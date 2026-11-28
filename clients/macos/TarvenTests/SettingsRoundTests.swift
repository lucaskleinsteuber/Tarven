import Foundation
import Testing

@testable import Tarven

/// The settings of 28.11.2026: Home rows, the subtitle look, separate skips, languages, time left,
/// full screen, Continue Watching cleanup and night sound.
struct SettingsRoundTests {
  @Test func settingsSavedBeforeSkipBackStartFromTheOldStep() throws {
    var saved = PlaybackPreferences.defaultValue
    saved.seekInterval = 30
    var json = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
    for key in [
      "seekBackInterval", "subtitleColor", "subtitleEdge", "subtitlePosition", "showRemainingTime",
      "opensFullScreen", "nightSoundAtHours", "nightSoundFrom", "nightSoundUntil",
    ] {
      json.removeValue(forKey: key)
    }
    let decoded = try JSONDecoder().decode(
      PlaybackPreferences.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(decoded.seekBackInterval == 30)
    #expect(decoded.subtitleColor == .white)
    #expect(decoded.subtitleEdge == .outline)
    #expect(decoded.subtitlePosition == .bottom)
    #expect(!decoded.showRemainingTime && !decoded.opensFullScreen && !decoded.nightSoundAtHours)
    #expect(decoded.nightSoundFrom == 22 && decoded.nightSoundUntil == 7)
  }

  @Test func newSettingsAreKeptAndBounded() throws {
    var value = PlaybackPreferences.defaultValue
    value.seekBackInterval = 99
    value.nightSoundFrom = 30
    value.subtitleColor = .yellow
    value.opensFullScreen = true
    let normalized = value.normalized
    #expect(normalized.seekBackInterval == 60)
    #expect(normalized.nightSoundFrom == 23)
    let decoded = try JSONDecoder().decode(
      PlaybackPreferences.self, from: JSONEncoder().encode(normalized))
    #expect(decoded == normalized)
  }

  @Test func theDefaultLookAddsNothingAndEachChoiceItsOption() {
    #expect(SubtitleAppearance.vlcOptions(size: .medium, background: .transparent).isEmpty)
    #expect(
      SubtitleAppearance.vlcOptions(size: .extraLarge, background: .transparent).contains(
        "--sub-text-scale=180"))
    #expect(
      SubtitleAppearance.vlcOptions(size: .medium, background: .transparent, color: .yellow)
        == ["--freetype-color=\(0xFFE34D)"])
    #expect(
      SubtitleAppearance.vlcOptions(size: .medium, background: .transparent, edge: .none)
        == ["--freetype-outline-thickness=0", "--freetype-shadow-opacity=0"])
    #expect(
      SubtitleAppearance.vlcOptions(size: .medium, background: .transparent, edge: .shadow)
        .contains("--freetype-shadow-opacity=255"))
    #expect(
      SubtitleAppearance.vlcOptions(size: .medium, background: .transparent, position: .raised)
        == ["--sub-margin=110"])
  }

  @Test func theNewLanguagesMatchTheCodesFilesUse() {
    #expect(PlaybackLanguage.choices.count == 18)
    for (code, language) in [
      ("pol", "pl"), ("swe", "sv"), ("nob", "no"), ("kor", "ko"), ("chi", "zh"), ("ara", "ar"),
      ("tr-TR", "tr"),
    ] {
      #expect(PlaybackLanguage.matches(code, language), "\(code)")
    }
    #expect(PlaybackLanguage.isChoice("ko", off: "off"))
    #expect(PlaybackLanguage.title("de") == "German")
  }

  @Test func homeRowsFollowTheChosenOrderAndLeaveOutHiddenOnes() {
    #expect(HomeRowPreferences.order("") == HomeRow.allCases)
    #expect(
      HomeRowPreferences.order("favorites,nonsense,favorites").prefix(2) == [
        .favorites, .continueWatching,
      ])
    let moved = HomeRowPreferences.moving(.favorites, by: -1, in: "")
    #expect(HomeRowPreferences.order(moved).firstIndex(of: .favorites) == 2)
    #expect(
      HomeRowPreferences.moving(.continueWatching, by: -1, in: "")
        == HomeRowPreferences.format(HomeRow.allCases))
    let shown = HomeRowPreferences.shown(order: "recentlyAdded", hidden: "genres,favorites,bogus")
    #expect(shown == [.recentlyAdded, .continueWatching, .becauseYouWatched, .collections])
  }

  @Test func continueWatchingCanLeaveOutTitlesNobodyPlayedForMonths() {
    let now = ISO8601DateFormatter().date(from: "2026-11-28T12:00:00Z")!
    let fresh = item(lastPlayed: "2026-11-20T00:00:00Z")
    let old = item(lastPlayed: "2026-06-01T00:00:00.000Z")
    let undated = item(lastPlayed: nil)
    #expect(
      HomeRowPreferences.recentlyContinued([fresh, old, undated], months: 0, now: now).count == 3)
    #expect(
      HomeRowPreferences.recentlyContinued([fresh, old, undated], months: 3, now: now).map(\.id)
        == [
          fresh.id, undated.id,
        ])
  }

  @Test func theNightHoursReachAcrossMidnightAndAChoiceInThePlayerWins() throws {
    #expect(NightSound.within(hour: 23, from: 22, until: 7))
    #expect(NightSound.within(hour: 3, from: 22, until: 7))
    #expect(!NightSound.within(hour: 7, from: 22, until: 7))
    #expect(NightSound.within(hour: 14, from: 13, until: 15))
    #expect(!NightSound.within(hour: 5, from: 5, until: 5))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let late = ISO8601DateFormatter().date(from: "2026-11-28T23:30:00Z")!
    let noon = ISO8601DateFormatter().date(from: "2026-11-28T12:00:00Z")!
    var preferences = PlaybackPreferences.defaultValue
    preferences.volumeLeveling = .standard
    preferences.nightSoundAtHours = true
    #expect(NightSound.leveling(for: preferences, now: late, calendar: calendar) == .sleep)
    #expect(NightSound.leveling(for: preferences, now: noon, calendar: calendar) == .standard)
    #expect(
      NightSound.leveling(for: preferences, chosenInPlayer: .off, now: late, calendar: calendar)
        == .off)
    preferences.nightSoundAtHours = false
    #expect(NightSound.leveling(for: preferences, now: late, calendar: calendar) == .standard)
  }

  @Test func theTimeRightOfTheTimelineIsTheLengthOrWhatIsLeft() {
    #expect(
      PlaybackEndLabel.text(position: 60_000, duration: 3_600_000, remaining: false) == "1:00:00")
    #expect(
      PlaybackEndLabel.text(position: 60_000, duration: 3_600_000, remaining: true) == "−59:00")
    #expect(PlaybackEndLabel.text(position: 0, duration: 0, remaining: true) == "0:00")
  }

  private func item(lastPlayed: String?) -> CatalogItemSummary {
    let id = UUID()
    return CatalogItemSummary(
      id: id, kind: .movie, title: "Invented", originalTitle: nil, year: 2001, overview: nil,
      genres: [], poster: nil, backdrop: nil, availability: .available, isFavorite: false,
      progress: PlaybackProgressResponse(
        mediaId: id, positionMilliseconds: 60_000, durationMilliseconds: 600_000,
        isCompleted: false, lastPlayedAt: lastPlayed, updatedAt: nil),
      addedAt: "2026-11-09T00:00:00Z")
  }
}
