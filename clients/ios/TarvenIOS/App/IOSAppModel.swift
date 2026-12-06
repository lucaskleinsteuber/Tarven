import Combine
import Foundation
import UIKit

@MainActor
final class IOSAppModel: ObservableObject {
  enum Phase { case connection, trust, pairing, setup, profiles, library }
  @Published private(set) var phase: Phase = .connection
  @Published private(set) var connection: IOSStoredConnection?
  @Published private(set) var session: IOSProfileSession? {
    didSet { if session?.user.id != oldValue?.user.id { reloadInterface() } }
  }
  /// Settings › Interface of the open profile on this device.
  @Published private(set) var interface = IOSInterfacePreferences()
  private let interfaceStore = IOSInterfacePreferencesStore()

  private func reloadInterface() {
    guard let server = connection?.serverID, let profile = session?.user.id else {
      interface = IOSInterfacePreferences()
      return
    }
    interface = interfaceStore.load(serverID: server, profileID: profile)
  }

  func saveInterface(_ value: IOSInterfacePreferences) {
    let before = interface
    interface = value.normalized
    guard let server = connection?.serverID, let profile = session?.user.id else { return }
    interfaceStore.save(interface, serverID: server, profileID: profile)
    writeProfilePreferences(from: before, to: interface)
  }

  /// The profile's choices as the server last answered ("profile-preferences-v1").
  private var storedProfilePreferences = IOSSharedPreferences()

  /// Home's rows and the start screen chosen in any app follow the profile here.
  private func adoptProfilePreferences(client: IOSAPIClient, profileID: UUID) {
    storedProfilePreferences = IOSSharedPreferences()
    guard capabilities?.capabilities?.contains(IOSProfilePreferenceSync.feature) == true else {
      return
    }
    Task {
      guard let response = try? await client.profilePreferences(),
        session?.user.id == profileID
      else { return }
      storedProfilePreferences = response.preferences
      let next = IOSProfilePreferenceSync.applying(response.preferences, to: interface)
      guard next != interface, let server = connection?.serverID else { return }
      interface = next
      interfaceStore.save(next, serverID: server, profileID: profileID)
    }
  }

  private func writeProfilePreferences(
    from before: IOSInterfacePreferences, to after: IOSInterfacePreferences
  ) {
    guard capabilities?.capabilities?.contains(IOSProfilePreferenceSync.feature) == true,
      let connection, let session
    else { return }
    let change = IOSProfilePreferenceSync.change(
      from: before, to: after, stored: storedProfilePreferences)
    guard !change.isEmpty else { return }
    let client = makeClient(connection: connection, session: session)
    Task {
      if let response = try? await client.saveProfilePreferences(change),
        self.session?.user.id == session.user.id
      {
        storedProfilePreferences = response.preferences
      }
    }
  }
  @Published private(set) var inspected: IOSInspectedServer?
  /// The inspected server has no owner yet and can be set up here (setup-code-v1).
  @Published private(set) var inspectedNeedsSetup = false
  /// The owner made during setup, while the viewing PIN still has to be set.
  @Published private(set) var setupSignedIn: IOSStoredConnection?
  @Published private(set) var pairing: IOSPairingStart?
  /// This device asked to be let in and waits for the owner ("device-requests-v1"); nil shows the
  /// code entry instead.
  @Published private(set) var deviceRequest: IOSDeviceRequestController?
  /// The devices waiting to be let in, for the owner's banner and Settings.
  let waitingDevices = IOSPendingDeviceRequests()
  @Published private(set) var profiles: [IOSWatchingProfile] = []
  @Published private(set) var isBusy = false
  @Published private(set) var error: String?
  /// The saved server did not answer at all, probably asleep: shown as a hint, not as an error.
  @Published private(set) var savedServerUnreachable = false
  /// "Mac" or "Linux PC" when the saved server runs inside the Tarven app there: its owner starts
  /// it by opening Tarven, and this device doesn't try to wake it.
  var savedServerAppHost: String? { connection.flatMap { IOSWakeOnLan.appHost(for: $0.serverID) } }
  @Published var selectedProfile: IOSWatchingProfile?
  /// "Who's watching?" opens the profile this device starts with only once, never after Switch Profile.
  private var startingProfileOffered = false
  @Published private(set) var defaultProfileIDs = IOSDefaultProfile.chosen()
  /// The profile without a PIN that opens by itself right now.
  @Published private var startingProfileID: UUID?
  /// The profile the server ended (not the person): it opens again by itself when it has no PIN.
  private var reopenProfileID: UUID?
  private var isConfirmingDeviceRejection = false
  /// Servers with "profile-sessions-renew-v1" end an unused profile themselves; older servers end
  /// it 12 hours after it was opened, so the app follows that deadline.
  private var closesProfileOnOwnClock: Bool { capabilities?.supportsProfileSessionRenewal != true }

  /// The profile choice stays hidden while Tarven opens the chosen profile by itself: before the
  /// list arrives when one was chosen on this device, and while it opens (owner, 30.11.2026).
  var waitsForStartingProfile: Bool {
    guard session == nil, selectedProfile == nil, error == nil else { return false }
    if startingProfileID != nil { return true }
    return !startingProfileOffered && profiles.isEmpty && !defaultProfileIDs.isEmpty
  }
  /// Counts rejected PINs, so the entry clears and shakes even when the message repeats.
  @Published private(set) var pinRejections = 0
  @Published private(set) var detailRefresh = UUID()
  let browser = IOSBonjourBrowser()
  /// Genre shelves for Home, built from the preloaded Movies and TV Shows pages.
  @Published private(set) var homeGenres: [IOSHomeGenreRow] = []
  let movies = IOSLibraryListing(kind: .movie)
  let shows = IOSLibraryListing(kind: .series)
  let artwork = IOSArtworkPipeline()
  @Published var progressWarning: String?
  @Published private(set) var capabilities: IOSCapabilities?
  @Published private(set) var watchlistItems: [IOSCatalogItem] = []
  @Published private(set) var watchlistIds: Set<UUID> = []
  @Published private(set) var home: IOSHome?

  var supportsWatchlist: Bool { capabilities?.supportsWatchlistAndPeople ?? false }
  var supportsCollections: Bool { capabilities?.supportsCollections ?? false }
  var supportsCollectionsV3: Bool { capabilities?.supportsCollectionsV3 ?? false }
  var supportsScrubPreviews: Bool { capabilities?.supportsScrubPreviews ?? false }
  var supportsFileChecks: Bool { capabilities?.supportsFileChecks ?? false }
  var supportsSuggestions: Bool { capabilities?.supportsSuggestions ?? false }
  var supportsWrapped: Bool { capabilities?.supportsWrapped ?? false }
  var supportsMonthlyWrapped: Bool { capabilities?.supportsMonthlyWrapped ?? false }
  var supportsAdaptiveStreaming: Bool { capabilities?.supportsAdaptiveStreaming ?? false }
  var supportsWishes: Bool { capabilities?.supportsWishes ?? false }
  /// A title's Subtitles with AI: owners and administrators of a server that has tasks, as on the Mac.
  var canGiveAITasks: Bool {
    capabilities?.supportsAITasks == true
      && IOSAdminPermissions(role: session?.user.role, accessMode: session?.user.accessMode)
        .administrator
  }
  /// A page Settings opens next, such as AI Subtitles from a title's Subtitles with AI.
  @Published var requestedSettingsPage: IOSSettingsPage?
  var supportsPeople: Bool { capabilities?.supportsPeople ?? false }
  var isWishAdmin: Bool { IOSWishPresentation.isAdministrator(session?.user) }
  @Published private(set) var wishSummary: IOSWishSummaryResponse?
  @Published var wishNotificationsEnabled: Bool = IOSWishNotificationCenter.shared
    .isEnabledInSettings
  @Published var wishesPresented = false
  let wishPosterBytes = IOSWishPosterByteCache()
  private var previousWishSummary: IOSWishSummaryResponse?
  private var wishSummaryTask: Task<Void, Never>?

