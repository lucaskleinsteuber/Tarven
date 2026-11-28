import Foundation
import Testing

@testable import Tarven

struct ComfortFeatureTests {
  @Test func stillWatchingIsAskedAfterTwoUnattendedTitles() {
    #expect(StillWatchingPolicy.after == 2)
    #expect(!StillWatchingPolicy.due(unattendedTitles: 0))
    #expect(!StillWatchingPolicy.due(unattendedTitles: 1))
    #expect(StillWatchingPolicy.due(unattendedTitles: 2))
  }

  @Test func subtitleTimingMovesInHalfSecondsAndIsKeptPerTitle() throws {
    #expect(SubtitleTimingNudge.moved(0, by: 0.5) == 0.5)
    #expect(SubtitleTimingNudge.moved(0.5, by: -0.5) == 0)
    #expect(SubtitleTimingNudge.moved(29.8, by: 0.5) == 30)
    #expect(SubtitleTimingNudge.moved(-30, by: -0.5) == -30)
    #expect(SubtitleTimingNudge.label(0) == "Subtitles on time")
    #expect(SubtitleTimingNudge.label(1.5) == "Subtitles 1.5 s later")
    #expect(SubtitleTimingNudge.label(-0.5) == "Subtitles 0.5 s earlier")
    let defaults = try #require(UserDefaults(suiteName: "ComfortFeatureTests-\(UUID().uuidString)"))
    let title = UUID()
    SubtitleTimingNudge.store(1, for: title, defaults)
    #expect(SubtitleTimingNudge.stored(for: title, defaults) == 1)
    SubtitleTimingNudge.store(0, for: title, defaults)
    #expect(SubtitleTimingNudge.stored(for: title, defaults) == 0)
  }

  @Test func recentSearchesKeepTheNewestFiveEachOnce() throws {
    var searches: [String] = []
    for query in ["Dune", "x", " Alien ", "dune", "Up", "Heat", "Jaws", "Big"] {
      searches = RecentSearches.remembering(query, in: searches)
    }
    #expect(searches == ["Big", "Jaws", "Heat", "Up", "dune"])
    let defaults = try #require(UserDefaults(suiteName: "ComfortFeatureTests-\(UUID().uuidString)"))
    let user = UUID()
    RecentSearches.remember("Alien", userID: user, defaults)
    #expect(RecentSearches.stored(userID: user, defaults) == ["Alien"])
    #expect(RecentSearches.stored(userID: UUID(), defaults).isEmpty)
    RecentSearches.clear(userID: user, defaults)
    #expect(RecentSearches.stored(userID: user, defaults).isEmpty)
  }
}
