import SwiftUI

struct MediaDetailView: View {
  @EnvironmentObject private var model: AppModel
  let mediaId: UUID
  let onBack: () -> Void
  @State private var detail: CatalogDetailPresentation?
  @State private var errorMessage: String?
  @State private var selectedSeason: Int?
  @State private var showingMetadataEditor = false
  @State private var showingMatchEditor = false
  @State private var showingRemoveConfirmation = false
  @State private var playbackPlan: PlaybackPlanResponse?
  @State private var isLoadingPlaybackPlan = false
  @State private var isStartingPlayback = false
  @State private var loadGeneration = UUID()
  @State private var loadedProfile: StoredServerProfile?
  @State private var primarySeasonApplied = false
  @State private var playbackTask: Task<Void, Never>?
  @State private var usedPreparedDetail = false
  @State private var isSavingFranchise = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @StateObject private var watchActions = MediaWatchActionController()

  /// What the page shows now: loaded details, else prepared ones, else the list entry that
  /// was just selected, so artwork, title and overview appear in the first frame.
  private var shownDetail: CatalogDetailPresentation? {
    if let detail { return detail }
    guard errorMessage == nil else { return nil }
    return model.preparedDetail(id: mediaId)?.detail
      ?? model.listedItem(id: mediaId).map(AppModel.provisionalDetail)
  }

  /// The page shows a list entry while the full details are still on their way.
  private var isWaitingForDetails: Bool {
    detail == nil && errorMessage == nil && model.preparedDetail(id: mediaId) == nil
  }

  private var shownPlan: PlaybackPlanResponse? {
    playbackPlan ?? (detail == nil ? model.preparedDetail(id: mediaId)?.plan : nil)
  }

