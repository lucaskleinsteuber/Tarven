import Foundation
import Testing

@Suite("iPhone and iPad: still watching, subtitle timing and recent searches")
struct IOSComfortTests {
  @Test func stillWatchingIsAskedAfterTwoUnattendedTitles() {
    #expect(IOSStillWatching.after == 2)
    #expect(!IOSStillWatching.due(unattendedTitles: 1))
    #expect(IOSStillWatching.due(unattendedTitles: 2))
  }

  @Test func subtitleTimingMovesInHalfSecondsAndIsKeptPerTitle() throws {
    #expect(IOSSubtitleTiming.moved(0, by: 0.5) == 0.5)
    #expect(IOSSubtitleTiming.moved(0.5, by: -0.5) == 0)
    #expect(IOSSubtitleTiming.moved(29.8, by: 0.5) == 30)
    #expect(IOSSubtitleTiming.moved(-30, by: -0.5) == -30)
    #expect(IOSSubtitleTiming.label(0) == "Subtitles on time")
    #expect(IOSSubtitleTiming.label(1.5) == "Subtitles 1.5 s later")
    #expect(IOSSubtitleTiming.label(-0.5) == "Subtitles 0.5 s earlier")
    let defaults = try #require(UserDefaults(suiteName: "IOSComfortTests-\(UUID().uuidString)"))
    let title = UUID()
    IOSSubtitleTiming.store(1, for: title, defaults)
    #expect(IOSSubtitleTiming.stored(for: title, defaults) == 1)
    IOSSubtitleTiming.store(0, for: title, defaults)
    #expect(IOSSubtitleTiming.stored(for: title, defaults) == 0)
  }

  @Test func recentSearchesKeepTheNewestFiveEachOnce() throws {
    var searches: [String] = []
    for query in ["Dune", "x", " Alien ", "dune", "Up", "Heat", "Jaws", "Big"] {
      searches = IOSRecentSearches.remembering(query, in: searches)
    }
    #expect(searches == ["Big", "Jaws", "Heat", "Up", "dune"])
    let defaults = try #require(UserDefaults(suiteName: "IOSComfortTests-\(UUID().uuidString)"))
    let user = UUID()
    IOSRecentSearches.remember("Alien", userID: user, defaults)
    #expect(IOSRecentSearches.stored(userID: user, defaults) == ["Alien"])
    #expect(IOSRecentSearches.stored(userID: UUID(), defaults).isEmpty)
  }
}
