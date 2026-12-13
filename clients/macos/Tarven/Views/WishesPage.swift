import AppKit
import SwiftUI

struct WishesPage: View {
  @Environment(\.tarvenAppearance) private var appearance
  @Environment(\.tarvenCorners) private var corners
  enum Filter: String, CaseIterable, Identifiable {
    case all = "All"
    case open = "Open"
    case fulfilled = "In library"
    case declined = "Declined"

    var id: String { rawValue }

    var wishState: WishState? {
      switch self {
      case .all: nil
      case .open: .open
      case .fulfilled: .fulfilled
      case .declined: .declined
      }
    }
  }

  @EnvironmentObject private var model: AppModel
  let onOpenMedia: (UUID) -> Void
  /// Cmd-F on this page focuses the wish search instead of switching to the library.
  var findRequestID: UUID?

  @State private var wishes: [WishSummary] = []
  @State private var filter: Filter = .open
  @State private var isLoading = false
  @State private var isLoadingMore = false
  @State private var hasMore = false
  @State private var providerEnabled = true
  @State private var bannerMessage: String?
  @State private var errorMessage: String?
  /// The list itself failed to load, so it is not shown as empty and the banner offers Try Again.
  @State private var loadFailed = false
  /// Counts list reloads; an answer for an older filter or reload is dropped.
  @State private var loadGeneration = 0
  @FocusState private var searchFocused: Bool
  /// A wish waiting for "Withdraw" or "Delete" to be confirmed.
  @State private var deletingWish: WishSummary?
  @State private var alreadyInLibraryConflict: WishAlreadyInLibraryProblem?

  // Search & request composer
  @State private var searchQuery = ""
  @State private var searchKindFilter: MediaKind? = nil
  @State private var wishNote = ""
  @State private var isSearching = false
  @State private var searchGeneration = 0
  @State private var searchResults: [WishSearchHit]?
  @State private var showManualForm = false
  @State private var manualKind: MediaKind = .movie
  @State private var manualTitle = ""
  @State private var manualYear = ""
  @State private var manualNote = ""
  @State private var submittingKey: String?
  @State private var busyWishIDs: Set<UUID> = []

  // Admin decline modal state
  @State private var decliningWish: WishSummary?
  @State private var declineNote = ""

  private static let pageSize = 30

  /// The search result whose Wish button asks for an optional note.
  @State private var notingHit: WishSearchHit?

  private let posterColumns = [
    GridItem(.adaptive(minimum: 158, maximum: 200), spacing: 18, alignment: .top)
  ]
  private let wishColumns = [
    GridItem(.adaptive(minimum: 210, maximum: 260), spacing: 20, alignment: .top)
  ]

