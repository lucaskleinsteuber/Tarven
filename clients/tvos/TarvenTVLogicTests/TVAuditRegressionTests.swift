import Foundation
import Testing

@Suite("Apple TV live audit regressions")
struct TVAuditRegressionTests {
  private static let serverID = UUID(uuidString: "00000000-0000-4000-8000-000000000081")!
  private static let baseURL = URL(string: "https://192.0.2.25:43111")!
  private static let fingerprint = String(repeating: "A", count: 64)

  @Test func inspectReportsLanAccessDisabledWhenFingerprintIsOmitted() async {
    let closedJSON = """
      {"serverId":"\(Self.serverID)","name":"Closed Server","version":"3.0.0","isSetup":true,
      "lanAccessEnabled":false,"lanHttpsPort":43111,"publicKeyFingerprint":null,
      "capabilities":["device-authorization-v1","library-state-v1"]}
      """
    let transport = TVAuditFakeTransport(
      responses: [
        TVHTTPResponse(
          statusCode: 200, headers: ["Content-Type": "application/json"],
          body: Data(closedJSON.utf8), fingerprint: Self.fingerprint)
      ])
    await #expect(throws: TVCoreError.lanAccessDisabled) {
      try await TVAPIClient.inspect(baseURL: Self.baseURL, transport: transport)
    }

    // When a fingerprint is present and does not match, identityMismatch still wins.
    let mismatchJSON = """
      {"serverId":"\(Self.serverID)","name":"Mismatched","version":"3.0.0","isSetup":true,
      "lanAccessEnabled":false,"lanHttpsPort":43111,"publicKeyFingerprint":"\(Self.fingerprint)",
      "capabilities":["device-authorization-v1","library-state-v1"]}
      """
    let mismatchTransport = TVAuditFakeTransport(
      responses: [
        TVHTTPResponse(
          statusCode: 200, headers: ["Content-Type": "application/json"],
          body: Data(mismatchJSON.utf8), fingerprint: String(repeating: "B", count: 64))
      ])
    await #expect(throws: TVCoreError.identityMismatch) {
      try await TVAPIClient.inspect(baseURL: Self.baseURL, transport: mismatchTransport)
    }
  }

  @Test func chartYAxisValuesAvoidDuplicateRoundedLabels() {
    for maxHours in [0.0, 0.01, 2.0 / 60.0, 0.5, 1.4, 8.2, 42.0] {
      let ticks = TVWatchTime.chartYAxisValues(maxHours: maxHours)
      let labels = ticks.map { TVWatchTime.text(hours: $0) }
      #expect(ticks.first == 0)
      #expect((ticks.last ?? 0) >= maxHours)
      #expect(Set(labels).count == labels.count, "Duplicate labels for \(maxHours): \(labels)")
    }
  }

  @Test func resettingPlaybackAndSubtitleDefaultsStayScoped() {
    var prefs = TVPlaybackPreferences.defaultValue
    prefs.automaticResume = false
    prefs.seekInterval = 45
    prefs.seekBackInterval = 30
    prefs.showRemainingTime = true
    prefs.defaultAudioLanguage = "de"
    prefs.subtitleSize = .large
    prefs.introSkipping = .automatic
    prefs.upNextAtCredits = false

    let afterPlaybackReset = prefs.resettingPlaybackDefaults()
    #expect(afterPlaybackReset.automaticResume == true)
    #expect(afterPlaybackReset.seekInterval == 10)
    #expect(afterPlaybackReset.seekBackInterval == 10)
    #expect(afterPlaybackReset.showRemainingTime == false)
    // Subtitle & intro settings stay intact.
    #expect(afterPlaybackReset.defaultAudioLanguage == "de")
    #expect(afterPlaybackReset.subtitleSize == .large)
    #expect(afterPlaybackReset.introSkipping == .automatic)
    #expect(afterPlaybackReset.upNextAtCredits == false)

    let afterSubtitleReset = prefs.resettingSubtitleDefaults()
    #expect(afterSubtitleReset.defaultAudioLanguage == TVPlaybackLanguage.original)
    #expect(afterSubtitleReset.subtitleSize == .medium)
    #expect(afterSubtitleReset.introSkipping == .button)
    #expect(afterSubtitleReset.upNextAtCredits == true)
    // Playback settings stay intact.
    #expect(afterSubtitleReset.automaticResume == false)
    #expect(afterSubtitleReset.seekInterval == 45)
    #expect(afterSubtitleReset.seekBackInterval == 30)
    #expect(afterSubtitleReset.showRemainingTime == true)
  }

  @Test func sleepTimerDistinguishesMovieAndEpisodeEnding() {
    #expect(TVSleepTimer.endOfEpisode.title(isEpisode: true) == "At End of Episode")
    #expect(TVSleepTimer.endOfEpisode.title(isEpisode: false) == "At End of Movie")
    #expect(TVSleepTimer.minutes(30).title(isEpisode: false) == "30 minutes")
    #expect(TVSleepTimer.off.title(isEpisode: false) == "Off")
  }

  @Test func coreErrorDescriptionsAvoidMacOnlyWording() {
    for failure in [TVCoreError.identityMismatch, TVCoreError.lanAccessDisabled] {
      let text = failure.errorDescription ?? ""
      #expect(!text.contains("your Mac"), "Stale Mac-only wording: \(text)")
    }
  }
}

private actor TVAuditFakeTransport: TVHTTPTransport {
  private var responses: [TVHTTPResponse]
  init(responses: [TVHTTPResponse]) { self.responses = responses }
  func execute(_ request: URLRequest, trust: TVTrustMode) async throws -> TVHTTPResponse {
    guard !responses.isEmpty else { throw TVCoreError.invalidResponse }
    return responses.removeFirst()
  }
}
