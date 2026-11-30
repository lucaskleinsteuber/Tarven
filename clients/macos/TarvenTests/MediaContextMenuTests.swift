import Foundation
import Testing

@testable import Tarven

@MainActor
struct MediaContextMenuTests {
  @Test func addToCollectionListsOwnThenAutomaticCollections() throws {
    let decoder = JSONDecoder()
    func collection(_ json: String) throws -> CollectionSummary {
      try decoder.decode(CollectionSummary.self, from: Data(json.utf8))
    }
    let own = try collection(
      #"{"id":"00000000-0000-0000-0000-000000000001","name":"Mine","canEdit":true,"canAddTitles":true}"#
    )
    let saga = try collection(
      #"{"id":"00000000-0000-0000-0000-000000000002","name":"Saga","provider":"tmdb","canEdit":false,"canAddTitles":true}"#
    )
    let locked = try collection(
      #"{"id":"00000000-0000-0000-0000-000000000003","name":"Other","provider":"tmdb","canEdit":false,"canAddTitles":false}"#
    )
    let smart = try collection(
      #"{"id":"00000000-0000-0000-0000-000000000004","name":"Smart","isSmart":true,"canEdit":true}"#
    )
    let groups = AddToCollectionMenuPolicy.groups([own, saga, locked, smart])
    #expect(groups.own.map(\.name) == ["Mine"])
    #expect(groups.automatic.map(\.name) == ["Saga"])
    #expect(!smart.canAddTitles)
  }

  @Test func aiTasksDecodeAndSayWhyTheyWait() throws {
    let json = #"""
      {"items":[{"mediaId":"00000000-0000-0000-0000-000000000001","title":"Show · S01E01","kind":"translate",
        "language":"de","state":"working","progress":0.4,"pausedForPlayback":true,"message":null,
        "pausedBecause":"owner"}],"speechWorker":"server","translationWorker":"Living Room Mac",
       "preparing":0,"paused":true}
      """#
    let tasks = try JSONDecoder().decode(AITasksResponse.self, from: Data(json.utf8))
    #expect(tasks.paused)
    let item = try #require(tasks.items.first)
    #expect(AITaskText.state(item) == "Paused")
    #expect(AITaskText.detail(item) == "Waits until you choose Resume.")
    #expect(AITaskText.worker(tasks.speechWorker) == "This server")
    let request = StartAITaskRequest(
      mediaId: item.mediaId, kind: .translate, language: "de", quality: .accurate)
    let body = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
    #expect(body.contains(#""quality":"accurate""#))
  }

  @Test func episodesNavigateToTheSeriesAndNeverToTheirOwnIdentity() {
    let parent = UUID()
    let episode = item(kind: .episode, parent: parent)
    #expect(MediaContextMenuPolicy.seriesID(episode) == parent)
    #expect(MediaContextMenuPolicy.seriesID(item(kind: .movie, parent: parent)) == nil)
    #expect(MediaContextMenuPolicy.seriesID(item(kind: .episode)) == nil)
  }

  @Test func resumeRequiresProgressAndCompletedTitlesKeepPlayAvailable() {
    #expect(!MediaContextMenuPolicy.canResume(item(kind: .movie)))
    #expect(MediaContextMenuPolicy.canResume(item(kind: .episode, position: 10_000)))
    #expect(
      !MediaContextMenuPolicy.canResume(item(kind: .movie, position: 10_000, completed: true)))
    #expect(MediaContextMenuPolicy.canResume(item(kind: .series, state: .inProgress)))
  }

  @Test func aProgressRowAtTheStartIsNotAStartedTitle() {
    let untouched = item(kind: .movie, position: 0, keepEmptyProgress: true)
    #expect(untouched.progress != nil)
    #expect(untouched.progressFraction == nil)
    #expect(!MediaContextMenuPolicy.canResume(untouched))
    #expect(item(kind: .movie, position: 50_000).progressFraction == 0.5)
  }

  @Test(arguments: [MediaKind.movie, .series, .episode, .extra, .trailer])
  func favoritesOnlyUseServerSupportedIdentities(kind: MediaKind) {
    #expect(
      MediaContextMenuPolicy.canFavorite(item(kind: kind)) == (kind == .movie || kind == .series))
  }

  @Test(arguments: [UserRole.owner, .admin, .user])
  func editMetadataPermissionsFollowAdministratorOrOwnerRole(role: UserRole) {
    #expect(role.canManageLibraries == (role == .owner || role == .admin))
  }

  private func item(
    kind: MediaKind, parent: UUID? = nil, position: Int64 = 0, completed: Bool = false,
    state: CatalogWatchState? = nil, keepEmptyProgress: Bool = false
  ) -> CatalogItemSummary {
    let id = UUID()
    return CatalogItemSummary(
      id: id, kind: kind, title: "Invented Title", originalTitle: nil, year: nil, overview: nil,
      genres: [], poster: nil, backdrop: nil, availability: .available, isFavorite: false,
      progress: position == 0 && !keepEmptyProgress
        ? nil
        : PlaybackProgressResponse(
          mediaId: id, positionMilliseconds: position, durationMilliseconds: 100_000,
          isCompleted: completed, lastPlayedAt: nil, updatedAt: nil),
      addedAt: "", watchState: state, parentId: parent)
  }
}
