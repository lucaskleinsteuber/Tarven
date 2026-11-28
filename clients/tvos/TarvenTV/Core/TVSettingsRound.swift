import Foundation

/// Night Sound at Set Hours (Settings › Playback): a title that starts in the night hours plays
/// with Sleep leveling, while the saved Volume Leveling stays, as on the Mac and in the browser.
enum TVNightSound {
  /// Whether `hour` lies from `from` until `until`, across midnight too; equal hours mean never.
  static func within(hour: Int, from: Int, until: Int) -> Bool {
    guard from != until else { return false }
    return from < until ? hour >= from && hour < until : hour >= from || hour < until
  }

  static func leveling(
    for preferences: TVPlaybackPreferences, now: Date = Date(), calendar: Calendar = .current
  ) -> VolumeLeveling {
    guard preferences.nightSoundAtHours,
      within(
        hour: calendar.component(.hour, from: now), from: preferences.nightSoundFrom,
        until: preferences.nightSoundUntil)
    else { return preferences.volumeLeveling }
    return .sleep
  }
}

/// The page the app opens on (Settings › Interface).
enum TVStartScreen: String, Codable, CaseIterable, Identifiable, Sendable {
  case home, movies, shows, search

  var id: String { rawValue }
  var title: String {
    switch self {
    case .home: "Home"
    case .movies: "Movies"
    case .shows: "TV Shows"
    case .search: "Search"
    }
  }
}

/// How large posters are in rows and grids (Settings › Interface).
enum TVPosterSize: String, Codable, CaseIterable, Identifiable, Sendable {
  case compact, standard, large

  var id: String { rawValue }
  var title: String {
    switch self {
    case .compact: "Compact"
    case .standard: "Standard"
    case .large: "Large"
    }
  }
  /// The factor applied to the standard poster width.
  var scale: Double {
    switch self {
    case .compact: 0.8
    case .standard: 1
    case .large: 1.25
    }
  }
}

/// Home's rows (Settings › Interface › Customize Home), in today's default order.
enum TVHomeRow: String, Codable, CaseIterable, Identifiable, Sendable {
  case continueWatching, becauseYouWatched, watchlist, genres, favorites, collections, recentlyAdded

  var id: String { rawValue }
  var title: String {
    switch self {
    case .continueWatching: "Continue Watching"
    case .becauseYouWatched: "Because You Watched"
    case .watchlist: "Watchlist"
    case .genres: "Genres"
    case .favorites: "Favorites"
    case .collections: "Collections"
    case .recentlyAdded: "Recently Added"
    }
  }
}

/// Settings › Interface, kept per server and profile on this device.
struct TVInterfacePreferences: Codable, Equatable, Sendable {
  static let continueWatchingMonthChoices = [0, 1, 3, 6]

  var startScreen: TVStartScreen = .home
  var showWatchedInRows = true
  var posterSize: TVPosterSize = .standard
  var homeRowOrder: [TVHomeRow] = TVHomeRow.allCases
  var hiddenHomeRows: Set<TVHomeRow> = []
  /// "Remove from Continue Watching After": 0 (never), 1, 3 or 6 months without playing.
  var continueWatchingMonths = 0

  init() {}

  /// Every row once, in the saved order; rows added later go last.
  var normalized: Self {
    var value = self
    var order: [TVHomeRow] = []
    for row in homeRowOrder where !order.contains(row) { order.append(row) }
    value.homeRowOrder = order + TVHomeRow.allCases.filter { !order.contains($0) }
    if !Self.continueWatchingMonthChoices.contains(value.continueWatchingMonths) {
      value.continueWatchingMonths = 0
    }
    return value
  }

  /// The rows Home shows, in order.
  var shownRows: [TVHomeRow] { normalized.homeRowOrder.filter { !hiddenHomeRows.contains($0) } }

  mutating func move(_ row: TVHomeRow, by offset: Int) {
    var order = normalized.homeRowOrder
    guard let index = order.firstIndex(of: row), order.indices.contains(index + offset) else {
      return
    }
    order.swapAt(index, index + offset)
    homeRowOrder = order
  }

