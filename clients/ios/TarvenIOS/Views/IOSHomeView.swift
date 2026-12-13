import SwiftUI

/// Home follows the Mac layout: a full-bleed hero, then quiet section headers and
/// horizontal shelves. Focus moves only through the native focus engine.
struct IOSHomeView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  @StateObject private var actions = IOSLibraryActions()
  @State private var playback: IOSHomePlayback?
  @State private var launching = false
  @State private var detailItem: IOSHomeDetail?
  @State private var unavailable: IOSCatalogItem?
  @State private var monthlyWrapped: IOSWrappedLaunch?
  @State private var loadedRevision: UUID?
  @State private var failedHeroArtwork: IOSArtwork?
  @State private var containerWidth: CGFloat?
  /// The server returns at most this many items in Home's catalog shelves.
  private static let shelfLimit = 30
  private var margin: CGFloat { IOSDesign.margin(for: sizeClass) }

  private var familyWishesStrip: some View {
    let badge = model.wishBadgeCount
    let panelShape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    let iconShape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    return NavigationLink {
      IOSWishesView()
    } label: {
      HStack(spacing: 14) {
        if !dynamicTypeSize.isAccessibilitySize {
          ZStack {
            iconShape.fill(.tarvenWindow)
              .overlay { iconShape.strokeBorder(.tarvenLine, lineWidth: 1) }
              .frame(width: 44, height: 40)
            TarvenIcon("sparkles", size: 20)
              .foregroundStyle(.tarvenAccentText)
          }
          .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text("Family wishes").font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
          Text(
            badge > 0
              ? (model.isWishAdmin
                ? "\(badge) open or awaiting review"
                : "\(badge) new update\(badge == 1 ? "" : "s")")
              : "Request a movie or TV show."
          )
          .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        }
        Spacer()
        if badge > 0 {
          Text("\(badge)")
            .font(IOSType.captionEmphasis)
            .monospacedDigit()
            .foregroundStyle(.tarvenAccentText)
        }
        TarvenIcon("chevron.right", size: 16).foregroundStyle(.tarvenTextMuted)
          .accessibilityHidden(true)
      }
      .padding(14)
      .background(.tarvenField, in: panelShape)
      .overlay { panelShape.strokeBorder(.tarvenLine, lineWidth: 1) }
    }
    .buttonStyle(IOSContentButtonStyle())
    .frame(maxWidth: IOSLayoutMetrics.readableContentMaxWidth, alignment: .leading)
    .padding(.horizontal, margin)
    .accessibilityIdentifier("home-wishes")
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        if let home = model.home {
          if let hero = hero(home) {
            IOSHomeHero(
              item: model.overlay(hero), launching: launching, play: { play($0) },
              showsArtwork: showsHeroArtwork,
              artworkUnavailable: { failedHeroArtwork = hero.backdrop ?? hero.poster })
          } else {
            Text("Home").font(IOSType.hero).foregroundStyle(.tarvenText)
              .accessibilityAddTraits(.isHeader)
              .padding(.horizontal, margin).padding(.top, 12)
          }
          if model.supportsMonthlyWrapped, IOSWrapped.monthIsNew(),
            IOSWrapped.homeMonthlyWrappedReady(home: home)
          {
            IOSMonthlyWrappedButton { monthlyWrapped = $0 }
              .frame(maxWidth: IOSLayoutMetrics.readableContentMaxWidth, alignment: .leading)
              .padding(.horizontal, margin)
          }
          if model.supportsWishes { familyWishesStrip }
          // The Mac Home page's order, unless Settings › Interface › Customize Home changed it.
          ForEach(model.interface.shownRows) { row in homeRow(row, home: home) }
          if home.continueWatching.isEmpty && model.watchlistItems.isEmpty && home.favorites.isEmpty
            && home.recentlyAdded.isEmpty
          {
            let empty = IOSEmptyLibraryText(
              user: model.session?.user,
              managesStorage: IOSAdminPermissions(
                role: model.session?.user.role, accessMode: model.session?.user.accessMode
              ).storage)
            ContentUnavailableView(
              empty.title, systemImage: "film", description: Text(empty.message))
          }
        }
        if model.homeLoading && model.home == nil {
          ProgressView().frame(maxWidth: .infinity).padding(.top, 160)
        }
        if let error = model.homeError {
          VStack(spacing: 12) {
            IOSErrorText(message: error)
            Button("Try again") { Task { await model.loadHome() } }.buttonStyle(IOSButtonStyle())
          }
          .frame(maxWidth: .infinity)
          .padding(.horizontal, margin).padding(.top, model.home == nil ? 120 : 0)
        }
      }.padding(.bottom, 32)
    }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: { width in
      if width > 0 { containerWidth = width }
    }
    // Only real artwork extends under the status bar; the text feature uses native safe areas.
    .ignoresSafeArea(edges: showsHeroArtwork ? .top : [])
    .toolbar(.hidden, for: .navigationBar)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .task(id: model.libraryRefresh) {
      let revision = model.libraryRefresh
      let automatic = loadedRevision != nil && loadedRevision != revision
      loadedRevision = revision
      if automatic {
        await IOSAPIClient.withBackgroundRequests { await refreshHome() }
      } else {
        await refreshHome()
      }
      #if DEBUG
        if IOSShowcasePage.current == "detail", detailItem == nil, let home = model.home,
          let featured = hero(home)
        {
          detailItem = IOSHomeDetail(item: featured)
        }
      #endif
    }
    .modifier(IOSLibraryActionPresentation(actions: actions))
    .navigationDestination(item: $detailItem) { value in
      IOSDetailView(id: value.item.detailID, initial: value.item)
    }
    .fullScreenCover(
      item: $playback,
      onDismiss: {
        model.playerPresented = false
        Task { await model.loadHome() }
      },
      content: { request in
        if let connection = model.connection, let session = model.session {
          IOSPlayerView(makeController: {
            let controller = IOSPlaybackController(
              connection: connection, session: session, mediaID: request.target.id,
              title: request.title, outbox: model.environment.outbox,
              api: model.makeClient(connection: connection, session: session),
              runtime: model.environment.makePlaybackRuntime(),
              queue: request.queue,
              seriesID: request.target.kind == .episode ? request.target.parentId : nil,
              preferencesStore: model.environment.preferences,
              adaptiveStreaming: model.supportsAdaptiveStreaming,
              supportsSuggestions: model.supportsSuggestions,
              onClose: { playback = nil },
              onSessionFailure: { failure in
                guard model.session?.sessionId == session.sessionId else { return }
                model.handleSessionFailure(failure)
                playback = nil
              })
            controller.nowPlayingArtwork = request.target.poster
            return controller
          })
        }
      }
    )
    .fullScreenCover(item: $monthlyWrapped) { launch in
      IOSWrappedView(launch: launch).environmentObject(model)
    }
    .onChange(of: model.session?.sessionId) { _, _ in
      playback = nil
    }
    .onChange(of: featuredArtwork) { _, _ in failedHeroArtwork = nil }
    .onChange(of: model.libraryRefresh) { _, _ in failedHeroArtwork = nil }
    .onChange(of: model.remoteStopRequests) { _, _ in playback = nil }
    .onChange(of: model.suggestedPlaybackItem) { _, item in
      guard let item else { return }
      model.suggestedPlaybackItem = nil
      Task {
        // The player closes first, so it saves its progress, then the suggestion plays.
        if model.playerPresented { model.stopPlayer() }
        for _ in 0..<20 where model.playerPresented {
          try? await Task.sleep(for: .milliseconds(100))
        }
        play(item, viaPlan: true)
      }
    }
    .alert(
      "Not available",
      isPresented: Binding(get: { unavailable != nil }, set: { if !$0 { unavailable = nil } }),
      presenting: unavailable
    ) { item in
      Button("Show details") {
        detailItem = IOSHomeDetail(item: item)
        unavailable = nil
      }
      Button("OK", role: .cancel) { unavailable = nil }
    } message: { item in
      Text(
        "\(item.availabilityMessage ?? "This title can't be played right now.") Connect the drive on your server computer, then try again."
      )
    }
  }

  private func refreshHome() async {
    await model.loadHome()
    await model.preloadLibrary()
  }

  /// Continue Watching starts playback right away from the server's resume target.
  /// `viaPlan` plays a show from its plan (such as a suggestion): a show itself is
  /// not playable; its plan picks the episode.
  private func play(_ item: IOSCatalogItem, viaPlan: Bool = false) {
    // Offline titles stay reachable in Continue Watching; selecting one explains why. A show
    // started from a suggestion is not playable itself; its plan picks the episode.
    guard item.isPlayable || (viaPlan && item.kind == .series) else {
      unavailable = item
      return
    }
    guard !launching, playback == nil, let api = model.client else { return }
    launching = true
    let sessionID = model.session?.sessionId
    Task {
      defer { launching = false }
      do {
        let plan = try await api.playbackPlan(mediaID: item.id)
        guard model.session?.sessionId == sessionID, playback == nil else { return }
        guard let target = plan.target else {
          detailItem = IOSHomeDetail(item: item)
          return
        }
        guard target.isPlayable else {
          unavailable = target
          return
        }
        let series = target.parentTitle ?? item.parentTitle
        let title = target.episodeLabel.map { "\(series ?? target.title), \($0)" } ?? target.title
        model.playerPresented = true
        playback = IOSHomePlayback(target: target, queue: plan.queue, title: title)
      } catch {
        guard model.session?.sessionId == sessionID else { return }
        actions.error = error.localizedDescription
        model.handleSessionFailure(error)
      }
    }
  }

  private func hero(_ home: IOSHome) -> IOSCatalogItem? {
    let candidates =
      [home.recommendation].compactMap { $0 } + home.continueWatching
      + home.recentlyAdded
    return candidates.first(where: \.isPlayable) ?? candidates.first
  }

  private var featuredArtwork: IOSArtwork? {
    guard let home = model.home, let item = hero(home) else { return nil }
    return item.backdrop ?? item.poster
  }

  private var showsHeroArtwork: Bool {
    guard let featuredArtwork else { return false }
    return featuredArtwork != failedHeroArtwork
  }

  @ViewBuilder
  private func homeRow(_ row: IOSHomeRow, home: IOSHome) -> some View {
    let showWatched = model.interface.showWatchedInRows
    switch row {
    case .continueWatching:
      shelf(
        "Continue watching",
        items: IOSHomeFilter.recentlyContinued(
          home.continueWatching, months: model.interface.continueWatchingMonths),
        section: .continueWatching)
    case .becauseYouWatched:
      ForEach(home.becauseYouWatched ?? []) { rail in
        genreShelf(
          IOSHomeGenreRow(
            genre: "Because you watched \(rail.sourceTitle)",
            items: IOSHomeFilter.visible(rail.suggestions.map(\.item), showWatched: showWatched)))
      }
    case .watchlist:
      if model.supportsWatchlist && !model.watchlistItems.isEmpty {
        shelf("Watchlist", items: model.watchlistItems, section: .watchlist)
      }
    case .genres:
      ForEach(model.homeGenres) { row in
        genreShelf(
          IOSHomeGenreRow(
            genre: row.genre, items: IOSHomeFilter.visible(row.items, showWatched: showWatched)))
      }
    case .favorites:
      shelf(
        "Favorites", items: IOSHomeFilter.visible(home.favorites, showWatched: showWatched),
        section: .favorites)
    case .collections:
      if !home.collections.isEmpty { collections(home.collections) }
    case .recentlyAdded:
      shelf(
        "Recently added",
        items: IOSHomeFilter.visible(home.recentlyAdded, showWatched: showWatched),
        section: .recentlyAdded)
    }
  }

  /// Settings › Interface › Poster Size, on iPad only.
  private var posterWidth: CGFloat {
    let width = IOSDesign.posterWidth(for: sizeClass, typeSize: dynamicTypeSize)
    return sizeClass == .regular ? width * model.interface.posterSize.scale : width
  }

  @ViewBuilder
  private func shelf(_ title: String, items: [IOSCatalogItem], section: IOSBrowseSection)
    -> some View
  {
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        if section != .continueWatching, items.count >= Self.shelfLimit {
          IOSSectionHeader(
            title: title, count: nil, destination: IOSBrowseDestination(section: section))
        } else {
          IOSSectionHeader(title: title)
        }
        IOSShelf {
          ForEach(items) { original in
            let item = model.overlay(original)
            Group {
              if section == .continueWatching {
                Button {
                  play(item)
                } label: {
                  IOSContinueCard(item: item, availableWidth: containerWidth)
                }
              } else {
                NavigationLink {
                  IOSDetailView(id: item.detailID, initial: item)
                } label: {
                  IOSPosterLabel(item: item)
                    .frame(width: posterWidth)
                }
              }
            }
            .buttonStyle(IOSContentButtonStyle())
            .accessibilityIdentifier("home-\(section.rawValue)-\(item.id)")
            .contextMenu {
              if section == .continueWatching {
                Button("Show details", systemImage: "info.circle") {
                  detailItem = IOSHomeDetail(item: item)
                }
              }
              IOSMediaContextActions(
                item: item, actions: actions, continuation: section == .continueWatching)
            }
          }
        }
      }
    }
  }

  private func genreShelf(_ row: IOSHomeGenreRow) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      IOSSectionHeader(title: row.genre)
      IOSShelf {
        ForEach(row.items) { original in
          let item = model.overlay(original)
          NavigationLink {
            IOSDetailView(id: item.detailID, initial: item)
          } label: {
            IOSPosterLabel(item: item)
              .frame(width: posterWidth)
          }.buttonStyle(IOSContentButtonStyle())
            .accessibilityIdentifier("home-genre-\(row.genre)-\(item.id)")
            .contextMenu { IOSMediaContextActions(item: item, actions: actions) }
        }
      }
    }
  }

  private func collections(_ values: [IOSCollection]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      IOSSectionHeader(title: "Collections", count: nil, destination: IOSCollectionsView())
      IOSShelf {
        ForEach(values) { collection in
          NavigationLink {
            IOSCollectionView(collection: collection)
          } label: {
            IOSCollectionCard(collection: collection)
              .frame(width: posterWidth)
          }.buttonStyle(IOSContentButtonStyle()).accessibilityIdentifier(
            "collection-\(collection.id)")
        }
      }
    }
  }
}