  var body: some View {
    ScrollView {
      if let detail = shownDetail {
        LazyVStack(alignment: .leading, spacing: 38) {
          let playLabel = DetailPlaybackPresentation.label(detail: detail, plan: shownPlan)
          DetailHero(
            detail: detail,
            seasonNumber: activeSeason(detail)?.number,
            playLabel: playLabel,
            remainingText: playLabel.hasPrefix("Resume")
              ? DetailPlaybackPresentation.remainingText(for: primaryTarget(detail)) : nil,
            playTarget: primaryTarget(detail),
            isPlayLoading: isLoadingPlaybackPlan || isStartingPlayback,
            canPlay: primaryTarget(detail).map(MediaAvailabilityPresentation.canPlay) == true,
            watchActions: watchActions,
            onBack: onBack,
            onPlay: { playPrimary(detail) },
            onFavorite: {
              Task {
                if await model.setFavorite(
                  mediaId: detail.item.id, isFavorite: !detail.item.isFavorite)
                {
                  await load()
                }
              }
            },
            isWatchlisted: model.isWatchlisted(detail.item.id),
            onWatchlist: model.supportsWatchlist
              ? {
                Task {
                  _ = await model.setWatchlist(
                    mediaId: detail.item.id,
                    isWatchlisted: !model.isWatchlisted(detail.item.id))
                }
              } : nil,
            // Editing waits for the full details; a list entry shown first is incomplete.
            metadataReady: self.detail != nil,
            onEdit: model.canEditMetadata
              ? { showingMetadataEditor = true } : nil,
            onMatch: model.canEditMetadata
              ? { showingMatchEditor = true } : nil,
            onRemove: model.canEditMetadata
              ? { showingRemoveConfirmation = true } : nil
          )

          if isWaitingForDetails {
            DetailLoadingPlaceholder(isSeries: detail.item.kind == .series)
              .transition(.opacity)
          } else {
            Group {
              if !detail.seasons.isEmpty {
                seasons(detail)
              }
              if let franchise = detail.franchise {
                MediaDetailFranchiseSection(
                  franchise: franchise, isSavingFranchise: $isSavingFranchise,
                  errorMessage: $errorMessage)
              }
              MediaDetailSupplementsSection(
                supplements: detail.supplements, parentTitle: detail.item.title,
                headingPrefix: detail.item.kind == .series ? "Series " : "")
              MediaDetailCreditsSection(values: detail.metadata.credits)
              MediaDetailAboutSection(detail: detail)
            }
            .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 16)))
          }
        }
        .padding(.bottom, 48)
      } else if let errorMessage {
        TarvenUnavailableView(
          title: "Media unavailable",
          systemImage: "exclamationmark.triangle",
          message: errorMessage,
          primaryAction: TarvenUnavailableAction(
            title: "Try again",
            shortcut: .defaultAction
          ) {
            self.errorMessage = nil
            Task { await load() }
          },
          secondaryAction: TarvenUnavailableAction(
            title: "Back",
            prominent: false,
            shortcut: .cancelAction,
            action: onBack
          ),
          minHeight: 420
        )
        .padding(TarvenDesign.pagePadding)
      } else {
        ZStack {
          MediaArtworkPlaceholder(symbol: "film")
          LinearGradient(
            colors: [.clear, TarvenDesign.canvas],
            startPoint: .top,
            endPoint: .bottom)
          TarvenDelayedProgress()
        }
        .frame(height: 500)
      }
    }
    .defaultScrollAnchor(.topLeading)
    .scrollClipDisabled()
    .scrollIndicators(.automatic, axes: .vertical)
    .tarvenOverlayScrollbars()
    .accessibilityIdentifier("media-detail-scroll")
    .tarvenCompactHeader(
      title: shownDetail?.metadata.title ?? "", threshold: TarvenDesign.compactHeaderThreshold,
      onBack: onBack
    )
    // Details prepared while the pointer rested on the title appear in the first frame.
    .onAppear { applyPreparedDetail() }
    .task(
      id: DetailRefreshKey(
        mediaId: mediaId, revision: model.catalogVisibilityRevision,
        profile: model.profile)
    ) { await load() }
    .modifier(MediaWatchActionConfirmation(controller: watchActions))
    .onDisappear {
      loadGeneration = UUID()
      playbackTask?.cancel()
      playbackTask = nil
      isStartingPlayback = false
    }
    .modifier(
      MediaDetailDialogsModifier(
        mediaId: mediaId, detail: detail, watchActions: watchActions,
        showingRemoveConfirmation: $showingRemoveConfirmation,
        showingMetadataEditor: $showingMetadataEditor,
        showingMatchEditor: $showingMatchEditor,
        errorMessage: $errorMessage, onBack: onBack, onReload: { await load() }))
  }

  private func applyPreparedDetail() {
    guard detail == nil, let prepared = model.preparedDetail(id: mediaId) else { return }
    loadedProfile = model.profile
    detail = prepared.detail
    selectedSeason = prepared.detail.seasons.first?.number
    errorMessage = nil
    if model.supportsLibraryState, let plan = prepared.plan {
      apply(plan, to: prepared.detail)
    }
    isLoadingPlaybackPlan = false
    usedPreparedDetail = true
  }

  private func apply(_ plan: PlaybackPlanResponse, to detail: CatalogDetailPresentation) {
    // The same answer again changes nothing, so Play never re-lays out (owner, 30.11.2026).
    if let changed = DetailReloadPolicy.replacement(shown: playbackPlan, loaded: plan) {
      playbackPlan = changed
    }
    if !primarySeasonApplied, let targetSeason = plan.target?.seasonNumber,
      detail.seasons.contains(where: { $0.number == targetSeason })
    {
      selectedSeason = targetSeason
    }
    primarySeasonApplied = true
  }

  private func load() async {
    // The prepared detail is at most 30 seconds old and from this session and catalog revision.
    if usedPreparedDetail {
      usedPreparedDetail = false
      if detail?.item.id == mediaId, model.preparedDetail(id: mediaId) != nil { return }
    }
    let request = UUID()
    loadGeneration = request
    let profile = model.profile
    if detail?.item.id != mediaId || loadedProfile != profile {
      detail = nil
      playbackPlan = nil
      selectedSeason = nil
      primarySeasonApplied = false
      // Start the hero artwork together with the details instead of after them.
      if let summary = model.catalogItems.first(where: { $0.id == mediaId }),
        let backdrop = summary.backdrop
      {
        model.prefetchHeroArtwork(backdrop)
      }
    }
    loadedProfile = profile
    // A page already showing its plan reloads quietly: Play stays as it is until a different
    // answer arrives (progress from another device must not make the button disappear).
    isLoadingPlaybackPlan = DetailReloadPolicy.showsLoading(
      supportsLibraryState: model.supportsLibraryState, hasShownPlan: playbackPlan != nil)
    do {
      // Details and the playback plan load in parallel; the details appear first.
      async let loadedPlan = model.optionalPlaybackPlan(mediaId: mediaId)
      let loadedDetail = try await model.catalogDetail(id: mediaId)
      guard loadGeneration == request, model.profile == profile, !Task.isCancelled else { return }
      // Seasons, cast and information appear at once under the hero that is already shown:
      // animating their arrival laid out the whole page again in every frame.
      if let changed = DetailReloadPolicy.replacement(shown: detail, loaded: loadedDetail) {
        detail = changed
      }
      if !loadedDetail.seasons.contains(where: { $0.number == selectedSeason }) {
        selectedSeason = loadedDetail.seasons.first?.number
      }
      errorMessage = nil
      if let plan = try await loadedPlan {
        guard loadGeneration == request, model.profile == profile, !Task.isCancelled else { return }
        apply(plan, to: loadedDetail)
      }
      isLoadingPlaybackPlan = false
    } catch {
      guard loadGeneration == request, model.profile == profile, !Task.isCancelled else { return }
      isLoadingPlaybackPlan = false
      if !(error is CancellationError) { errorMessage = error.localizedDescription }
    }
  }

  private func primaryTarget(_ detail: CatalogDetailPresentation) -> CatalogItemSummary? {
    if model.supportsLibraryState { return shownPlan?.target }
    if detail.item.kind != .series { return detail.item }
    return DetailPlaybackPresentation.firstEpisode(episodes(in: detail))?.item
  }

  private func playPrimary(_ detail: CatalogDetailPresentation) {
    if model.supportsLibraryState {
      // The plan this page shows is the one Play promises: no second request before the player.
      requestPlannedPlayback(
        mediaId: detail.item.id, known: detail.item.id == mediaId ? shownPlan : nil)
    } else if detail.item.kind == .movie {
      model.startPlayback(
        mediaId: detail.item.id, title: detail.item.title,
        artwork: CatalogPlaybackLogic.artwork(for: detail.item))
    } else {
      let availableEpisodes = episodes(in: detail)
      if let episode = DetailPlaybackPresentation.firstEpisode(availableEpisodes) {
        play(episode, seriesTitle: detail.item.title, allEpisodes: availableEpisodes)
      }
    }
  }

  private func play(
    _ episode: EpisodePresentation,
    seriesTitle: String,
    allEpisodes: [EpisodePresentation]
  ) {
    if model.supportsLibraryState {
      requestPlannedPlayback(mediaId: episode.id, intent: .play)
      return
    }
    let queue =
      episode.seasonNumber == 0
      ? []
      : allEpisodes
        .filter { $0.seasonNumber > 0 }
        .drop(while: { $0.id != episode.id }).dropFirst().map {
          queuedEpisode($0, seriesTitle: seriesTitle)
        }
    model.startPlayback(
      mediaId: episode.item.id,
      title: episode.item.title,
      subtitle:
        "\(seriesTitle), S\(String(format: "%02d", episode.seasonNumber)) E\(String(format: "%02d", episode.episodeNumber))",
      queue: queue,
      previousItems: episode.seasonNumber == 0
        ? []
        : allEpisodes.filter { $0.seasonNumber > 0 }
          .prefix(while: { $0.id != episode.id }).map {
            queuedEpisode($0, seriesTitle: seriesTitle)
          },
      trackScope: episode.item.parentId,
      artwork: CatalogPlaybackLogic.artwork(for: episode.item)
    )
  }

  private func requestPlannedPlayback(
    mediaId: UUID, intent: PlaybackStartIntent? = nil, known: PlaybackPlanResponse? = nil
  ) {
    guard !isStartingPlayback else { return }
    isStartingPlayback = true
    let profile = model.profile
    playbackTask = Task {
      do {
        try await model.startPlannedPlayback(mediaId: mediaId, intent: intent, known: known)
      } catch {
        if model.profile == profile, !Task.isCancelled, !(error is CancellationError) {
          errorMessage = error.localizedDescription
        }
      }
      if model.profile == profile, !Task.isCancelled { isStartingPlayback = false }
    }
  }

  private func episodes(in detail: CatalogDetailPresentation) -> [EpisodePresentation] {
    detail.seasons
      .sorted { $0.number < $1.number }
      .flatMap { $0.episodes.sorted { $0.episodeNumber < $1.episodeNumber } }
      .filter { MediaAvailabilityPresentation.canPlay($0.item) }
  }

  private func queuedEpisode(
    _ episode: EpisodePresentation,
    seriesTitle: String
  ) -> PlaybackQueueItem {
    PlaybackQueueItem(
      mediaId: episode.item.id,
      title: episode.item.title,
      subtitle:
        "\(seriesTitle), S\(String(format: "%02d", episode.seasonNumber)) E\(String(format: "%02d", episode.episodeNumber))",
      artwork: CatalogPlaybackLogic.artwork(for: episode.item)
    )
  }

  @ViewBuilder
  private func seasons(_ detail: CatalogDetailPresentation) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .center) {
        Menu {
          ForEach(detail.seasons) { season in
            Button {
              withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                selectedSeason = season.number
              }
            } label: {
              if season.number == activeSeason(detail)?.number {
                Label(seasonTitle(season.number), systemImage: "checkmark")
              } else {
                Text(seasonTitle(season.number))
              }
            }
          }
          if let season = activeSeason(detail) {
            MediaWatchMenuItems(
              item: detail.item, controller: watchActions, scope: .season,
              seasonNumber: season.number, includeContinueWatching: false,
              subjectPrefix: "Season")
            MediaWatchMenuItems(
              item: detail.item, controller: watchActions, scope: .series,
              includeContinueWatching: false, subjectPrefix: "Series")
            Divider()
            AddToCollectionMenu(item: detail.item, seasonNumber: season.number)
            seasonDownloadButton(season)
          }
        } label: {
          // One text, so the menu doesn't lift the arrow in front of the title as its icon.
          Text(
            "\(Text(seasonTitle(selectedSeason ?? detail.seasons.first?.number ?? 0)).font(TarvenType.section))  \(Text(Image(systemName: "chevron.up.chevron.down")).font(.system(size: 12, weight: .regular)))"
          )
          .foregroundStyle(.tarvenText)
          .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityIdentifier("season-\(selectedSeason ?? detail.seasons.first?.number ?? 0)")
        .contextMenu {
          if let season = activeSeason(detail) {
            MediaWatchMenuItems(
              item: detail.item, controller: watchActions, scope: .season,
              seasonNumber: season.number, includeContinueWatching: false,
              subjectPrefix: "Season")
            MediaWatchMenuItems(
              item: detail.item, controller: watchActions, scope: .series,
              includeContinueWatching: false, subjectPrefix: "Series")
            Divider()
            AddToCollectionMenu(item: detail.item, seasonNumber: season.number)
          }
        }
        Spacer()
        if let season = activeSeason(detail) {
          if !season.episodes.isEmpty,
            season.episodes.allSatisfy({ MediaWatchPresentation.isWatched($0.item) })
          {
            Text("Watched").font(TarvenType.body).foregroundStyle(.tarvenTextMuted)
          }
          Text(season.episodes.count == 1 ? "1 episode" : "\(season.episodes.count) episodes")
            .font(TarvenType.body)
            .foregroundStyle(.tarvenTextMuted)
            .contentTransition(.numericText())
        }
      }
      .padding(.horizontal, TarvenDesign.detailRailLeadingInset)

      if let season = activeSeason(detail) {
        TarvenHorizontalRail(
          leadingInset: TarvenDesign.detailRailLeadingInset, cardWidth: 420,
          itemCount: season.episodes.count, title: "Episodes"
        ) {
          ForEach(season.episodes) { episode in
            Button {
              guard MediaAvailabilityPresentation.canPlay(episode.item), !isStartingPlayback else {
                return
              }
              play(
                episode,
                seriesTitle: detail.item.title,
                allEpisodes: episodes(in: detail))
            } label: {
              EpisodeCard(episode: episode)
            }
            .buttonStyle(TarvenCardButtonStyle())
            .disabled(!MediaAvailabilityPresentation.canPlay(episode.item) || isStartingPlayback)
            .accessibilityIdentifier("episode-\(episode.seasonNumber)-\(episode.episodeNumber)")
            .mediaActions(
              item: episode.item, seasonNumber: season.number, showGoToSeries: false)
          }
        }
        .id(season.number)
        .transition(.opacity.combined(with: .offset(x: reduceMotion ? 0 : 28)))
        MediaDetailSupplementsSection(
          supplements: season.supplements,
          parentTitle: "\(detail.item.title), Season \(season.number)")
      }
    }
  }

  /// Downloads every episode of the season not on this Mac yet, one after another.
  @ViewBuilder
  private func seasonDownloadButton(_ season: SeasonPresentation) -> some View {
    let missing = season.episodes.map(\.item).filter {
      $0.isPlayable && !OfflineDownloads.shared.isDownloaded($0.id)
        && OfflineDownloads.shared.active[$0.id] == nil
    }
    if !missing.isEmpty {
      Divider()
      Button("Download \(seasonTitle(season.number))", systemImage: "arrow.down.circle") {
        model.download(episodes: missing)
      }
      .accessibilityIdentifier("season-download")
    }
  }

  private func activeSeason(_ detail: CatalogDetailPresentation) -> SeasonPresentation? {
    detail.seasons.first { $0.number == selectedSeason } ?? detail.seasons.first
  }

  private func seasonTitle(_ number: Int) -> String {
    number == 0 ? "Specials" : "Season \(number)"
  }
}

