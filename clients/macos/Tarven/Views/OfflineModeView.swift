import AppKit
import SwiftUI

/// Tarven without the server: the downloads on this Mac as a small library, and nothing that
/// needs the server (no settings, management, search or other profiles' titles).
struct OfflineModeView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    Group {
      switch model.offlineMode {
      case .open(let session):
        OfflineLibraryView(session: session)
      case .choosingProfile, nil:
        OfflineProfileChooser()
      }
    }
    .accessibilityIdentifier("offline-mode")
  }
}

/// A small tag that says the app shows only what is on this Mac.
struct OfflineBadge: View {
  var body: some View {
    Label("Offline", systemImage: "wifi.slash")
      .font(.tarven(.caption, emphasized: true))
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(.white.opacity(0.12), in: Capsule())
      .accessibilityLabel("Offline mode")
  }
}

// MARK: Profiles

/// Whose downloads to show. A PIN is checked on this Mac against the check value kept the last
/// time the profile opened with the server, so offline mode keeps profiles apart as before.
private struct OfflineProfileChooser: View {
  @EnvironmentObject private var model: AppModel
  @State private var choice: OfflineProfileCard?
  @State private var pin = ""
  @State private var error: String?
  @State private var verifying = false
  @FocusState private var pinFocused: Bool

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(spacing: 30) {
          OfflineBadge()
          if let choice {
            unlock(choice)
          } else {
            VStack(spacing: 8) {
              Text("Watch offline").font(TarvenType.size(40, emphasized: true))
              Text(
                "Tarven stopped looking for the server. Choose whose downloads to show; they play from this Mac."
              )
              .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(
                .center
              )
              .frame(maxWidth: 460)
            }
            profiles
          }
          Button("Connect to server") {
            guard !verifying else { return }
            verifying = true
            Task {
              defer { verifying = false }
              await model.leaveOfflineMode()
            }
          }
          .buttonStyle(.bordered)
          .disabled(verifying)
          .accessibilityIdentifier("offline-leave")
        }
        .padding(40)
        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
      }
      .scrollIndicators(.never)
    }
    .background { TarvenAmbientBackground() }
    .onExitCommand { if choice != nil { back() } }
  }

  private var profiles: some View {
    let choices = model.offlineProfileChoices
    return VStack(spacing: 18) {
      CenteredProfileLayout {
        ForEach(choices) { entry in
          Button {
            select(entry)
          } label: {
            VStack(spacing: 12) {
              TarvenProfileAvatar(
                id: entry.userId, name: entry.card?.name ?? "?", size: 112,
                pictureKey: entry.card?.pictureKey,
                pictureRevision: entry.card?.pictureRevision ?? 0
              )
              .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
              HStack(spacing: 5) {
                Text(entry.card?.name ?? "Profile").font(.tarven(.headline)).lineLimit(2)
                  .multilineTextAlignment(.center)
                if entry.card?.pinProtected == true {
                  Image(systemName: "lock.fill").font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tarvenTextMuted)
                }
              }
              Text(downloadCount(entry.userId)).font(.tarven(.caption)).foregroundStyle(
                .tarvenTextMuted)
            }
            .frame(width: CenteredProfileLayout.entryWidth)
            .contentShape(Rectangle())
          }
          .buttonStyle(TarvenCardButtonStyle())
          .disabled(entry.card == nil)
          .opacity(entry.card == nil ? 0.5 : 1)
          .help(
            entry.card == nil
              ? "Open this profile once while the server answers to use its downloads offline."
              : "Show the downloads of \(entry.card?.name ?? "this profile")"
          )
          .accessibilityIdentifier("offline-profile-\(entry.userId.uuidString)")
        }
      }
      if choices.contains(where: { $0.card == nil }) {
        Text(
          "Dimmed profiles haven’t been opened on this Mac since offline viewing was added. "
            + "Open them once while the server answers to use their downloads offline."
        )
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
        .frame(maxWidth: 460)
      }
    }
  }

  private func unlock(_ card: OfflineProfileCard) -> some View {
    VStack(spacing: 20) {
      Button(action: back) {
        TarvenProfileAvatar(
          id: card.userId, name: card.name, size: 112, pictureKey: card.pictureKey,
          pictureRevision: card.pictureRevision)
      }
      .buttonStyle(TarvenCardButtonStyle())
      .help("Choose another profile")
      .accessibilityLabel("Choose another profile")
      VStack(spacing: 6) {
        Text(card.name).font(.tarven(.title2, emphasized: true))
        Text("Enter your PIN").font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
      }
      TarvenPINEntry(
        pin: $pin, focus: $pinFocused, isBusy: verifying,
        fieldIdentifier: "offline-profile-pin", submitIdentifier: "offline-profile-unlock"
      ) { submit(card) }
      .tarvenGlass(in: Capsule())
      Group {
        if let until = model.offlinePINLockedUntil(for: card), until > Date() {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            if until > context.date {
              Text(
                "Too many wrong PINs. Try again in \(Int(until.timeIntervalSince(context.date).rounded(.up))) s."
              )
              .font(.tarven(.callout)).foregroundStyle(.orange)
            } else if let error {
              Text(error).font(.tarven(.callout)).foregroundStyle(.orange)
            }
          }
        } else if let error {
          Text(error).font(.tarven(.callout)).foregroundStyle(.orange)
        }
      }
      .frame(minHeight: 22)
    }
    .task(id: card.userId) {
      await Task.yield()
      pinFocused = true
    }
  }

  private func select(_ entry: OfflineProfileChoice) {
    guard !verifying, let card = entry.card else { return }
    error = nil
    pin = ""
    if card.pinProtected {
      choice = card
    } else {
      verifying = true
      Task {
        defer { verifying = false }
        _ = await model.openOfflineProfile(card, pin: "")
      }
    }
  }

  private func submit(_ card: OfflineProfileCard) {
    guard !pin.isEmpty, !verifying else { return }
    let entered = pin
    verifying = true
    Task {
      let ok = await model.openOfflineProfile(card, pin: entered)
      verifying = false
      if !ok {
        error = ProfilePIN.incorrect
        pin = ""
        pinFocused = true
      }
    }
  }

  private func back() {
    choice = nil
    pin = ""
    error = nil
  }

  private func downloadCount(_ user: UUID) -> String {
    let count = OfflineDownloads.shared.titles.filter { $0.userId == user }.count
    return count == 1 ? "1 download" : "\(count) downloads"
  }

}