/// The featured title across the top: its artwork to the screen edges, fading into the page,
/// with the title and one main action, like the Apple TV app on iPhone.
private struct IOSHomeHero: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @Environment(\.tarvenCorners) private var corners
  let item: IOSCatalogItem
  let launching: Bool
  let play: (IOSCatalogItem) -> Void
  let showsArtwork: Bool
  let artworkUnavailable: () -> Void

  private var heroHeight: CGFloat {
    IOSLayoutMetrics.heroBackdropHeight(
      isRegularWidth: sizeClass == .regular, isCompactHeight: verticalSizeClass == .compact,
      isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
  }

  private var heroMetadataParts: [String] {
    var parts: [String] = []
    if item.kind == .episode {
      parts.append("TV show")
      if let episode = item.episodeLabel { parts.append(episode) }
    } else {
      parts.append(item.kindLabel)
      if let year = item.year { parts.append(String(year)) }
    }
    if !item.genres.isEmpty {
      parts.append(item.genres.prefix(3).joined(separator: ", "))
    }
    return parts
  }

  @ViewBuilder
  var body: some View {
    if showsArtwork {
      artworkHero
    } else {
      compactFeature
    }
  }

  private var compactFeature: some View {
    let iconShape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    return VStack(alignment: .leading, spacing: 20) {
      Text("Home").font(IOSType.hero).foregroundStyle(.tarvenText)
        .accessibilityAddTraits(.isHeader)
      if dynamicTypeSize.isAccessibilitySize {
        featureText
      } else {
        HStack(alignment: .top, spacing: 16) {
          TarvenIcon(item.kind == .movie ? "film" : "tv", size: 24)
            .foregroundStyle(.tarvenTextMuted)
            .frame(width: 52, height: 64)
            .background(.tarvenField, in: iconShape)
            .overlay { iconShape.strokeBorder(.tarvenLine, lineWidth: 1) }
            .accessibilityHidden(true)
          featureText
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, IOSDesign.margin(for: sizeClass)).padding(.top, 12)
  }

  private var featureText: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(item.parentTitle ?? item.title).font(IOSType.section).foregroundStyle(.tarvenText)
        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
      IOSMetadataLine(parts: heroMetadataParts)
      if let unavailable = item.availabilityMessage {
        Label(unavailable, tarvenIcon: "exclamationmark.triangle.fill")
          .font(IOSType.captionEmphasis).foregroundStyle(.tarvenWarningText)
          .accessibilityIdentifier("home-hero-offline")
      }
      mainAction.padding(.top, 6)
    }
    .frame(maxWidth: 640, alignment: .leading)
  }

  private var artworkHero: some View {
    VStack(spacing: 10) {
      Spacer(minLength: verticalSizeClass == .compact ? 24 : 72)
      IOSMetadataLine(
        parts: (item.kind == .episode
          ? ["TV show", item.episodeLabel] : [item.kindLabel, item.year.map(String.init)])
          .compactMap { $0 }, onArtwork: true, alignment: .center)
      Text(item.parentTitle ?? item.title).font(IOSType.hero)
        .foregroundStyle(IOSPalette.heroText)
        .multilineTextAlignment(.center)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        .minimumScaleFactor(0.8)
        .fixedSize(horizontal: false, vertical: true)
      if !item.genres.isEmpty {
        Text(item.genres.prefix(3).joined(separator: ", ")).font(IOSType.caption)
          .foregroundStyle(IOSPalette.heroMetadata)
          .multilineTextAlignment(.center)
      }
      if let unavailable = item.availabilityMessage {
        Label(unavailable, tarvenIcon: "exclamationmark.triangle.fill")
          .font(IOSType.captionEmphasis)
          .foregroundStyle(IOSPalette(dark: true, accentColor: .fjordBlue).color(.warningText))
          .multilineTextAlignment(.center)
          .accessibilityIdentifier("home-hero-offline")
      }
      mainAction.padding(.top, 6)
    }
    .padding(.horizontal, IOSDesign.margin(for: sizeClass)).padding(.bottom, 18)
    .frame(maxWidth: IOSLayoutMetrics.readableContentMaxWidth)
    .frame(maxWidth: .infinity, minHeight: heroHeight, alignment: .bottom)
    .background {
      IOSHeroBackdrop(
        artwork: item.backdrop ?? item.poster,
        strengthenScrim: dynamicTypeSize.isAccessibilitySize,
        onUnavailable: artworkUnavailable)
    }
  }

  private var mainAction: some View {
    Group {
      if item.progressFraction != nil {
        Button {
          play(item)
        } label: {
          Label("Continue", tarvenIcon: "play.fill").frame(minWidth: 140)
        }.disabled(launching)
      } else {
        NavigationLink {
          IOSDetailView(id: item.detailID, initial: item)
        } label: {
          // The button itself is at least 180 points wide (with its padding), so it lines up
          // with the title beside the symbol instead of sitting inside a wider, centered frame.
          Label("Details", tarvenIcon: "info.circle").frame(minWidth: 140)
        }
      }
    }
    .buttonStyle(IOSButtonStyle(kind: .primary))
    .accessibilityIdentifier("home-hero")
  }
}