  private enum CodingKeys: String, CodingKey {
    case startScreen, showWatchedInRows, posterSize, homeRowOrder, hiddenHomeRows
    case continueWatchingMonths
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    startScreen = (try? values.decodeIfPresent(TVStartScreen.self, forKey: .startScreen)) ?? .home
    showWatchedInRows = (try? values.decodeIfPresent(Bool.self, forKey: .showWatchedInRows)) ?? true
    posterSize =
      (try? values.decodeIfPresent(TVPosterSize.self, forKey: .posterSize)) ?? .standard
    // Unknown rows from a newer version are skipped rather than failing the whole value.
    let order = (try? values.decodeIfPresent([String].self, forKey: .homeRowOrder)) ?? []
    homeRowOrder = order.compactMap(TVHomeRow.init(rawValue:))
    let hidden = (try? values.decodeIfPresent([String].self, forKey: .hiddenHomeRows)) ?? []
    hiddenHomeRows = Set(hidden.compactMap(TVHomeRow.init(rawValue:)))
    continueWatchingMonths =
      (try? values.decodeIfPresent(Int.self, forKey: .continueWatchingMonths)) ?? 0
    self = normalized
  }

  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(startScreen, forKey: .startScreen)
    try values.encode(showWatchedInRows, forKey: .showWatchedInRows)
    try values.encode(posterSize, forKey: .posterSize)
    try values.encode(homeRowOrder.map(\.rawValue), forKey: .homeRowOrder)
    try values.encode(
      TVHomeRow.allCases.filter(hiddenHomeRows.contains).map(\.rawValue), forKey: .hiddenHomeRows)
    try values.encode(continueWatchingMonths, forKey: .continueWatchingMonths)
  }
}

/// Settings › Interface on this device, per server and profile.
struct TVInterfacePreferencesStore {
  var defaults: UserDefaults = .standard

  func load(serverID: UUID, profileID: UUID) -> TVInterfacePreferences {
    guard let data = defaults.data(forKey: key(serverID, profileID)), data.count <= 4_096,
      let value = try? JSONDecoder().decode(TVInterfacePreferences.self, from: data)
    else { return TVInterfacePreferences() }
    return value.normalized
  }

  func save(_ value: TVInterfacePreferences, serverID: UUID, profileID: UUID) {
    guard let data = try? JSONEncoder().encode(value.normalized), data.count <= 4_096 else {
      return
    }
    defaults.set(data, forKey: key(serverID, profileID))
  }

  private func key(_ serverID: UUID, _ profileID: UUID) -> String {
    "tarven.interface.v1.\(serverID).\(profileID)"
  }
}

enum TVHomeFilter {
  /// Continue Watching without titles nobody played for `months` (30-day months); a title without
  /// a date stays. Nothing changes on the server.
  static func recentlyContinued(
    _ items: [TVCatalogItem], months: Int, now: Date = Date()
  ) -> [TVCatalogItem] {
    guard months > 0 else { return items }
    let oldest = now.addingTimeInterval(-Double(months) * 30 * 24 * 60 * 60)
    return items.filter { item in
      guard let text = item.progress?.lastPlayedAt, let played = date(text) else { return true }
      return played >= oldest
    }
  }

  /// Home rows without finished titles when "Show Watched Titles in Rows" is off.
  static func visible(_ items: [TVCatalogItem], showWatched: Bool) -> [TVCatalogItem] {
    showWatched
      ? items
      : items.filter { $0.watchState != "completed" && $0.progress?.isCompleted != true }
  }

  /// "−12:34" left, or the title's length, for the time right of the timeline.
  static func endLabel(position: Int64, duration: Int64, remaining: Bool) -> String {
    guard duration > 0 else { return "0:00" }
    let seconds = Int((remaining ? max(0, duration - position) : duration) / 1_000)
    let clock =
      seconds >= 3_600
      ? String(format: "%d:%02d:%02d", seconds / 3_600, (seconds % 3_600) / 60, seconds % 60)
      : String(format: "%d:%02d", seconds / 60, seconds % 60)
    return remaining ? "−\(clock)" : clock
  }

  private static func date(_ text: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
  }
}
