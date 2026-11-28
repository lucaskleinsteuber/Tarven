import Foundation
import Testing

@Suite("Settings of 28.11.2026: Home rows, subtitle look, skips, languages, time and night sound")
struct TVSettingsRoundTests {
  private let serverID = UUID(uuidString: "71000000-0000-0000-0000-0000000000a1")!
  private let profileID = UUID(uuidString: "72000000-0000-0000-0000-0000000000a1")!

  @Test func settingsSavedBeforeSkipBackStartFromTheOldStep() throws {
    let old = Data(#"{"seekInterval":30,"subtitleSize":"large"}"#.utf8)
    let decoded = try JSONDecoder().decode(TVPlaybackPreferences.self, from: old)
    #expect(decoded.seekBackInterval == 30)
    #expect(decoded.subtitleColor == .white && decoded.subtitleEdge == .outline)
    #expect(decoded.subtitlePosition == .bottom)
    #expect(!decoded.showRemainingTime && !decoded.nightSoundAtHours)
    #expect(decoded.nightSoundFrom == 22 && decoded.nightSoundUntil == 7)
    var value = decoded
    value.seekBackInterval = 99
    value.nightSoundUntil = -4
    value.subtitleColor = .yellow
    let normalized = value.normalized
    #expect(normalized.seekBackInterval == 60 && normalized.nightSoundUntil == 0)
    let again = try JSONDecoder().decode(
      TVPlaybackPreferences.self, from: JSONEncoder().encode(normalized))
    #expect(again == normalized)
  }

  @Test func theDefaultLookAddsNothingAndEachChoiceItsOption() {
    #expect(TVSubtitleAppearance.vlcOptions(size: .medium, background: .transparent).isEmpty)
    #expect(
      TVSubtitleAppearance.vlcOptions(size: .extraLarge, background: .transparent).contains(
        "--sub-text-scale=180"))
    #expect(
      TVSubtitleAppearance.vlcOptions(size: .medium, background: .transparent, color: .yellow)
        == ["--freetype-color=\(0xFFE34D)"])
    #expect(
      TVSubtitleAppearance.vlcOptions(size: .medium, background: .transparent, edge: .none)
        == ["--freetype-outline-thickness=0", "--freetype-shadow-opacity=0"])
    #expect(
      TVSubtitleAppearance.vlcOptions(size: .medium, background: .transparent, position: .raised)
        == ["--sub-margin=110"])
  }

  @Test func theNewLanguagesMatchTheCodesFilesUse() {
    #expect(TVPlaybackLanguage.choices.count == 18)
    for (code, language) in [
      ("pol", "pl"), ("swe", "sv"), ("nob", "no"), ("kor", "ko"), ("chi", "zh"), ("ara", "ar"),
      ("tr-TR", "tr"),
    ] {
      #expect(TVPlaybackLanguage.matches(code, language), "\(code)")
    }
    #expect(TVPlaybackLanguage.title("ko") == "Korean")
    #expect(TVPlaybackLanguage.normalized("ko", fallback: "off") == "ko")
  }

  @Test func homeRowsFollowTheChosenOrderAndLeaveOutHiddenOnes() throws {
    var value = TVInterfacePreferences()
    #expect(value.shownRows == TVHomeRow.allCases)
    value.move(.favorites, by: -1)
    #expect(value.homeRowOrder.firstIndex(of: .favorites) == 3)
    value.move(.continueWatching, by: -1)
    #expect(value.homeRowOrder.first == .continueWatching)
    value.hiddenHomeRows = [.genres, .watchlist]
    #expect(!value.shownRows.contains(.genres) && !value.shownRows.contains(.watchlist))
    let unknown = Data(
      #"{"homeRowOrder":["recentlyAdded","fromTheFuture"],"hiddenHomeRows":["nope"],"continueWatchingMonths":2,"startScreen":"movies"}"#
        .utf8)
    let decoded = try JSONDecoder().decode(TVInterfacePreferences.self, from: unknown)
    #expect(decoded.homeRowOrder.first == .recentlyAdded)
    #expect(decoded.homeRowOrder.count == TVHomeRow.allCases.count)
    #expect(decoded.hiddenHomeRows.isEmpty && decoded.continueWatchingMonths == 0)
    #expect(decoded.startScreen == .movies)
  }

  @Test func interfaceSettingsAreKeptPerServerAndProfile() throws {
    let defaults = try #require(
      UserDefaults(suiteName: "TVSettingsRoundTests-\(UUID().uuidString)"))
    let store = TVInterfacePreferencesStore(defaults: defaults)
    var value = TVInterfacePreferences()
    value.startScreen = .search
    value.posterSize = .large
    store.save(value, serverID: serverID, profileID: profileID)
    #expect(store.load(serverID: serverID, profileID: profileID).startScreen == .search)
    #expect(store.load(serverID: serverID, profileID: UUID()).startScreen == .home)
  }

  @Test func continueWatchingCanLeaveOutTitlesNobodyPlayedForMonths() {
    let now = ISO8601DateFormatter().date(from: "2026-11-28T12:00:00Z")!
    let fresh = item(lastPlayed: "2026-11-20T00:00:00Z")
    let old = item(lastPlayed: "2026-06-01T00:00:00.000Z")
    let undated = item(lastPlayed: nil)
    #expect(TVHomeFilter.recentlyContinued([fresh, old, undated], months: 0, now: now).count == 3)
    #expect(
      TVHomeFilter.recentlyContinued([fresh, old, undated], months: 3, now: now).map(\.id) == [
        fresh.id, undated.id,
      ])
    let watched = item(lastPlayed: nil, state: "completed")
    #expect(TVHomeFilter.visible([fresh, watched], showWatched: false).map(\.id) == [fresh.id])
    #expect(TVHomeFilter.visible([fresh, watched], showWatched: true).count == 2)
  }

  @Test func theNightHoursReachAcrossMidnight() throws {
    #expect(TVNightSound.within(hour: 23, from: 22, until: 7))
    #expect(TVNightSound.within(hour: 3, from: 22, until: 7))
    #expect(!TVNightSound.within(hour: 7, from: 22, until: 7))
    #expect(!TVNightSound.within(hour: 5, from: 5, until: 5))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    var preferences = TVPlaybackPreferences()
    preferences.volumeLeveling = .standard
    preferences.nightSoundAtHours = true
    let late = ISO8601DateFormatter().date(from: "2026-11-28T23:30:00Z")!
    let noon = ISO8601DateFormatter().date(from: "2026-11-28T12:00:00Z")!
    #expect(TVNightSound.leveling(for: preferences, now: late, calendar: calendar) == .sleep)
    #expect(TVNightSound.leveling(for: preferences, now: noon, calendar: calendar) == .standard)
  }

  @Test func theTimeRightOfTheTimelineIsTheLengthOrWhatIsLeft() {
    #expect(
      TVHomeFilter.endLabel(position: 60_000, duration: 3_600_000, remaining: false) == "1:00:00")
    #expect(
      TVHomeFilter.endLabel(position: 60_000, duration: 3_600_000, remaining: true) == "−59:00")
    #expect(TVHomeFilter.endLabel(position: 0, duration: 0, remaining: true) == "0:00")
  }

  private func item(lastPlayed: String?, state: String = "inProgress") -> TVCatalogItem {
    let id = UUID()
    return TVCatalogItem(
      id: id, kind: .movie, title: "Synthetic title", originalTitle: nil, year: 2026,
      overview: nil, genres: [], poster: nil, backdrop: nil, availability: .available,
      isFavorite: false,
      progress: TVPlaybackProgress(
        mediaId: id, positionMilliseconds: 60_000, durationMilliseconds: 600_000,
        isCompleted: false, lastPlayedAt: lastPlayed, updatedAt: nil, revision: 1,
        lastMutationId: nil),
      addedAt: "2026-01-01T00:00:00Z", parentTitle: nil, seasonNumber: nil, episodeNumber: nil,
      parentId: nil, watchState: state, libraryAvailability: .available,
      continueWatchingHidden: false)
  }
}