// MARK: Library

/// One profile's downloads, arranged like a small version of the library: a large picture of
/// the title to continue, Continue Watching, movies and each series with its episodes.
private struct OfflineLibraryView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var downloads = OfflineDownloads.shared
  let session: OfflineSession
  @State private var detail: OfflineTitle?
  @State private var leaving = false

  private var layout: OfflineLibraryLayout { OfflineLibraryLayout(model.offlineModeTitles) }

  var body: some View {
    let layout = layout
    ScrollView {
      VStack(alignment: .leading, spacing: TarvenDesign.sectionSpacing) {
        if let featured = layout.featured {
          OfflineHero(title: featured) { detail = featured }
        }
        VStack(alignment: .leading, spacing: TarvenDesign.sectionSpacing) {
          if layout.featured == nil {
            ContentUnavailableView(
              "No Downloads", systemImage: "arrow.down.circle",
              description: Text(
                "This profile has no downloads on this Mac. Connect to the server to download titles."
              )
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 80)
          }
          if !layout.continueWatching.isEmpty {
            section("Continue watching", count: layout.continueWatching.count) {
              rail(layout.continueWatching, title: "Continue watching")
            }
          }
          if !layout.movies.isEmpty {
            section("Movies", count: layout.movies.count) {
              LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 154, maximum: 154), spacing: 20)],
                alignment: .leading, spacing: 24
              ) {
                ForEach(layout.movies) { title in
                  Button {
                    detail = title
                  } label: {
                    OfflinePosterCard(title: title)
                  }
                  .buttonStyle(TarvenCardButtonStyle())
                  .contextMenu { menu(title) }
                }
              }
            }
          }
          ForEach(layout.series) { series in
            section(series.title, count: series.episodes.count) {
              rail(series.episodes, title: series.title)
            }
          }
        }
        .padding(.horizontal, TarvenDesign.pagePadding)
        .padding(.bottom, TarvenDesign.pagePadding)
      }
    }
    .scrollIndicators(.never)
    .background(TarvenDesign.canvas)
    .overlay(alignment: .top) { topBar }
    .sheet(item: $detail) { title in
      OfflineTitleDetail(title: title).environmentObject(model)
    }
  }

  private var topBar: some View {
    HStack(spacing: 12) {
      OfflineBadge()
      Text("Only downloads on this Mac. Progress goes to the server when it answers again.")
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).lineLimit(1)
      Spacer(minLength: 12)
      Menu {
        if model.offlineProfileChoices.count > 1 {
          Button("Switch profile", systemImage: "person.2") { model.chooseOtherOfflineProfile() }
        }
        Button("Connect to server", systemImage: "arrow.clockwise") {
          Task { await model.leaveOfflineMode() }
        }
      } label: {
        HStack(spacing: 8) {
          TarvenProfileAvatar(
            id: session.userId, name: session.name, size: 26, pictureKey: session.pictureKey,
            pictureRevision: session.pictureRevision)
          Text(session.name).font(.tarven(.callout, emphasized: true))
        }
      }
      .menuStyle(.button)
      .buttonStyle(TarvenPressableButtonStyle())
      .fixedSize()
      .accessibilityIdentifier("offline-profile-menu")
      Button("Connect to server") {
        guard !leaving else { return }
        leaving = true
        Task {
          defer { leaving = false }
          await model.leaveOfflineMode()
        }
      }
      .buttonStyle(.bordered)
      .disabled(leaving)
      .accessibilityIdentifier("offline-leave")
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 10)
    .tarvenGlass(in: Capsule())
    .padding(.top, 12)
    .padding(.horizontal, 80)
  }

  private func section<Content: View>(
    _ title: String, count: Int, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      TarvenSectionHeading(title: title, count: count)
      content()
    }
  }

  private func rail(_ titles: [OfflineTitle], title: String) -> some View {
    TarvenHorizontalRail(cardWidth: 300, itemCount: titles.count, title: title) {
      ForEach(titles) { entry in
        Button {
          detail = entry
        } label: {
          OfflineLandscapeCard(title: entry)
        }
        .buttonStyle(TarvenCardButtonStyle())
        .contextMenu { menu(entry) }
      }
    }
  }

  @ViewBuilder private func menu(_ title: OfflineTitle) -> some View {
    Button(title.isInProgress ? "Resume" : "Play", systemImage: "play.fill") {
      model.playOffline(title)
    }
    Button("Details", systemImage: "info.circle") { detail = title }
  }
}

