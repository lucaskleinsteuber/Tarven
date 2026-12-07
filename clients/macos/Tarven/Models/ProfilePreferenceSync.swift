import Foundation

/// The sidebar and Home choices that follow a profile to every app ("profile-preferences-v1",
/// owner, 30.11.2026). Ids are this app's own (`LibraryDestination`, `HomeRow`); other apps keep
/// the ones they know. A field that is nil is not chosen and leaves the app's default.
struct SharedProfilePreferences: Codable, Equatable, Sendable {
  var sidebarOrder: [String]?
  var sidebarHidden: [String]?
  var homeRowOrder: [String]?
  var homeRowsHidden: [String]?
  var continueWatchingMonths: Int?
  var startScreen: String?
  var showWatchedInRows: Bool?
  var hideOfflineTitles: Bool?

  var isEmpty: Bool { self == SharedProfilePreferences() }
}

struct SharedProfilePreferencesResponse: Decodable, Sendable {
  let preferences: SharedProfilePreferences
}

enum ProfilePreferenceSync {
  static let feature = "profile-preferences-v1"

  /// This Mac's choices as the profile keeps them.
  static func local(_ defaults: UserDefaults = .standard) -> SharedProfilePreferences {
    let order = SidebarPreferences.loadOrder(defaults: defaults)
    let rows = defaults.string(forKey: HomeRowPreferences.orderKey) ?? ""
    let hiddenRows = defaults.string(forKey: HomeRowPreferences.hiddenKey) ?? ""
    return SharedProfilePreferences(
      sidebarOrder: order.map(\.rawValue),
      sidebarHidden: order.filter { !SidebarPreferences.isVisible($0, defaults: defaults) }
        .map(\.rawValue),
      homeRowOrder: HomeRowPreferences.order(rows).map(\.rawValue),
      homeRowsHidden: HomeRow.allCases.filter(HomeRowPreferences.hidden(hiddenRows).contains)
        .map(\.rawValue),
      continueWatchingMonths: defaults.integer(
        forKey: HomeRowPreferences.continueWatchingMonthsKey),
      startScreen: defaults.string(forKey: GeneralPreferenceKeys.defaultStartScreen),
      showWatchedInRows: defaults.object(forKey: GeneralPreferenceKeys.showWatchedInRows) as? Bool
        ?? true,
      hideOfflineTitles: defaults.bool(forKey: GeneralPreferenceKeys.hideOfflineTitles))
  }

  /// Puts the profile's choices into this Mac's settings; ids this Mac doesn't know are left out.
  static func apply(_ remote: SharedProfilePreferences, to defaults: UserDefaults = .standard) {
    if let order = remote.sidebarOrder {
      let known = order.compactMap(LibraryDestination.init(rawValue:))
      if !known.isEmpty { SidebarPreferences.saveOrder(known, defaults: defaults) }
    }
    if let hidden = remote.sidebarHidden {
      let hiddenSet = Set(hidden)
      for destination in SidebarPreferences.defaultOrder
      where SidebarPreferences.isVisible(destination, defaults: defaults)
        == hiddenSet.contains(destination.rawValue)
      {
        SidebarPreferences.setVisible(
          destination, isVisible: !hiddenSet.contains(destination.rawValue), defaults: defaults)
      }
    }
    if let rows = remote.homeRowOrder {
      let value = HomeRowPreferences.format(rows.compactMap(HomeRow.init(rawValue:)))
      if defaults.string(forKey: HomeRowPreferences.orderKey) != value {
        defaults.set(value, forKey: HomeRowPreferences.orderKey)
      }
    }
    if let hidden = remote.homeRowsHidden {
      let value = HomeRowPreferences.format(Set(hidden.compactMap(HomeRow.init(rawValue:))))
      if defaults.string(forKey: HomeRowPreferences.hiddenKey) != value {
        defaults.set(value, forKey: HomeRowPreferences.hiddenKey)
      }
    }
    if let months = remote.continueWatchingMonths,
      HomeRowPreferences.continueWatchingMonthChoices.contains(months),
      defaults.integer(forKey: HomeRowPreferences.continueWatchingMonthsKey) != months
    {
      defaults.set(months, forKey: HomeRowPreferences.continueWatchingMonthsKey)
    }
    if let start = remote.startScreen, StartScreenPreference(rawValue: start) != nil,
      defaults.string(forKey: GeneralPreferenceKeys.defaultStartScreen) != start
    {
      defaults.set(start, forKey: GeneralPreferenceKeys.defaultStartScreen)
    }
    if let watched = remote.showWatchedInRows,
      defaults.object(forKey: GeneralPreferenceKeys.showWatchedInRows) as? Bool ?? true != watched
    {
      defaults.set(watched, forKey: GeneralPreferenceKeys.showWatchedInRows)
    }
    if let offline = remote.hideOfflineTitles,
      defaults.bool(forKey: GeneralPreferenceKeys.hideOfflineTitles) != offline
    {
      defaults.set(offline, forKey: GeneralPreferenceKeys.hideOfflineTitles)
    }
  }

