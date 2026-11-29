import Foundation
import Testing

/// A server that answers each status question from a script; synthetic data only.
private actor ScriptedDeviceRequests: IOSDeviceRequestTransport {
  private var starts = 0
  private var statuses: [IOSPairingState]
  private(set) var acknowledged: [UUID] = []
  private(set) var started: [UUID] = []

  init(_ statuses: [IOSPairingState]) { self.statuses = statuses }

  func start(deviceName: String) async throws -> IOSPairingStart {
    starts += 1
    let id = UUID()
    started.append(id)
    return IOSPairingStart(
      id: id, code: String(format: "%08d", 12_345_670 + starts),
      secret: String(repeating: "s", count: 40), expiresAt: "2099-01-01T00:00:00Z",
      pollIntervalSeconds: 5)
  }

  func status(id: UUID, secret: String) async throws -> IOSPairingStatus {
    let state = statuses.isEmpty ? .pending : statuses.removeFirst()
    return IOSPairingStatus(
      state: state, expiresAt: "2099-01-01T00:00:00Z", pollIntervalSeconds: 5,
      authentication: state == .approved ? IOSDeviceArrivalTests.authentication : nil,
      acknowledged: false)
  }

  func acknowledge(id: UUID, secret: String) async throws { acknowledged.append(id) }
  func cancel(id: UUID, secret: String) async throws {}
}

@Suite("iPhone and iPad ask to be let in, allow new devices and choose where AI runs (29.11.2026)")
struct IOSDeviceArrivalTests {
  static let authentication = IOSAuthentication(
    user: IOSUser(id: UUID(), username: "Kitchen iPad", role: "user"), sessionId: UUID(),
    token: String(repeating: "t", count: 48), expiresAt: "2099-01-01T00:00:00Z")

  private func status(_ state: IOSPairingState, interval: Int = 5, signedIn: Bool = false)
    -> IOSPairingStatus
  {
    IOSPairingStatus(
      state: state, expiresAt: "2099-01-01T00:00:00Z", pollIntervalSeconds: interval,
      authentication: signedIn ? Self.authentication : nil, acknowledged: false)
  }

  private func waiting(_ name: String, code: String?, expiresAt: String = "2099-01-01T00:00:00Z")
    -> IOSPendingDeviceRequest
  {
    IOSPendingDeviceRequest(
      id: UUID(), deviceName: name, code: code, platform: "tvos",
      createdAt: "2026-11-29T10:00:00Z", expiresAt: expiresAt)
  }

