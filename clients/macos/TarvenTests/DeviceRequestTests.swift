import Foundation
import Testing

@testable import Tarven

/// A synthetic server for a new Mac's request: statuses come from a script, nothing goes out.
private actor ScriptedDeviceRequests: DeviceRequestTransport {
  var statuses: [DeviceAuthorizationStatusResponse]
  private(set) var starts = 0
  private(set) var acknowledged: [UUID] = []
  private(set) var cancelled: [UUID] = []
  private(set) var events: [String] = []

  init(_ statuses: [DeviceAuthorizationStatusResponse]) { self.statuses = statuses }

  func start(deviceName: String) async throws -> DeviceAuthorizationStartResponse {
    starts += 1
    events.append("start")
    return DeviceAuthorizationStartResponse(
      id: UUID(), code: starts == 1 ? "12345678" : "87654321", secret: "secret-\(starts)",
      expiresAt: "2099-01-01T00:00:00Z", pollIntervalSeconds: 5)
  }

  func status(id: UUID, secret: String) async throws -> DeviceAuthorizationStatusResponse {
    events.append("status")
    guard !statuses.isEmpty else { throw CancellationError() }
    return statuses.removeFirst()
  }

  func acknowledge(id: UUID, secret: String) async throws {
    events.append("ack")
    acknowledged.append(id)
  }

  func cancel(id: UUID, secret: String) async throws {
    events.append("cancel")
    cancelled.append(id)
  }

  func note(_ event: String) { events.append(event) }
}

private func status(
  _ state: DeviceAuthorizationState, authentication: AuthenticationResponse? = nil
) -> DeviceAuthorizationStatusResponse {
  DeviceAuthorizationStatusResponse(
    state: state, expiresAt: "2099-01-01T00:00:00Z", pollIntervalSeconds: 5,
    authentication: authentication, acknowledged: false)
}

private func syntheticAuthentication() -> AuthenticationResponse {
  AuthenticationResponse(
    user: UserSummary(
      id: UUID(), username: "synthetic-owner", role: .owner, createdAt: "2026-11-29T00:00:00Z"),
    sessionId: UUID(), token: "synthetic-only-token", expiresAt: "2099-01-01T00:00:00Z")
}

private func pending(_ name: String, code: String?, expires: String = "2099-01-01T00:00:00Z")
  -> DeviceAuthorizationPendingRequest
{
  DeviceAuthorizationPendingRequest(
    id: UUID(), deviceName: name, code: code, platform: "tvos",
    createdAt: "2026-11-29T10:00:00Z", expiresAt: expires)
}

@MainActor
struct DeviceRequestTests {
  @Test func pendingThenApprovedStoresTheCredentialAndThenAcknowledges() async throws {
    let server = ScriptedDeviceRequests([
      status(.pending), status(.approved, authentication: syntheticAuthentication()),
    ])
    let controller = DeviceRequestController(
      transport: server, deviceName: "Synthetic Mac", sleep: { _ in })
    var stored: [String] = []
    await controller.run { authentication in
      stored.append(authentication.token)
      await server.note("store")
    }
    #expect(controller.phase == .approved)
    #expect(stored == ["synthetic-only-token"])
    #expect(await server.events == ["start", "status", "status", "store", "ack"])
    #expect(await server.acknowledged.count == 1)
  }

  @Test func anExpiredRequestStartsANewOneWithANewCode() async throws {
    let server = ScriptedDeviceRequests([
      status(.expired), status(.pending),
      status(.approved, authentication: syntheticAuthentication()),
    ])
    let controller = DeviceRequestController(
      transport: server, deviceName: "Synthetic Mac", sleep: { _ in })
    await controller.run { _ in }
    #expect(await server.starts == 2)
    #expect(controller.requests == 2)
    #expect(controller.phase == .approved)
  }

  @Test func aDeniedRequestStopsWithoutCredentialOrAcknowledgement() async throws {
    let server = ScriptedDeviceRequests([status(.pending), status(.denied)])
    let controller = DeviceRequestController(
      transport: server, deviceName: "Synthetic Mac", sleep: { _ in })
    var stored = false
    await controller.run { _ in stored = true }
    #expect(controller.phase == .denied)
    #expect(!stored)
    #expect(await server.acknowledged.isEmpty)
  }