private struct MediaDetailDialogsModifier: ViewModifier {
  @EnvironmentObject private var model: AppModel
  let mediaId: UUID
  let detail: CatalogDetailPresentation?
  @ObservedObject var watchActions: MediaWatchActionController
  @Binding var showingRemoveConfirmation: Bool
  @Binding var showingMetadataEditor: Bool
  @Binding var showingMatchEditor: Bool
  @Binding var errorMessage: String?
  let onBack: () -> Void
  let onReload: () async -> Void

  func body(content: Content) -> some View {
    content
      .confirmationDialog(
        "Remove \(detail?.item.title ?? "Title")?", isPresented: $showingRemoveConfirmation,
        titleVisibility: .visible
      ) {
        Button("Remove from library", role: .destructive) {
          Task {
            do {
              try await model.removeMedia(id: mediaId)
              onBack()
            } catch { errorMessage = error.localizedDescription }
          }
        }
      } message: {
        Text(
          "This removes Tarven metadata, images, favorites and playback history, including associated episodes and extras. Videos are never changed. Scans will not reimport the excluded sources."
        )
      }
      .alert(
        "Something went wrong",
        isPresented: Binding(
          get: { detail != nil && (errorMessage != nil || watchActions.errorMessage != nil) },
          set: {
            if !$0 {
              errorMessage = nil
              watchActions.errorMessage = nil
            }
          })
      ) {
        Button("OK") {
          errorMessage = nil
          watchActions.errorMessage = nil
        }
      } message: {
        Text(errorMessage ?? watchActions.errorMessage ?? "")
      }
      .sheet(isPresented: $showingMetadataEditor) {
        if let detail {
          MetadataEditorSheet(metadata: detail.metadata) { await onReload() }
            .environmentObject(model)
        }
      }
      .sheet(isPresented: $showingMatchEditor) {
        if let detail {
          MetadataMatchSheet(metadata: detail.metadata) { await onReload() }
            .environmentObject(model)
        }
      }
  }
}