/// The large picture at the top: backdrop, title, description and Play.
private struct OfflineHero: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var downloads = OfflineDownloads.shared
  let title: OfflineTitle
  let showDetails: () -> Void

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Group {
        if let image = downloads.artwork(title, backdrop: true)
          ?? downloads.artwork(title, series: true) ?? downloads.artwork(title)
        {
          Image(nsImage: image).resizable().scaledToFill()
        } else {
          MediaArtworkPlaceholder(symbol: title.isEpisode ? "tv" : "film", symbolSize: 64)
        }
      }
      .frame(maxWidth: .infinity)
      .frame(height: 460)
      .clipped()
      .overlay {
        LinearGradient(
          colors: [.clear, TarvenDesign.canvas.opacity(0.65), TarvenDesign.canvas],
          startPoint: .center, endPoint: .bottom)
      }
      .overlay {
        LinearGradient(
          colors: [TarvenDesign.canvas.opacity(0.75), .clear], startPoint: .leading,
          endPoint: .center)
      }
      VStack(alignment: .leading, spacing: 10) {
        Text(title.isInProgress ? "Continue watching" : "Downloaded")
          .font(.tarven(.caption, emphasized: true)).foregroundStyle(.tarvenTextMuted).textCase(
            .uppercase)
        Text(title.isEpisode ? OfflineLibraryLayout.seriesName(title) : title.title)
          .font(TarvenDesign.heroTitle).lineLimit(2)
        Text(OfflineTitleText.meta(title)).font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
        if let overview = title.overview, !overview.isEmpty {
          Text(overview).font(.tarven(.callout)).lineLimit(3).frame(
            maxWidth: 560, alignment: .leading)
        }
        HStack(spacing: 12) {
          Button {
            model.playOffline(title)
          } label: {
            Label(title.isInProgress ? "Resume" : "Play", systemImage: "play.fill")
          }
          .buttonStyle(TarvenPrimaryActionButtonStyle())
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier("offline-hero-play")
          Button("Details", action: showDetails).buttonStyle(.bordered)
          if title.isInProgress {
            ProgressView(value: title.watchedShare).frame(width: 120).tint(.white)
          }
        }
        .padding(.top, 6)
      }
      .padding(.horizontal, TarvenDesign.pagePadding)
      .padding(.bottom, 24)
    }
  }
}