  @Test func theWaitingScreenShowsTheCodeAndCancelWithdrawsTheRequest() async throws {
    let server = ScriptedDeviceRequests([])
    let controller = DeviceRequestController(
      transport: server, deviceName: "Synthetic Mac",
      sleep: { _ in try await Task.sleep(for: .seconds(60)) })
    let run = Task { await controller.run { _ in } }
    for _ in 0..<100 where controller.requests == 0 { await Task.yield() }
    #expect(
      controller.phase
        == .waiting(
          code: "12345678", expiresAt: ISO8601DateFormatter.flexibleDate("2099-01-01T00:00:00Z")))
    await controller.cancel()
    run.cancel()
    await run.value
    #expect(await server.cancelled.count == 1)
  }

  @Test func stepsFollowTheServersAnswer() {
    let now = Date()
    #expect(
      DeviceRequestStep.next(for: status(.pending), expiresAt: nil, now: now) == .wait(seconds: 5))
    #expect(
      DeviceRequestStep.next(
        for: status(.pending), expiresAt: now.addingTimeInterval(-1), now: now) == .restart)
    #expect(DeviceRequestStep.next(for: status(.approved), expiresAt: nil, now: now) == .restart)
    #expect(
      DeviceRequestStep.next(
        for: status(.approved, authentication: syntheticAuthentication()), expiresAt: nil, now: now)
        == .adopt)
    #expect(
      DeviceRequestStep.next(for: status(.denied), expiresAt: nil, now: now) == .stop(.denied))
    #expect(DeviceRequestStep.next(for: status(.expired), expiresAt: nil, now: now) == .restart)
  }

  @Test func codesAreShownInTwoGroupsOfFour() {
    #expect(DeviceCodeText.grouped("12345678") == "1234 5678")
    #expect(DeviceCodeText.grouped("1234 5678") == "1234 5678")
    #expect(DeviceCodeText.grouped("123") == "123")
  }

  // MARK: The owner's notice

  @Test func theNoticeNamesTheDeviceAndTheCodeToCompare() throws {
    let first = pending("Living Room Apple TV", code: "12345678")
    let second = pending("Kitchen iPad", code: nil)
    let notice = try #require(DeviceRequestNotice.current(in: [first, second], dismissed: []))
    #expect(notice.title == "Living Room Apple TV wants to connect")
    #expect(notice.detail == "Allow it only if it shows 1234 5678.")
    #expect(notice.canAllowDirectly)
    #expect(notice.othersWaiting == 1)

    let next = try #require(
      DeviceRequestNotice.current(in: [first, second], dismissed: [first.id]))
    #expect(next.request.id == second.id)
    #expect(!next.canAllowDirectly)
    #expect(next.detail == "Type the code it shows to allow it.")
    #expect(DeviceRequestNotice.current(in: [first], dismissed: [first.id]) == nil)
    let expired = pending("Old Phone", code: "11112222", expires: "2020-01-01T00:00:00Z")
    #expect(DeviceRequestNotice.current(in: [expired], dismissed: []) == nil)
  }

  @Test func onlyTheOwnerInFrontAsksForWaitingDevices() {
    let features: Set<String> = [ServerFeatureNames.deviceRequests]
    #expect(DeviceRequestNotice.shouldPoll(capabilities: features, role: .owner, appActive: true))
    #expect(!DeviceRequestNotice.shouldPoll(capabilities: features, role: .owner, appActive: false))
    #expect(!DeviceRequestNotice.shouldPoll(capabilities: features, role: .admin, appActive: true))
    #expect(!DeviceRequestNotice.shouldPoll(capabilities: [], role: .owner, appActive: true))
  }

  @Test func allowingRemovesTheDeviceAndAFailureIsShown() async {
    let requests = PendingDeviceRequests()
    let device = pending("Living Room Apple TV", code: "12345678")
    await requests.reload { [device] }
    #expect(requests.notice?.request.id == device.id)
    var decided: [(UUID, Bool)] = []
    await requests.decide(device, approve: true) { id, approve in decided.append((id, approve)) }
    #expect(decided.count == 1 && decided[0].0 == device.id && decided[0].1)
    #expect(requests.requests.isEmpty)
    #expect(requests.notice == nil)

    await requests.reload { [device] }
    await requests.decide(device, approve: false) { _, _ in
      throw APIClientError.serverRejected(code: "gone", message: "The request ran out.")
    }
    #expect(requests.problem == "The request ran out.")
    #expect(requests.requests.count == 1)
    await requests.reload {
      throw APIClientError.httpFailure(status: 403, retryAfter: nil, code: nil, message: nil)
    }
    #expect(requests.requests.isEmpty)
  }

  @Test func pendingRequestsDecodeWithAndWithoutCode() throws {
    let json = Data(
      """
      [{"id":"15500000-0000-0000-0000-000000000001","deviceName":"Living Room Apple TV",
      "code":"12345678","platform":"tvos","createdAt":"2026-11-29T10:00:00Z",
      "expiresAt":"2026-11-29T10:05:00Z"},
      {"id":"15500000-0000-0000-0000-000000000002","deviceName":"Browser","code":null,
      "platform":null,"createdAt":"2026-11-29T10:00:00Z","expiresAt":"2026-11-29T10:05:00Z"}]
      """.utf8)
    let decoded = try JSONDecoder().decode([DeviceAuthorizationPendingRequest].self, from: json)
    #expect(decoded.map(\.code) == ["12345678", nil])
  }
}