/// Wide artwork that fills the top of Home under a dark scrim that stays readable in light and dark
/// themes (DESIGN.md › Artwork).
struct IOSHeroBackdrop: View {
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  let artwork: IOSArtwork?
  var strengthenScrim = false
  var onUnavailable: (() -> Void)?
  var body: some View {
    GeometryReader { geometry in
      IOSArtworkView(artwork: artwork, width: 1280, symbol: nil, onUnavailable: onUnavailable)
        .frame(width: geometry.size.width, height: geometry.size.height)
        .overlay {
          LinearGradient(
            stops: strengthenScrim
              ? [
                .init(color: IOSPalette.darkScrim.opacity(0.6), location: 0),
                .init(color: IOSPalette.darkScrim.opacity(0.45), location: 0.3),
                .init(color: IOSPalette.darkScrim.opacity(0.86), location: 0.68),
                .init(color: IOSPalette.darkScrim.opacity(0.95), location: 1),
              ]
              : [
                .init(color: IOSPalette.darkScrim.opacity(0.4), location: 0),
                .init(color: .clear, location: 0.25),
                .init(color: .clear, location: 0.42),
                .init(color: IOSPalette.darkScrim.opacity(0.78), location: 0.75),
                .init(color: IOSPalette.darkScrim.opacity(0.94), location: 1),
              ],
            startPoint: .top, endPoint: .bottom)
        }
        .mask {
          if verticalSizeClass == .compact {
            LinearGradient(
              stops: [
                .init(color: .clear, location: 0),
                .init(color: .white, location: 0.08),
                .init(color: .white, location: 0.92),
                .init(color: .clear, location: 1),
              ],
              startPoint: .leading, endPoint: .trailing)
          } else {
            Color.white
          }
        }
    }
    .accessibilityHidden(true)
  }
}

