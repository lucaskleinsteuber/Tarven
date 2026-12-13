import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MetadataMatchSheet: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  let mediaId: UUID
  let mediaTitle: String
  let providerMediaId: String?
  let onSaved: () async -> Void
  @State private var query: String
  @StateObject private var searchController = MetadataSearchController()
  @State private var searchRequest = UUID()
  @State private var isWorking = false
  @State private var errorMessage: String?

  init(metadata: MediaMetadataSummary, onSaved: @escaping () async -> Void) {
    self.mediaId = metadata.mediaId
    self.mediaTitle = metadata.title
    self.providerMediaId = metadata.providerMediaId
    self.onSaved = onSaved
    _query = State(initialValue: metadata.title)
  }

  init(
    mediaId: UUID,
    title: String,
    providerMediaId: String? = nil,
    onSaved: @escaping () async -> Void
  ) {
    self.mediaId = mediaId
    self.mediaTitle = title
    self.providerMediaId = providerMediaId
    self.onSaved = onSaved
    _query = State(initialValue: title)
  }

  var body: some View {
    VStack(spacing: 0) {
      sheetHeader("Find metadata match", subtitle: mediaTitle, symbol: "magnifyingglass")
      VStack(spacing: 16) {
        HStack {
          TextField("Search title", text: $query).textFieldStyle(.roundedBorder)
            .accessibilityIdentifier("metadata-match-query")
            .onSubmit { searchRequest = UUID() }
            .disabled(isWorking)
          if searchController.isSearching {
            ProgressView().controlSize(.small).accessibilityLabel("Searching metadata")
          }
        }
        if searchController.candidates.isEmpty {
          if let message = searchController.errorMessage {
            TarvenUnavailableView(
              title: "Couldn't find matches",
              systemImage: "exclamationmark.triangle",
              message: message,
              primaryAction: TarvenUnavailableAction(title: "Try again") {
                searchRequest = UUID()
              },
              minHeight: 240
            )
            .frame(maxHeight: .infinity)
          } else {
            TarvenUnavailableView(
              title: searchController.isSearching ? "Searching…" : "Compare matches",
              systemImage: "rectangle.and.text.magnifyingglass",
              message: "Type a title to find matches, then choose the correct result.",
              minHeight: 240
            )
            .frame(maxHeight: .infinity)
          }
        } else {
          List(searchController.candidates) { candidate in
            HStack(alignment: .top, spacing: 14) {
              MediaArtworkPlaceholder(symbol: "film")
                .frame(width: 72, height: 108)
                .clipShape(RoundedRectangle(cornerRadius: corners.control))
              VStack(alignment: .leading, spacing: 5) {
                Text(candidate.title).font(.tarven(.headline))
                Text(
                  [candidate.originalTitle, candidate.year.map(String.init)]
                    .compactMap { $0 }.joined(separator: ", ")
                )
                .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
                if let overview = candidate.overview {
                  Text(overview).font(.tarven(.caption)).lineLimit(3)
                }
                Text("\(Int(candidate.confidence * 100))% match")
                  .font(.tarven(.caption, emphasized: true)).foregroundStyle(.tarvenTextMuted)
              }
              Spacer()
              Button("Use match") { Task { await select(candidate) } }
                .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
                .disabled(isWorking)
            }
            .padding(.vertical, 6)
          }
          .listStyle(.inset)
          .scrollContentBackground(.hidden)
        }
        if let errorMessage { ErrorBanner(message: errorMessage, inline: true) }
        if !searchController.candidates.isEmpty, let message = searchController.errorMessage {
          ErrorBanner(message: message, retry: { searchRequest = UUID() }, inline: true)
        }
      }
      .padding(24)
      Divider()
      HStack {
        if providerMediaId != nil {
          Button("Remove match…", role: .destructive) {
            guard
              TarvenConfirm.ask(
                "Remove the match?",
                "The title loses its TMDB information and artwork until it is matched again.",
                action: "Remove match")
            else { return }
            Task { await removeMatch() }
          }
          .disabled(isWorking)
        }
        Spacer()
        Button("Done") { dismiss() }
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .keyboardShortcut(.cancelAction)
          .disabled(isWorking)
      }.padding(16)
    }
    .tarvenSheetFrame(minWidth: 560, idealWidth: 720, minHeight: 440, idealHeight: 640)
    .background(TarvenBackdrop())
    .interactiveDismissDisabled(isWorking)
    .onChange(of: query) { searchController.invalidate() }
    .task(id: query + searchRequest.uuidString) {
      await searchController.search(query: query) { value in
        try await model.metadataCandidates(mediaId: mediaId, query: value)
      }
    }
    .onDisappear { searchController.invalidate() }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("metadata-match-editor")
  }

  private func select(_ candidate: MetadataCandidateSummary) async {
    isWorking = true
    defer { isWorking = false }
    do {
      _ = try await model.selectMetadataMatch(
        mediaId: mediaId,
        providerMediaId: candidate.providerMediaId,
        mediaType: candidate.mediaType)
      await onSaved()
      dismiss()
    } catch { errorMessage = error.localizedDescription }
  }

  private func removeMatch() async {
    isWorking = true
    defer { isWorking = false }
    do {
      _ = try await model.clearMetadataMatch(mediaId: mediaId)
      await onSaved()
      dismiss()
    } catch { errorMessage = error.localizedDescription }
  }
}

