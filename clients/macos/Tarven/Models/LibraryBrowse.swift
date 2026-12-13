import AppKit
import Combine
import Foundation

enum CatalogWatchFilter: String, Codable, CaseIterable, Sendable {
  case all
  case unwatched
  case inProgress
  case watched

  var title: String {
    switch self {
    case .all: "All"
    case .unwatched: "Unwatched"
    case .inProgress: "In progress"
    case .watched: "Watched"
    }
  }
}

enum CatalogBrowseSort: String, Codable, CaseIterable, Sendable {
  case title
  case dateAdded
  case releaseYear
  case lastPlayed

  var title: String {
    switch self {
    case .title: "Title"
    case .dateAdded: "Recently added"
    case .releaseYear: "Release year"
    case .lastPlayed: "Last watched"
    }
  }
}

struct CatalogBrowseQuery: Codable, Equatable, Sendable {
  var kind: MediaKind? = nil
  var favoritesOnly = false
  var genre: String? = nil
  var yearFrom: Int? = nil
  var yearTo: Int? = nil
  var watchState: CatalogWatchFilter = .all
  var sort: CatalogBrowseSort? = nil
  var descending = false

  var hasFilters: Bool {
    kind != nil || favoritesOnly || genre != nil || yearFrom != nil || yearTo != nil
      || watchState != .all
  }

  var requestKey: String {
    [
      kind?.rawValue ?? "", String(favoritesOnly), genre ?? "",
      yearFrom.map(String.init) ?? "", yearTo.map(String.init) ?? "",
      watchState.rawValue, sort?.rawValue ?? "", String(descending),
    ].joined(separator: "\u{1f}")
  }

  mutating func clearFilters(preserving kind: MediaKind? = nil) {
    self.kind = kind
    favoritesOnly = false
    genre = nil
    yearFrom = nil
    yearTo = nil
    watchState = .all
  }
}

enum CatalogBrowseSection: String, Codable, CaseIterable, Sendable {
  case library
  case movies
  case tvShows
  case recentlyAdded
  /// The results of the search field at the top of the sidebar, across the whole library.
  case search

  var title: String {
    switch self {
    case .library: "Library"
    case .movies: "Movies"
    case .tvShows: "TV shows"
    case .recentlyAdded: "Recently added"
    case .search: "Search"
    }
  }

  var fixedKind: MediaKind? {
    switch self {
    case .movies: .movie
    case .tvShows: .series
    case .library, .recentlyAdded, .search: nil
    }
  }

  var defaultQuery: CatalogBrowseQuery {
    var query = CatalogBrowseQuery(kind: fixedKind)
    if self == .recentlyAdded {
      query.sort = .dateAdded
      query.descending = true
    }
    return query
  }

  func constraining(_ stored: CatalogBrowseQuery) -> CatalogBrowseQuery {
    var query = stored
    if let fixedKind { query.kind = fixedKind }
    if query.kind != nil, query.kind != .movie, query.kind != .series { query.kind = fixedKind }
    if let from = query.yearFrom, let to = query.yearTo, from > to { query.yearTo = from }
    return query
  }

  func hasUserFilters(_ query: CatalogBrowseQuery) -> Bool {
    var query = query
    if fixedKind != nil { query.kind = nil }
    return query.hasFilters
  }
}

/// Search text and credentials never enter the persistent preference payload.
struct LibraryBrowsePreferenceStore {
  let defaults: UserDefaults

  @MainActor static let applicationDefaults: UserDefaults = {
    #if DEBUG
      if ProcessInfo.processInfo.environment["TARVEN_UI_TEST_MODE"] != nil {
        let suite =
          ProcessInfo.processInfo.environment["TARVEN_BROWSE_PREFERENCES_SUITE"]
          ?? "Tarven.LibraryBrowse.UI.\(UUID().uuidString)"
        return UserDefaults(suiteName: suite) ?? .standard
      }
    #endif
    return .standard
  }()

  func load(serverId: UUID, userId: UUID, section: CatalogBrowseSection) -> CatalogBrowseQuery {
    guard let data = defaults.data(forKey: key(serverId, userId, section)),
      let stored = try? JSONDecoder().decode(CatalogBrowseQuery.self, from: data)
    else { return section.defaultQuery }
    return section.constraining(stored)
  }

  func save(
    _ query: CatalogBrowseQuery, serverId: UUID, userId: UUID, section: CatalogBrowseSection
  ) {
    guard let encoded = try? JSONEncoder().encode(section.constraining(query)) else { return }
    defaults.set(encoded, forKey: key(serverId, userId, section))
  }

  private func key(_ serverId: UUID, _ userId: UUID, _ section: CatalogBrowseSection) -> String {
    "tarven.library-browse.v1.\(serverId.uuidString).\(userId.uuidString).\(section.rawValue)"
  }
}