  var wishBadgeCount: Int {
    guard supportsWishes else { return 0 }
    return IOSWishPresentation.badgeCount(summary: wishSummary, isAdmin: isWishAdmin)
  }
  @Published private(set) var homeLoading = false
  @Published private(set) var homeError: String?
  @Published private(set) var libraryRefresh = UUID()
  @Published private(set) var pendingProgress: [UUID: IOSProgressSnapshot] = [:]
  @Published private(set) var acknowledgedProgress: [UUID: IOSPlaybackProgress] = [:]
  @Published private var mutationSummaries: [UUID: IOSCatalogItem] = [:]
  /// Watch Now on a suggestion in the player: Home closes the player and plays this title.
  @Published var suggestedPlaybackItem: IOSCatalogItem?
  /// Counts requests to close the player; the screen showing it closes it.
  @Published private(set) var remoteStopRequests = 0
  /// The player on screen.
  private weak var openPlayer: IOSPlaybackController?
  /// Downloads on this device; the synthetic UI fixtures get an empty store of their own.
  let offline: IOSOfflineStore
  enum OfflineMode: Equatable {
    case choosing
    case open(IOSOfflineSession)
  }
  /// Tarven without the server, showing only this device's downloads.
  @Published private(set) var offlineMode: OfflineMode?
  /// Wrong PINs in the offline mode, which no server limits.
  @Published private(set) var offlinePinLock = IOSOfflinePinLock()
  private var syncTask: Task<Void, Never>?
  private var progressObserver: Task<Void, Never>?
  private var refreshTask: Task<Void, Never>?
  private var deferredRefresh = false
  private var homeRequest = UUID()
  var playerPresented = false {
    didSet { if !playerPresented && deferredRefresh { scheduleLibraryRefresh() } }
  }

  /// The name the Mac and other devices show for this one.
  var deviceName: String {
    IOSDeviceName.display(
      systemName: UIDevice.current.name, model: UIDevice.current.model,
      tag: UIDevice.current.identifierForVendor)
  }
  private let credentials = IOSCredentialStore()
  let environment: IOSAppEnvironment
  private var generation = UUID()
  private var task: Task<Void, Never>?
  private var expiry: Task<Void, Never>?
  private var started = false
  /// Waking the server is for someone who just opened Tarven or pressed Try Again, not for a
  /// screen left on for hours.
  private var wakeAllowedUntil: Date?
  private var isForeground = true
  private var outboxTransition: Task<Void, Never>?

  var client: IOSAPIClient? {
    guard let connection, let session else { return nil }
    return makeClient(connection: connection, session: session)
  }

  var browsePreferences: IOSBrowsePreferenceStore { environment.browsePreferences }
  /// The setup assistant: introduction, guided connection and the tour.
  let setupGuide: IOSSetupGuide
  private var setupGuideObservation: AnyCancellable?

  init(customEnvironment: IOSAppEnvironment? = nil, forceFixture: Bool = false) {
    #if DEBUG
      let fixture =
        forceFixture || IOSUITestScenario.current != nil
        || IOSAppEnvironment.isRunningHostedUnitTests
      let assistantFixture =
        !forceFixture && ProcessInfo.processInfo.environment["TARVEN_IOS_ASSISTANT"] == "1"
    #else
      let fixture = false
      let assistantFixture = false
    #endif
    environment = customEnvironment ?? IOSAppEnvironment.current()
    offline = Self.offlineStore(fixture: fixture)
    if !fixture { convertedBackground = IOSConvertedBackground(store: offline) }
    if !fixture { IOSTestEdition.forgetLeftoversAfterReinstall() }
    let alreadyConnected = !fixture && (try? IOSCredentialStore().load()) != nil
    setupGuide = IOSSetupGuide(
      defaults: fixture
        ? (UserDefaults(suiteName: "Tarven.IOS.SetupGuide.\(UUID().uuidString)") ?? .standard)
        : .standard,
      alreadySetUp: alreadyConnected || (fixture && !assistantFixture))
    setupGuideObservation = setupGuide.objectWillChange.sink { [weak self] _ in
      self?.objectWillChange.send()
    }
    IOSProfilePhotoCache.shared.loader = { [weak self] id, revision in
      guard let self, let connection = self.connection else { throw IOSCoreError.profileRequired }
      return try await self.makeClient(connection: connection).profilePhoto(
        id: id, revision: revision)
    }
  }

  #if DEBUG
    static func layoutFixture(
      scenario: IOSUITestScenario = .library,
      phase targetPhase: Phase? = nil
    ) async -> IOSAppModel {
      let model = IOSAppModel(customEnvironment: .fixture(scenario: scenario), forceFixture: true)
      model.started = true
      model.connection = IOSUITestFixtures.connection
      model.capabilities = IOSCapabilities(
        formatVersion: 2, minimumClientVersion: "1.0",
        capabilities: [
          "device-authorization-v1", "library-state-v1", "watchlist-people-v1",
          "scrub-previews-v1", "wishes-v1", "year-wrapped-v1",
          "screen-time-v1", "security-v1", "power-now-v1", "converted-downloads-v1",
        ])
      let resolvedPhase = targetPhase ?? (scenario == .profiles ? .profiles : .library)
      model.phase = resolvedPhase
      switch resolvedPhase {
      case .connection:
        model.connection = nil
      case .pairing:
        model.pairing = IOSPairingStart(
          id: UUID(), code: "48291736", secret: String(repeating: "S", count: 43),
          expiresAt: IOSUITestFixtures.expiry, pollIntervalSeconds: 5)
      case .profiles:
        await model.refreshProfiles()
      case .library:
        let activeSession =
          scenario == .admin ? IOSUITestFixtures.ownerSession : IOSUITestFixtures.session
        model.session = activeSession
        await model.loadHome()
      case .trust, .setup:
        break
      }
      return model
    }
  #endif

  /// The synthetic UI fixtures never see or start real downloads.
  private static func offlineStore(fixture: Bool) -> IOSOfflineStore {
    guard fixture else { return .shared }
    return IOSOfflineStore(
      root: FileManager.default.temporaryDirectory.appendingPathComponent(
        "TarvenIOSFixtureDownloads-\(UUID().uuidString)", isDirectory: true),
      transfers: false)
  }

  var supportsProfilePersonalization: Bool {
    capabilities?.supportsProfilePersonalization ?? false
  }

  /// The signed-in profile was renamed or got a new picture.
  func updateProfileUser(_ user: IOSUser) {
    if let session, session.user.id == user.id {
      self.session = IOSProfileSession(
        user: user, sessionId: session.sessionId, token: session.token,
        expiresAt: session.expiresAt)
    }
    if let index = profiles.firstIndex(where: { $0.id == user.id }) {
      let old = profiles[index]
      profiles[index] = IOSWatchingProfile(
        id: old.id, name: user.shownName, role: old.role, needsPinSetup: old.needsPinSetup,
        pinProtectionEnabled: old.pinProtectionEnabled, pictureKey: user.pictureKey,
        pictureRevision: user.pictureRevision ?? 0, ageLimit: user.ageLimit)
      if let connection {
        offline.refreshCards(serverID: connection.serverID, profiles: [profiles[index]])
      }
    }
  }

  func start() async {
    guard !started else { return }
    started = true
    #if DEBUG
      if let scenario = IOSUITestScenario.current {
        connection = IOSUITestFixtures.connection
        capabilities = IOSCapabilities(
          formatVersion: 2, minimumClientVersion: "1.0",
          capabilities: [
            "device-authorization-v1", "library-state-v1", "watchlist-people-v1",
            "scrub-previews-v1",
          ]
            + (scenario == .admin
              ? ["security-v1", "power-now-v1", "ai-tasks-v1", "server-speech-v1"] : []))
        if scenario == .profiles {
          phase = .profiles
          await refreshProfiles()
        } else {
          let fixture =
            scenario == .showcase
            ? IOSShowcaseTransport.session
            : scenario == .admin ? IOSUITestFixtures.ownerSession : IOSUITestFixtures.session
          session = fixture
          phase = .library
          activateProgress(connection: IOSUITestFixtures.connection, session: fixture)
        }
        return
      }
    #endif
    allowWaking()
    do {
      connection = environment.allowsPersistentCredentials ? try credentials.load() : nil
      if connection != nil { await reconnect() } else { startDiscovery() }
    } catch {
      self.error = "The saved connection could not be read. Try connecting again."
      startDiscovery()
    }
  }