private struct MediaDetailFranchiseSection: View {
  @EnvironmentObject private var model: AppModel
  let franchise: CollectionSummary
  @Binding var isSavingFranchise: Bool
  @Binding var errorMessage: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text("Part of the \(franchise.name)")
            .font(TarvenDesign.sectionTitle)
          Text(
            "\(TarvenCountText.format(franchise.items.count, singular: "title")) in your library"
          )
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
        }
        Spacer()
        Button(isSavingFranchise ? "Saving…" : "Save as collection") {
          // One collection per click: the button stays off until the server answered.
          isSavingFranchise = true
          Task {
            defer { isSavingFranchise = false }
            do {
              _ = try await model.createCollectionFromFranchise(franchise.id.uuidString)
            } catch is CancellationError {
            } catch {
              errorMessage = "Couldn't save the collection. \(error.localizedDescription)"
            }
          }
        }
        .buttonStyle(.bordered)
        .disabled(isSavingFranchise)
        .accessibilityIdentifier("save-franchise-collection")
      }
      .padding(.horizontal, TarvenDesign.detailRailLeadingInset)

      TarvenHorizontalRail(
        leadingInset: TarvenDesign.detailRailLeadingInset,
        cardWidth: 154,
        itemCount: franchise.items.count,
        title: franchise.name
      ) {
        ForEach(franchise.items) { item in
          Button {
            model.requestedMediaDetail = item.id
          } label: {
            MediaPosterCard(item: item)
          }
          .buttonStyle(TarvenCardButtonStyle())
          .accessibilityIdentifier("franchise-media-\(item.id.uuidString)")
          .mediaActions(item: item)
        }
      }
    }
  }
}

private struct MediaDetailSupplementsSection: View {
  @EnvironmentObject private var model: AppModel
  let supplements: [SupplementPresentation]
  let parentTitle: String
  var headingPrefix: String = ""