@MainActor
struct SetupWelcomeTests {
  private let server = DiscoveredServer(
    id: "synthetic", name: "Living Room", serverId: UUID(),
    baseURL: URL(string: "https://living-room.local:43111")!)

  @Test func theFirstPageSaysWhatTheSearchFound() {
    #expect(SetupWelcomeState.resolve(servers: [], searchedFor: 0) == .searching)
    #expect(
      SetupWelcomeState.resolve(servers: [], searchedFor: SetupWelcomeState.searchSeconds) == .none)
    let found = SetupWelcomeState.resolve(servers: [server], searchedFor: 0)
    #expect(found == .found([server]))
    #expect(found.headline == "Tarven found Living Room in your network")
    // A server that answers after the search gave up still appears.
    #expect(SetupWelcomeState.resolve(servers: [server], searchedFor: 60) == .found([server]))
    let two = SetupWelcomeState.resolve(servers: [server, server], searchedFor: 1)
    #expect(two.headline == "Tarven found 2 servers in your network")
    #expect(SetupWelcomeState.none.headline == "Welcome to Tarven")
  }

  @Test func theStepBarNamesOnlyTheCurrentStepWhenThereAreMany() {
    #expect(!SetupStepBar.isCompact(stepCount: 4))
    #expect(SetupStepBar.isCompact(stepCount: 9))
  }

  @Test func hostExtrasShowOnceForTheOwnerWhileGuiding() {
    let name = "TarvenSetupWelcomeTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    let guide = SetupGuide(defaults: defaults, alreadySetUp: false)
    #expect(!guide.showsHostExtras(hosting: true, isOwner: true))
    guide.start()
    #expect(guide.showsHostExtras(hosting: true, isOwner: true))
    #expect(!guide.showsHostExtras(hosting: false, isOwner: true))
    #expect(!guide.showsHostExtras(hosting: true, isOwner: false))
    guide.finishHostExtras()
    #expect(
      !SetupGuide(defaults: defaults, alreadySetUp: false).showsHostExtras(
        hosting: true, isOwner: true))
  }
}

@MainActor
struct HouseholdLanguageTests {
  @Test func householdLanguagesBecomeThisMacsDefaults() {
    #expect(HouseholdLanguages(audio: "de", subtitles: "en").playbackDefaults == ("de", "en"))
    #expect(HouseholdLanguages(audio: nil, subtitles: nil).playbackDefaults == ("original", "off"))
    #expect(HouseholdLanguages(audio: "DE", subtitles: "off").playbackDefaults == ("de", "off"))
    // A language the Mac doesn't offer keeps the original sound and no subtitles.
    let unknown = HouseholdLanguages(audio: "xx", subtitles: "yy").playbackDefaults
    #expect(unknown == ("original", "off"))
  }

  @Test func thisMacsChoicesBecomeTheHouseholdsLanguages() throws {
    #expect(
      HouseholdLanguages.from(audio: "original", subtitles: "off")
        == HouseholdLanguages(audio: nil, subtitles: "off"))
    #expect(
      HouseholdLanguages.from(audio: "fr", subtitles: "de")
        == HouseholdLanguages(audio: "fr", subtitles: "de"))
    let json = try JSONEncoder().encode(HouseholdLanguages(audio: nil, subtitles: "off"))
    let object = try JSONSerialization.jsonObject(with: json) as? [String: Any]
    #expect(object?["audio"] is NSNull)
    #expect(object?["subtitles"] as? String == "off")
  }

  @Test func onlyAMacWithoutItsOwnChoiceTakesThemAndOnlyOnce() {
    let adopt = HouseholdLanguages.shouldAdopt
    #expect(adopt("original", "off", false))
    #expect(!adopt("original", "off", true))
    #expect(!adopt("de", "off", false))

    let name = "TarvenHouseholdLanguageTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    let store = PlaybackPreferencesStore(defaults: defaults)
    #expect(store.adoptHouseholdLanguages(HouseholdLanguages(audio: "de", subtitles: "en")))
    #expect(store.preferences.defaultAudioLanguage == "de")
    #expect(store.preferences.defaultSubtitleLanguage == "en")
    store.preferences.defaultAudioLanguage = "original"
    store.preferences.defaultSubtitleLanguage = "off"
    // Once taken, a later server's languages never overwrite this Mac's.
    #expect(!store.adoptHouseholdLanguages(HouseholdLanguages(audio: "fr", subtitles: "fr")))
    #expect(store.preferences.defaultAudioLanguage == "original")
  }
}
