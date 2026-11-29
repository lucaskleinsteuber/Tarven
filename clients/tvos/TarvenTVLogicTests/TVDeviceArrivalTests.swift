import Foundation
import Testing

/// A server that answers each status question from a script; synthetic data only.
private actor ScriptedDeviceRequests: TVDeviceRequestTransport {
  private var starts = 0
  private var statuses: [TVPairingState]
  private(set) var acknowledged: [UUID] = []
  private(set) var cancelled: [UUID] = []
  private(set) var started: [UUID] = []

  init(_ statuses: [TVPairingState]) { self.statuses = statuses }

  func start(deviceName: String) async throws -> TVPairingStart {
    starts += 1
    let id = UUID()
    started.append(id)
    return TVPairingStart(
      id: id, code: String(format: "%08d", 12_345_670 + starts),
      secret: String(repeating: "s", count: 40), expiresAt: "2099-01-01T00:00:00Z",
      pollIntervalSeconds: 5)
  }

  func status(id: UUID, secret: String) async throws -> TVPairingStatus {
    let state = statuses.isEmpty ? .pending : statuses.removeFirst()
    return TVPairingStatus(
      state: state, expiresAt: "2099-01-01T00:00:00Z", pollIntervalSeconds: 5,
      authentication: state == .approved ? TVDeviceArrivalTests.authentication : nil,
      acknowledged: false)
  }

  func acknowledge(id: UUID, secret: String) async throws { acknowledged.append(id) }
  func cancel(id: UUID, secret: String) async throws { cancelled.append(id) }
}

@Suite("Apple TV asks to be let in and finds servers on the first page (29.11.2026)")
struct TVDeviceArrivalTests {
  static let authentication = TVAuthentication(
    user: TVUser(id: UUID(), username: "Living Room", role: "user"), sessionId: UUID(),
    token: String(repeating: "t", count: 48), expiresAt: "2099-01-01T00:00:00Z")

  private func status(_ state: TVPairingState, interval: Int = 5, signedIn: Bool = false)
    -> TVPairingStatus
  {
    TVPairingStatus(
      state: state, expiresAt: "2099-01-01T00:00:00Z", pollIntervalSeconds: interval,
      authentication: signedIn ? Self.authentication : nil, acknowledged: false)
  }

