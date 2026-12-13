import Foundation
import Testing

@testable import Tarven

struct DefaultProfileTests {
  private func profile(
    _ name: String, needsPinSetup: Bool = false, closedUntil: String? = nil
  ) -> WatchingProfile {
    WatchingProfile(
      id: UUID(), name: name, role: .user, needsPinSetup: needsPinSetup, closedUntil: closedUntil)
  }

  @Test func startsWithTheChosenProfileOrTheOnlyOne() {
    let anna = profile("Anna")
    let ben = profile("Ben")
    #expect(DefaultProfile.starting(in: [anna, ben], chosen: []) == nil)
    #expect(DefaultProfile.starting(in: [anna, ben], chosen: [ben.id]) == ben)
    #expect(DefaultProfile.starting(in: [anna], chosen: []) == anna)
    // A profile of another server doesn't count here.
    #expect(DefaultProfile.starting(in: [anna, ben], chosen: [UUID()]) == nil)
  }

  @Test func theChoiceStaysHiddenWhileTheChosenProfileOpens() {
    let anna = profile("Anna")
    let ben = profile("Ben")
    // Before the list arrives: hidden only when this Mac chose a profile somewhere.
    #expect(DefaultProfile.waitsForStart(offered: false, profiles: [], chosen: [ben.id]))
    #expect(!DefaultProfile.waitsForStart(offered: false, profiles: [], chosen: []))
    #expect(DefaultProfile.waitsForStart(offered: false, profiles: [anna, ben], chosen: [ben.id]))
    #expect(!DefaultProfile.waitsForStart(offered: false, profiles: [anna, ben], chosen: [UUID()]))
    #expect(!DefaultProfile.waitsForStart(offered: true, profiles: [anna, ben], chosen: [ben.id]))
  }

  @Test func aProfileThatCannotOpenIsNotStarted() {
    let closed = profile("Kid", closedUntil: "2026-11-29T07:00:00Z")
    let waiting = profile("New", needsPinSetup: true)
    #expect(DefaultProfile.starting(in: [closed, profile("Anna")], chosen: [closed.id]) == nil)
    #expect(DefaultProfile.starting(in: [waiting], chosen: []) == nil)
  }

  @Test func eachServerKeepsOneDefault() {
    let anna = profile("Anna")
    let ben = profile("Ben")
    let otherServer = UUID()
    var chosen = DefaultProfile.choosing(
      anna, isDefault: true, among: [anna, ben], chosen: [otherServer])
    #expect(chosen == [anna.id, otherServer])
    chosen = DefaultProfile.choosing(ben, isDefault: true, among: [anna, ben], chosen: chosen)
    #expect(chosen == [ben.id, otherServer])
    chosen = DefaultProfile.choosing(ben, isDefault: false, among: [anna, ben], chosen: chosen)
    #expect(chosen == [otherServer])
  }

  @Test func isKeptInThisMacsSettings() throws {
    let defaults = try #require(UserDefaults(suiteName: "DefaultProfileTests-\(UUID().uuidString)"))
    let anna = profile("Anna")
    #expect(!DefaultProfile.isDefault(anna, defaults))
    DefaultProfile.set(anna, isDefault: true, among: [anna], defaults)
    #expect(DefaultProfile.isDefault(anna, defaults))
    DefaultProfile.set(anna, isDefault: false, among: [anna], defaults)
    #expect(DefaultProfile.chosen(defaults).isEmpty)
  }
}

struct ProfilePreferenceSyncTests {
  @Test func aChangeWritesOnlyWhatChangedAndKeepsOtherAppsPlaces() {
    var old = SharedProfilePreferences(
      sidebarOrder: ["home", "library"], sidebarHidden: ["history"], continueWatchingMonths: 0,
      startScreen: "lastScreen")
    var new = old
    new.sidebarHidden = ["history", "statistics"]
    let stored = SharedProfilePreferences(sidebarHidden: ["history", "browserOnly"])
    let change = ProfilePreferenceSync.change(from: old, to: new, stored: stored)
    #expect(change.sidebarHidden == ["browserOnly", "history", "statistics"])
    #expect(change.sidebarOrder == nil && change.startScreen == nil)
    old = new
    new.sidebarOrder = ["library", "home"]
    let moved = ProfilePreferenceSync.change(
      from: old, to: new,
      stored: SharedProfilePreferences(sidebarOrder: ["home", "elsewhere", "library"]))
    #expect(moved.sidebarOrder == ["library", "elsewhere", "home"])
    #expect(ProfilePreferenceSync.change(from: new, to: new, stored: stored).isEmpty)
  }

  @Test func theProfilesChoicesReplaceThisMacsOwn() throws {
    let defaults = try #require(UserDefaults(suiteName: "ProfilePreferenceSyncTests-\(UUID())"))
    ProfilePreferenceSync.apply(
      SharedProfilePreferences(
        sidebarHidden: ["movies"], homeRowsHidden: ["genres"], continueWatchingMonths: 3,
        startScreen: "series", showWatchedInRows: false),
      to: defaults)
    #expect(!SidebarPreferences.isVisible(.movies, defaults: defaults))
    #expect(SidebarPreferences.isVisible(.history, defaults: defaults))
    let local = ProfilePreferenceSync.local(defaults)
    #expect(local.homeRowsHidden == ["genres"])
    #expect(local.continueWatchingMonths == 3)
    #expect(local.startScreen == "series")
    #expect(local.showWatchedInRows == false)
  }
}