enum LibraryDestination: String, CaseIterable, Identifiable, Sendable {
  case home
  case library
  case collections
  case watchlist
  case people
  case wishes
  case recentlyAdded
  case tvShows
  case movies
  case history
  case statistics
  case downloads

  var id: String { rawValue }

  var title: String {
    switch self {
    case .home: "Home"
    case .library: "Library"
    case .collections: "Collections"
    case .watchlist: "Watchlist"
    case .people: "People"
    case .wishes: "Wishes"
    case .recentlyAdded: "Recently added"
    case .tvShows: "TV shows"
    case .movies: "Movies"
    case .history: "History"
    case .statistics: "Statistics"
    case .downloads: "Downloads"
    }
  }

  var symbol: String {
    switch self {
    case .home: "house"
    case .library: "rectangle.stack"
    case .collections: "square.stack.3d.up"
    case .watchlist: "bookmark"
    case .people: "person.2"
    case .wishes: "sparkles"
    case .recentlyAdded: "clock"
    case .tvShows: "tv"
    case .movies: "film.stack"
    case .history: "clock.arrow.circlepath"
    case .statistics: "chart.bar.xaxis"
    case .downloads: "arrow.down.circle"
    }
  }
}

/// Remembers the last selected library screen per server and user.
struct LibraryDestinationStore {
  let defaults: UserDefaults

  @MainActor
  init(defaults: UserDefaults = LibraryBrowsePreferenceStore.applicationDefaults) {
    self.defaults = defaults
  }

  func load(serverId: UUID, userId: UUID) -> LibraryDestination {
    guard let raw = defaults.string(forKey: key(serverId, userId)),
      let destination = LibraryDestination(rawValue: raw)
    else { return .home }
    return destination
  }

  func save(_ destination: LibraryDestination, serverId: UUID, userId: UUID) {
    defaults.set(destination.rawValue, forKey: key(serverId, userId))
  }

  private func key(_ serverId: UUID, _ userId: UUID) -> String {
    "tarven.library-destination.v1.\(serverId.uuidString).\(userId.uuidString)"
  }
}

/// One page of library search results and how many there are in all.
struct LibrarySearchPage: Equatable, Sendable {
  var items: [CatalogItemSummary]
  var total: Int
  var revision: String?
}

/// The library search at the top of the sidebar. Titles this Mac already knows appear with the
/// first key press; the server's answer (with episodes, original titles and descriptions) then
/// replaces them, one page at a time.
enum LibrarySearchLogic {
  static let pageSize = 100
  static let localLimit = 60

  /// Lower case, without accents and with single spaces, so "Amélie" matches "amelie".
  static func normalized(_ text: String) -> String {
    let folded = text.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    return folded.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// Letters and digits only, so "spiderman" finds "Spider-Man".
  private static func compact(_ normalized: String) -> String {
    let scalars = normalized.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
    return String(String.UnicodeScalarView(scalars))
  }

  /// How well a title matches an already `normalized` search: 0 starts with it, 1 a word starts
  /// with it, 2 contains it, 3 contains it once spaces and punctuation are ignored; nil is none.
  static func rank(title: String, search: String) -> Int? {
    let title = normalized(title)
    guard !search.isEmpty, !title.isEmpty else { return nil }
    if title.hasPrefix(search) { return 0 }
    if title.split(separator: " ").contains(where: { $0.hasPrefix(search) }) { return 1 }
    if title.contains(search) { return 2 }
    let compactSearch = compact(search)
    if !compactSearch.isEmpty, compact(title).contains(compactSearch) { return 3 }
    return nil
  }

  /// Movies and series whose title or original title matches, best matches first.
  static func localMatches(
    _ search: String, in items: [CatalogItemSummary], limit: Int = localLimit
  ) -> [CatalogItemSummary] {
    let search = normalized(search)
    guard !search.isEmpty, limit > 0 else { return [] }
    var ranked: [(rank: Int, item: CatalogItemSummary)] = []
    for item in items where item.kind == .movie || item.kind == .series {
      let best = [item.title, item.originalTitle ?? ""]
        .compactMap { rank(title: $0, search: search) }.min()
      if let best { ranked.append((best, item)) }
    }
    return
      ranked
      .sorted {
        $0.rank != $1.rank
          ? $0.rank < $1.rank
          : $0.item.title.localizedCaseInsensitiveCompare($1.item.title) == .orderedAscending
      }
      .prefix(limit)
      .map(\.item)
  }
}

/// An older query, a profile switch, and a view teardown cannot publish stale cards.
@MainActor final class LibraryBrowseController: ObservableObject {
  @Published private(set) var items: [CatalogItemSummary] = []
  @Published private(set) var isLoading = false
  @Published private(set) var errorMessage: String?
  /// How many search results there are in all; more pages load only when asked.
  @Published private(set) var searchTotal: Int?
  @Published private(set) var isLoadingMore = false
  private var searchRevision: String?
  private var generation = UUID()

