import Foundation
import Testing

struct TVProfilePreferenceSyncTests {
  @Test func theProfilesHomeRowsAndStartScreenReplaceThisDevicesOwn() {
    let remote = TVSharedPreferences(
      homeRowsHidden: ["genres", "elsewhere"], continueWatchingMonths: 3, startScreen: "series",
      showWatchedInRows: false)
    let next = TVProfilePreferenceSync.applying(remote, to: TVInterfacePreferences())
    #expect(next.hiddenHomeRows == [.genres])
    #expect(next.continueWatchingMonths == 3)
    #expect(next.startScreen == .shows)
    #expect(!next.showWatchedInRows)
    let unknown = TVProfilePreferenceSync.applying(
      TVSharedPreferences(startScreen: "collections"), to: next)
    #expect(unknown.startScreen == .shows)
  }

  @Test func aChangeWritesOnlyWhatChangedAndKeepsOtherAppsRows() {
    let old = TVInterfacePreferences()
    var new = old
    new.hiddenHomeRows = [.favorites]
    let change = TVProfilePreferenceSync.change(
      from: old, to: new, stored: TVSharedPreferences(homeRowsHidden: ["macOnly"]))
    #expect(change.homeRowsHidden == ["macOnly", "favorites"])
    #expect(change.homeRowOrder == nil && change.startScreen == nil)
    #expect(TVProfilePreferenceSync.change(from: new, to: new, stored: .init()).isEmpty)
    #expect(
      TVProfilePreferenceSync.merged(
        order: ["recentlyAdded", "continueWatching"],
        into: ["continueWatching", "macOnly", "recentlyAdded"],
        known: ["continueWatching", "recentlyAdded"]) == [
          "recentlyAdded", "macOnly", "continueWatching",
        ])
  }
}
