import Foundation
import Testing

@testable import Tarven

@MainActor struct LibrarySearchTests {
  @Test func localMatchesRankStartsBeforeWordsBeforeInsideAndSkipEpisodes() {
    let items = [
      item("The Breaking Point"),
      item("Unbreakable"),
      item("Breaking Bad", kind: .series),
      item("Breakfast Club"),
      item("Pilot", kind: .episode),
      item("Heat"),
    ]
    let titles = LibrarySearchLogic.localMatches("break", in: items).map(\.title)
    #expect(titles == ["Breakfast Club", "Breaking Bad", "The Breaking Point", "Unbreakable"])
    #expect(LibrarySearchLogic.localMatches("pilot", in: items).isEmpty)
  }

  @Test func localMatchesIgnoreCaseAccentsSpacesAndPunctuation() {
    let items = [
      item("Amélie"), item("Spider-Man: No Way Home"),
      item("Le fabuleux destin", original: "Fabelhafte Welt"),
    ]
    #expect(LibrarySearchLogic.localMatches("AMELIE", in: items).map(\.title) == ["Amélie"])
    #expect(
      LibrarySearchLogic.localMatches("spiderman", in: items).map(\.title) == [
        "Spider-Man: No Way Home"
      ])
    #expect(
      LibrarySearchLogic.localMatches("  no   way ", in: items).map(\.title) == [
        "Spider-Man: No Way Home"
      ])
    #expect(
      LibrarySearchLogic.localMatches("fabelhafte", in: items).map(\.title) == [
        "Le fabuleux destin"
      ])
    #expect(LibrarySearchLogic.localMatches("   ", in: items).isEmpty)
  }

  @Test func localMatchesStopAtTheLimit() {
    let items = (0..<100).map { item("Title \($0)") }
    #expect(LibrarySearchLogic.localMatches("title", in: items, limit: 7).count == 7)
  }

  @Test func searchShowsLocalTitlesAtOnceThenTheServersFirstPage() async {
    let controller = LibraryBrowseController()
    let local = [item("Breaking Bad", kind: .series)]
    controller.showSearch(nil, local: local)
    #expect(controller.items == local)
    #expect(!controller.canLoadMore)

    let server = [item("Breaking Bad", kind: .series), item("Pilot", kind: .episode)]
    let page = await controller.loadSearch(debounce: .zero, quietly: true) {
      LibrarySearchPage(items: server, total: 150, revision: "r1")
    }
    #expect(page?.items == server)
    #expect(controller.items == server)
    #expect(controller.searchTotal == 150)
    #expect(controller.canLoadMore)
    #expect(!controller.isLoading)
  }

  @Test func quietSearchFailureKeepsTheLocalTitles() async {
    let controller = LibraryBrowseController()
    let local = [item("Heat")]
    controller.showSearch(nil, local: local)
    await controller.loadSearch(debounce: .zero, quietly: true) {
      throw URLError(.notConnectedToInternet)
    }
    #expect(controller.items == local)
    #expect(controller.errorMessage == nil)
  }

  @Test func moreResultsAppendTheNextPageWithTheSameRevisionAndWithoutDuplicates() async {
    let controller = LibraryBrowseController()
    let first = (0..<3).map { item("Result \($0)") }
    controller.showSearch(LibrarySearchPage(items: first, total: 5, revision: "r1"), local: [])
    var asked: (Int, String?)?
    let next = [first[2], item("Result 3"), item("Result 4")]
    let page = await controller.loadMoreSearchResults { offset, revision in
      asked = (offset, revision)
      return LibrarySearchPage(items: next, total: 5, revision: "r1")
    }
    #expect(asked?.0 == 3)
    #expect(asked?.1 == "r1")
    #expect(controller.items.count == 5)
    #expect(page?.items.count == 5)
    #expect(!controller.canLoadMore)
  }

  @Test func searchSectionHasNoFixedKindAndKeepsKindFilters() {
    #expect(CatalogBrowseSection.search.fixedKind == nil)
    #expect(CatalogBrowseSection.search.defaultQuery == CatalogBrowseQuery())
    #expect(CatalogBrowseSection.search.hasUserFilters(CatalogBrowseQuery(kind: .movie)))
  }

  private func item(_ title: String, kind: MediaKind = .movie, original: String? = nil)
    -> CatalogItemSummary
  {
    CatalogItemSummary(
      id: UUID(), kind: kind, title: title, originalTitle: original, year: 2020, overview: nil,
      genres: [], poster: nil, backdrop: nil, availability: .available, isFavorite: false,
      progress: nil, addedAt: "2026-10-14T00:00:00Z")
  }
}