  var canLoadMore: Bool { searchTotal.map { items.count < $0 } ?? false }

  func invalidate() {
    generation = UUID()
    items = []
    errorMessage = nil
    isLoading = false
    isLoadingMore = false
    searchTotal = nil
    searchRevision = nil
  }

  /// Shows a list that is already known, for example the last result of this page.
  func show(_ cached: [CatalogItemSummary]) {
    generation = UUID()
    items = cached
    errorMessage = nil
    searchTotal = nil
    searchRevision = nil
    isLoadingMore = false
  }

  /// Shows search results already known: the last answer for this text, or matching titles
  /// this Mac already has while the server answers.
  func showSearch(_ page: LibrarySearchPage?, local: [CatalogItemSummary]) {
    generation = UUID()
    items = page?.items ?? local
    searchTotal = page?.total
    searchRevision = page?.revision
    errorMessage = nil
    isLoadingMore = false
  }

  /// Asks the server for the first page of results after a short pause in typing. The shown
  /// titles stay until the answer replaces them; with `quietly`, a failure keeps them.
  @discardableResult
  func loadSearch(
    debounce: Duration = .milliseconds(120), quietly: Bool,
    operation: () async throws -> LibrarySearchPage
  ) async -> LibrarySearchPage? {
    generation = UUID()
    let request = generation
    isLoading = true
    defer { if request == generation { isLoading = false } }
    do {
      try await Task.sleep(for: debounce)
      try Task.checkCancellation()
      let page = try await operation()
      try Task.checkCancellation()
      guard request == generation else { return nil }
      if items != page.items { items = page.items }
      searchTotal = page.total
      searchRevision = page.revision
      errorMessage = nil
      return page
    } catch {
      guard request == generation, !Task.isCancelled, !(error is CancellationError) else {
        return nil
      }
      if !quietly || items.isEmpty {
        items = []
        errorMessage = error.localizedDescription
      }
      return nil
    }
  }

  /// Adds the next page of search results.
  @discardableResult
  func loadMoreSearchResults(
    operation: (_ offset: Int, _ revision: String?) async throws -> LibrarySearchPage
  ) async -> LibrarySearchPage? {
    guard canLoadMore, !isLoadingMore, !isLoading else { return nil }
    let request = generation
    isLoadingMore = true
    defer { if request == generation { isLoadingMore = false } }
    do {
      let page = try await operation(items.count, searchRevision)
      guard request == generation, !Task.isCancelled else { return nil }
      let known = Set(items.map(\.id))
      items += page.items.filter { !known.contains($0.id) }
      searchTotal = page.items.isEmpty ? items.count : page.total
      return LibrarySearchPage(
        items: items, total: searchTotal ?? items.count, revision: searchRevision)
    } catch {
      // The library changed meanwhile: the next try asks without the old revision.
      if request == generation { searchRevision = nil }
      return nil
    }
  }

  /// Loads a list. The visible items stay until the new result replaces them, so pages never
  /// flash empty. With `quietly`, a failure keeps the shown list instead of an error.
  func load(
    query: CatalogBrowseQuery, search: String, debounce: Duration = .milliseconds(220),
    quietly: Bool = false,
    operation: (CatalogBrowseQuery, String) async throws -> [CatalogItemSummary]
  ) async {
    generation = UUID()
    let request = generation
    let normalized = search.trimmingCharacters(in: .whitespacesAndNewlines)
    isLoading = true
    defer { if request == generation { isLoading = false } }
    do {
      if !normalized.isEmpty { try await Task.sleep(for: debounce) }
      try Task.checkCancellation()
      let result = try await operation(query, normalized)
      try Task.checkCancellation()
      guard request == generation else { return }
      if items != result { items = result }
      errorMessage = nil
    } catch {
      guard request == generation, !Task.isCancelled, !(error is CancellationError), !quietly
      else { return }
      items = []
      errorMessage = error.localizedDescription
    }
  }
}

enum LibraryFindShortcutPolicy {
  static func consumes(
    characters: String?, modifiers: NSEvent.ModifierFlags, isRepeat: Bool,
    activeShellWindow: Bool, blocked: Bool
  ) -> Bool {
    characters?.lowercased() == "f"
      && modifiers.intersection([.command, .control, .option, .shift]) == .command
      && !isRepeat && activeShellWindow && !blocked
  }

  /// ⌘[ returns from a title, collection, or person detail page without injecting a hidden
  /// duplicate Back button into the accessibility hierarchy.
  static func consumesBack(
    characters: String?, modifiers: NSEvent.ModifierFlags, isRepeat: Bool,
    activeShellWindow: Bool, blocked: Bool, canGoBack: Bool
  ) -> Bool {
    canGoBack && characters == "["
      && modifiers.intersection([.command, .control, .option, .shift]) == .command
      && !isRepeat && activeShellWindow && !blocked
  }
}