private struct CollectionMemberDraft: Identifiable, Equatable {
  let mediaId: UUID
  let seasonNumber: Int?
  let title: String
  let kind: MediaKind

  var id: String {
    "\(mediaId.uuidString.lowercased()):\(seasonNumber.map(String.init) ?? "")"
  }

  var asInput: CollectionMemberInput {
    CollectionMemberInput(mediaId: mediaId, seasonNumber: seasonNumber)
  }

  var typeLabel: String {
    if let seasonNumber {
      return seasonNumber == 0 ? "Specials (season 0)" : "Season \(seasonNumber)"
    }
    switch kind {
    case .movie: return "Movie"
    case .series: return "TV show"
    case .episode: return "Episode"
    default: return kind.displayName
    }
  }
}

private struct CollectionCropTarget: Identifiable {
  let id = UUID()
  let kind: String
  let image: NSImage
  let uploadId: UUID?
  let data: Data
  let initialCrop: ArtworkCrop?
}

struct CollectionEditorSheet: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.tarvenContrast) private var contrast
  let collection: CollectionSummary?
  @State private var name: String
  @State private var overview: String
  @State private var sortMode: String
  @State private var members: [CollectionMemberDraft]
  @State private var isSmart: Bool
  @State private var isShared: Bool
  @State private var smartKind: String = "all"
  @State private var smartGenre: String = ""
  @State private var smartYearMin: String = ""
  @State private var smartYearMax: String = ""
  @State private var smartRatingMin: String = ""
  @State private var smartWatched: String = "any"
  @State private var smartDays: String = "any"
  @State private var smartFavoritesOnly: Bool = false
  @State private var smartSearch: String = ""
  @State private var smartMatch: String = "all"
  @State private var searchQuery: String = ""
  @State private var expandedSeries: [UUID: [SeasonPresentation]] = [:]
  @State private var openSeriesIds: Set<UUID> = []
  @State private var loadingSeriesIds: Set<UUID> = []
  @State private var posterPreview: NSImage?
  @State private var posterUpload: (uploadId: UUID?, data: Data?, crop: ArtworkCrop)?
  @State private var removePoster = false
  @State private var backdropPreview: NSImage?
  @State private var backdropUpload: (uploadId: UUID?, data: Data?, crop: ArtworkCrop)?
  @State private var removeBackdrop = false
  @State private var cropTarget: CollectionCropTarget?
  @State private var unusedUploadIds: [UUID] = []
  @State private var isSaving = false
  @State private var isUploadingArtwork = false
  @State private var errorMessage: String?
  @State private var showingDeleteConfirmation = false
  /// What the sheet opened with, so the full details loading afterwards never replace members or
  /// an order the person already changed.
  private let initialMemberIds: [String]
  private let initialSortMode: String

  init(collection: CollectionSummary?) {
    self.collection = collection
    _name = State(initialValue: collection?.name ?? "")
    _overview = State(initialValue: collection?.overview ?? "")
    let sort =
      collection?.sortMode ?? ((collection?.isSmart ?? false) ? "release" : "custom")
    _sortMode = State(initialValue: sort)
    initialSortMode = sort
    let drafts = (collection?.items ?? []).map {
      CollectionMemberDraft(mediaId: $0.id, seasonNumber: nil, title: $0.title, kind: $0.kind)
    }
    _members = State(initialValue: drafts)
    initialMemberIds = drafts.map(\.id)
    _isSmart = State(initialValue: collection?.isSmart ?? false)
    _isShared = State(initialValue: collection?.isShared ?? false)
    if let rulesJson = collection?.rulesJson,
      let data = rulesJson.data(using: .utf8),
      let rules = try? JSONDecoder().decode(SmartCollectionRules.self, from: data)
    {
      _smartKind = State(initialValue: rules.kind ?? "all")
      _smartGenre = State(initialValue: rules.genres?.joined(separator: ", ") ?? "")
      _smartYearMin = State(initialValue: rules.yearMin.map(String.init) ?? "")
      _smartYearMax = State(initialValue: rules.yearMax.map(String.init) ?? "")
      _smartRatingMin = State(
        initialValue: rules.ratingMin.map { String(format: "%.1f", $0) } ?? "")
      _smartWatched = State(initialValue: rules.watched ?? "any")
      _smartDays = State(initialValue: rules.addedWithinDays.map(String.init) ?? "any")
      _smartFavoritesOnly = State(initialValue: rules.favoritesOnly ?? false)
      _smartSearch = State(initialValue: rules.search ?? "")
      _smartMatch = State(initialValue: rules.match ?? "all")
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      sheetHeader(
        collection == nil ? "New collection" : "Edit collection",
        subtitle: isSmart
          ? "Define automatic rules for this smart list."
          : "Customize metadata, artwork, sort order, and members.",
        symbol: isSmart ? "sparkles.rectangle.stack" : "rectangle.stack.badge.plus")

      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Name")
              .font(.tarven(.caption, emphasized: true))
              .foregroundStyle(.tarvenTextMuted)
            TextField("Collection name", text: $name)
              .textFieldStyle(.roundedBorder)
          }

          VStack(alignment: .leading, spacing: 4) {
            Text("Description")
              .font(.tarven(.caption, emphasized: true))
              .foregroundStyle(.tarvenTextMuted)
            TextField(
              "Optional description of this collection…", text: $overview, axis: .vertical
            )
            .lineLimit(2...4)
            .textFieldStyle(.roundedBorder)
          }

          HStack(spacing: 16) {
            Picker("Collection type", selection: $isSmart) {
              Text("Box set").tag(false)
              Text("Smart list").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: isSmart) { _, nowSmart in
              if nowSmart && sortMode == "custom" { sortMode = "release" }
            }

            Picker("Sort order", selection: $sortMode) {
              if !isSmart {
                Text("Custom order").tag("custom")
              }
              Text("Release date").tag("release")
              Text("Title").tag("title")
            }
            .frame(maxWidth: 220)
          }

          artworkEditorRow

          if isSmart {
            smartListRuleBuilder
          } else {
            standardItemPicker
          }

          if model.canManageMedia {
            Toggle("Shared Collection (visible to all profiles)", isOn: $isShared)
              .font(.tarven(.caption))
          }

          if let errorMessage {
            ErrorBanner(message: errorMessage, inline: true)
          }
        }
        .padding(24)
      }

      Divider()
      HStack(spacing: 10) {
        if collection != nil {
          Button("Delete collection", role: .destructive) { showingDeleteConfirmation = true }
            .disabled(isSaving || isUploadingArtwork)
        }
        Spacer()
        Button("Cancel") {
          clearPreselection()
          Task { await discardUnusedUploads() }
          dismiss()
        }
        .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
        .keyboardShortcut(.cancelAction)
        .disabled(isSaving || isUploadingArtwork)
        Button(isSaving ? "Saving…" : "Save") {
          Task { await save() }
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .keyboardShortcut(.defaultAction)
        .disabled(!isValid || isSaving || isUploadingArtwork)
      }
      .padding(16)
    }
    .tarvenSheetFrame(minWidth: 600, idealWidth: 780, minHeight: 480, idealHeight: 760)
    .background(TarvenBackdrop())
    .interactiveDismissDisabled(isSaving || isUploadingArtwork)
    .onAppear {
      applyPreselection()
    }
    .task {
      await loadCollectionDetails()
    }
    .onDisappear {
      clearPreselection()
    }
    .sheet(item: $cropTarget) { target in
      ArtworkCropSheet(
        image: target.image,
        ratio: target.kind == "poster" ? (2.0 / 3.0) : (16.0 / 9.0),
        roundPreview: false,
        initial: target.initialCrop,
        title: target.kind == "poster" ? "Adjust collection cover" : "Adjust collection backdrop",
        previewAccessibilityLabel: target.kind == "poster" ? "Cover preview" : "Backdrop preview",
        note: "Only the cropped region is sent to the server."
      ) { crop in
        if target.kind == "poster" {
          posterPreview = CropImage.render(target.image, crop: crop, maximumDimension: 512)
          posterUpload = (target.uploadId, target.data, crop)
          removePoster = false
        } else {
          backdropPreview = CropImage.render(target.image, crop: crop, maximumDimension: 1024)
          backdropUpload = (target.uploadId, target.data, crop)
          removeBackdrop = false
        }
        cropTarget = nil
      }
    }
    .confirmationDialog(
      "Delete \(collection?.name ?? "Collection")?",
      isPresented: $showingDeleteConfirmation,
      titleVisibility: .visible
    ) {
      Button("Delete collection", role: .destructive) { Task { await deleteCollection() } }
    } message: {
      Text("Only the collection is removed. Media and files remain untouched.")
    }
    .accessibilityIdentifier("collection-editor")
  }

  private var artworkEditorRow: some View {
    HStack(spacing: 18) {
      artworkSlot(
        title: "Cover (2:3)",
        kind: "poster",
        localImage: posterPreview,
        existingArtwork: removePoster ? nil : collection?.poster,
        width: 84,
        height: 126,
        canReset: posterUpload != nil || (collection?.poster != nil && !removePoster),
        onReset: {
          posterPreview = nil
          posterUpload = nil
          removePoster = collection?.poster != nil
        })

      artworkSlot(
        title: "Backdrop (16:9)",
        kind: "backdrop",
        localImage: backdropPreview,
        existingArtwork: removeBackdrop ? nil : collection?.backdrop,
        width: 224,
        height: 126,
        canReset: backdropUpload != nil || (collection?.backdrop != nil && !removeBackdrop),
        onReset: {
          backdropPreview = nil
          backdropUpload = nil
          removeBackdrop = collection?.backdrop != nil
        })

      Spacer()
    }
    .padding(12)
    .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: corners.artwork))
    .overlay {
      RoundedRectangle(cornerRadius: corners.artwork)
        .stroke(
          TarvenDesign.cardStroke(for: contrast),
          lineWidth: TarvenDesign.strokeWidth(for: contrast))
    }
  }

  private func artworkSlot(
    title: String,
    kind: String,
    localImage: NSImage?,
    existingArtwork: ArtworkSummary?,
    width: CGFloat,
    height: CGFloat,
    canReset: Bool,
    onReset: @escaping () -> Void
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.tarven(.caption, emphasized: true)).foregroundStyle(.tarvenTextMuted)
      HStack(spacing: 10) {
        Group {
          if let localImage {
            Image(nsImage: localImage).resizable().scaledToFill()
          } else {
            AuthenticatedArtwork(
              artwork: existingArtwork,
              symbol: kind == "poster" ? "rectangle.stack.fill" : "photo.fill",
              contentMode: .fill)
          }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: corners.control))
        .overlay {
          RoundedRectangle(cornerRadius: corners.control)
            .stroke(
              TarvenDesign.cardStroke(for: contrast),
              lineWidth: TarvenDesign.strokeWidth(for: contrast))
        }

        VStack(alignment: .leading, spacing: 6) {
          Button(isUploadingArtwork ? "Uploading…" : "Choose image…") { chooseArtwork(kind: kind) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isSaving || isUploadingArtwork)
          if canReset {
            Button("Use automatic", action: onReset)
              .buttonStyle(.bordered)
              .controlSize(.small)
              .disabled(isSaving || isUploadingArtwork)
          }
        }
      }
    }
  }

  private var standardItemPicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !members.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text("Selected members (\(members.count))")
              .font(.tarven(.caption, emphasized: true))
              .foregroundStyle(.tarvenTextMuted)
            Spacer()
            if sortMode != "custom" {
              Text("Sorted on server by \(sortMode == "title" ? "Title" : "Release Date")")
                .font(.tarven(.caption2))
                .foregroundStyle(.tarvenTextMuted)
            }
          }
          List {
            ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
              HStack(spacing: 8) {
                // The List moves a row dragged anywhere; the handle shows where to grab it.
                Image(systemName: "equal")
                  .foregroundStyle(.tarvenTextMuted)
                  .font(.system(size: 13, weight: .medium))
                  .help("Drag to move")
                Text(member.title)
                  .lineLimit(1)
                Spacer()
                Text(member.typeLabel)
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
                Button {
                  guard members.indices.contains(index) else { return }
                  members.remove(at: index)
                } label: {
                  Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.tarvenTextMuted)
                }
                .buttonStyle(.borderless)
                .help("Remove from collection")
                .accessibilityLabel("Remove from collection")
              }
              .accessibilityElement(children: .contain)
              .accessibilityAction(named: "Move up") { moveMember(index, by: -1) }
              .accessibilityAction(named: "Move down") { moveMember(index, by: 1) }
            }
            .onMove { from, to in
              members.move(fromOffsets: from, toOffset: to)
              sortMode = "custom"
            }
          }
          .listStyle(.inset)
          .scrollContentBackground(.hidden)
          .frame(height: min(CGFloat(members.count) * 34 + 16, 175))
          .clipShape(RoundedRectangle(cornerRadius: corners.control))
        }
      }

      HStack {
        Text("Library titles & seasons")
          .font(.tarven(.caption, emphasized: true))
          .foregroundStyle(.tarvenTextMuted)
        Spacer()
        TextField("Search library…", text: $searchQuery)
          .textFieldStyle(.roundedBorder)
          .frame(width: 240)
      }

      List {
        ForEach(filteredCatalogItems) { item in
          HStack(spacing: 8) {
            let selected = isSelected(mediaId: item.id, seasonNumber: nil)
            Button {
              toggleMember(
                CollectionMemberDraft(
                  mediaId: item.id, seasonNumber: nil, title: item.title, kind: item.kind))
            } label: {
              HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(selected ? Color.accentColor : .secondary)
                Text(item.title)
                Spacer()
                Text(item.kind.displayName)
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if item.kind == .series {
              Button {
                toggleSeriesExpansion(item)
              } label: {
                if loadingSeriesIds.contains(item.id) {
                  ProgressView().controlSize(.small)
                } else {
                  Image(
                    systemName: openSeriesIds.contains(item.id)
                      ? "chevron.down" : "chevron.right"
                  )
                  .foregroundStyle(.tarvenTextMuted)
                }
              }
              .buttonStyle(.borderless)
              .help("Choose seasons or individual episodes")
            }
          }

          if item.kind == .series, openSeriesIds.contains(item.id),
            let seasons = expandedSeries[item.id]
          {
            ForEach(seasons) { season in
              let seasonDraft = CollectionMemberDraft(
                mediaId: item.id,
                seasonNumber: season.number,
                title:
                  "\(item.title), \(season.number == 0 ? "Specials" : "Season \(season.number)")",
                kind: .series)
              let seasonSelected = isSelected(mediaId: item.id, seasonNumber: season.number)
              Button {
                toggleMember(seasonDraft)
              } label: {
                HStack {
                  Image(systemName: seasonSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(seasonSelected ? Color.accentColor : .secondary)
                  Text(season.number == 0 ? "Specials (season 0)" : "Season \(season.number)")
                    .font(.tarven(.callout, emphasized: true))
                  Spacer()
                  Text(TarvenCountText.format(season.episodes.count, singular: "episode"))
                    .font(.tarven(.caption))
                    .foregroundStyle(.tarvenTextMuted)
                }
                .padding(.leading, 22)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)

              ForEach(season.episodes) { episode in
                let epCode =
                  "S\(String(format: "%02d", episode.seasonNumber))E\(String(format: "%02d", episode.episodeNumber))"
                let epDraft = CollectionMemberDraft(
                  mediaId: episode.id,
                  seasonNumber: nil,
                  title: "\(item.title), \(epCode), \(episode.item.title)",
                  kind: .episode)
                let epSelected = isSelected(mediaId: episode.id, seasonNumber: nil)
                Button {
                  toggleMember(epDraft)
                } label: {
                  HStack {
                    Image(systemName: epSelected ? "checkmark.circle.fill" : "circle")
                      .foregroundStyle(epSelected ? Color.accentColor : .secondary)
                    Text("\(epCode), \(episode.item.title)")
                      .font(.tarven(.caption))
                      .foregroundStyle(.tarvenTextMuted)
                    Spacer()
                    Text("Episode")
                      .font(.tarven(.caption2))
                      .foregroundStyle(.tarvenTextMuted)
                  }
                  .padding(.leading, 42)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            }
          }
        }
      }
      .listStyle(.inset)
      .scrollContentBackground(.hidden)
      .frame(minHeight: 200)
      .clipShape(RoundedRectangle(cornerRadius: corners.control))
    }
  }

  private var filteredCatalogItems: [CatalogItemSummary] {
    let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    let candidates = model.catalogItems.filter { $0.kind == .movie || $0.kind == .series }
    if query.isEmpty { return candidates }
    return candidates.filter { $0.title.localizedCaseInsensitiveContains(query) }
  }

  private var smartListRuleBuilder: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Rules").font(.tarven(.headline))
        Spacer()
        Picker("Match", selection: $smartMatch) {
          Text("All rules (AND)").tag("all")
          Text("Any rule (OR)").tag("any")
        }
        .pickerStyle(.segmented)
        .frame(width: 220)
      }

      Form {
        Picker("Media type", selection: $smartKind) {
          Text("All titles").tag("all")
          Text("Movies only").tag("movies")
          Text("TV shows only").tag("series")
        }

        TextField("Genre (comma separated)", text: $smartGenre)

        HStack {
          TextField("Min year", text: $smartYearMin)
          TextField("Max year", text: $smartYearMax)
        }

        HStack {
          TextField("Min rating (0.0 - 10.0)", text: $smartRatingMin)
          Picker("Watched", selection: $smartWatched) {
            Text("Any").tag("any")
            Text("Unwatched").tag("unwatched")
            Text("Watched").tag("watched")
          }
        }

        HStack {
          Picker("Added within", selection: $smartDays) {
            Text("Anytime").tag("any")
            Text("Past 30 days").tag("30")
            Text("Past 90 days").tag("90")
            Text("Past 365 days").tag("365")
          }
          Toggle("Favorites only", isOn: $smartFavoritesOnly)
        }

        TextField("Search title query", text: $smartSearch)
      }
      .formStyle(.grouped)

      HStack {
        Image(systemName: "sparkles")
          .foregroundStyle(.tint)
        Text(previewMatchText)
          .font(.tarven(.callout))
          .foregroundStyle(.tarvenTextMuted)
      }
      .padding(.top, 4)
    }
  }

  private var previewMatchText: String {
    let count = SmartCollectionPreview.matchCount(model.catalogItems, rules: builtRules)
    let titles = count == 1 ? "1 title" : "\(count) titles"
    // The library list carries no ratings; the server applies Min Rating when the list is saved.
    guard builtRules.ratingMin != nil else { return "Matching \(titles) in your library" }
    return smartMatch == "any"
      ? "At least \(titles) match; Min Rating is checked when you save."
      : "Up to \(titles) match; Min Rating is checked when you save."
  }

  private var builtRules: SmartCollectionRules {
    let genresList = smartGenre.components(separatedBy: ",").map {
      $0.trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }
    return SmartCollectionRules(
      kind: smartKind == "all" ? nil : smartKind,
      genres: genresList.isEmpty ? nil : genresList,
      yearMin: Int(smartYearMin),
      yearMax: Int(smartYearMax),
      ratingMin: Double(smartRatingMin),
      ratingMax: nil,
      watched: smartWatched == "any" ? nil : smartWatched,
      addedWithinDays: Int(smartDays),
      favoritesOnly: smartFavoritesOnly ? true : nil,
      search: smartSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? nil : smartSearch.trimmingCharacters(in: .whitespacesAndNewlines),
      match: smartMatch
    )
  }

  private var builtRulesJson: String? {
    guard let data = try? JSONEncoder().encode(builtRules) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private var isValid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func isSelected(mediaId: UUID, seasonNumber: Int?) -> Bool {
    members.contains { $0.mediaId == mediaId && $0.seasonNumber == seasonNumber }
  }

  private func toggleMember(_ draft: CollectionMemberDraft) {
    if let index = members.firstIndex(where: { $0.id == draft.id }) {
      members.remove(at: index)
    } else {
      members.append(draft)
    }
  }

  private func moveMember(_ index: Int, by offset: Int) {
    let target = index + offset
    guard members.indices.contains(target) else { return }
    members.swapAt(index, target)
    sortMode = "custom"
  }

  private func toggleSeriesExpansion(_ item: CatalogItemSummary) {
    if openSeriesIds.contains(item.id) {
      openSeriesIds.remove(item.id)
      return
    }
    openSeriesIds.insert(item.id)
    guard expandedSeries[item.id] == nil, !loadingSeriesIds.contains(item.id) else { return }
    loadingSeriesIds.insert(item.id)
    Task {
      defer { loadingSeriesIds.remove(item.id) }
      if let detail = try? await model.catalogDetail(id: item.id) {
        expandedSeries[item.id] = detail.seasons
      }
    }
  }

  private func chooseArtwork(kind: String) {
    guard !isUploadingArtwork else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.jpeg, .png, .heic, .webP, .image]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    isUploadingArtwork = true
    Task {
      defer { isUploadingArtwork = false }
      do {
        let png = try EditorImageImport.png(url: url)
        guard let nsImage = NSImage(data: png) else { return }
        var uploadedId: UUID?
        if let collection, let profile = model.profile {
          let uploaded = try await APIClient(profile: profile).uploadCollectionEditorImage(
            id: collection.id, png: png)
          uploadedId = uploaded.id
          unusedUploadIds.append(uploaded.id)
        }
        cropTarget = CollectionCropTarget(
          kind: kind,
          image: nsImage,
          uploadId: uploadedId,
          data: png,
          initialCrop: kind == "poster" ? posterUpload?.crop : backdropUpload?.crop)
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  }

  private func applyPreselection() {
    guard collection == nil, let preselected = model.preselectedCollectionItem else { return }
    let season = model.preselectedCollectionSeasonNumber
    let title: String
    if let season {
      title = "\(preselected.title), \(season == 0 ? "Specials" : "Season \(season)")"
    } else {
      title = preselected.title
    }
    let draft = CollectionMemberDraft(
      mediaId: preselected.id, seasonNumber: season, title: title, kind: preselected.kind)
    if !members.contains(where: { $0.id == draft.id }) {
      members.append(draft)
    }
  }

  private func clearPreselection() {
    model.preselectedCollectionItem = nil
    model.preselectedCollectionSeasonNumber = nil
  }

  private func loadCollectionDetails() async {
    guard let collection else { return }
    guard let detail = try? await model.collectionDetail(id: collection.id) else { return }
    if overview.isEmpty, let fetchedOverview = detail.overview {
      overview = fetchedOverview
    }
    if sortMode == initialSortMode { sortMode = detail.sortMode }
    guard members.map(\.id) == initialMemberIds else { return }
    members = detail.members.map {
      CollectionMemberDraft(
        mediaId: $0.mediaId,
        seasonNumber: $0.seasonNumber,
        title: $0.title,
        kind: $0.kind)
    }
  }

  private func discardUnusedUploads() async {
    guard let collection, let profile = model.profile, !unusedUploadIds.isEmpty else { return }
    let client = APIClient(profile: profile)
    for uploadId in unusedUploadIds {
      try? await client.discardCollectionEditorImage(id: collection.id, uploadId: uploadId)
    }
    unusedUploadIds.removeAll()
  }

  private func save() async {
    isSaving = true
    defer { isSaving = false }
    do {
      let cleanedOverview = overview.trimmingCharacters(in: .whitespacesAndNewlines)
      let effectiveSort = isSmart && sortMode == "custom" ? "release" : sortMode
      _ = try await model.saveCollection(
        id: collection?.id,
        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
        mediaIds: [],
        isSmart: isSmart,
        isShared: isShared,
        rulesJson: isSmart ? builtRulesJson : nil,
        overview: cleanedOverview.isEmpty ? "" : cleanedOverview,
        sortMode: effectiveSort,
        members: isSmart ? nil : members.map(\.asInput),
        posterUpload: posterUpload,
        backdropUpload: backdropUpload,
        removePoster: removePoster,
        removeBackdrop: removeBackdrop
      )
      unusedUploadIds.removeAll()
      clearPreselection()
      dismiss()
    } catch { errorMessage = error.localizedDescription }
  }

  private func deleteCollection() async {
    guard let collection, !isSaving else { return }
    isSaving = true
    defer { isSaving = false }
    do {
      try await model.deleteCollection(id: collection.id)
      clearPreselection()
      dismiss()
    } catch { errorMessage = error.localizedDescription }
  }
}

struct MetadataReviewQueueSheet: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var reviews: [MetadataReviewSummary] = []
  @State private var errorMessage: String?
  @State private var manualReview: MetadataReviewSummary?
  @State private var hasLoaded = false
  @State private var busyReviewIDs: Set<UUID> = []
  /// The queue itself failed to load: no "Nothing to Review" then, and the banner offers Try Again.
  @State private var loadFailed = false

  var body: some View {
    TarvenSheet(
      title: "Review queue",
      subtitle: "Choose the right match for titles Tarven wasn't sure about.",
      symbol: "checklist",
      errorMessage: errorMessage,
      retry: loadRetry,
      onCancel: { dismiss() }
    ) {
      if !hasLoaded && !loadFailed {
        TarvenDelayedProgress()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityLabel("Loading review queue")
      } else if reviews.isEmpty {
        if !loadFailed {
          ContentUnavailableView(
            "Nothing to Review", systemImage: "checkmark.circle",
            description: Text("Items that need a decision will appear here.")
          )
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        List(reviews) { review in
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              VStack(alignment: .leading) {
                Text(review.title).font(.tarven(.headline))
                Text(review.reason).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              }
              Spacer()
              Text(review.state == .needsReview ? "Needs review" : "Resolved")
                .font(.tarven(.caption, emphasized: true))
            }
            ForEach(review.candidates.prefix(3)) { candidate in
              HStack {
                Text(candidate.title)
                Spacer()
                Text(candidate.year.map(String.init) ?? "").foregroundStyle(.tarvenTextMuted)
                Text("\(Int((candidate.confidence * 100).rounded()))% match")
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
                Button("Use match") { Task { await choose(review, candidate) } }
                  .disabled(review.state != .needsReview || busyReviewIDs.contains(review.id))
              }
            }
            Button("Search manually…") { manualReview = review }
              .disabled(review.state != .needsReview || busyReviewIDs.contains(review.id))
          }.padding(.vertical, 8)
        }
        .scrollContentBackground(.hidden)
      }
    }
    .tarvenSheetFrame(minWidth: 560, idealWidth: 720, minHeight: 440, idealHeight: 640)
    .task { await load() }
    .sheet(item: $manualReview) { review in
      MetadataMatchSheet(mediaId: review.mediaId, title: review.title) {
        await load()
      }
      .environmentObject(model)
    }
  }

  private var loadRetry: (() -> Void)? {
    guard loadFailed else { return nil }
    return { Task { await load() } }
  }

  private func load() async {
    do {
      reviews = try await model.metadataReviews()
      hasLoaded = true
      loadFailed = false
      errorMessage = nil
    } catch is CancellationError {
    } catch {
      loadFailed = true
      errorMessage = "Couldn't load the review queue. \(error.localizedDescription)"
    }
  }
  private func choose(_ review: MetadataReviewSummary, _ candidate: MetadataCandidateSummary) async
  {
    guard busyReviewIDs.insert(review.id).inserted else { return }
    defer { busyReviewIDs.remove(review.id) }
    do {
      _ = try await model.selectMetadataMatch(
        mediaId: review.mediaId,
        providerMediaId: candidate.providerMediaId,
        mediaType: candidate.mediaType)
      await load()
    } catch { errorMessage = error.localizedDescription }
  }
}