  /// What a change on this Mac writes: only the fields that changed, with the stored lists'
  /// ids of other apps kept.
  static func change(
    from old: SharedProfilePreferences, to new: SharedProfilePreferences,
    stored: SharedProfilePreferences
  ) -> SharedProfilePreferences {
    var change = SharedProfilePreferences()
    let places = Set(LibraryDestination.allCases.map(\.rawValue))
    let rows = Set(HomeRow.allCases.map(\.rawValue))
    if old.sidebarOrder != new.sidebarOrder, let order = new.sidebarOrder {
      change.sidebarOrder = merged(order: order, into: stored.sidebarOrder, known: places)
    }
    if old.sidebarHidden != new.sidebarHidden, let hidden = new.sidebarHidden {
      change.sidebarHidden = (stored.sidebarHidden ?? []).filter { !places.contains($0) } + hidden
    }
    if old.homeRowOrder != new.homeRowOrder, let order = new.homeRowOrder {
      change.homeRowOrder = merged(order: order, into: stored.homeRowOrder, known: rows)
    }
    if old.homeRowsHidden != new.homeRowsHidden, let hidden = new.homeRowsHidden {
      change.homeRowsHidden = (stored.homeRowsHidden ?? []).filter { !rows.contains($0) } + hidden
    }
    if old.continueWatchingMonths != new.continueWatchingMonths {
      change.continueWatchingMonths = new.continueWatchingMonths
    }
    if old.startScreen != new.startScreen { change.startScreen = new.startScreen }
    if old.showWatchedInRows != new.showWatchedInRows {
      change.showWatchedInRows = new.showWatchedInRows
    }
    if old.hideOfflineTitles != new.hideOfflineTitles {
      change.hideOfflineTitles = new.hideOfflineTitles
    }
    return change
  }

  /// This Mac's order in the slots its ids had, other apps' ids where they were.
  static func merged(order mine: [String], into stored: [String]?, known: Set<String>) -> [String] {
    let base = (stored?.isEmpty == false) ? stored! : mine
    var queue = mine
    var result: [String] = []
    for id in base {
      if known.contains(id) {
        if !queue.isEmpty { result.append(queue.removeFirst()) }
      } else {
        result.append(id)
      }
    }
    for id in queue + mine where !result.contains(id) { result.append(id) }
    var seen = Set<String>()
    return result.filter { seen.insert($0).inserted }
  }
}

/// Reads the profile's choices when it opens and writes changes made in Settings.
@MainActor
final class ProfilePreferenceSyncController {
  private var stored = SharedProfilePreferences()
  private var lastLocal = ProfilePreferenceSync.local()
  private var client: APIClient?
  private var observer: NSObjectProtocol?
  private var pending: Task<Void, Never>?
  private var run = UUID()
  private var applying = false

  /// Starts for a newly opened profile: its choices replace this Mac's, then changes go back.
  func start(client: APIClient) async {
    stop()
    let currentRun = UUID()
    run = currentRun
    self.client = client
    if let response = try? await client.profilePreferences() {
      guard run == currentRun, !Task.isCancelled else { return }
      stored = response.preferences
      applying = true
      ProfilePreferenceSync.apply(stored)
      applying = false
    }
    guard run == currentRun, !Task.isCancelled else { return }
    lastLocal = ProfilePreferenceSync.local()
    observer = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.localChanged() }
    }
  }

  func stop() {
    run = UUID()
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    pending?.cancel()
    pending = nil
    client = nil
    stored = SharedProfilePreferences()
  }

  private func localChanged() {
    guard !applying, client != nil else { return }
    pending?.cancel()
    let currentRun = run
    // A burst of changes (moving a row twice) is written once.
    pending = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled else { return }
      await self?.write(expectedRun: currentRun)
    }
  }

  private func write(expectedRun: UUID) async {
    guard run == expectedRun, let client else { return }
    let now = ProfilePreferenceSync.local()
    let change = ProfilePreferenceSync.change(from: lastLocal, to: now, stored: stored)
    guard !change.isEmpty else { return }
    if let response = try? await client.saveProfilePreferences(change) {
      guard run == expectedRun else { return }
      stored = response.preferences
      lastLocal = now
    }
  }
}
