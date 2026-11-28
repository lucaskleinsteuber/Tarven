import Foundation
import Testing

@Suite("Apple TV: still watching, subtitle timing and recent searches")
struct TVComfortTests {
  @Test func stillWatchingIsAskedAfterTwoUnattendedTitles() {
    #expect(TVStillWatching.after == 2)
    #expect(!TVStillWatching.due(unattendedTitles: 1))
    #expect(TVStillWatching.due(unattendedTitles: 2))
  }

  @Test func subtitleTimingMovesInHalfSecondsAndIsKeptPerTitle() throws {
    #expect(TVSubtitleTiming.moved(0, by: 0.5) == 0.5)
    #expect(TVSubtitleTiming.moved(0.5, by: -0.5) == 0)
    #expect(TVSubtitleTiming.moved(29.8, by: 0.5) == 30)
    #expect(TVSubtitleTiming.moved(-30, by: -0.5) == -30)
    #expect(TVSubtitleTiming.label(0) == "Subtitles on time")
    #expect(TVSubtitleTiming.label(1.5) == "Subtitles 1.5 s later")
    #expect(TVSubtitleTiming.label(-0.5) == "Subtitles 0.5 s earlier")
    let defaults = try #require(UserDefaults(suiteName: "TVComfortTests-\(UUID().uuidString)"))
    let title = UUID()
    TVSubtitleTiming.store(1, for: title, defaults)
    #expect(TVSubtitleTiming.stored(for: title, defaults) == 1)
    TVSubtitleTiming.store(0, for: title, defaults)
    #expect(TVSubtitleTiming.stored(for: title, defaults) == 0)
  }

  @Test func recentSearchesKeepTheNewestFiveEachOnce() throws {
    var searches: [String] = []
    for query in ["Dune", "x", " Alien ", "dune", "Up", "Heat", "Jaws", "Big"] {
      searches = TVRecentSearches.remembering(query, in: searches)
    }
    #expect(searches == ["Big", "Jaws", "Heat", "Up", "dune"])
    let defaults = try #require(UserDefaults(suiteName: "TVComfortTests-\(UUID().uuidString)"))
    let user = UUID()
    TVRecentSearches.remember("Alien", userID: user, defaults)
    #expect(TVRecentSearches.stored(userID: user, defaults) == ["Alien"])
    #expect(TVRecentSearches.stored(userID: UUID(), defaults).isEmpty)
  }
}
