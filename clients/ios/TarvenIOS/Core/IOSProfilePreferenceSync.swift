import Foundation

/// The sidebar and Home choices that follow a profile to every app ("profile-preferences-v1",
/// owner, 30.11.2026), with the Mac app's ids. This device keeps the rows and pages it knows;
/// the others stay as other apps set them. A nil field is not chosen.
struct IOSSharedPreferences: Codable, Equatable, Sendable {
  var sidebarOrder: [String]?
  var sidebarHidden: [String]?
  var homeRowOrder: [String]?
  var homeRowsHidden: [String]?
  var continueWatchingMonths: Int?
  var startScreen: String?
  var showWatchedInRows: Bool?
  var hideOfflineTitles: Bool?

  var isEmpty: Bool { self == IOSSharedPreferences() }
}

struct IOSSharedPreferencesResponse: Decodable, Sendable {
  let preferences: IOSSharedPreferences
}

enum IOSProfilePreferenceSync {
  static let feature = "profile-preferences-v1"

  private static func shared(_ start: IOSStartScreen) -> String {
    start == .shows ? "series" : start.rawValue
  }

  private static func local(_ shared: String) -> IOSStartScreen? {
    switch shared {
    case "home", "continueWatching", "lastScreen": .home
    case "series": .shows
    default: IOSStartScreen(rawValue: shared)
    }
  }

  /// This device's Settings › Interface with the profile's choices put in.
  static func applying(_ remote: IOSSharedPreferences, to value: IOSInterfacePreferences)
    -> IOSInterfacePreferences
  {
    var next = value
    if let order = remote.homeRowOrder {
      next.homeRowOrder = order.compactMap(IOSHomeRow.init(rawValue:))
    }
    if let hidden = remote.homeRowsHidden {
      next.hiddenHomeRows = Set(hidden.compactMap(IOSHomeRow.init(rawValue:)))
    }
    if let months = remote.continueWatchingMonths,
      IOSInterfacePreferences.continueWatchingMonthChoices.contains(months)
    {
      next.continueWatchingMonths = months
    }
    if let start = remote.startScreen.flatMap(local) { next.startScreen = start }
    if let watched = remote.showWatchedInRows { next.showWatchedInRows = watched }
    return next.normalized
  }

  /// What a change on this device writes: only what changed, with other apps' rows kept.
  static func change(
    from old: IOSInterfacePreferences, to new: IOSInterfacePreferences,
    stored: IOSSharedPreferences
  ) -> IOSSharedPreferences {
    var change = IOSSharedPreferences()
    let known = Set(IOSHomeRow.allCases.map(\.rawValue))
    if old.normalized.homeRowOrder != new.normalized.homeRowOrder {
      change.homeRowOrder = merged(
        order: new.normalized.homeRowOrder.map(\.rawValue), into: stored.homeRowOrder, known: known)
    }
    if old.hiddenHomeRows != new.hiddenHomeRows {
      change.homeRowsHidden =
        (stored.homeRowsHidden ?? []).filter { !known.contains($0) }
        + IOSHomeRow.allCases.filter(new.hiddenHomeRows.contains).map(\.rawValue)
    }
    if old.continueWatchingMonths != new.continueWatchingMonths {
      change.continueWatchingMonths = new.continueWatchingMonths
    }
    if old.startScreen != new.startScreen { change.startScreen = shared(new.startScreen) }
    if old.showWatchedInRows != new.showWatchedInRows {
      change.showWatchedInRows = new.showWatchedInRows
    }
    return change
  }

  /// This device's order in the slots its rows had; other apps' rows stay where they were.
  static func merged(order mine: [String], into stored: [String]?, known: Set<String>) -> [String] {
    var queue = mine
    var result: [String] = []
    for id in (stored?.isEmpty == false ? stored! : mine) {
      if !known.contains(id) {
        result.append(id)
      } else if !queue.isEmpty {
        result.append(queue.removeFirst())
      }
    }
    result += queue
    var seen = Set<String>()
    return result.filter { seen.insert($0).inserted }
  }
}