  var body: some View {
    ForEach(supplementGroups(supplements), id: \.title) { group in
      VStack(alignment: .leading, spacing: 14) {
        Text(headingPrefix + group.title).font(TarvenDesign.sectionTitle)
          .padding(.horizontal, TarvenDesign.detailRailLeadingInset)
        TarvenHorizontalRail(
          leadingInset: TarvenDesign.detailRailLeadingInset, cardWidth: 360,
          itemCount: group.items.count, title: headingPrefix + group.title
        ) {
          ForEach(group.items) { supplement in
            Button {
              model.startPlayback(
                mediaId: supplement.item.id,
                title: supplement.item.title,
                subtitle: parentTitle, artwork: CatalogPlaybackLogic.artwork(for: supplement.item))
            } label: {
              ZStack {
                LandscapeMediaCard(
                  item: supplement.item, width: 360, eyebrow: supplement.category)
                Image(systemName: "play.fill")
                  .font(.tarven(.title2))
                  .frame(width: 50, height: 50)
                  .tarvenGlass(in: Circle())
              }
            }
            .buttonStyle(TarvenCardButtonStyle())
            .disabled(!MediaAvailabilityPresentation.canPlay(supplement.item))
            .accessibilityIdentifier("supplement-\(supplement.id.uuidString)")
          }
        }
      }
    }
  }

  private func supplementGroups(
    _ supplements: [SupplementPresentation]
  ) -> [(title: String, items: [SupplementPresentation])] {
    let trailers = supplements.filter {
      $0.item.kind == .trailer || $0.category.localizedCaseInsensitiveContains("trailer")
    }
    let extras = supplements.filter { supplement in
      !trailers.contains { $0.id == supplement.id }
    }
    return [
      trailers.isEmpty ? nil : ("Trailers", trailers),
      extras.isEmpty ? nil : ("Extras", extras),
    ].compactMap { $0 }
  }
}

private struct MediaDetailCreditsSection: View {
  @EnvironmentObject private var model: AppModel
  let values: [CreditSummary]

  var body: some View {
    if !values.isEmpty {
      let people = CreditPresentation.people(values)
      VStack(alignment: .leading, spacing: 16) {
        Text("Cast & crew").font(TarvenDesign.sectionTitle)
          .padding(.horizontal, TarvenDesign.detailRailLeadingInset)
        TarvenHorizontalRail(
          spacing: 30,
          leadingInset: TarvenDesign.detailRailLeadingInset,
          cardWidth: 132, itemCount: people.count, title: "Cast & crew",
          arrowHeight: 112
        ) {
          ForEach(people) { credit in
            Button {
              model.requestedPersonDetail = PersonSelection(
                name: credit.name,
                personKey: credit.id.hasPrefix("unidentified:") ? nil : credit.id,
                profile: credit.profile,
                subtitle: credit.subtitle)
            } label: {
              PersonCreditCard(credit: credit)
            }
            .buttonStyle(TarvenCardButtonStyle())
            .accessibilityIdentifier("person-\(credit.id)")
          }
        }
      }
      .accessibilityIdentifier("cast-and-crew")
    }
  }
}

private struct MediaDetailAboutSection: View {
  let detail: CatalogDetailPresentation

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      if let overview = detail.metadata.overview, !overview.isEmpty {
        VStack(alignment: .leading, spacing: 9) {
          Text("About \(detail.metadata.title)").font(TarvenDesign.sectionTitle)
          Text(overview).foregroundStyle(.tarvenTextMuted).fixedSize(
            horizontal: false, vertical: true)
        }
      }
      // Only what is known is listed, like the Linux app; unknown fields are left out.
      let fields = MediaInformationPresentation.fields(for: detail).filter {
        $0.value?.isEmpty == false
      }
      if !fields.isEmpty {
        Text("Information").font(TarvenDesign.sectionTitle)
        LazyVGrid(
          columns: detail.item.kind == .series
            ? [GridItem(.adaptive(minimum: 240, maximum: 320), spacing: 46)]
            : Array(repeating: GridItem(.flexible(minimum: 160), alignment: .leading), count: 2),
          alignment: .leading,
          spacing: 22
        ) {
          ForEach(fields) { field in
            InfoValue(title: field.title, value: field.value)
          }
        }
      }
    }
    .padding(.horizontal, TarvenDesign.pagePadding)
    .frame(maxWidth: 1040, alignment: .leading)
    .accessibilityIdentifier("media-information")
  }
}

struct MediaInformationField: Identifiable, Equatable {
  let title: String
  let value: String?

  var id: String { title }
}

/// How a detail page that is already shown takes a reload: no loading state while it shows a
/// plan, and an answer equal to the shown one is not put in again.
enum DetailReloadPolicy {
  static func showsLoading(supportsLibraryState: Bool, hasShownPlan: Bool) -> Bool {
    supportsLibraryState && !hasShownPlan
  }

  static func replacement<Value: Equatable>(shown: Value?, loaded: Value) -> Value? {
    shown == loaded ? nil : loaded
  }
}

private struct DetailRefreshKey: Equatable {
  let mediaId: UUID
  let revision: UInt64
  let profile: StoredServerProfile?
}

enum DetailPlaybackPresentation {
  static func label(detail: CatalogDetailPresentation, plan: PlaybackPlanResponse?) -> String {
    guard let plan else { return detail.item.progressFraction == nil ? "Play" : "Resume" }
    let action: String
    switch plan.action {
    case .play: action = "Play"
    case .resume: action = "Resume"
    case .playAgain: action = "Play again"
    }
    guard detail.item.kind == .series, let target = plan.target,
      let season = target.seasonNumber, let episode = target.episodeNumber
    else { return action }
    return "\(action) S\(String(format: "%02d", season)) E\(String(format: "%02d", episode))"
  }

  /// The episode a series' Play starts without the server's plan: the first regular episode.
  /// Specials (season 0) only when nothing else can be played.
  static func firstEpisode(_ episodes: [EpisodePresentation]) -> EpisodePresentation? {
    episodes.first { $0.seasonNumber > 0 } ?? episodes.first
  }