/// Counts the library titles a smart list's rules match, as far as this Mac knows: the library
/// list carries no ratings, so the rating rule is left to the server.
enum SmartCollectionPreview {
  static func matchCount(
    _ items: [CatalogItemSummary], rules: SmartCollectionRules, now: Date = Date()
  ) -> Int {
    items.filter { matches($0, rules: rules, now: now) }.count
  }

  static func matches(_ item: CatalogItemSummary, rules: SmartCollectionRules, now: Date) -> Bool {
    var matches: [Bool] = []
    if rules.kind == "movies" {
      matches.append(item.kind == .movie)
    } else if rules.kind == "series" {
      matches.append(item.kind == .series)
    }
    if let yMin = rules.yearMin, let itemYear = item.year { matches.append(itemYear >= yMin) }
    if let yMax = rules.yearMax, let itemYear = item.year { matches.append(itemYear <= yMax) }
    let targets = (rules.genres ?? []).map {
      $0.trimmingCharacters(in: .whitespaces).lowercased()
    }.filter { !$0.isEmpty }
    if !targets.isEmpty {
      matches.append(
        item.genres.contains { genre in targets.contains { genre.lowercased().contains($0) } })
    }
    if rules.watched == "watched" {
      matches.append(item.watchState == .completed)
    } else if rules.watched == "unwatched" {
      matches.append(item.watchState != .completed)
    }
    if rules.favoritesOnly == true { matches.append(item.isFavorite) }
    let search = rules.search?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !search.isEmpty { matches.append(item.title.localizedCaseInsensitiveContains(search)) }
    if let days = rules.addedWithinDays, let added = ServerDate.parse(item.addedAt) {
      matches.append(now.timeIntervalSince(added) <= Double(days) * 86_400)
    }
    if matches.isEmpty { return true }
    return rules.match == "any" ? matches.contains(true) : !matches.contains(false)
  }
}

private func sheetHeader(_ title: String, subtitle: String, symbol: String) -> some View {
  TarvenSheetHeader(title: title, subtitle: subtitle, symbol: symbol)
}