private struct OfflinePosterCard: View {
  @Environment(\.tarvenCorners) private var corners
  @ObservedObject private var downloads = OfflineDownloads.shared
  let title: OfflineTitle
  @State private var hovering = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenContrast) private var contrast

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      ZStack(alignment: .bottom) {
        if let image = downloads.artwork(title) {
          Image(nsImage: image).resizable().scaledToFill()
        } else {
          MediaArtworkPlaceholder(symbol: "film")
        }
        OfflineProgressBar(title: title)
      }
      .frame(width: 154, height: 231)
      .clipShape(RoundedRectangle(cornerRadius: corners.artwork, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
          .stroke(
            TarvenDesign.cardStroke(for: contrast, hovering: hovering),
            lineWidth: TarvenDesign.strokeWidth(for: contrast, hovering: hovering))
      }
      Text(title.title).font(.tarven(.headline)).lineLimit(1).frame(width: 154, alignment: .leading)
      Text(title.year.map(String.init) ?? "Movie").font(.tarven(.caption)).foregroundStyle(
        .tarvenTextMuted
      )
      .frame(width: 154, alignment: .leading)
    }
    .scaleEffect(hovering && !reduceMotion ? 1.035 : 1)
    .animation(
      reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.78), value: hovering
    )
    .onHover { hovering = $0 }
  }
}

private struct OfflineLandscapeCard: View {
  @Environment(\.tarvenCorners) private var corners
  @ObservedObject private var downloads = OfflineDownloads.shared
  let title: OfflineTitle
  @State private var hovering = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenContrast) private var contrast

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ZStack(alignment: .bottom) {
        if let image = downloads.artwork(title, backdrop: true)
          ?? downloads.artwork(title, series: true) ?? downloads.artwork(title)
        {
          Image(nsImage: image).resizable().scaledToFill()
        } else {
          MediaArtworkPlaceholder(symbol: title.isEpisode ? "tv" : "film")
        }
        OfflineProgressBar(title: title)
      }
      .frame(width: 300, height: 169)
      .clipShape(RoundedRectangle(cornerRadius: corners.artwork, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
          .stroke(
            TarvenDesign.cardStroke(for: contrast, hovering: hovering),
            lineWidth: TarvenDesign.strokeWidth(for: contrast, hovering: hovering))
      }
      if let label = title.episodeLabel {
        Text(label).font(.tarven(.caption, emphasized: true)).foregroundStyle(.tarvenTextMuted)
      }
      Text(title.title).font(.tarven(.headline)).lineLimit(1).frame(width: 300, alignment: .leading)
    }
    .scaleEffect(hovering && !reduceMotion ? 1.03 : 1)
    .animation(
      reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.78), value: hovering
    )
    .onHover { hovering = $0 }
  }
}

private struct OfflineProgressBar: View {
  let title: OfflineTitle

  var body: some View {
    if title.isInProgress {
      GeometryReader { geometry in
        VStack {
          Spacer()
          Capsule().fill(.black.opacity(0.42)).frame(height: 4)
            .overlay(alignment: .leading) {
              Capsule().fill(.white).frame(width: geometry.size.width * title.watchedShare)
            }
            .padding(8)
        }
      }
    } else if title.isCompleted {
      HStack {
        Spacer()
        VStack {
          Image(systemName: "checkmark.circle.fill").font(.tarven(.caption, emphasized: true))
            .padding(8).background(.black.opacity(0.44), in: Circle()).padding(8)
            .accessibilityLabel("Watched")
          Spacer()
        }
      }
    }
  }
}