  /// "23 min left" beside Resume, from the title's saved progress.
  static func remainingText(for target: CatalogItemSummary?) -> String? {
    guard let progress = target?.progress, !progress.isCompleted,
      progress.positionMilliseconds > 0,
      progress.durationMilliseconds > progress.positionMilliseconds
    else { return nil }
    let seconds = Int((progress.durationMilliseconds - progress.positionMilliseconds) / 1_000)
    guard seconds > 0 else { return nil }
    return "\(WatchTime.text(seconds: seconds)) left"
  }
}

enum MediaInformationPresentation {
  static func fields(for detail: CatalogDetailPresentation) -> [MediaInformationField] {
    let metadata = detail.metadata
    let country = metadata.countries.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    let studio = metadata.studios.isEmpty ? nil : metadata.studios.joined(separator: ", ")
    let genres = metadata.genres.joined(separator: ", ")
    let year = metadata.year

    if detail.item.kind == .series {
      return [
        MediaInformationField(title: "Seasons", value: String(detail.seasons.count)),
        MediaInformationField(
          title: "Episodes",
          value: String(detail.seasons.reduce(0) { $0 + $1.episodes.count })),
        MediaInformationField(title: "Studio", value: studio),
        MediaInformationField(title: "Released", value: year.map(String.init)),
        MediaInformationField(title: "Country of origin", value: country),
        MediaInformationField(title: "Genres", value: genres),
        MediaInformationField(title: "FSK", value: metadata.fskAge.map { "FSK \($0)" }),
      ]
    }

    var fields = [
      MediaInformationField(title: "Release year", value: year.map(String.init)),
      MediaInformationField(title: "Genres", value: genres),
      MediaInformationField(title: "Studio", value: studio),
      MediaInformationField(title: "Country of origin", value: country),
      MediaInformationField(title: "FSK", value: metadata.fskAge.map { "FSK \($0)" }),
    ]
    if detail.item.kind == .movie {
      fields.insert(
        MediaInformationField(title: "Runtime", value: metadata.runtimeMinutes.map { "\($0) min" }),
        at: 0)
    }
    return fields
  }
}