  func inspect(address: String) {
    guard !isBusy else { return }
    let url: URL
    do { url = try IOSServerAddress.normalize(address) } catch {
      self.error = error.localizedDescription
      return
    }
    let run = beginWork()
    task = Task {
      defer { finish(run) }
      do {
        let candidate = try await IOSAPIClient.inspect(
          baseURL: url, transport: environment.transport)
        let capabilities = try await makeClient(inspected: candidate).capabilities()
        try validate(capabilities)
        guard current(run) else { return }
        self.capabilities = capabilities
        guard candidate.info.isSetup || capabilities.supportsSetupCode else {
          throw IOSCoreError.server(
            status: 409, code: "setup_required",
            message:
              "Set up this server in Tarven on the Mac or Linux computer that runs it first.",
            retryAfter: nil)
        }
        inspectedNeedsSetup = !candidate.info.isSetup
        inspected = candidate
        phase = .trust
        browser.stop()
      } catch { show(error, run: run) }
    }
  }

  func reconnect(userInitiated: Bool = false) async {
    guard let saved = connection, !isBusy else { return }
    if userInitiated { allowWaking(explicit: true) }
    let run = beginWork()
    defer { finish(run) }
    if savedServerUnreachable { wakeIfAllowed(saved.serverID) }
    // A sleeping server does not answer at all, and every try waits for a timeout. After a few
    // seconds the "server is off" hint shows while the tries go on.
    let hint = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(5)) } catch { return }
      guard let self, self.current(run), self.phase == .connection else { return }
      self.savedServerUnreachable = true
      self.wakeIfAllowed(saved.serverID)
    }
    defer { hint.cancel() }
    do {
      let candidate = try await inspectKnownServer(saved, run: run)
      guard current(run) else { return }
      var relocated = saved.relocating(to: candidate.baseURL)
      let caps = try await makeClient(connection: relocated).capabilities()
      try validate(caps)
      self.capabilities = caps
      if let pending = relocated.pendingAcknowledgement {
        let receipt = try await makeClient(connection: relocated).acknowledgePairing(
          id: pending.id, secret: pending.secret)
        guard receipt.acknowledged else { throw IOSCoreError.invalidResponse }
        relocated.pendingAcknowledgement = nil
      }
      guard current(run) else { return }
      try saveCredentials(relocated)
      connection = relocated
      savedServerUnreachable = false
      wakeSignalSentAt = nil
      let discovered = browser.servers.filter { $0.serverID == saved.serverID }
        .flatMap { [$0.baseURL] + $0.alternativeURLs }
      IOSWakeOnLan.rememberResolving(
        serverID: saved.serverID, info: candidate.info,
        hosts: ([candidate.baseURL] + discovered).compactMap(\.host))
      try await loadProfiles(run: run)
    } catch {
      if current(run), IOSServerReachability.isUnreachable(error) {
        savedServerUnreachable = true
        self.error = nil
      } else {
        savedServerUnreachable = false
        show(error, run: run)
      }
      if current(run) {
        phase = .connection
        startDiscovery()
      }
    }
  }

  /// The app may wake the server for ten minutes. Someone asking for it (Try Again, Wake Server)
  /// also ends the quiet hour after a sleep timer.
  private func allowWaking(explicit: Bool = false) {
    wakeAllowedUntil = Date().addingTimeInterval(600)
    if explicit { IOSSleepTimerWakeRule.clear() }
  }

  /// What Settings shows about waking the saved server.
  var wakeOnLanStatus: IOSWakeOnLan.Status {
    connection.map { IOSWakeOnLan.status(for: $0.serverID) }
      ?? IOSWakeOnLan.Status(cards: 0, addresses: 0, appHost: nil)
  }
  /// Whether Wake Server is waiting for the server it woke.
  @Published private(set) var isWakingServer = false
  /// When this device first sent a wake signal to the server that doesn't answer yet; the
  /// "server is off" screen then says it is waking the server and counts the seconds.
  @Published private(set) var wakeSignalSentAt: Date?

  private func noteWakeSignal() {
    guard wakeOnLanStatus.canWake else { return }
    if !IOSWakeOnLan.Waking.isWaking(since: wakeSignalSentAt) { wakeSignalSentAt = Date() }
  }

  /// Sends the Wake-on-LAN packet once, when someone asks for it.
  func sendWakeSignal() {
    guard let saved = connection else { return }
    IOSWakeOnLan.wake(serverID: saved.serverID)
  }

  /// Wake Server on the "server is off" screen: sends the packet now and again every ten seconds,
  /// and connects as soon as the server answers, for up to two minutes.
  func wakeServerNow() async {
    guard let saved = connection, !isWakingServer, wakeOnLanStatus.canWake else { return }
    isWakingServer = true
    defer { isWakingServer = false }
    allowWaking(explicit: true)
    noteWakeSignal()
    let deadline = Date().addingTimeInterval(TimeInterval(IOSWakeOnLan.Plan.totalSeconds))
    while Date() < deadline, phase == .connection, connection?.serverID == saved.serverID {
      IOSWakeOnLan.wake(serverID: saved.serverID)
      do { try await Task.sleep(for: .seconds(IOSWakeOnLan.Plan.resendSeconds)) } catch { return }
      if !isBusy { await reconnect() }
    }
  }

  private func wakeIfAllowed(_ serverID: UUID) {
    guard isForeground, let until = wakeAllowedUntil, until > Date(),
      IOSSleepTimerWakeRule.mayWakeAutomatically()
    else { return }
    IOSWakeOnLan.wake(serverID: serverID)
    noteWakeSignal()
  }

  /// Stops trying the saved server, so another one can be chosen at once.
  func stopReconnecting() {
    guard phase == .connection, connection != nil else { return }
    retireWork()
    savedServerUnreachable = false
    wakeSignalSentAt = nil
    error = nil
    startDiscovery()
  }

  /// After the server's fingerprint is trusted. A server that lists waiting devices
  /// ("device-requests-v1") gets a request with a code to compare, which the owner allows on
  /// tarven.local or in another Tarven app; older servers ask for the 8-digit code made there.
  func beginPairing() {
    guard !isBusy, let inspected else { return }
    retireWork()
    error = nil
    pairing = nil
    deviceRequest = nil
    if inspectedNeedsSetup {
      phase = .setup
    } else {
      phase = .pairing
      if capabilities?.supportsDeviceRequests == true { startDeviceRequest(inspected) }
    }
  }

  /// Asks the server to let this device in and waits, with a new code every five minutes.
  private func startDeviceRequest(_ inspected: IOSInspectedServer) {
    let controller = IOSDeviceRequestController(
      transport: IOSPinnedDeviceRequests(client: makeClient(inspected: inspected)),
      deviceName: deviceName)
    deviceRequest = controller
    let run = generation
    task = Task { [weak self] in
      await controller.run { [weak self] authentication in
        guard let self, self.current(run) else { throw CancellationError() }
        let paired = try inspected.connection(authentication: authentication)
        IOSWakeOnLan.rememberResolving(
          serverID: inspected.info.serverId, info: inspected.info,
          hosts: [inspected.baseURL.host].compactMap { $0 })
        try self.saveCredentials(paired)
        self.connection = paired
      }
      guard let self, self.current(run), controller.phase == .approved else { return }
      self.isBusy = true
      defer { self.finish(run) }
      do { try await self.loadProfiles(run: run) } catch { self.show(error, run: run) }
      if self.current(run) { self.deviceRequest = nil }
    }
  }

  /// "Ask Again" after the owner said no or the request failed.
  func retryDeviceRequest() {
    guard !isBusy, let inspected, phase == .pairing else { return }
    retireWork()
    error = nil
    startDeviceRequest(inspected)
  }

  /// "Enter a Code Instead": the request is withdrawn and the code entry shows.
  func enterCodeInstead() {
    guard phase == .pairing, let request = deviceRequest else { return }
    retireWork()
    deviceRequest = nil
    error = nil
    Task { await request.cancel() }
  }

  /// A client for the inspected server before this device is signed in (setup and moves).
  func inspectedClient() -> IOSAPIClient? {
    inspected.map { makeClient(inspected: $0) }
  }

  /// Sets up the inspected server: the first owner with the code from the server computer, this
  /// device signed in, and the owner's viewing PIN.
  func setUpServer(code: String, ownerName: String, password: String, pin: String) {
    guard !isBusy, let inspected, let setupCode = IOSServerMoveText.setupCode(code) else { return }
    let run = beginWork()
    task = Task {
      defer { finish(run) }
      do {
        // A try whose PIN step failed already created the owner: only the PIN is sent again.
        let paired: IOSStoredConnection
        if let signedIn = setupSignedIn {
          paired = signedIn
        } else {
          let auth = try await makeClient(inspected: inspected).setupOwner(
            code: setupCode, ownerName: ownerName.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password, deviceName: deviceName)
          guard current(run) else { return }
          paired = try inspected.connection(authentication: auth)
          try saveCredentials(paired)
          connection = paired
          setupSignedIn = paired
        }
        try await makeClient(connection: paired).initializeProfiles(password: password, pin: pin)
        setupSignedIn = nil
        inspectedNeedsSetup = false
        guard current(run) else { return }
        IOSWakeOnLan.rememberResolving(
          serverID: inspected.info.serverId, info: inspected.info,
          hosts: [inspected.baseURL.host].compactMap { $0 })
        try await loadProfiles(run: run)
      } catch {
        if let failure = error as? IOSCoreError,
          let text = IOSServerMoveText.problem(failure.problemCode)
        {
          if current(run) { self.error = text }
        } else {
          show(error, run: run)
        }
      }
    }
  }

  /// After a move into the inspected server: it restarts with the old server's data, and this
  /// device connects again like any other.
  func finishedMoveIntoServer() {
    inspectedNeedsSetup = false
    inspected = nil
    phase = .connection
    startDiscovery()
  }

  /// Pairs this device with the code from the main device.
  func pair(code: String) {
    guard !isBusy, let inspected else { return }
    let digits = code.filter(\.isNumber)
    guard digits.count == 8 else {
      error = "Enter the 8-digit code from another Tarven app or the browser."
      return
    }
    let run = beginWork()
    task = Task {
      defer { finish(run) }
      do {
        let auth = try await makeClient(inspected: inspected).redeemPairingCode(
          digits, deviceName: deviceName)
        guard current(run) else { return }
        let paired = try inspected.connection(authentication: auth)
        IOSWakeOnLan.rememberResolving(
          serverID: inspected.info.serverId, info: inspected.info,
          hosts: [inspected.baseURL.host].compactMap { $0 })
        try saveCredentials(paired)
        connection = paired
        try await loadProfiles(run: run)
      } catch { show(error, run: run) }
    }
  }

  func cancelPairing() {
    let pending = pairing
    let server = inspected
    let request = deviceRequest
    deviceRequest = nil
    let unclaimed: IOSStoredConnection?
    if let pending, let saved = connection, saved.pendingAcknowledgement?.id == pending.id {
      unclaimed = saved
    } else {
      unclaimed = nil
    }
    retireWork()
    if unclaimed != nil {
      do { try deleteCredentials() } catch { self.error = error.localizedDescription }
      connection = nil
    }
    pairing = nil
    inspected = nil
    inspectedNeedsSetup = false
    phase = .connection
    startDiscovery()
    Task {
      // The receipt may have committed even when its response was lost. A
      // credential saved before acknowledgement lets cancellation revoke it.
      if let unclaimed { try? await makeClient(connection: unclaimed).disconnectDevice() }
      await request?.cancel()
      if let pending, let server {
        _ = try? await makeClient(inspected: server).cancelPairing(
          id: pending.id, secret: pending.secret)
      }
    }
  }

  func openProfile(_ profile: IOSWatchingProfile, pin: String? = nil) {
    guard !isBusy, !profile.needsPinSetup, let connection else { return }
    if profile.pinProtectionEnabled && pin == nil {
      selectedProfile = profile
      error = nil
      return
    }
    if let pin, !IOSProfilePIN.isValid(pin) {
      // Answered like any wrong PIN, so the length rule gives nothing away.
      error = IOSProfilePIN.incorrect
      pinRejections += 1
      return
    }
    let run = beginWork()
    task = Task { [self] in
      defer { finish(run) }
      do {
        let opened = try await makeClient(connection: connection).unlockProfile(
          id: profile.id, pin: pin)
        guard current(run) else { return }
        guard opened.user.id == profile.id, let end = IOSServerDate.parse(opened.expiresAt),
          end > Date()
        else { throw IOSCoreError.invalidResponse }
        session = opened
        startingProfileID = nil
        selectedProfile = nil
        rememberForOffline(profile, pin: pin, serverID: connection.serverID)
        phase = .library
        browser.stop()
        activateProgress(connection: connection, session: opened)
        adoptHouseholdLanguages(connection: connection, session: opened)
        adoptProfilePreferences(
          client: makeClient(connection: connection, session: opened), profileID: opened.user.id)
        expiry?.cancel()
        expiry = Task { [weak self] in
          do { try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow))) } catch {
            return
          }
          guard !Task.isCancelled, let self, self.session?.sessionId == opened.sessionId,
            self.closesProfileOnOwnClock
          else {
            return
          }
          self.expiry = nil
          await self.switchProfile(reopening: true)
        }
      } catch { show(error, run: run) }
    }
  }

  /// A profile without language choices of its own on this device starts with the household's
  /// ("household-languages-v1"), once.
  private func adoptHouseholdLanguages(
    connection: IOSStoredConnection, session: IOSProfileSession
  ) {
    let store = environment.preferences
    guard capabilities?.supportsHouseholdLanguages == true,
      store.takesHouseholdLanguages(serverID: connection.serverID, profileID: session.user.id)
    else { return }
    let client = makeClient(connection: connection, session: session)
    Task {
      guard let languages = try? await client.householdLanguages() else { return }
      store.adoptHouseholdLanguages(
        languages, serverID: connection.serverID, profileID: session.user.id)
    }
  }

  /// "Start with This Profile": this device opens the profile by itself when Tarven starts.
  func setDefaultProfile(_ profile: IOSWatchingProfile, _ isDefault: Bool) {
    IOSDefaultProfile.set(profile, isDefault: isDefault, among: profiles)
    defaultProfileIDs = IOSDefaultProfile.chosen()
  }

  private func offerStartingProfile() {
    guard !startingProfileOffered, session == nil, selectedProfile == nil else { return }
    startingProfileOffered = true
    guard let profile = IOSDefaultProfile.starting(in: profiles, chosen: defaultProfileIDs) else {
      return
    }
    if profile.pinProtectionEnabled {
      selectedProfile = profile
    } else {
      // Opens once the profile list's own work has finished.
      startingProfileID = profile.id
      Task { [weak self] in self?.openProfile(profile) }
    }
  }

  func cancelProfileSelection() {
    retireWork()
    startingProfileID = nil
    selectedProfile = nil
    error = nil
  }

  /// `reopening`: the server's deadline ended the profile, not the person.
  func switchProfile(reopening: Bool = false) async {
    reopenProfileID = reopening ? session?.user.id : nil
    startingProfileOffered = true
    startingProfileID = nil
    let old = client
    retireWork()
    clearPersonalState()
    phase = .profiles
    isBusy = true
    let run = generation
    defer { finish(run) }
    if let old { try? await old.endProfile() }
    do { try await loadProfiles(run: run) } catch { show(error, run: run) }
  }

  func refreshProfiles() async {
    guard !isBusy, connection != nil, session == nil, selectedProfile == nil else { return }
    let run = beginWork()
    defer { finish(run) }
    do { try await loadProfiles(run: run) } catch { show(error, run: run) }
  }

  func disconnect() async {
    let stored = connection
    retireWork()
    clearPersonalState()
    connection = nil
    inspected = nil
    pairing = nil
    phase = .connection
    do { try deleteCredentials() } catch { self.error = error.localizedDescription }
    startDiscovery()
    // Nothing of this server stays behind: stored artwork and its wake address go too.
    await artwork.removeStored()
    guard let stored else { return }
    IOSWakeOnLan.forget(serverID: stored.serverID)
    offline.forget(serverID: stored.serverID)
    do {
      try await makeClient(connection: stored).disconnectDevice()
    } catch let failure as IOSCoreError where failure.isAuthenticationFailure {
      // The server had already removed this device.
    } catch {
      if self.error == nil {
        self.error =
          "This \(IOSDesign.deviceName) is disconnected, but the server could not be told. Remove it under Settings › Profiles and Devices in another Tarven app or a browser."
      }
    }
  }

  func handleSessionFailure(_ failure: Error) {
    guard let core = failure as? IOSCoreError else { return }
    if core.code == "invalid_profile_pin" || core.code == "invalid_pin_format" { return }
    // The server moved to another computer: find it at its new address and keep the pairing.
    if core.code == "server_moved" {
      retireWork()
      error = nil
      Task { await reconnect() }
      return
    }
    if core == .identityMismatch {
      retireWork()
      clearPersonalState()
      phase = .connection
      error = core.localizedDescription
      startDiscovery()
    } else if core.statusCode == 401
      || ["profile_session_expired", "profile_session_revoked", "device_session_revoked"].contains(
        core.code ?? "")
    {
      if core.code != "device_session_revoked", session == nil {
        // A request that still carried the ended profile can answer after the profile closed.
        // Only a refusal of the device's own credential means it must be paired again.
        Task { await confirmDeviceRejection() }
        return
      }
      let deviceRejected = core.code == "device_session_revoked"
      reopenProfileID = core.code == "profile_session_revoked" ? nil : session?.user.id
      retireWork()
      clearPersonalState()
      if deviceRejected {
        phase = .connection
        startDiscovery()
        error = "Pair this device with your server again."
      } else {
        phase = .profiles
        let run = generation
        isBusy = true
        task = Task {
          defer { finish(run) }
          do { try await loadProfiles(run: run) } catch { show(error, run: run) }
        }
      }
    }
  }

  private func confirmDeviceRejection() async {
    guard let connection, !isConfirmingDeviceRejection else { return }
    isConfirmingDeviceRejection = true
    defer { isConfirmingDeviceRejection = false }
    do {
      _ = try await makeClient(connection: connection).profiles()
    } catch let failure as IOSCoreError
      where failure.statusCode == 401 || failure.code == "device_session_revoked"
    {
      guard self.connection == connection, session == nil else { return }
      handleSessionFailure(
        IOSCoreError.server(
          status: 401, code: "device_session_revoked", message: failure.localizedDescription,
          retryAfter: nil))
    } catch {}
  }

  func enterBackground() {
    isForeground = false
    deactivateProgress()
    refreshTask?.cancel()
    refreshTask = nil
    wishSummaryTask?.cancel()
    wishSummaryTask = nil
    browser.stop()
  }

  func enterForeground() {
    isForeground = true
    allowWaking()
    scheduleLibraryRefresh()
    if phase == .connection { startDiscovery() }
    // The server may have been woken meanwhile, for example by opening Tarven on a Mac.
    if phase == .connection, savedServerUnreachable { Task { await reconnect() } }
    if phase == .profiles, selectedProfile == nil { Task { await refreshProfiles() } }
    if let session, closesProfileOnOwnClock, let date = IOSServerDate.parse(session.expiresAt),
      date <= Date()
    {
      Task { await switchProfile(reopening: true) }
    } else if let connection, let session {
      activateProgress(connection: connection, session: session)
    }
  }

  func updateSummary(_ item: IOSCatalogItem) {
    mutationSummaries[item.id] = nil
    movies.update(item)
    shows.update(item)
  }

  func applyMutationSummary(_ item: IOSCatalogItem) {
    updateSummary(item)
    mutationSummaries[item.id] = item
    if mutationSummaries.count > 256,
      let oldest = mutationSummaries.keys.first(where: { $0 != item.id })
    {
      mutationSummaries.removeValue(forKey: oldest)
    }
  }

  func makeClient(connection: IOSStoredConnection, session: IOSProfileSession? = nil)
    -> IOSAPIClient
  {
    IOSAPIClient(connection: connection, session: session, transport: environment.transport)
  }

  private func makeClient(inspected: IOSInspectedServer) -> IOSAPIClient {
    IOSAPIClient(inspected: inspected, transport: environment.transport)
  }

  private func saveCredentials(_ connection: IOSStoredConnection) throws {
    if environment.allowsPersistentCredentials { try credentials.save(connection) }
  }

  private func deleteCredentials() throws {
    if environment.allowsPersistentCredentials { try credentials.delete() }
  }

  private func startDiscovery() {
    if environment.allowsDiscovery { browser.start() }
  }

  private func inspectKnownServer(_ saved: IOSStoredConnection, run: UUID) async throws
    -> IOSInspectedServer
  {
    var lastFailure: Error = URLError(.cannotConnectToHost)
    for delay in [0, 3, 6, 12] {
      guard current(run) else { throw CancellationError() }
      if delay > 0 {
        startDiscovery()
        try await Task.sleep(for: .seconds(delay))
      }
      guard current(run) else { throw CancellationError() }
      let discovered = browser.servers.filter { $0.serverID == saved.serverID }
        .flatMap { [$0.baseURL] + $0.alternativeURLs }
      var tried: Set<URL> = []
      var queue = [saved.baseURL] + discovered
      var index = 0
      while index < queue.count {
        let address = queue[index]
        index += 1
        guard tried.insert(address).inserted else { continue }
        do {
          let candidate = try await IOSAPIClient.inspect(
            baseURL: address, transport: environment.transport)
          guard current(run) else { throw CancellationError() }
          try candidate.validate(against: saved)
          // A server that moved still answers here; follow it to its new computer.
          if let moved = candidate.info.moved {
            queue += moved.followable(for: saved.serverID, tried: tried)
            lastFailure = URLError(.cannotConnectToHost)
            continue
          }
          return candidate
        } catch {
          guard current(run) else { throw CancellationError() }
          // An address found on the network may be a stale entry or another computer; only the
          // saved address itself proves that the server's identity changed.
          if address != saved.baseURL, (error as? IOSCoreError) == .identityMismatch { continue }
          guard (error as? IOSCoreError)?.isTransient == true || error is URLError else {
            throw error
          }
          lastFailure = error
        }
      }
    }
    throw lastFailure
  }

  private func loadProfiles(run: UUID) async throws {
    guard current(run), let connection else { return }
    phase = .profiles
    let result = try await makeClient(connection: connection).profiles()
    guard current(run) else { return }
    let discovered = browser.servers.filter { $0.serverID == connection.serverID }
      .flatMap { [$0.baseURL] + $0.alternativeURLs }
    IOSWakeOnLan.rememberResolving(
      serverID: connection.serverID,
      wakeOnLanAddresses: result.wakeOnLanAddresses,
      hosting: result.hosting,
      hosts: ([connection.baseURL] + discovered).compactMap(\.host))
    try IOSProtocolVersion.check(result.formatVersion)
    if result.managementSetupRequired {
      throw IOSCoreError.server(
        status: 409, code: "setup_required",
        message:
          "Finish profile setup in Tarven on the Mac or Linux computer that runs the server.",
        retryAfter: nil)
    }
    profiles = result.profiles
    offline.refreshCards(serverID: connection.serverID, profiles: profiles)
    error = nil
    phase = .profiles
    browser.stop()
    if let ended = reopenProfileID {
      reopenProfileID = nil
      if let profile = profiles.first(where: {
        $0.id == ended && !$0.pinProtectionEnabled && !$0.needsPinSetup && $0.closedUntil == nil
      }) {
        startingProfileOffered = true
        startingProfileID = profile.id
        Task { [weak self] in self?.openProfile(profile) }
        return
      }
    }
    offerStartingProfile()
  }

  private func validate(_ capabilities: IOSCapabilities) throws {
    try IOSProtocolVersion.check(capabilities.formatVersion)
    guard
      Set(["device-authorization-v1", "library-state-v1"]).isSubset(
        of: Set(capabilities.capabilities ?? []))
    else { throw IOSCoreError.unsupportedServer }
  }

  private func beginWork() -> UUID {
    retireWork()
    isBusy = true
    error = nil
    return generation
  }
  private func finish(_ run: UUID) {
    if generation == run {
      isBusy = false
      task = nil
    }
  }
  private func current(_ run: UUID) -> Bool { generation == run && !Task.isCancelled }
  private func show(_ failure: Error, run: UUID) {
    guard current(run), !(failure is CancellationError) else { return }
    if (failure as? IOSCoreError)?.code == "invalid_profile_pin" {
      error = IOSProfilePIN.incorrect
      pinRejections += 1
    } else {
      error = failure.localizedDescription
    }
    handleSessionFailure(failure)
  }
  private func retireWork() {
    generation = UUID()
    task?.cancel()
    task = nil
    isBusy = false
  }
  func playerOpened(_ controller: IOSPlaybackController) {
    openPlayer = controller
  }

  func playerClosed(_ controller: IOSPlaybackController) {
    if openPlayer === controller { openPlayer = nil }
    guard IOSRemoveWatchedDownloads.isOn else { return }
    for id in controller.finishedTitles where !controller.isOffline { offline.noteFinished(id) }
    offline.removeWatched()
  }

  private func clearPersonalState() {
    expiry?.cancel()
    expiry = nil
    if let connection, let session {
      offline.cancelPreparations(serverID: connection.serverID, profileID: session.user.id)
      offline.errorMessage = nil
    }
    session = nil
    selectedProfile = nil
    profiles = []
    waitingDevices.clear()
    movies.clear()
    shows.clear()
    homeGenres = []
    home = nil
    homeError = nil
    homeLoading = false
    homeRequest = UUID()
    progressWarning = nil
    pendingProgress.removeAll()
    acknowledgedProgress.removeAll()
    mutationSummaries.removeAll()
    suggestedPlaybackItem = nil
    downloadChoice = nil
    downloadChoiceTask?.cancel()
    downloadChoiceTask = nil
    downloadChoiceRequest = UUID()
    watchlistItems = []
    watchlistIds = []
    syncTask?.cancel()
    syncTask = nil
    progressObserver?.cancel()
    progressObserver = nil
    refreshTask?.cancel()
    refreshTask = nil
    deferredRefresh = false
    wishSummaryTask?.cancel()
    wishSummaryTask = nil
    wishSummary = nil
    previousWishSummary = nil
    wishesPresented = false
    wishPosterBytes.clear()
    Task { await artwork.clear() }
    playerPresented = false
    deactivateProgress()
  }

  func overlay(_ original: IOSCatalogItem) -> IOSCatalogItem {
    let item = mutationSummaries[original.id] ?? original
    if let pending = pendingProgress[item.id] {
      return item.replacing(
        progress: IOSPlaybackProgress(
          mediaId: item.id, positionMilliseconds: pending.position,
          durationMilliseconds: pending.duration, isCompleted: pending.finished,
          lastPlayedAt: item.progress?.lastPlayedAt, updatedAt: nil,
          revision: item.progress?.revision ?? 0, lastMutationId: nil))
    }
    if let progress = acknowledgedProgress[item.id],
      progress.revision >= (item.progress?.revision ?? 0)
    {
      return item.replacing(progress: progress)
    }
    return item
  }

  func loadHome() async {
    guard let api = client, let sessionID = session?.sessionId else { return }
    let request = UUID()
    homeRequest = request
    homeLoading = true
    defer { if homeRequest == request { homeLoading = false } }
    do {
      let value = try await api.home()
      guard !Task.isCancelled, session?.sessionId == sessionID, homeRequest == request else {
        return
      }
      let refreshed = value.continueWatching + value.favorites + value.recentlyAdded
      for item in refreshed { mutationSummaries[item.id] = nil }
      if let item = value.recommendation { mutationSummaries[item.id] = nil }
      home = value
      homeError = nil
      if supportsWishes && wishSummary == nil {
        Task { [weak self] in await self?.refreshWishSummary(notify: false) }
      }
      if supportsWatchlist {
        await loadWatchlist()
      }
    } catch {
      guard !Task.isCancelled, session?.sessionId == sessionID, homeRequest == request else {
        return
      }
      homeError = error.localizedDescription
      handleSessionFailure(error)
    }
  }

  func isWatchlisted(_ mediaId: UUID) -> Bool {
    watchlistIds.contains(mediaId)
  }

  func openWishesFromNotification() {
    guard session != nil, supportsWishes else { return }
    wishesPresented = true
  }

  func setWishNotificationsEnabled(_ enabled: Bool) async {
    wishNotificationsEnabled = enabled
    IOSWishNotificationCenter.shared.isEnabledInSettings = enabled
    if enabled {
      await IOSWishNotificationCenter.shared.requestPermissionOnFirstVisitIfNeeded()
    }
  }

  func updateWishSummaryFromPage(_ summary: IOSWishSummaryResponse) {
    wishSummary = summary
    previousWishSummary = summary
  }

  func refreshWishSummary(notify: Bool) async {
    guard let api = client?.background, let sessionID = session?.sessionId, supportsWishes else {
      return
    }
    wishSummaryTask?.cancel()
    let task = Task { [weak self] in
      guard let summary = try? await api.wishSummary() else { return }
      guard let self, !Task.isCancelled, self.session?.sessionId == sessionID else { return }
      let previous = self.previousWishSummary
      self.wishSummary = summary
      self.previousWishSummary = summary

      guard notify,
        let baseEvent = IOSWishPresentation.notificationEvent(
          previous: previous, current: summary, isAdmin: self.isWishAdmin)
      else { return }

      var latestWish: IOSWishSummary?
      if baseEvent.kind == .wishFulfilled,
        let fulfilled = try? await api.wishes(state: .fulfilled, offset: 0, limit: 5),
        !Task.isCancelled
      {
        latestWish =
          fulfilled.wishes.first {
            $0.userId == self.session?.user.id || $0.seenByWisherAt == nil
          } ?? fulfilled.wishes.first
      } else if baseEvent.kind == .newWishes,
        let opened = try? await api.wishes(state: .open, offset: 0, limit: 5),
        !Task.isCancelled
      {
        latestWish = opened.wishes.first
      }
      guard !Task.isCancelled, self.session?.sessionId == sessionID else { return }
      if let event = IOSWishPresentation.notificationEvent(
        previous: previous, current: summary, isAdmin: self.isWishAdmin, latestWish: latestWish)
      {
        await IOSWishNotificationCenter.shared.notify(event)
      }
    }
    wishSummaryTask = task
    await task.value
  }

  func loadWatchlist() async {
    guard let api = client, let sessionID = session?.sessionId, supportsWatchlist else { return }
    do {
      let response = try await api.watchlist()
      guard !Task.isCancelled, session?.sessionId == sessionID else { return }
      watchlistItems = response.items
      watchlistIds = Set(response.mediaIds)
    } catch {
      guard !Task.isCancelled, session?.sessionId == sessionID else { return }
      handleSessionFailure(error)
    }
  }

  func setWatchlist(mediaId: UUID, isWatchlisted: Bool) async -> Bool {
    guard let api = client, let sessionID = session?.sessionId, supportsWatchlist else {
      return false
    }
    do {
      let state = try await api.setWatchlist(mediaID: mediaId, isWatchlisted: isWatchlisted)
      guard !Task.isCancelled, session?.sessionId == sessionID else { return false }
      if state.isWatchlisted {
        watchlistIds.insert(mediaId)
      } else {
        watchlistIds.remove(mediaId)
        watchlistItems.removeAll { $0.id == mediaId }
      }
      Task {
        await IOSAPIClient.withBackgroundRequests { await loadWatchlist() }
      }
      return true
    } catch {
      guard !Task.isCancelled, session?.sessionId == sessionID else { return false }
      handleSessionFailure(error)
      return false
    }
  }

  /// Loads the first Movies and TV Shows pages and their leading posters in the
  /// background, so the tabs are already filled when they are opened.
  func preloadLibrary() async {
    guard let api = client?.background, let connection, let session else { return }
    for listing in [movies, shows] where listing.items.isEmpty && !listing.loading {
      let query = environment.browsePreferences.load(
        serverID: connection.serverID, profileID: session.user.id, section: listing.section)
      listing.configure(query: query, search: "", profileID: session.user.id)
      await listing.loadNext(api: api, onFailure: handleSessionFailure)
      guard self.session?.sessionId == session.sessionId else { return }
    }
    let genres = IOSDetailPresentation.genreRows(movies.items + shows.items).map {
      IOSHomeGenreRow(genre: $0.genre, items: $0.items)
    }
    if homeGenres != genres { homeGenres = genres }
    for listing in [movies, shows] {
      for item in listing.items.prefix(12) {
        guard self.session?.sessionId == session.sessionId else { return }
        if let poster = item.poster {
          _ = try? await artwork.image(artwork: poster, width: 640, api: api)
        }
      }
    }
  }

  func scheduleLibraryRefresh() {
    deferredRefresh = true
    guard isForeground, !playerPresented, refreshTask == nil else { return }
    let sessionID = session?.sessionId
    refreshTask = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
      guard let self else { return }
      refreshTask = nil
      guard session?.sessionId == sessionID, !playerPresented else { return }
      deferredRefresh = false
      libraryRefresh = UUID()
      // Lists observe this revision and refresh in place without clearing.
      detailRefresh = UUID()
    }
  }

  /// Closes the open player, wherever it shows. Closing it saves the progress as usual.
  func stopPlayer() { remoteStopRequests += 1 }

  private func observePersonalState(connection: IOSStoredConnection, session: IOSProfileSession) {
    syncTask?.cancel()
    progressObserver?.cancel()
    let api = makeClient(connection: connection, session: session).background
    let sessionID = session.sessionId
    let scope = IOSProgressScope(connection: connection, session: session)

    progressObserver = Task { [weak self] in
      guard let self else { return }
      let stream = await environment.outbox.changes(scope: scope)
      guard !Task.isCancelled, self.session?.sessionId == sessionID else { return }
      let initialSnapshots = await environment.outbox.pendingSnapshots(scope: scope)
      guard !Task.isCancelled, self.session?.sessionId == sessionID else { return }
      pendingProgress = initialSnapshots
      let storageFailed = await environment.outbox.storageFailed
      guard !Task.isCancelled, self.session?.sessionId == sessionID else { return }
      if storageFailed {
        progressWarning =
          "Playback progress could not be saved on this device. Free storage and try again."
      }
      for await change in stream {
        guard !Task.isCancelled, self.session?.sessionId == sessionID else { return }
        let snapshots = await environment.outbox.pendingSnapshots(scope: scope)
        guard !Task.isCancelled, self.session?.sessionId == sessionID else { return }
        pendingProgress = snapshots
        if change.requiresUserAttention {
          progressWarning =
            "Playback progress could not be saved on this device. Free storage and try again."
        }
        if let progress = change.progress {
          acknowledgedProgress[progress.mediaId] = progress
          if acknowledgedProgress.count > 256 {
            acknowledgedProgress.removeValue(forKey: acknowledgedProgress.keys.first!)
          }
        }
        if change.reason != .enqueued { scheduleLibraryRefresh() }
      }
    }
    syncTask = Task { [weak self] in
      var cursor: Int64 = 0
      var generation: String?
      while !Task.isCancelled {
        do {
          let result = try await api.syncChanges(after: cursor, generation: generation)
          guard let self, !Task.isCancelled, self.session?.sessionId == sessionID else { return }
          cursor = result.cursor
          generation = result.generation
          if result.resetRequired {
            mutationSummaries.removeAll()
          } else {
            for id in result.changedMediaIds { mutationSummaries[id] = nil }
          }
          if result.resetRequired || !result.changedAreas.isEmpty { scheduleLibraryRefresh() }
          if supportsWishes,
            result.resetRequired
              || result.changedAreas.contains(where: {
                let area = $0.lowercased()
                return area == "userstate" || area == "catalog"
              })
          {
            Task { [weak self] in await self?.refreshWishSummary(notify: true) }
          }
          // A well-behaved server long-polls. This also bounds an immediate empty response.
          try await Task.sleep(for: .seconds(1))
        } catch {
          guard let self, !Task.isCancelled, self.session?.sessionId == sessionID else { return }
          handleSessionFailure(error)
          if (error as? IOSCoreError)?.isAuthenticationFailure == true { return }
          do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
      }
    }
  }

  private func deactivateProgress() {
    syncTask?.cancel()
    syncTask = nil
    progressObserver?.cancel()
    progressObserver = nil
    let previous = outboxTransition
    outboxTransition = Task {
      await previous?.value
      await environment.outbox.deactivate()
    }
  }

  private func activateProgress(connection: IOSStoredConnection, session: IOSProfileSession) {
    // An unlock or reconnect may finish after the scene has entered the background.
    guard isForeground else { return }
    observePersonalState(connection: connection, session: session)
    let previous = outboxTransition
    let run = generation
    outboxTransition = Task { [weak self] in
      await previous?.value
      guard let self, self.current(run), self.isForeground,
        self.session?.sessionId == session.sessionId
      else { return }
      await environment.outbox.activate(
        scope: IOSProgressScope(connection: connection, session: session),
        client: makeClient(connection: connection, session: session),
        sessionID: session.sessionId,
        onAuthenticationFailure: { [weak self] failure in
          await self?.handleProgressFailure(failure, sessionID: session.sessionId)
        })
      // Progress watched offline goes to the server, and downloads take over the server's.
      await offline.syncProgress(api: makeClient(connection: connection, session: session))
      if IOSRemoveWatchedDownloads.isOn { offline.removeWatched() }
    }
  }

  // MARK: Downloads

  /// The open profile, as the offline mode would show it.
  var currentOfflineSession: IOSOfflineSession? {
    guard let connection, let session else { return nil }
    return IOSOfflineSession(
      serverID: connection.serverID, profileID: session.user.id, name: session.user.shownName,
      pictureKey: session.user.pictureKey, pictureRevision: session.user.pictureRevision ?? 0)
  }

  /// Keeps converted downloads going in the background; nil in UI tests.
  private var convertedBackground: IOSConvertedBackground?
  /// Downloads whose quality the person chooses now (Settings › Playback › Download Quality).
  @Published var downloadChoice: IOSPendingDownloadChoice?
  private var downloadChoiceTask: Task<Void, Never>?
  private var downloadChoiceRequest = UUID()
  var supportsConvertedDownloads: Bool { capabilities?.supportsConvertedDownloads ?? false }

  /// Downloads a movie or episode for the open profile.
  func download(_ item: IOSCatalogItem) {
    guard IOSOfflineRules.canDownload(item) else { return }
    chooseQuality(for: [item])
  }

  /// Downloads every episode of a season that isn't on this device yet, one after another.
  func download(episodes: [IOSCatalogItem]) {
    let wanted = episodes.filter {
      IOSOfflineRules.canDownload($0) && offline.title($0.id) == nil
        && offline.pending($0.id) == nil
    }
    guard !wanted.isEmpty else { return }
    chooseQuality(for: wanted)
  }

  /// The original, or a smaller copy when the server offers one: as set, or asked for now.
  private func chooseQuality(for items: [IOSCatalogItem]) {
    guard let client, let sessionID = session?.sessionId, let first = items.first else { return }
    downloadChoiceTask?.cancel()
    downloadChoiceTask = nil
    let request = UUID()
    downloadChoiceRequest = request
    downloadChoice = nil
    offline.errorMessage = nil
    let preference =
      UserDefaults.standard.string(forKey: IOSDownloadQualityPreference.key)
      ?? IOSDownloadQualityPreference.ask
    guard supportsConvertedDownloads, preference != IOSDownloadQualityPreference.original else {
      startDownloads(items, quality: nil)
      return
    }
    downloadChoiceTask = Task {
      defer { if downloadChoiceRequest == request { downloadChoiceTask = nil } }
      do {
        let resolved = try await IOSDownloadQualityPreference.resolve(preference) {
          try await client.downloadOptions(mediaID: first.id)
        }
        guard !Task.isCancelled, self.session?.sessionId == sessionID,
          downloadChoiceRequest == request
        else { return }
        switch resolved.choice {
        case .original: startDownloads(items, quality: nil)
        case .ask:
          downloadChoice = IOSPendingDownloadChoice(
            items: items, options: resolved.options, sessionID: sessionID, id: request)
        case .converted(let quality):
          startDownloads(
            items, quality: quality, audio: resolved.options.audioTrack, options: resolved.options)
        }
      } catch {
        guard !Task.isCancelled, self.session?.sessionId == sessionID,
          downloadChoiceRequest == request
        else { return }
        offline.errorMessage =
          "Download options for \(first.title) could not be loaded. \(error.localizedDescription)"
      }
    }
  }

  /// SwiftUI can dismiss the confirmation dialog before delivering its chosen action.
  /// Keep its request/session identity separate from the optional presented dialog.
  func confirmDownloads(_ choice: IOSPendingDownloadChoice, quality: IOSDownloadQuality?) {
    guard choice.id == downloadChoiceRequest, choice.sessionID == session?.sessionId else {
      return
    }
    downloadChoice = nil
    downloadChoiceRequest = UUID()
    startDownloads(
      choice.items, quality: quality?.id, audio: quality == nil ? nil : choice.options.audioTrack,
      options: choice.options)
  }

  /// Starts the downloads in one quality; nil keeps the original files. Each further episode
  /// takes the same quality, or its own original when that quality would not be smaller.
  func startDownloads(
    _ items: [IOSCatalogItem], quality: String?, audio: Int? = nil,
    options: IOSDownloadOptions? = nil
  ) {
    guard let client, let first = items.first else { return }
    Task {
      let series: IOSCatalogItem? =
        if first.kind == .episode, let parent = first.parentId {
          try? await client.summary(id: parent)
        } else { nil }
      for (index, item) in items.enumerated() {
        guard !Task.isCancelled, self.session?.sessionId == client.session?.sessionId else {
          return
        }
        var chosen = quality
        var chosenAudio = audio
        var expected = options?.qualities.first { $0.id == quality }?.estimatedBytes
        if let wanted = quality, index > 0 || options == nil {
          do {
            let resolved = try await IOSDownloadQualityPreference.resolve(wanted) {
              try await client.downloadOptions(mediaID: item.id)
            }
            guard !Task.isCancelled, self.session?.sessionId == client.session?.sessionId else {
              return
            }
            if case .converted(let ownQuality) = resolved.choice {
              chosen = ownQuality
              chosenAudio = resolved.options.audioTrack
              expected = resolved.options.qualities.first { $0.id == ownQuality }?.estimatedBytes
            } else {
              chosen = nil
              chosenAudio = nil
              expected = nil
            }
          } catch {
            guard !Task.isCancelled, self.session?.sessionId == client.session?.sessionId else {
              return
            }
            offline.errorMessage =
              "Download options for \(item.title) could not be loaded. \(error.localizedDescription)"
            return
          }
        }
        await offline.download(
          item, series: series, api: client, quality: chosen,
          audio: chosen == nil ? nil : chosenAudio,
          expectedBytes: expected)
        // Keep the failed title and its feedback visible; another episode must not clear
        // that error by starting a new preparation immediately afterwards.
        if offline.errorMessage != nil { return }
      }
    }
  }

  func retryDownload(_ id: UUID) {
    Task { await offline.retry(id, api: client) }
  }

  /// Whether the offline mode has anything to show for the saved server.
  var canWatchOffline: Bool {
    connection.map { offline.hasDownloads(serverID: $0.serverID) } ?? false
  }

  func enterOfflineMode() {
    guard let connection, canWatchOffline else { return }
    let cards = offline.offlineProfiles(serverID: connection.serverID)
    if cards.count == 1, let only = cards.first, !only.pinProtected {
      _ = openOffline(only, pin: "")
    } else {
      offlineMode = .choosing
    }
  }

  /// Opens a profile's downloads offline; false when its PIN is wrong or too many were.
  func openOffline(_ card: IOSOfflineProfileCard, pin: String) -> Bool {
    guard card.serverID == connection?.serverID, !offlinePinLock.isLocked() else { return false }
    guard card.accepts(pin) else {
      offlinePinLock.recordFailure()
      return false
    }
    offlinePinLock.recordSuccess()
    offlineMode = .open(
      IOSOfflineSession(
        serverID: card.serverID, profileID: card.profileID, name: card.name,
        pictureKey: card.pictureKey, pictureRevision: card.pictureRevision))
    return true
  }

  func chooseOfflineProfile() { offlineMode = .choosing }

  func leaveOfflineMode() {
    offlineMode = nil
    Task { await reconnect(userInitiated: true) }
  }

  func offlinePlayback(
    title: IOSOfflineTitle, profile: IOSOfflineSession, connection: IOSStoredConnection
  ) -> IOSOfflinePlayback {
    IOSOfflinePlayback(
      title: title, profile: profile, connection: connection, store: offline,
      base: environment.makePlaybackRuntime())
  }

  /// A download played while the server answers: its progress goes there right away.
  func offlinePlayerClosed() {
    guard let client else { return }
    Task {
      await offline.syncProgress(api: client)
      if IOSRemoveWatchedDownloads.isOn { offline.removeWatched() }
      scheduleLibraryRefresh()
    }
  }

  /// Remembers a profile that opened while the server answered, for the offline mode.
  private func rememberForOffline(_ profile: IOSWatchingProfile, pin: String?, serverID: UUID) {
    let store = offline
    let run = generation
    let sessionID = session?.sessionId
    // Deriving the PIN check takes a moment; keep it off the main actor.
    Task { [weak self] in
      let card = await Task.detached(priority: .utility) {
        IOSOfflineProfileCard.make(serverID: serverID, profile: profile, pin: pin)
      }.value
      guard let self, self.current(run), self.connection?.serverID == serverID,
        self.session?.sessionId == sessionID, let card
      else { return }
      store.remember(card)
    }
  }

  private func handleProgressFailure(_ failure: IOSCoreError, sessionID: UUID) {
    guard session?.sessionId == sessionID else { return }
    handleSessionFailure(failure)
  }
}

struct IOSHomeGenreRow: Equatable, Identifiable {
  let genre: String
  let items: [IOSCatalogItem]
  var id: String { genre }
}
