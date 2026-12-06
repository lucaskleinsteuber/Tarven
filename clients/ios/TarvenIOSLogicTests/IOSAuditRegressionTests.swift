import Foundation
import Testing

private struct IOSAuditFakeTransport: IOSHTTPTransport {
  let response: IOSHTTPResponse
  func execute(_ request: URLRequest, trust: IOSTrustMode) async throws -> IOSHTTPResponse {
    response
  }
}

@Suite("iOS Audit Regressions")
struct IOSAuditRegressionTests {
  private static let baseURL = URL(string: "https://192.0.2.20:43111")!
  private static let fingerprint = String(repeating: "A", count: 64)

  @Test func inspectReportsLanAccessDisabledWhenLocalOnlyServerOmitsFingerprint() async throws {
    let body = Data(
      """
      {"serverId":"11111111-1111-4111-8111-111111111111","name":"Local Server","version":"3.8.0",
       "isSetup":true,"lanAccessEnabled":false,"lanHttpsPort":43111,"publicKeyFingerprint":null}
      """.utf8)
    let transport = IOSAuditFakeTransport(
      response: IOSHTTPResponse(
        statusCode: 200, headers: [:], body: body, fingerprint: Self.fingerprint))
    await #expect(throws: IOSCoreError.lanAccessDisabled) {
      try await IOSAPIClient.inspect(baseURL: Self.baseURL, transport: transport)
    }
  }

  @Test func inspectStillRejectsMismatchedFingerprintWhenServerProvidesOne() async throws {
    let body = Data(
      """
      {"serverId":"11111111-1111-4111-8111-111111111111","name":"Local Server","version":"3.8.0",
       "isSetup":true,"lanAccessEnabled":false,"lanHttpsPort":43111,
       "publicKeyFingerprint":"\(Self.fingerprint)"}
      """.utf8)
    let transport = IOSAuditFakeTransport(
      response: IOSHTTPResponse(
        statusCode: 200, headers: [:], body: body, fingerprint: String(repeating: "B", count: 64)))
    await #expect(throws: IOSCoreError.identityMismatch) {
      try await IOSAPIClient.inspect(baseURL: Self.baseURL, transport: transport)
    }
  }

  @Test func statisticsYAxisValuesNeverProduceDuplicateRoundedLabels() {
    for maxHours in [0.0, 1.0 / 60.0, 2.0 / 60.0, 5.0 / 60.0, 0.5, 1.5, 9.5, 42.0] {
      let ticks = IOSWatchTime.chartYAxisValues(maxHours: maxHours)
      #expect(ticks.first == 0)
      #expect((ticks.last ?? 0) >= maxHours)
      let labels = ticks.map { IOSWatchTime.text(hours: $0) }
      #expect(
        Set(labels).count == labels.count,
        "Duplicate Y-axis labels for maxHours=\(maxHours): \(labels)")
    }
  }

  @Test func playbackAndSubtitleDefaultResetsStayScopedToTheirOwnPage() {
    var prefs = IOSPlaybackPreferences.defaultValue
    prefs.automaticResume = false
    prefs.defaultPlaybackRate = 1.5
    prefs.seekInterval = 30
    prefs.defaultAudioLanguage = "de"
    prefs.subtitleSize = .large
    prefs.introSkipping = .automatic

    let afterPlaybackReset = prefs.resettingPlaybackDefaults()
    #expect(afterPlaybackReset.automaticResume == true)
    #expect(afterPlaybackReset.defaultPlaybackRate == 1)
    #expect(afterPlaybackReset.seekInterval == 10)
    #expect(afterPlaybackReset.defaultAudioLanguage == "de")
    #expect(afterPlaybackReset.subtitleSize == .large)
    #expect(afterPlaybackReset.introSkipping == .automatic)

    let afterSubtitleReset = prefs.resettingSubtitleDefaults()
    #expect(afterSubtitleReset.automaticResume == false)
    #expect(afterSubtitleReset.defaultPlaybackRate == 1.5)
    #expect(afterSubtitleReset.seekInterval == 30)
    #expect(afterSubtitleReset.defaultAudioLanguage == IOSPlaybackLanguage.original)
    #expect(afterSubtitleReset.subtitleSize == .medium)
    #expect(afterSubtitleReset.introSkipping == .button)
  }

  @Test func sleepTimerDistinguishesMoviesFromEpisodes() {
    #expect(IOSSleepTimer.endOfEpisode.title(isEpisode: true) == "At End of Episode")
    #expect(IOSSleepTimer.endOfEpisode.title(isEpisode: false) == "At End of Movie")
    #expect(IOSSleepTimer.off.title(isEpisode: false) == "Off")
    #expect(IOSSleepTimer.minutes(30).title(isEpisode: false) == "30 minutes")
  }

  @Test func errorMessagesAvoidHardcodedMacOnlyWording() {
    #expect(!(IOSCoreError.identityMismatch.errorDescription ?? "").contains("on your Mac"))
    #expect(!(IOSCoreError.lanAccessDisabled.errorDescription ?? "").contains("on your Mac"))
  }
}