  @Test func eachAnswerLeadsToTheRightStep() {
    let now = Date()
    let later = now.addingTimeInterval(60)
    #expect(
      IOSDeviceRequestStep.next(for: status(.pending), expiresAt: later, now: now)
        == .wait(seconds: 5))
    #expect(
      IOSDeviceRequestStep.next(for: status(.pending, interval: 1), expiresAt: later, now: now)
        == .wait(seconds: 2))
    #expect(
      IOSDeviceRequestStep.next(for: status(.pending), expiresAt: now, now: later) == .restart)
    #expect(
      IOSDeviceRequestStep.next(for: status(.approved, signedIn: true), expiresAt: later, now: now)
        == .adopt)
    #expect(
      IOSDeviceRequestStep.next(for: status(.approved), expiresAt: later, now: now) == .restart)
    #expect(
      IOSDeviceRequestStep.next(for: status(.expired), expiresAt: later, now: now) == .restart)
    #expect(
      IOSDeviceRequestStep.next(for: status(.denied), expiresAt: later, now: now) == .stop(.denied))
  }

  @Test @MainActor func anAllowedRequestStoresTheCredentialThenAcknowledgesIt() async {
    let server = ScriptedDeviceRequests([.pending, .approved])
    let controller = IOSDeviceRequestController(
      transport: server, deviceName: "Kitchen iPad", sleep: { _ in })
    var adopted: IOSAuthentication?
    await controller.run { adopted = $0 }
    #expect(controller.phase == .approved)
    #expect(adopted == Self.authentication)
    let started = await server.started
    #expect(await server.acknowledged == started)
  }

  @Test @MainActor func anExpiredCodeIsReplacedAndADenialStops() async {
    let server = ScriptedDeviceRequests([.expired, .pending, .denied])
    let controller = IOSDeviceRequestController(
      transport: server, deviceName: "Kitchen iPad", sleep: { _ in })
    await controller.run { _ in Issue.record("A denied device must not be signed in.") }
    #expect(controller.phase == .denied)
    #expect(controller.requests == 2)
    #expect(await server.acknowledged.isEmpty)
  }

  @Test func theFirstPageNamesTheServersItFound() throws {
    let url = try #require(URL(string: "https://192.0.2.10:43111"))
    let one = IOSDiscoveredServer(id: "a", name: "Living Room", serverID: nil, baseURL: url)
    let two = IOSDiscoveredServer(id: "b", name: "Attic", serverID: nil, baseURL: url)
    #expect(IOSFoundServers([]).headline == nil)
    #expect(IOSFoundServers([]).otherServerTitle == "Connect to My Server")
    #expect(IOSFoundServers([one]).headline == "Tarven found “Living Room” in your network")
    #expect(IOSFoundServers([one, two]).headline == "Tarven found 2 servers in your network")
    #expect(IOSDeviceCodeText.grouped("12345678") == "1234 5678")
  }

  @Test func theOwnersNoticeShowsTheCodeToCompare() throws {
    let tv = waiting("Living Room", code: "12345678")
    let laptop = waiting("Laptop", code: nil)
    let old = waiting("Old Phone", code: "87654321", expiresAt: "2001-01-01T00:00:00Z")
    let notice = try #require(IOSDeviceRequestNotice.current(in: [old, tv, laptop], dismissed: []))
    #expect(notice.request == tv)
    #expect(notice.title == "Living Room wants to connect")
    #expect(notice.detail == "Allow it only if it shows 1234 5678.")
    #expect(notice.canAllowDirectly)
    #expect(notice.others == "One more device waits in Settings › Profiles and Devices.")

    let typed = try #require(IOSDeviceRequestNotice.current(in: [tv, laptop], dismissed: [tv.id]))
    #expect(typed.request == laptop && !typed.canAllowDirectly && typed.others == nil)
    #expect(typed.detail == "Type the code it shows to allow it.")
    #expect(IOSDeviceRequestNotice.current(in: [tv], dismissed: [tv.id]) == nil)
  }

  @Test func onlyAnOwnerInFrontAsksForWaitingDevices() {
    let new = IOSCapabilities(
      formatVersion: 2, minimumClientVersion: "1.0", capabilities: ["device-requests-v1"])
    let old = IOSCapabilities(formatVersion: 2, minimumClientVersion: "1.0", capabilities: [])
    #expect(IOSDeviceRequestNotice.shouldPoll(capabilities: new, role: "owner", active: true))
    #expect(!IOSDeviceRequestNotice.shouldPoll(capabilities: new, role: "owner", active: false))
    #expect(!IOSDeviceRequestNotice.shouldPoll(capabilities: new, role: "user", active: true))
    #expect(!IOSDeviceRequestNotice.shouldPoll(capabilities: old, role: "owner", active: true))
  }

  @Test @MainActor func aDecidedDeviceLeavesTheListAndARefusalEmptiesIt() async {
    let list = IOSPendingDeviceRequests()
    let tv = waiting("Living Room", code: "12345678")
    let laptop = waiting("Laptop", code: "11112222")
    await list.reload { [tv, laptop] }
    #expect(list.requests == [tv, laptop])
    var decided: (UUID, Bool)?
    await list.decide(tv, approve: true) { decided = ($0, $1) }
    #expect(decided?.0 == tv.id && decided?.1 == true)
    #expect(list.requests == [laptop])
    await list.reload {
      throw IOSCoreError.server(status: 403, code: nil, message: nil, retryAfter: nil)
    }
    #expect(list.requests.isEmpty)
  }

  @Test func whereAIRunsKeepsUnsavedChoicesAndSendsAnyHelperAsNull() throws {
    let pc = IOSAIHelperDevice(
      deviceId: UUID(), name: "Desk PC", platform: "linux", lastSeenAt: "2026-11-29T10:00:00Z",
      online: true, speechModels: ["large-v3-turbo-q5_0"], translationModels: ["qwen3.5-2b"],
      acceleration: "cpu")
    #expect(pc.summary == "Online · Large Turbo, Qwen 3.5 Standard")
    let saved = IOSAIPlaceSettings(
      speechPlace: .server, translationPlace: .server, helperDeviceId: nil, serverFallback: false,
      helpers: [])
    #expect(!saved.usesHelper)
    var draft = saved
    draft.translationPlace = .helper
    #expect(draft.usesHelper)
    let loaded = IOSAIPlaceSettings(
      speechPlace: .server, translationPlace: .server, helperDeviceId: nil, serverFallback: false,
      helpers: [pc])
    let kept = draft.keepingChoices(over: loaded, saved: saved)
    #expect(kept.translationPlace == .helper && kept.helpers == [pc])
    #expect(saved.keepingChoices(over: loaded, saved: saved) == loaded)

    var gone = draft
    gone.helperDeviceId = UUID()
    #expect(gone.missingHelper == gone.helperDeviceId)
    let body = try #require(String(data: JSONEncoder().encode(draft.update), encoding: .utf8))
    #expect(body.contains("\"helperDeviceId\":null"))
  }

  @Test func modelsSayWhatSuitsTheServer() {
    let small = IOSSpeechModelChoice(
      name: "small", label: "Small", bytes: 1, description: "", fit: "recommended",
      estimate: "About 10 minutes per episode")
    let large = IOSSpeechModelChoice(
      name: "medium", label: "Medium", bytes: 1, description: "", fit: "tooBig")
    #expect(small.fitSummary == "Recommended here · About 10 minutes per episode")
    #expect(large.fitSummary == "Needs more memory than this server has")
    #expect(IOSSpeechModelChoice.recommended(in: [large, small]) == small)
  }

  @Test @MainActor func householdLanguagesAreTakenOnceAndNeverOverAChoice() throws {
    let suite = "Tarven-iOS-Household-Tests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = IOSPlaybackPreferencesStore(defaults: defaults)
    let server = UUID()
    let profile = UUID()
    let household = IOSHouseholdLanguages(audio: "DE", subtitles: nil)
    #expect(household.playbackDefaults.audio == "de")
    #expect(household.playbackDefaults.subtitles == IOSPlaybackLanguage.off)
    #expect(store.adoptHouseholdLanguages(household, serverID: server, profileID: profile))
    #expect(!store.adoptHouseholdLanguages(household, serverID: server, profileID: profile))
    var own = IOSPlaybackPreferences()
    own.defaultSubtitleLanguage = "fr"
    let chooser = UUID()
    #expect(store.save(own, serverID: server, profileID: chooser))
    #expect(!store.adoptHouseholdLanguages(household, serverID: server, profileID: chooser))
  }
}