/// A download's details: backdrop, description, Play and Remove.
private struct OfflineTitleDetail: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @ObservedObject private var downloads = OfflineDownloads.shared
  let title: OfflineTitle
  @State private var confirmingRemoval = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ZStack(alignment: .bottomLeading) {
        Group {
          if let image = downloads.artwork(title, backdrop: true)
            ?? downloads.artwork(title, series: true)
          {
            Image(nsImage: image).resizable().scaledToFill()
          } else {
            MediaArtworkPlaceholder(symbol: title.isEpisode ? "tv" : "film", symbolSize: 54)
          }
        }
        .frame(width: 620, height: 300)
        .clipped()
        .overlay {
          LinearGradient(
            colors: [.clear, TarvenDesign.canvas], startPoint: .center, endPoint: .bottom)
        }
        VStack(alignment: .leading, spacing: 4) {
          if title.isEpisode {
            Text(OfflineLibraryLayout.seriesName(title)).font(.tarven(.headline))
              .foregroundStyle(.tarvenTextMuted)
          }
          Text(title.title).font(.tarven(.title, emphasized: true)).lineLimit(2)
        }
        .padding(24)
      }
      VStack(alignment: .leading, spacing: 14) {
        Text(OfflineTitleText.meta(title)).font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
        if let overview = title.overview, !overview.isEmpty {
          ScrollView { Text(overview).frame(maxWidth: .infinity, alignment: .leading) }
            .frame(maxHeight: 140)
        }
        if let genres = title.genres, !genres.isEmpty {
          Text(genres.joined(separator: ", ")).font(.tarven(.caption)).foregroundStyle(
            .tarvenTextMuted)
        }
        HStack(spacing: 12) {
          Button {
            dismiss()
            model.playOffline(title)
          } label: {
            Label(title.isInProgress ? "Resume" : "Play", systemImage: "play.fill")
          }
          .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
          .keyboardShortcut(.defaultAction)
          Button("Remove download", role: .destructive) { confirmingRemoval = true }
            .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          Spacer()
          Button("Close") { dismiss() }
            .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
            .keyboardShortcut(.cancelAction)
        }
      }
      .padding(24)
    }
    .tarvenSheetFrame(minWidth: 520, idealWidth: 620, minHeight: 400, idealHeight: 520)
    .background(TarvenBackdrop())
    .confirmationDialog("Remove \(title.title)?", isPresented: $confirmingRemoval) {
      Button("Remove download", role: .destructive) {
        let profile = model.profile
        Task { await downloads.remove(title.id, profile: profile) }
        dismiss()
      }
    } message: {
      Text(OfflineTitleText.removalMessage(for: title, hasServerProfile: model.profile != nil))
    }
  }
}

enum OfflineTitleText {
  /// "2019, S1 E3, 1.2 GB, 40 % watched" for a download.
  static func meta(_ title: OfflineTitle) -> String {
    var parts: [String] = []
    if let label = title.episodeLabel { parts.append(label) }
    if let year = title.year { parts.append(String(year)) }
    if title.durationMilliseconds > 0 {
      let minutes = Int(title.durationMilliseconds / 60_000)
      parts.append(minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min")
    }
    parts.append(ByteCountFormatter.string(fromByteCount: title.bytes, countStyle: .file))
    if title.isCompleted {
      parts.append("Watched")
    } else if title.isInProgress {
      parts.append("\(Int(title.watchedShare * 100)) % watched")
    }
    if title.progressDirty { parts.append("Progress not yet on the server") }
    return parts.joined(separator: ", ")
  }

  static func removalMessage(for title: OfflineTitle, hasServerProfile: Bool) -> String {
    let base = "The copy on this Mac is deleted. The title stays on the server."
    guard title.progressDirty else { return base }
    if hasServerProfile {
      return "\(base) Tarven will try to sync your offline watch progress before removing it."
    }
    return
      "\(base) Offline watch progress has not been synced to the server yet and will be lost if you remove this download while offline."
  }
}