  // Owner, 30.11.2026: "Wishes looks really bad". A wide search at the top, results and wishes as
  // posters like the rest of the library, and the note asked for only when wishing.
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: TarvenDesign.sectionSpacing) {
        headerSection
        composerSection
        feedbackSection
        listSection
      }
      .padding(TarvenDesign.pagePadding)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollClipDisabled()
    .tarvenOverlayScrollbars()
    .task {
      await WishNotificationCenter.shared.requestPermissionOnFirstVisitIfNeeded()
      await loadWishes(reset: true, markSeen: true)
    }
    .onChange(of: filter) { _, _ in
      // The old filter's list must not stay visible or receive "Load More" pages meanwhile.
      wishes = []
      hasMore = false
      Task { await loadWishes(reset: true, markSeen: false) }
    }
    .task(id: findRequestID) {
      guard findRequestID != nil else { return }
      searchFocused = false
      await Task.yield()
      guard !Task.isCancelled else { return }
      searchFocused = true
    }
    .sheet(item: $decliningWish) { wish in
      declineSheet(for: wish)
    }
    .confirmationDialog(
      "Remove the wish for \(deletingWish?.title ?? "this title")?",
      isPresented: Binding(get: { deletingWish != nil }, set: { if !$0 { deletingWish = nil } }),
      titleVisibility: .visible, presenting: deletingWish
    ) { wish in
      Button("Remove wish", role: .destructive) { Task { await deleteWish(wish.id) } }
    } message: { _ in
      Text("It disappears for everyone, together with its Me Too votes.")
    }
    .accessibilityIdentifier("wishes-page")
  }

  private var headerSection: some View {
    TarvenPageHeader(
      title: "Wishes",
      subtitle: "Wish for a movie or series. Tarven tells you when it's in the library.",
      count: wishes.count
    ) {
      Button {
        Task { await loadWishes(reset: true, markSeen: true) }
      } label: {
        Image(systemName: "arrow.clockwise")
      }
      .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
      .help("Refresh")
      .accessibilityLabel("Refresh")
      .disabled(isLoading)
    }
  }

  private var composerSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        wishSearchField
          .frame(maxWidth: 640)
        if isSearching { ProgressView().controlSize(.small) }
      }
      HStack(spacing: 10) {
        Picker("Type", selection: $searchKindFilter) {
          Text("Movies & series").tag(Optional<MediaKind>.none)
          Text("Movies").tag(Optional<MediaKind>.some(.movie))
          Text("Series").tag(Optional<MediaKind>.some(.series))
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .onChange(of: searchKindFilter) { _, _ in
          if searchResults != nil { Task { await runSearch() } }
        }
        Button {
          Task { await runSearch() }
        } label: {
          Text("Search")
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .fixedSize()
        .disabled(
          isSearching || searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        .accessibilityIdentifier("wishes-search-button")
        Spacer()
        if providerEnabled {
          Button(showManualForm ? "Hide" : "Not found? Add by title") {
            showManualForm.toggle()
          }
          .buttonStyle(.link)
          .fixedSize()
        }
      }

      if !providerEnabled || showManualForm {
        TarvenSurface(radius: TarvenDesign.compactRadius, padding: 16) {
          manualComposer
        }
      }

      if let searchResults {
        searchResultsView(searchResults)
      }
    }
  }

  private var wishSearchField: some View {
    TarvenSearchField(
      prompt: "Which movie or series would you like?",
      text: $searchQuery,
      focus: $searchFocused,
      identifier: "wishes-search-field"
    ) {
      Task { await runSearch() }
    }
  }

  private var manualComposer: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        providerEnabled
          ? "Add a wish by its title when search doesn't find it."
          : "Searching the movie database is off on this server. Add your wish by title and "
            + "optional year."
      )
      .font(.tarven(.callout))
      .foregroundStyle(.tarvenTextMuted)

      HStack(spacing: 10) {
        Picker("Kind", selection: $manualKind) {
          Text("Movie").tag(MediaKind.movie)
          Text("Series").tag(MediaKind.series)
        }
        .labelsHidden()
        .frame(width: 110)

        TextField("Title", text: $manualTitle)
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("wishes-manual-title")

        TextField("Year", text: $manualYear)
          .textFieldStyle(.roundedBorder)
          .frame(width: 84)
          .accessibilityIdentifier("wishes-manual-year")
      }

      HStack(spacing: 10) {
        TextField("A note for the family (optional)", text: $manualNote)
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("wishes-manual-note")

        Button("Add wish") {
          Task { await submitManualWish() }
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .disabled(
          submittingKey == "manual"
            || manualTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        .accessibilityIdentifier("wishes-manual-submit")
      }
    }
  }

  @ViewBuilder
  private func searchResultsView(_ results: [WishSearchHit]) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Results").font(.tarven(.title3, emphasized: true))
        Spacer()
        Button("Clear") { self.searchResults = nil }
          .buttonStyle(.plain)
          .foregroundStyle(.tarvenTextMuted)
      }
      if results.isEmpty {
        Text("Nothing found. Try another spelling, or add it by its title.")
          .font(.tarven(.callout))
          .foregroundStyle(.tarvenTextMuted)
      } else {
        LazyVGrid(columns: posterColumns, alignment: .leading, spacing: 22) {
          ForEach(results) { hit in
            searchResultCard(hit)
          }
        }
      }
    }
    .padding(.top, 6)
  }

  private func searchResultCard(_ hit: WishSearchHit) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      poster(hit.posterPath)
        .overlay(alignment: .topLeading) {
          if hit.alreadyInLibrary {
            badgePill("In library", tint: stateTint(.fulfilled))
              .background(Capsule().fill(.black.opacity(0.55)))
              .padding(8)
          } else if hit.alreadyWished {
            badgePill("Wished", tint: stateTint(.open))
              .background(Capsule().fill(.black.opacity(0.55)))
              .padding(8)
          }
        }
        .help(hit.overview ?? hit.title)
      VStack(alignment: .leading, spacing: 2) {
        Text(hit.title).font(.tarven(.headline)).lineLimit(2)
        Text(
          [hit.year.map(String.init), WishPresentation.kindLabel(hit.kind)].compactMap { $0 }
            .joined(separator: ", ")
        )
        .font(.tarven(.caption))
        .foregroundStyle(.tarvenTextMuted)
      }
      Group {
        if hit.alreadyInLibrary {
          if let mediaId = hit.existingMediaId {
            Button("Open") { onOpenMedia(mediaId) }
              .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          }
        } else if hit.alreadyWished, let existingId = hit.existingWishId {
          if hit.supportedByCaller {
            Label("You want it too", systemImage: "checkmark")
              .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
          } else {
            Button("Me too") {
              Task { await toggleSupport(wishID: existingId, supported: true) }
            }
            .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
            .disabled(busyWishIDs.contains(existingId))
          }
        } else {
          Button {
            wishNote = ""
            notingHit = hit
          } label: {
            Label("Wish", systemImage: "sparkles")
          }
          .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
          .disabled(submittingKey == hit.id)
          .popover(
            isPresented: Binding(
              get: { notingHit?.id == hit.id }, set: { if !$0 { notingHit = nil } }),
            arrowEdge: .bottom
          ) {
            wishPopover(hit)
          }
        }
      }
    }
  }

  /// Asks for the optional note only when wishing.
  private func wishPopover(_ hit: WishSearchHit) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Wish for “\(hit.title)”").font(.tarven(.headline))
      TextField("A note for the family (optional)", text: $wishNote)
        .textFieldStyle(.roundedBorder)
        .frame(width: 300)
        .onSubmit { wish(hit) }
      Text("For example the director's cut, or which season.")
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      HStack {
        Spacer()
        Button("Cancel") { notingHit = nil }
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .keyboardShortcut(.cancelAction)
        Button("Wish") { wish(hit) }
          .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
          .keyboardShortcut(.defaultAction)
      }
    }
    .padding(16)
  }

  private func wish(_ hit: WishSearchHit) {
    notingHit = nil
    Task { await submitSearchWish(hit) }
  }

  private func poster(_ path: String?) -> some View {
    Group {
      if let profile = model.profile {
        WishPosterThumbnail(
          posterPath: path, width: 342, profile: profile, cache: model.wishPosterCache)
      } else {
        RoundedRectangle(cornerRadius: TarvenDesign.smallRadius).fill(TarvenDesign.raisedSurface)
      }
    }
    .aspectRatio(2 / 3, contentMode: .fit)
    .frame(maxWidth: .infinity)
    .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
  }

  @ViewBuilder
  private var feedbackSection: some View {
    if let conflict = alreadyInLibraryConflict {
      HStack(spacing: 12) {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(.green)
        Text(conflict.message)
          .font(.tarven(.callout))
        Spacer()
        Button("Open \(conflict.title)") {
          onOpenMedia(conflict.mediaId)
          alreadyInLibraryConflict = nil
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle())
      }
      .padding(14)
      .background(
        Color.green.opacity(0.14),
        in: RoundedRectangle(cornerRadius: TarvenDesign.compactRadius, style: .continuous))
    }

    if let bannerMessage {
      Text(bannerMessage)
        .font(.tarven(.callout))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          Color.accentColor.opacity(0.14),
          in: RoundedRectangle(cornerRadius: TarvenDesign.compactRadius, style: .continuous))
    }

    if let errorMessage, !(loadFailed && wishes.isEmpty) {
      ErrorBanner(message: errorMessage, retry: loadRetry, retryDisabled: isLoading, inline: true)
    }
  }

  private var listSection: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(searchResults == nil ? "The family's wishes" : "Wishes")
          .font(.tarven(.title3, emphasized: true))
        Spacer()
        Picker("Show", selection: $filter) {
          ForEach(Filter.allCases) { item in
            Text(item.rawValue).tag(item)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
      }

      if isLoading && wishes.isEmpty {
        TarvenDelayedProgress()
          .frame(maxWidth: .infinity, minHeight: 160)
          .accessibilityLabel("Loading family wishes")
      } else if wishes.isEmpty {
        if loadFailed, let errorMessage {
          TarvenUnavailableView(
            title: "Couldn’t load wishes",
            systemImage: "exclamationmark.triangle",
            message: errorMessage,
            primaryAction: TarvenUnavailableAction(title: "Try again") {
              Task { await loadWishes(reset: true, markSeen: false) }
            },
            minHeight: 240)
        } else {
          TarvenUnavailableView(
            title: "No wishes here",
            systemImage: "sparkles",
            message: emptyListMessage,
            minHeight: 240)
        }
      } else {
        LazyVGrid(columns: wishColumns, alignment: .leading, spacing: 26) {
          ForEach(wishes) { wish in
            wishCard(wish)
          }
        }
        if hasMore {
          HStack {
            Spacer()
            Button {
              Task { await loadWishes(reset: false, markSeen: false) }
            } label: {
              if isLoadingMore {
                ProgressView().controlSize(.small)
              } else {
                Text("Load more")
              }
            }
            .buttonStyle(.bordered)
            .disabled(isLoadingMore)
          }
          .padding(.top, 4)
        }
      }
    }
  }

  private var emptyListMessage: String {
    switch filter {
    case .all, .open: "Search above for a movie or series you'd like to watch."
    case .fulfilled: "Wishes appear here once their title is in the library."
    case .declined: "No wishes have been declined."
    }
  }

  private var loadRetry: (() -> Void)? {
    guard loadFailed else { return nil }
    return { Task { await loadWishes(reset: true, markSeen: false) } }
  }

  private func wishCard(_ wish: WishSummary) -> some View {
    let callerId = model.profile?.user?.id
    let isOwner = callerId == wish.userId
    let isBusy = busyWishIDs.contains(wish.id)
    return VStack(alignment: .leading, spacing: 10) {
      poster(wish.posterPath)
        .overlay(alignment: .topLeading) {
          badgePill(WishPresentation.stateLabel(wish.state), tint: stateTint(wish.state))
            .padding(8)
        }
        .overlay(alignment: .bottomTrailing) {
          if !wish.supporters.isEmpty {
            Label("\(wish.supporters.count + 1)", systemImage: "person.2.fill")
              .font(.tarven(.caption, emphasized: true))
              .padding(.horizontal, 8).padding(.vertical, 4)
              .background(Capsule().fill(.black.opacity(0.55)))
              .foregroundStyle(.white)
              .padding(8)
              .help("\(wish.supporters.count + 1) want this")
          }
        }
        .help(wish.overview ?? wish.title)

      VStack(alignment: .leading, spacing: 3) {
        Text(wish.title).font(.tarven(.headline)).lineLimit(2)
        Text(
          [
            wish.year.map(String.init), WishPresentation.kindLabel(wish.kind), wish.ageRating,
          ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        )
        .font(.tarven(.caption))
        .foregroundStyle(.tarvenTextMuted)
        Text("Wished by \(wish.userName)")
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
        if let note = wish.note, !note.isEmpty {
          Text("“\(note)”")
            .font(.tarven(.callout))
            .foregroundStyle(.tarvenTextMuted)
            .lineLimit(2)
        }
        if let resolutionNote = wish.resolutionNote, !resolutionNote.isEmpty {
          Text(resolutionNote)
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .lineLimit(2)
        }
      }

      if model.isWishAdmin, wish.state == .open, !wish.suggestions.isEmpty {
        suggestionsStrip(wish)
      }

      HStack(spacing: 8) {
        if wish.state == .fulfilled, let mediaId = wish.fulfilledMediaItemId {
          Button("Watch") { onOpenMedia(mediaId) }
            .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        } else if wish.state == .open, wish.canSupport {
          Button {
            Task { await toggleSupport(wishID: wish.id, supported: !wish.supportedByCaller) }
          } label: {
            if wish.supportedByCaller {
              Label("Me too", systemImage: "checkmark")
            } else {
              Text("Me too")
            }
          }
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .help(
            wish.supportedByCaller
              ? "You want this too. Click to take it back."
              : "Tell the owner you want this too."
          )
          .disabled(isBusy)
        }
        Spacer(minLength: 0)
        if model.isWishAdmin || (wish.state == .open && isOwner) {
          Menu {
            if model.isWishAdmin {
              adminActions(for: wish, isBusy: isBusy)
            } else {
              Button("Withdraw…") { deletingWish = wish }
            }
          } label: {
            Image(systemName: "ellipsis.circle")
          }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .fixedSize()
          .disabled(isBusy)
          .accessibilityLabel("More for \(wish.title)")
        }
      }
    }
  }

  @ViewBuilder
  private func suggestionsStrip(_ wish: WishSummary) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Is this that wish?")
        .font(.tarven(.caption, emphasized: true))
        .foregroundStyle(.tarvenTextMuted)
      VStack(alignment: .leading, spacing: 6) {
        ForEach(wish.suggestions) { suggestion in
          Button {
            Task {
              await setWishState(
                wish.id, state: .fulfilled, resolutionNote: nil, mediaId: suggestion.mediaId)
            }
          } label: {
            Label(
              suggestion.year.map { "\(suggestion.title) (\($0))" } ?? suggestion.title,
              systemImage: "checkmark.circle"
            )
          }
          .buttonStyle(.bordered)
          .disabled(busyWishIDs.contains(wish.id))
        }
      }
    }
    .padding(10)
    .background(
      TarvenDesign.raisedSurface,
      in: RoundedRectangle(cornerRadius: TarvenDesign.smallRadius, style: .continuous))
  }

  @ViewBuilder
  private func adminActions(for wish: WishSummary, isBusy: Bool) -> some View {
    switch wish.state {
    case .open:
      Button("Mark as added") {
        Task { await setWishState(wish.id, state: .fulfilled, resolutionNote: nil, mediaId: nil) }
      }
      Button("Decline…") {
        declineNote = ""
        decliningWish = wish
      }
    case .fulfilled, .declined:
      Button("Reopen") {
        Task { await setWishState(wish.id, state: .open, resolutionNote: nil, mediaId: nil) }
      }
    }
    Divider()
    Button("Delete…", role: .destructive) { deletingWish = wish }
  }

  private func declineSheet(for wish: WishSummary) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Decline “\(wish.title)”?")
        .font(.tarven(.headline))
      TextField("Optional note explaining why", text: $declineNote)
        .textFieldStyle(.roundedBorder)
        .frame(width: 340)
      HStack(spacing: 10) {
        Spacer()
        Button("Cancel") { decliningWish = nil }
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .keyboardShortcut(.cancelAction)
        Button("Decline") {
          let note = declineNote.trimmingCharacters(in: .whitespacesAndNewlines)
          decliningWish = nil
          Task {
            await setWishState(
              wish.id,
              state: .declined,
              resolutionNote: note.isEmpty ? nil : note,
              mediaId: nil)
          }
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .keyboardShortcut(.defaultAction)
      }
    }
    .padding(22)
    .tarvenSheetFrame(minWidth: 380, idealWidth: 420, minHeight: 160, idealHeight: 190)
    .background(TarvenBackdrop())
  }

  /// The state's mark: a small dot, warm while waiting, the accent once it is in the library.
  private func stateTint(_ state: WishState) -> Color {
    switch state {
    case .open: Color(red: 217 / 255, green: 164 / 255, blue: 65 / 255)
    case .fulfilled:
      TarvenPalette(dark: true, accentColor: appearance.accent, increasedContrast: false)
        .color(.accentText)
    case .declined: .white.opacity(0.55)
    }
  }

  /// A label on artwork: always light text on the dark scrim, so it reads on any poster in either
  /// theme, with the state as a dot instead of coloured text.
  private func badgePill(_ text: String, tint: Color) -> some View {
    HStack(spacing: 6) {
      Circle().fill(tint).frame(width: 7, height: 7)
      Text(text)
    }
    .font(.tarven(.caption))
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .background(
      TarvenPalette.darkScrim.opacity(0.72),
      in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    )
    .foregroundStyle(.white)
  }

  // MARK: - Actions

  private func loadWishes(reset: Bool, markSeen: Bool) async {
    guard let profile = model.profile, model.supportsWishes else { return }
    if reset {
      // A newer reload or filter replaces any page still loading for the old list.
      loadGeneration += 1
      isLoading = true
      isLoadingMore = false
    } else {
      guard !isLoading else { return }
      isLoadingMore = true
    }
    let generation = loadGeneration
    let requestedFilter = filter
    let offset = reset ? 0 : wishes.count
    do {
      let response = try await APIClient(profile: profile).wishes(
        state: requestedFilter.wishState, offset: offset, limit: Self.pageSize)
      guard generation == loadGeneration, requestedFilter == filter else { return }
      isLoading = false
      isLoadingMore = false
      loadFailed = false
      providerEnabled = response.providerEnabled
      if reset {
        wishes = response.wishes
      } else {
        let existingIds = Set(wishes.map(\.id))
        wishes.append(contentsOf: response.wishes.filter { !existingIds.contains($0.id) })
      }
      hasMore = response.wishes.count >= Self.pageSize
      model.updateWishSummary(
        WishSummaryResponse(
          openCount: response.openCount,
          newlyFulfilledCount: response.newlyFulfilledCount))
      errorMessage = nil
      if markSeen, response.newlyFulfilledCount > 0 {
        if let updated = try? await APIClient(profile: profile).markWishesSeen() {
          model.updateWishSummary(updated)
        }
      }
    } catch {
      guard generation == loadGeneration, requestedFilter == filter else { return }
      isLoading = false
      isLoadingMore = false
      if reset { loadFailed = true }
      errorMessage = WishPresentation.describeError(error)
    }
  }

  private func runSearch() async {
    guard let profile = model.profile else { return }
    let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    searchGeneration += 1
    let generation = searchGeneration
    isSearching = true
    alreadyInLibraryConflict = nil
    errorMessage = nil
    defer { if generation == searchGeneration { isSearching = false } }
    do {
      let response = try await APIClient(profile: profile).wishSearch(
        query: trimmed, kind: searchKindFilter)
      guard generation == searchGeneration else { return }
      providerEnabled = response.providerEnabled
      searchResults = response.results
      if !response.providerEnabled {
        showManualForm = true
        if manualTitle.isEmpty { manualTitle = trimmed }
      }
    } catch let api as APIClientError where api.problemCode == "provider_disabled" {
      guard generation == searchGeneration else { return }
      providerEnabled = false
      showManualForm = true
      if manualTitle.isEmpty { manualTitle = trimmed }
      errorMessage = WishPresentation.describeError(api)
    } catch {
      guard generation == searchGeneration else { return }
      errorMessage = WishPresentation.describeError(error)
    }
  }

  private func submitSearchWish(_ hit: WishSearchHit) async {
    let trimmedNote = wishNote.trimmingCharacters(in: .whitespacesAndNewlines)
    await createWish(
      key: hit.id,
      payload: CreateWishRequest(
        kind: hit.kind,
        title: hit.title,
        year: hit.year,
        provider: hit.provider,
        providerMediaId: hit.providerMediaId,
        overview: hit.overview,
        posterPath: hit.posterPath,
        note: trimmedNote.isEmpty ? nil : trimmedNote))
  }

  private func submitManualWish() async {
    let trimmedTitle = manualTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedTitle.isEmpty else { return }
    let parsedYear = WishPresentation.parseYear(manualYear)
    if let yearError = parsedYear.error {
      errorMessage = yearError
      return
    }
    let trimmedNote = manualNote.trimmingCharacters(in: .whitespacesAndNewlines)
    let created = await createWish(
      key: "manual",
      payload: CreateWishRequest(
        kind: manualKind,
        title: trimmedTitle,
        year: parsedYear.year,
        provider: nil,
        providerMediaId: nil,
        overview: nil,
        posterPath: nil,
        note: trimmedNote.isEmpty ? nil : trimmedNote))
    if created {
      manualTitle = ""
      manualYear = ""
      manualNote = ""
    }
  }

  @discardableResult
  private func createWish(key: String, payload: CreateWishRequest) async -> Bool {
    guard let profile = model.profile else { return false }
    submittingKey = key
    errorMessage = nil
    alreadyInLibraryConflict = nil
    bannerMessage = nil
    defer { submittingKey = nil }
    do {
      let outcome = try await APIClient(profile: profile).createWish(payload)
      switch outcome {
      case .alreadyInLibrary(let conflict):
        alreadyInLibraryConflict = conflict
        return false
      case .created(let created):
        bannerMessage =
          created.mergedIntoExistingSupport
          ? "Added your Me Too support to “\(created.wish.title)”."
          : "Added “\(created.wish.title)” to Family Wishes."
        wishNote = ""
        searchResults = nil
        await loadWishes(reset: true, markSeen: false)
        return true
      }
    } catch {
      errorMessage = WishPresentation.describeError(error)
      return false
    }
  }

  private func toggleSupport(wishID: UUID, supported: Bool) async {
    guard let profile = model.profile else { return }
    busyWishIDs.insert(wishID)
    defer { busyWishIDs.remove(wishID) }
    do {
      let updated = try await APIClient(profile: profile).setWishSupport(
        id: wishID, supported: supported)
      replaceWish(updated)
      errorMessage = nil
      if let results = searchResults {
        searchResults = results.map { item in
          guard item.existingWishId == wishID else { return item }
          return WishSearchHit(
            provider: item.provider,
            providerMediaId: item.providerMediaId,
            kind: item.kind,
            title: item.title,
            year: item.year,
            overview: item.overview,
            posterPath: item.posterPath,
            posterUrl: item.posterUrl,
            alreadyInLibrary: item.alreadyInLibrary,
            existingMediaId: item.existingMediaId,
            alreadyWished: item.alreadyWished,
            existingWishId: item.existingWishId,
            supportedByCaller: updated.supportedByCaller)
        }
      }
    } catch {
      errorMessage = WishPresentation.describeError(error)
    }
  }

  private func setWishState(
    _ wishID: UUID, state: WishState, resolutionNote: String?, mediaId: UUID?
  ) async {
    guard let profile = model.profile else { return }
    busyWishIDs.insert(wishID)
    defer { busyWishIDs.remove(wishID) }
    do {
      let updated = try await APIClient(profile: profile).updateWishState(
        id: wishID, state: state, resolutionNote: resolutionNote, fulfilledMediaItemId: mediaId)
      replaceWish(updated)
      await model.refreshWishSummary(notify: false)
      errorMessage = nil
    } catch {
      errorMessage = WishPresentation.describeError(error)
    }
  }

  private func deleteWish(_ wishID: UUID) async {
    guard let profile = model.profile else { return }
    busyWishIDs.insert(wishID)
    defer { busyWishIDs.remove(wishID) }
    do {
      try await APIClient(profile: profile).deleteWish(id: wishID)
      wishes.removeAll { $0.id == wishID }
      await model.refreshWishSummary(notify: false)
      errorMessage = nil
    } catch {
      errorMessage = WishPresentation.describeError(error)
    }
  }

  private func replaceWish(_ updated: WishSummary) {
    if let target = filter.wishState, updated.state != target {
      wishes.removeAll { $0.id == updated.id }
      return
    }
    if let idx = wishes.firstIndex(where: { $0.id == updated.id }) {
      wishes[idx] = updated
    } else {
      wishes.insert(updated, at: 0)
    }
  }
}

struct WishPosterThumbnail: View {
  let posterPath: String?
  let width: Int
  let profile: StoredServerProfile
  let cache: WishPosterCache

  @State private var image: NSImage?

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: TarvenDesign.smallRadius, style: .continuous)
        .fill(TarvenDesign.raisedSurface)
      if let displayed = image
        ?? cache.cachedImage(posterPath: posterPath, width: width, profile: profile)
      {
        Image(nsImage: displayed)
          .resizable()
          .aspectRatio(contentMode: .fill)
      } else {
        Image(systemName: "film")
          .font(.tarven(.callout))
          .foregroundStyle(.tarvenTextMuted)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: TarvenDesign.smallRadius, style: .continuous))
    .task(id: posterPath) {
      image = await cache.image(posterPath: posterPath, width: width, profile: profile)
    }
  }
}