private struct DetailHero: View {
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  let detail: CatalogDetailPresentation
  /// The season shown below, which "Mark Season as Watched" in More Actions acts on.
  let seasonNumber: Int?
  let playLabel: String
  var remainingText: String? = nil
  let playTarget: CatalogItemSummary?
  let isPlayLoading: Bool
  let canPlay: Bool
  @ObservedObject var watchActions: MediaWatchActionController
  let onBack: () -> Void
  let onPlay: () -> Void
  let onFavorite: () -> Void
  var isWatchlisted = false
  var onWatchlist: (() -> Void)? = nil
  let metadataReady: Bool
  let onEdit: (() -> Void)?
  let onMatch: (() -> Void)?
  let onRemove: (() -> Void)?

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      AuthenticatedArtwork(
        artwork: AppModel.heroArtwork(detail),
        symbol: detail.item.kind == .movie ? "film.fill" : "tv.fill",
        contentMode: .fill,
        placeholderSymbolSize: 64
      )
      .backgroundExtensionEffect()
      // DESIGN.md's functional scrim, as on Home: the left side darkened for the text, and a
      // 96 pt fade at the bottom into the window.
      LinearGradient(
        stops: [
          .init(color: TarvenPalette.darkScrim.opacity(0.82), location: 0),
          .init(color: TarvenPalette.darkScrim.opacity(0.5), location: 0.38),
          .init(color: .clear, location: 0.7),
        ],
        startPoint: .leading,
        endPoint: .trailing)
      VStack(spacing: 0) {
        Spacer(minLength: 0)
        LinearGradient(
          colors: [.clear, TarvenDesign.canvas], startPoint: .top, endPoint: .bottom
        )
        .frame(height: 96)
      }

      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 16) {
          ForEach(metadataValues, id: \.self) { Text($0) }
        }
        .font(TarvenType.body)
        .foregroundStyle(.white.opacity(0.82))
        .lineLimit(1)
        .tarvenRiseIn(0)
        Text(detail.metadata.title)
          .font(TarvenType.hero)
          .foregroundStyle(.white)
          .lineLimit(2)
          .tarvenRiseIn(1)
        VStack(alignment: .leading, spacing: 8) {
          if let overview = detail.metadata.overview {
            Text(overview)
              .font(TarvenType.size(17))
              .lineLimit(3)
              .multilineTextAlignment(.leading)
              .foregroundStyle(.white.opacity(0.86))
              .lineSpacing(5)
              .frame(maxWidth: 640, alignment: .leading)
          }
          let starring = CreditPresentation.starring(detail.metadata.credits)
          if !starring.isEmpty {
            Text("With \(Self.listed(starring))")
              .font(TarvenType.body)
              .foregroundStyle(.white.opacity(0.78))
              .lineLimit(1)
              .accessibilityIdentifier("media-starring")
          }
        }
        .tarvenRiseIn(2)
        actionBar
          .padding(.top, 8)
          .tarvenRiseIn(4)
        if let playTarget,
          MediaAvailabilityPresentation.message(
            availability: playTarget.availability,
            libraryAvailability: playTarget.libraryAvailability) != nil
        {
          HStack(spacing: 10) {
            AvailabilityBadge(
              availability: playTarget.availability,
              libraryAvailability: playTarget.libraryAvailability)
            if MediaAvailabilityPresentation.isOffline(playTarget) {
              Text("Details and progress are kept.")
                .font(.tarven(.callout))
                .foregroundStyle(.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          .tarvenRiseIn(4)
        }
        if let remainingText, !isPlayLoading {
          HStack(spacing: 10) {
            if let fraction = playTarget?.progressFraction {
              ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .tint(.white)
                .frame(width: 120)
                .accessibilityHidden(true)
            }
            Text(remainingText)
              .font(.tarven(.caption, emphasized: true))
              .foregroundStyle(.white.opacity(0.8))
              .monospacedDigit()
          }
          .accessibilityElement(children: .combine)
          .tarvenRiseIn(4)
        }
      }
      .padding(.horizontal, TarvenDesign.pagePadding)
      .padding(.bottom, 96)

      VStack {
        HStack {
          TarvenIconControl(symbol: "chevron.left", label: "Back", action: onBack)
          Spacer()
          HStack(spacing: 10) {
            TarvenIconMenu(symbol: "ellipsis", label: "More actions") {
              MediaContextMenuItems(
                item: detail.item, controller: watchActions, onEdit: onEdit,
                onRemove: onRemove, metadataReady: metadataReady,
                seasonNumber: seasonNumber)
              if let onMatch {
                Button("Find metadata match…", systemImage: "magnifyingglass", action: onMatch)
                  .disabled(!metadataReady)
              }
            }
            .help("More actions")
            .accessibilityIdentifier("media-actions")
          }
        }
        .padding(TarvenDesign.pagePadding)
        Spacer()
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: 600)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("media-hero")
  }

  private enum ActionBarMode {
    case full
    case concise
    case icons
  }

  private var actionBar: some View {
    ViewThatFits(in: .horizontal) {
      actionRow(mode: .full)
      actionRow(mode: .concise)
      actionRow(mode: .icons)
    }
  }

  private func actionRow(mode: ActionBarMode) -> some View {
    HStack(spacing: 10) {
      Button(action: onPlay) {
        Label(isPlayLoading ? "Loading…" : playLabel, systemImage: "play.fill")
          .font(TarvenType.size(17, emphasized: true))
          .lineLimit(1)
          .padding(.horizontal, 6)
          .frame(minHeight: 46)
      }
      .buttonStyle(TarvenPrimaryActionButtonStyle())
      .fixedSize()
      .layoutPriority(1)
      .disabled(!canPlay || isPlayLoading)
      .accessibilityIdentifier("play-media")

      favoriteButton(mode: mode)

      if let onWatchlist {
        watchlistButton(mode: mode, action: onWatchlist)
      }

      if MediaWatchPresentation.isWatched(detail.item) {
        HStack(spacing: 8) {
          TarvenArtworkMarker(kind: .watched)
          Text("Watched").font(TarvenType.body).foregroundStyle(.white.opacity(0.86))
        }
        .fixedSize()
      }
    }
  }

  @ViewBuilder
  private func favoriteButton(mode: ActionBarMode) -> some View {
    let fullLabel = detail.item.isFavorite ? "Remove from favorites" : "Add to favorites"
    let symbol = detail.item.isFavorite ? "star.fill" : "star"
    if mode == .icons {
      TarvenIconControl(
        symbol: symbol, label: fullLabel, selected: detail.item.isFavorite, action: onFavorite
      )
      .help(fullLabel)
    } else {
      Button(action: onFavorite) {
        Label(
          mode == .full ? fullLabel : (detail.item.isFavorite ? "Favorited" : "Favorite"),
          systemImage: symbol
        )
        .lineLimit(1)
        .contentTransition(.symbolEffect(.replace))
        .symbolEffect(.bounce, value: reduceMotion ? false : detail.item.isFavorite)
      }
      .buttonStyle(TarvenOnArtworkButtonStyle(large: true))
      .fixedSize()
      .help(fullLabel)
      .accessibilityLabel(fullLabel)
    }
  }

  @ViewBuilder
  private func watchlistButton(mode: ActionBarMode, action: @escaping () -> Void) -> some View {
    let fullLabel = isWatchlisted ? "Remove from watchlist" : "Add to watchlist"
    let symbol = isWatchlisted ? "bookmark.fill" : "bookmark"
    if mode == .icons {
      TarvenIconControl(
        symbol: symbol, label: fullLabel, selected: isWatchlisted, action: action
      )
      .help(fullLabel)
      .accessibilityIdentifier("watchlist-media")
    } else {
      Button(action: action) {
        Label(
          mode == .full ? fullLabel : (isWatchlisted ? "Watchlisted" : "Watchlist"),
          systemImage: symbol
        )
        .lineLimit(1)
        .contentTransition(.symbolEffect(.replace))
        .symbolEffect(.bounce, value: reduceMotion ? false : isWatchlisted)
      }
      .buttonStyle(TarvenOnArtworkButtonStyle(large: true))
      .fixedSize()
      .help(fullLabel)
      .accessibilityLabel(fullLabel)
      .accessibilityIdentifier("watchlist-media")
    }
  }

  /// "Series  2022  Drama, thriller  FSK 16": words with space between them, no dots, no capitals.
  private var metadataValues: [String] {
    var values = [detail.item.kind.displayName]
    if let year = detail.metadata.year { values.append(String(year)) }
    let genres = detail.metadata.genres.prefix(2)
    if let first = genres.first {
      values.append(([first] + genres.dropFirst().map { $0.lowercased() }).joined(separator: ", "))
    }
    if detail.item.kind == .movie, let runtime = detail.metadata.runtimeMinutes {
      values.append(runtime >= 60 ? "\(runtime / 60) h \(runtime % 60) min" : "\(runtime) min")
    }
    if let fsk = detail.metadata.fskAge { values.append("FSK \(fsk)") }
    return values
  }

  /// "A", "A and B", "A, B and C".
  static func listed(_ names: [String]) -> String {
    let names = Array(names.prefix(3))
    guard names.count > 1, let last = names.last else { return names.first ?? "" }
    return names.dropLast().joined(separator: ", ") + " and " + last
  }

}