  @Test func eachAnswerLeadsToTheRightStep() {
    let now = Date()
    let later = now.addingTimeInterval(60)
    #expect(
      TVDeviceRequestStep.next(for: status(.pending), expiresAt: later, now: now)
        == .wait(seconds: 5))
    #expect(
      TVDeviceRequestStep.next(for: status(.pending, interval: 1), expiresAt: later, now: now)
        == .wait(seconds: 2))
    #expect(
      TVDeviceRequestStep.next(for: status(.pending, interval: 90), expiresAt: later, now: now)
        == .wait(seconds: 30))
    #expect(TVDeviceRequestStep.next(for: status(.pending), expiresAt: now, now: later) == .restart)
    #expect(
      TVDeviceRequestStep.next(for: status(.approved, signedIn: true), expiresAt: later, now: now)
        == .adopt)
    #expect(
      TVDeviceRequestStep.next(for: status(.approved), expiresAt: later, now: now) == .restart)
    #expect(TVDeviceRequestStep.next(for: status(.expired), expiresAt: later, now: now) == .restart)
    #expect(
      TVDeviceRequestStep.next(for: status(.denied), expiresAt: later, now: now) == .stop(.denied))
    #expect(
      TVDeviceRequestStep.next(for: status(.cancelled), expiresAt: later, now: now)
        == .stop(.cancelled))
  }

  @Test @MainActor func anAllowedRequestStoresTheCredentialThenAcknowledgesIt() async throws {
    let server = ScriptedDeviceRequests([.pending, .approved])
    let controller = TVDeviceRequestController(
      transport: server, deviceName: "Living Room", sleep: { _ in })
    var adopted: TVAuthentication?
    await controller.run { adopted = $0 }
    #expect(controller.phase == .approved)
    #expect(adopted == Self.authentication)
    let started = await server.started
    #expect(await server.acknowledged == started)
    #expect(controller.requests == 1)
  }

  @Test @MainActor func anExpiredCodeIsReplacedAndADenialStops() async {
    let server = ScriptedDeviceRequests([.pending, .expired, .pending, .denied])
    let controller = TVDeviceRequestController(
      transport: server, deviceName: "Living Room", sleep: { _ in })
    var adopted = false
    await controller.run { _ in adopted = true }
    #expect(controller.phase == .denied)
    #expect(controller.requests == 2)
    #expect(!adopted)
    #expect(await server.acknowledged.isEmpty)
  }

  @Test @MainActor func aCredentialThatCannotBeStoredEndsTheRequestUnacknowledged() async {
    struct KeychainFull: Error {}
    let server = ScriptedDeviceRequests([.approved])
    let controller = TVDeviceRequestController(
      transport: server, deviceName: "Living Room", sleep: { _ in })
    await controller.run { _ in throw KeychainFull() }
    #expect(controller.phase == .failed("Something went wrong. Try again."))
    #expect(await server.acknowledged.isEmpty)
  }

  @Test func theCodeShowsInTwoGroupsAndIsSpokenDigitByDigit() {
    #expect(TVDeviceCodeText.grouped("12345678") == "1234 5678")
    #expect(TVDeviceCodeText.grouped("123") == "123")
    #expect(TVDeviceCodeText.spoken("1234 5678") == "1 2 3 4 5 6 7 8")
  }

  @Test func theFirstPageNamesTheServersItFound() throws {
    let url = try #require(URL(string: "https://192.0.2.10:43111"))
    let one = TVDiscoveredServer(id: "a", name: "Living Room", serverID: nil, baseURL: url)
    let two = TVDiscoveredServer(id: "b", name: "Attic", serverID: nil, baseURL: url)
    #expect(TVFoundServers([]) == .none)
    #expect(TVFoundServers([]).headline == nil)
    #expect(TVFoundServers([]).otherServerTitle == "Connect to My Server")
    #expect(TVFoundServers([one]).headline == "Tarven found “Living Room” in your network")
    #expect(TVFoundServers([one]).otherServerTitle == "Connect to Another Server")
    #expect(TVFoundServers([one, two]).headline == "Tarven found 2 servers in your network")
    #expect(TVFoundServers([one, two]).servers == [one, two])
  }

  @Test func householdLanguagesBecomeThisAppsDefaults() {
    let german = TVHouseholdLanguages(audio: "DE", subtitles: "en").playbackDefaults
    #expect(german.audio == "de" && german.subtitles == "en")
    let original = TVHouseholdLanguages(audio: nil, subtitles: nil).playbackDefaults
    #expect(
      original.audio == TVPlaybackLanguage.original && original.subtitles == TVPlaybackLanguage.off)
    let unknown = TVHouseholdLanguages(audio: "xx", subtitles: "off").playbackDefaults
    #expect(
      unknown.audio == TVPlaybackLanguage.original && unknown.subtitles == TVPlaybackLanguage.off)
  }

  @Test @MainActor func householdLanguagesAreTakenOnceAndNeverOverAChoice() throws {
    let suite = "Tarven-TV-Household-Tests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = TVPlaybackPreferencesStore(defaults: defaults)
    let server = UUID()
    let profile = UUID()
    let household = TVHouseholdLanguages(audio: "de", subtitles: "en")
    #expect(store.adoptHouseholdLanguages(household, serverID: server, profileID: profile))
    #expect(store.preferences(serverID: server, profileID: profile).defaultAudioLanguage == "de")
    var changed = store.preferences(serverID: server, profileID: profile)
    changed.defaultAudioLanguage = TVPlaybackLanguage.original
    changed.defaultSubtitleLanguage = TVPlaybackLanguage.off
    #expect(store.save(changed, serverID: server, profileID: profile))
    #expect(!store.adoptHouseholdLanguages(household, serverID: server, profileID: profile))

    let chooser = UUID()
    var own = TVPlaybackPreferences()
    own.defaultSubtitleLanguage = "fr"
    #expect(store.save(own, serverID: server, profileID: chooser))
    #expect(!store.adoptHouseholdLanguages(household, serverID: server, profileID: chooser))
    #expect(store.preferences(serverID: server, profileID: chooser).defaultSubtitleLanguage == "fr")
  }
}
