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

  @Test func monthlyWrappedHidesEmptyMonthsAndHonorsHomeReadiness() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let dec6 = try #require(
      calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12)))

    let available = ["2026-12", "2026-09", "2025-11"]
    #expect(
      IOSWrapped.readyMonths(
        year: 2026, availableMonths: available, today: dec6, calendar: calendar) == [9])
    #expect(
      IOSWrapped.readyMonths(
        year: 2025, availableMonths: available, today: dec6, calendar: calendar) == [11])
    #expect(
      IOSWrapped.wrappedYears(
        activityYears: [2026, 2025], availableMonths: available, today: dec6, calendar: calendar)
        == [2026, 2025])
    #expect(
      !IOSWrapped.readyMonthAvailable(availableMonths: available, today: dec6, calendar: calendar))
    #expect(
      IOSWrapped.readyMonthAvailable(availableMonths: ["2026-11"], today: dec6, calendar: calendar))
    #expect(
      IOSWrapped.wrappedYears(
        activityYears: [2026], availableMonths: ["2026-12"], today: dec6, calendar: calendar
      ).isEmpty)

    let notReadyHome = IOSHome(
      recommendation: nil, continueWatching: [], recentlyAdded: [], favorites: [], collections: [],
      recommendationChangesAt: "2026-12-07T00:00:00Z", monthlyWrappedReady: false)
    let readyHome = IOSHome(
      recommendation: nil, continueWatching: [], recentlyAdded: [], favorites: [], collections: [],
      recommendationChangesAt: "2026-12-07T00:00:00Z", monthlyWrappedReady: true)
    #expect(!IOSWrapped.homeMonthlyWrappedReady(home: notReadyHome))
    #expect(IOSWrapped.homeMonthlyWrappedReady(home: readyHome))
  }

  @Test func introSkipSettingsNormalizeDecodeResetAndComputePolicy() throws {
    let legacyJSON = Data("{\"introSkipping\":\"automatic\"}".utf8)
    let decoded = try JSONDecoder().decode(IOSPlaybackPreferences.self, from: legacyJSON)
    #expect(decoded.introLandingLead == 1)
    #expect(decoded.introSkipDelay == 0)
    #expect(decoded.softIntroSkip == true)

    var wild = decoded
    wild.introLandingLead = 40
    wild.introSkipDelay = -3
    wild.softIntroSkip = false
    let normalized = wild.normalized
    #expect(normalized.introLandingLead == 5)
    #expect(normalized.introSkipDelay == 0)

    let afterPlayback = normalized.resettingPlaybackDefaults()
    #expect(afterPlayback.introLandingLead == 5)
    #expect(afterPlayback.softIntroSkip == false)

    let afterSubtitles = normalized.resettingSubtitleDefaults()
    #expect(afterSubtitles.introLandingLead == 1)
    #expect(afterSubtitles.introSkipDelay == 0)
    #expect(afterSubtitles.softIntroSkip == true)

    let landing = IOSPlayerPolicy.introLanding(
      introStart: 60_000, introEnd: 90_000, leadSeconds: 1.0)
    #expect(landing == 89_000)
    #expect(
      !IOSPlayerPolicy.showsSkipIntroAfterSkip(position: 89_000, landing: landing, skipped: true))
    #expect(
      IOSPlayerPolicy.showsSkipIntroAfterSkip(position: 70_000, landing: landing, skipped: true))
    #expect(
      !IOSPlayerPolicy.skipsIntroAutomatically(
        setting: .automatic, alreadySkipped: false, movedIntoIntro: false, buttonShown: true,
        position: 62_000, introStart: 60_000, delaySeconds: 3))
    #expect(
      IOSPlayerPolicy.skipsIntroAutomatically(
        setting: .automatic, alreadySkipped: false, movedIntoIntro: false, buttonShown: true,
        position: 63_000, introStart: 60_000, delaySeconds: 3))
  }

  @Test func watchHistoryNavigationResolvesMoviesAndEpisodes() throws {
    let movieID = UUID()
    let movie = IOSCatalogItem(
      id: movieID, kind: .movie, title: "Invented Film", originalTitle: nil, year: 2026,
      overview: nil, genres: [], poster: nil, backdrop: nil, availability: .available,
      isFavorite: false, progress: nil, addedAt: "2026-12-01T00:00:00Z", parentTitle: nil,
      seasonNumber: nil, episodeNumber: nil, parentId: nil, watchState: nil,
      libraryAvailability: nil)
    let moviePlan = IOSPlaybackPlan(
      target: movie, seriesId: nil, queue: [], action: .play, continueWatchingEligible: true)
    let movieDest = try #require(IOSHistoryNavigation.destination(from: moviePlan))
    #expect(movieDest.detailID == movieID)
    #expect(movieDest.selectedEpisodeID == nil)

    let seriesID = UUID()
    let episodeID = UUID()
    let episode = IOSCatalogItem(
      id: episodeID, kind: .episode, title: "Pilot", originalTitle: nil, year: 2026,
      overview: nil, genres: [], poster: nil, backdrop: nil, availability: .available,
      isFavorite: false, progress: nil, addedAt: "2026-12-01T00:00:00Z",
      parentTitle: "Invented Series", seasonNumber: 1, episodeNumber: 1, parentId: seriesID,
      watchState: nil, libraryAvailability: nil)
    let episodePlan = IOSPlaybackPlan(
      target: episode, seriesId: seriesID, queue: [], action: .resume,
      continueWatchingEligible: true)
    let episodeDest = try #require(IOSHistoryNavigation.destination(from: episodePlan))
    #expect(episodeDest.detailID == seriesID)
    #expect(episodeDest.selectedEpisodeID == episodeID)

    let emptyPlan = IOSPlaybackPlan(
      target: nil, seriesId: nil, queue: [], action: .play, continueWatchingEligible: false)
    #expect(IOSHistoryNavigation.destination(from: emptyPlan) == nil)
  }
}