struct SettingsPagesTests {
  @Test func everyPageSaysWhatItIsForAndSearchFindsItsSettings() {
    let all = SettingsCategory.allCases
    #expect(all.count == 13)
    for category in all {
      #expect(!category.summary.isEmpty)
      #expect(!category.keywords.isEmpty)
    }
    #expect(SettingsSearch.matches("backup", in: all).contains(.backupsAndMoving))
    #expect(SettingsSearch.matches("move", in: all).contains(.backupsAndMoving))
    #expect(SettingsSearch.matches("subtitle size", in: all) == [.playback])
    #expect(SettingsSearch.matches("opensubtitles", in: all) == [.subtitlesAndAI])
    #expect(SettingsSearch.matches("whisper", in: all) == [.subtitlesAndAI])
    #expect(SettingsSearch.matches("tailscale", in: all) == [.networkAndPower])
    #expect(SettingsSearch.matches("sleep", in: all).contains(.networkAndPower))
    #expect(SettingsSearch.matches("appearance", in: all) == [.general])
    #expect(SettingsSearch.matches("sidebar", in: all).contains(.homeAndSidebar))
    #expect(SettingsSearch.matches("history", in: all).contains(.profile))
    #expect(SettingsSearch.matches("touch id", in: all) == [.peopleAndSecurity])
    #expect(SettingsSearch.matches("diagnostics", in: all) == [.server])
    #expect(SettingsSearch.matches("duplicates", in: all).contains(.library))
    #expect(SettingsSearch.matches("attention", in: all) == [.needsAttention])
    #expect(SettingsSearch.matches("   ", in: all).isEmpty)
    // The server's pages come after the personal ones, starting with Needs attention.
    let firstServer = all.firstIndex { $0.isServerPage } ?? 0
    #expect(firstServer == 6)
    #expect(all[firstServer] == .needsAttention)
    let serverPagesFollow = all[firstServer...].allSatisfy { $0.isServerPage }
    #expect(serverPagesFollow)
  }

  @Test func legacySettingsCategoriesResolveToTheirNewPages() {
    for category in SettingsCategory.allCases {
      #expect(SettingsCategory.resolved(from: category.rawValue) == category)
    }
    let legacyMappings: [(String, SettingsCategory)] = [
      ("Appearance", .general),
      ("Home", .homeAndSidebar),
      ("Sidebar", .homeAndSidebar),
      ("Subtitles & intros", .playback),
      ("Activity", .profile),
      ("Updates", .updatesAndAbout),
      ("About", .updatesAndAbout),
      ("Storage locations", .library),
      ("Library maintenance", .library),
      ("AI subtitles", .subtitlesAndAI),
      ("Profiles and devices", .peopleAndSecurity),
      ("Security", .peopleAndSecurity),
      ("Server updates", .server),
      ("Performance", .server),
      ("Diagnostics", .server),
      ("Network & remote access", .networkAndPower),
      ("Power", .networkAndPower),
      ("Backups", .backupsAndMoving),
      ("Move to a new server", .backupsAndMoving),
    ]
    for (legacy, expected) in legacyMappings {
      #expect(SettingsCategory.resolved(from: legacy) == expected, "Failed mapping \(legacy)")
    }
    #expect(SettingsCategory.resolved(from: "UnknownPage") == nil)
  }
}

struct TarvenGuideTests {
  @Test func theTourCoversWhatTarvenDoesAndLeadsToItsSettings() {
    let viewer = TarvenGuide.pages(owner: false)
    let owner = TarvenGuide.pages(owner: true)
    #expect(owner.count == viewer.count + 1)
    #expect(
      viewer.map(\.id) == ["home", "library", "playback", "profiles", "downloads", "settings"])
    #expect(owner.last?.settings == .library)
    #expect(viewer.allSatisfy { !$0.title.isEmpty && !$0.text.isEmpty })
    #expect(TarvenGuide.pages(owner: false, downloads: false).allSatisfy { $0.id != "downloads" })
  }
}

struct ServerFolderTextTests {
  @Test func foldersSayHowManyVideosTheyHold() throws {
    let data = Data(
      #"{"path":"/mnt","parent":"/","folders":[{"name":"Movies","path":"/mnt/Movies","readable":true,"videos":12},{"name":"Locked","path":"/mnt/Locked","readable":false},{"name":"Old","path":"/mnt/Old"}]}"#
        .utf8)
    let listing = try JSONDecoder().decode(ServerFolderListing.self, from: data)
    #expect(listing.folders.map(\.countText) == ["12 videos", "Not readable", ""])
    #expect(
      ServerFolder(name: "Big", path: "/b", readable: true, videos: 101).countText == "100+ videos")
  }
}