/// A wide Continue watching card: artwork with progress, the title and what comes next below.
struct IOSContinueCard: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  let item: IOSCatalogItem
  var availableWidth: CGFloat? = nil

  private var cardWidth: CGFloat {
    IOSDesign.landscapeWidth(for: sizeClass, availableWidth: availableWidth)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    VStack(alignment: .leading, spacing: 6) {
      IOSArtworkView(
        artwork: item.backdrop ?? item.poster, width: 640, symbol: "play.rectangle",
        placeholderTitle: item.parentTitle ?? item.title
      )
      .frame(width: cardWidth, height: cardWidth * 9 / 16)
      .overlay(alignment: .bottomLeading) {
        if let fraction = item.progressFraction {
          IOSProgressBar(fraction: fraction).padding(.horizontal, 10).padding(.bottom, 10)
        }
      }
      .overlay(alignment: .topTrailing) {
        TarvenIcon("play.fill", size: 18)
          .foregroundStyle(.white)
          .frame(width: 40, height: 40)
          .background(IOSPalette.darkScrim.opacity(0.72), in: Circle())
          .padding(10)
          .accessibilityHidden(true)
      }
      .clipShape(shape)
      .overlay { shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }
      Text(item.parentTitle ?? item.title).font(IOSType.captionEmphasis)
        .foregroundStyle(.tarvenText)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
      Text(detail).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
    }
    .frame(width: cardWidth, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
  private var detail: String {
    if let message = item.availabilityMessage { return message }
    if let episode = item.episodeLabel { return "\(episode), \(item.title)" }
    return item.year.map(String.init) ?? item.kindLabel
  }
}

private struct IOSHomeDetail: Hashable {
  let item: IOSCatalogItem
  static func == (lhs: Self, rhs: Self) -> Bool { lhs.item.id == rhs.item.id }
  func hash(into hasher: inout Hasher) { hasher.combine(item.id) }
}

private struct IOSHomePlayback: Identifiable {
  let target: IOSCatalogItem
  let queue: [IOSCatalogItem]
  let title: String
  var id: UUID { target.id }
}
