import Foundation
import Testing

struct IOSProfilePreferenceSyncTests {
  @Test func theProfilesHomeRowsAndStartScreenReplaceThisDevicesOwn() {
    let remote = IOSSharedPreferences(
      homeRowsHidden: ["genres", "elsewhere"], continueWatchingMonths: 3, startScreen: "series",
      showWatchedInRows: false)
    let next = IOSProfilePreferenceSync.applying(remote, to: IOSInterfacePreferences())
    #expect(next.hiddenHomeRows == [.genres])
    #expect(next.continueWatchingMonths == 3)
    #expect(next.startScreen == .shows)
    #expect(!next.showWatchedInRows)
    let unknown = IOSProfilePreferenceSync.applying(
      IOSSharedPreferences(startScreen: "collections"), to: next)
    #expect(unknown.startScreen == .shows)
  }

  @Test func aChangeWritesOnlyWhatChangedAndKeepsOtherAppsRows() {
    let old = IOSInterfacePreferences()
    var new = old
    new.hiddenHomeRows = [.favorites]
    let change = IOSProfilePreferenceSync.change(
      from: old, to: new, stored: IOSSharedPreferences(homeRowsHidden: ["macOnly"]))
    #expect(change.homeRowsHidden == ["macOnly", "favorites"])
    #expect(change.homeRowOrder == nil && change.startScreen == nil)
    #expect(IOSProfilePreferenceSync.change(from: new, to: new, stored: .init()).isEmpty)
    #expect(
      IOSProfilePreferenceSync.merged(
        order: ["recentlyAdded", "continueWatching"],
        into: ["continueWatching", "macOnly", "recentlyAdded"],
        known: ["continueWatching", "recentlyAdded"]) == [
          "recentlyAdded", "macOnly", "continueWatching",
        ])
  }
}