private struct EpisodeCard: View {
  let episode: EpisodePresentation
  @State private var hovering = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    VStack(alignment: .leading, spacing: 12) {
      ZStack(alignment: .bottom) {
        AuthenticatedArtwork(
          artwork: episode.item.backdrop ?? episode.item.poster,
          symbol: "play.rectangle", placeholderTitle: episode.item.title)
        if MediaWatchPresentation.isWatched(episode.item) {
          Rectangle().fill(.tarvenScrim).opacity(0.35)
        }
        if let progress = episode.item.progressFraction {
          TarvenProgressPill(fraction: progress).padding(.horizontal, 12).padding(.bottom, 10)
        }
      }
      .frame(width: 420, height: 236)
      .clipShape(shape)
      .overlay(alignment: .topTrailing) {
        HStack(spacing: 6) {
          AvailabilityBadge(
            availability: episode.item.availability,
            libraryAvailability: episode.item.libraryAvailability)
          if MediaWatchPresentation.isWatched(episode.item) {
            TarvenArtworkMarker(kind: .watched)
          }
        }
        .padding(10)
      }
      .overlay {
        shape.strokeBorder(
          hovering ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenLine),
          lineWidth: hovering ? 2 : 1)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text("Episode \(episode.episodeNumber)")
          .font(TarvenType.body).foregroundStyle(.tarvenTextMuted)
        Text(episode.item.title)
          .font(TarvenType.size(17, emphasized: true)).foregroundStyle(.tarvenText)
          .lineLimit(1)
        if let overview = episode.item.overview {
          Text(overview)
            .font(TarvenType.body).foregroundStyle(.tarvenTextMuted)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(width: 420, alignment: .leading)
    }
    .contentShape(Rectangle())
    .animation(reduceMotion ? nil : TarvenMotion.quick, value: hovering)
    .onHover { hovering = $0 }
  }
}

/// A person in Cast & Crew. Pointing at it lifts the photo like an episode card, so it reads as
/// something to open.
private struct PersonCreditCard: View {
  let credit: PersonCardPresentation
  @State private var hovering = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenContrast) private var contrast

  var body: some View {
    VStack(spacing: 8) {
      AuthenticatedArtwork(artwork: credit.profile, symbol: "person.fill")
        .frame(width: 112, height: 112)
        .clipShape(Circle())
        .overlay {
          Circle().stroke(
            TarvenDesign.cardStroke(for: contrast, hovering: hovering),
            lineWidth: hovering || contrast == .increased ? 1.5 : 1)
        }
        .shadow(color: .black.opacity(hovering ? 0.34 : 0), radius: 14, y: 8)
        .scaleEffect(hovering && !reduceMotion ? 1.04 : 1)
      Text(credit.name).font(.tarven(.callout, emphasized: true)).lineLimit(1)
      if let subtitle = credit.subtitle {
        Text(subtitle).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).lineLimit(2)
      }
    }
    .frame(width: 132)
    .contentShape(Rectangle())
    .animation(reduceMotion ? nil : TarvenDesign.responsiveSpring, value: hovering)
    .onHover { hovering = $0 }
  }
}

private struct InfoValue: View {
  @Environment(\.tarvenContrast) private var contrast
  let title: String
  let value: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title)
        .font(.tarven(.footnote, emphasized: true))
        .foregroundStyle(TarvenDesign.subtleText(for: contrast))
      Text(value?.isEmpty == false ? value! : "—")
        .foregroundStyle(contrast == .increased ? Color.white : Color.primary.opacity(0.9))
        .lineLimit(2)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

// Compatibility entry points retained for older navigation tests.
struct MovieDetailView: View {
  let movieId: UUID
  let onBack: () -> Void
  var body: some View { MediaDetailView(mediaId: movieId, onBack: onBack) }
}

struct SeriesDetailView: View {
  let seriesId: UUID
  let onBack: () -> Void
  var body: some View { MediaDetailView(mediaId: seriesId, onBack: onBack) }
}

/// Shimmering stand-ins for the episodes and cast while the details load.
private struct DetailLoadingPlaceholder: View {
  let isSeries: Bool
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @State private var phase: CGFloat = -1

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      bar(width: 160, height: 22)
      HStack(spacing: 18) {
        ForEach(0..<4, id: \.self) { _ in
          VStack(alignment: .leading, spacing: 10) {
            bar(width: isSeries ? 260 : 154, height: isSeries ? 146 : 231)
            bar(width: isSeries ? 180 : 120, height: 14)
          }
        }
      }
      bar(width: 140, height: 22).padding(.top, 12)
      HStack(spacing: 22) {
        ForEach(0..<6, id: \.self) { _ in
          Circle().fill(TarvenDesign.surface).frame(width: 74, height: 74)
            .overlay { shimmer.clipShape(Circle()) }
        }
      }
    }
    .padding(.horizontal, TarvenDesign.pagePadding)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Loading details")
    .accessibilityIdentifier("detail-loading")
    .onAppear {
      guard !reduceMotion else { return }
      withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
    }
  }

  private func bar(width: CGFloat, height: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: min(12, height / 2), style: .continuous)
      .fill(TarvenDesign.surface)
      .frame(width: width, height: height)
      .overlay {
        shimmer.clipShape(RoundedRectangle(cornerRadius: min(12, height / 2), style: .continuous))
      }
  }

  private var shimmer: some View {
    GeometryReader { geometry in
      LinearGradient(
        colors: [.clear, .white.opacity(0.08), .clear], startPoint: .leading,
        endPoint: .trailing
      )
      .frame(width: geometry.size.width * 0.8)
      .offset(x: phase * geometry.size.width * 1.4)
    }
    .allowsHitTesting(false)
  }
}
