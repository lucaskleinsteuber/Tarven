import SwiftUI
import UIKit

/// Downloads in Settings: titles kept on this device to watch without the server, and the ones
/// loading now.
struct IOSDownloadsView: View {
  @EnvironmentObject private var model: IOSAppModel
  @ObservedObject private var store: IOSOfflineStore
  @AppStorage(IOSRemoveWatchedDownloads.key) private var removeWatchedDownloads = false
  @AppStorage(IOSDownloadQualityPreference.key) private var downloadQuality =
    IOSDownloadQualityPreference.ask
  @State private var playing: IOSOfflineTitle?

  init(store: IOSOfflineStore) { self.store = store }

  private var profile: IOSOfflineSession? { model.currentOfflineSession }
  private var titles: [IOSOfflineTitle] {
    profile.map { store.titles(serverID: $0.serverID, profileID: $0.profileID) } ?? []
  }
  private var loading: [IOSOfflinePending] {
    profile.map { store.pending(serverID: $0.serverID, profileID: $0.profileID) } ?? []
  }

  var body: some View {
    List {
      Section {
        LabeledContent("Used on this \(IOSDesign.deviceName)") {
          Text(store.totalBytes.formatted(.byteCount(style: .file)))
        }
        LabeledContent("Free") {
          Text(store.availableBytes.formatted(.byteCount(style: .file)))
        }
      } footer: {
        Text(
          "Downloaded titles play when the server is asleep or out of reach, for example on a train. Progress goes back to the server when it answers again."
        )
      }
      if model.supportsConvertedDownloads {
        Section {
          Picker("Download quality", selection: $downloadQuality) {
            ForEach(IOSDownloadQualityPreference.choices, id: \.id) { Text($0.title).tag($0.id) }
          }.accessibilityIdentifier("settings-download-quality")
        } footer: {
          Text(
            "Original keeps the file itself. A smaller quality has the server convert a copy while it downloads, which saves space on this \(IOSDesign.deviceName); a title that is already small keeps its original."
          )
        }
      }
      Section {
        Toggle("Remove watched downloads", isOn: $removeWatchedDownloads)
          .accessibilityIdentifier("settings-remove-watched-downloads")
      } footer: {
        Text(
          "A download you watched to the end leaves this \(IOSDesign.deviceName) when the player closes. What you watched reaches the server first, so nothing is lost."
        )
      }
      if let error = store.errorMessage {
        Section {
          Label(error, tarvenIcon: "exclamationmark.triangle.fill")
            .foregroundStyle(.tarvenWarningText)
        }
      }
      if store.leftoverBytes > 0 {
        Section {
          Text(
            "\(store.leftoverBytes.formatted(.byteCount(style: .file))) of earlier downloads can no longer be played."
          )
          Button("Remove", role: .destructive) { store.removeLeftovers() }
        }
      }
      if !loading.isEmpty || !store.preparing.isEmpty {
        Section("Downloading") {
          ForEach(loading) { entry in
            IOSPendingDownloadRow(entry: entry, store: store)
          }
          if !store.preparing.isEmpty {
            HStack(spacing: 10) {
              ProgressView()
              Text("Preparing…").foregroundStyle(.tarvenTextMuted)
            }
          }
        }
      }
      if titles.isEmpty && loading.isEmpty && store.preparing.isEmpty {
        Section {
          ContentUnavailableView(
            "No downloads", systemImage: "arrow.down.circle",
            description: Text(
              "Choose Download in a movie’s or episode’s menu to keep it on this \(IOSDesign.deviceName)."
            )
          )
          .accessibilityIdentifier("downloads-empty")
        }
      } else {
        IOSOfflineSections(titles: titles, store: store) { playing = $0 }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle("Downloads")
    .accessibilityIdentifier("downloads-page")
    .iosOfflinePlayer(title: $playing, profile: profile, onClosed: model.offlinePlayerClosed)
  }
}

/// The offline mode: Tarven without the server, showing only the downloads on this device.
struct IOSOfflineModeView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @ObservedObject private var store: IOSOfflineStore
  @State private var asking: IOSOfflineProfileCard?
  @State private var pin = ""
  @State private var rejected = false
  @State private var playing: IOSOfflineTitle?

  init(store: IOSOfflineStore) { self.store = store }

  var body: some View {
    NavigationStack {
      Group {
        if case .open(let profile) = model.offlineMode {
          let titles = store.titles(serverID: profile.serverID, profileID: profile.profileID)
          List {
            if titles.isEmpty {
              ContentUnavailableView(
                "No downloads", systemImage: "arrow.down.circle",
                description: Text(
                  "There are no downloads for this profile. Connect to the server to download a title."
                ))
            } else {
              IOSOfflineSections(titles: titles, store: store) { playing = $0 }
            }
          }
          .scrollContentBackground(.hidden)
          .navigationTitle("Downloads")
          .toolbar {
            ToolbarItem(placement: .topBarLeading) {
              Button("Profiles") { model.chooseOfflineProfile() }
            }
          }
          .iosOfflinePlayer(title: $playing, profile: profile, onClosed: {})
        } else {
          profiles
        }
      }
      .background(IOSDesign.canvas.ignoresSafeArea())
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: 0) {
          Rectangle().fill(.tarvenLine).frame(height: 1)
          Button("Connect to the server") { model.leaveOfflineMode() }
            .buttonStyle(IOSButtonStyle(kind: .secondary, fullWidth: true))
            .padding(.horizontal, IOSDesign.margin(for: sizeClass))
            .padding(.top, 10).padding(.bottom, 8)
            .accessibilityIdentifier("offline-leave")
        }
        .background(IOSDesign.canvas.opacity(reduceTransparency ? 1 : 0.94))
      }
    }
    .accessibilityIdentifier("offline-mode")
  }

  private var profiles: some View {
    let cards = model.connection.map { store.offlineProfiles(serverID: $0.serverID) } ?? []
    return ScrollView {
      VStack(spacing: 24) {
        TarvenIcon("arrow.down.circle", size: 44)
          .foregroundStyle(.tarvenTextMuted)
          .accessibilityHidden(true)
        VStack(spacing: 8) {
          Text("Watch downloads").font(IOSType.pageTitle).foregroundStyle(.tarvenText)
          Text(
            "Choose whose downloads to watch. Everything plays from this \(IOSDesign.deviceName)."
          )
          .font(IOSType.body).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 420)
        if cards.isEmpty {
          Text(
            "Open your profile once while the server answers, then its downloads open here too."
          )
          .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
          .frame(maxWidth: 420)
        }
        // Centered rows like "Who's watching?" (a lone profile sat at the left edge).
        IOSProfileRows(minimumColumnWidth: dynamicTypeSize.isAccessibilitySize ? 260 : 140) {
          ForEach(cards) { card in
            Button {
              if card.pinProtected {
                pin = ""
                asking = card
              } else {
                _ = model.openOffline(card, pin: "")
              }
            } label: {
              // The same entry as "Who's watching?"; it fills its place in the row, so a lone
              // profile is centered too.
              VStack(spacing: 10) {
                IOSProfilePicture(
                  id: card.profileID, name: card.name, size: 96, pictureKey: card.pictureKey,
                  pictureRevision: card.pictureRevision
                )
                HStack(spacing: 4) {
                  Text(card.name)
                    .font(IOSType.bodyEmphasis)
                    .foregroundStyle(.tarvenText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.center)
                  if card.pinProtected {
                    TarvenIcon("lock.fill", size: 13)
                      .foregroundStyle(.tarvenTextMuted)
                      .accessibilityHidden(true)
                  }
                }
              }
              .frame(maxWidth: .infinity)
            }
            .buttonStyle(IOSContentButtonStyle())
            .accessibilityLabel(card.name)
            .accessibilityValue(card.pinProtected ? "PIN protected" : "")
            .accessibilityIdentifier("offline-profile-\(card.profileID)")
          }
        }
      }
      .padding(IOSDesign.margin(for: sizeClass)).padding(.vertical, 32)
      .frame(maxWidth: .infinity)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .alert(
      asking.map { "PIN for \($0.name)" } ?? "PIN",
      isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })
    ) {
      SecureField("PIN", text: $pin).keyboardType(.numberPad)
      Button("Open") {
        if let card = asking, !model.openOffline(card, pin: pin) { rejected = true }
        asking = nil
      }
      .keyboardShortcut(.defaultAction)
      Button("Cancel", role: .cancel) { asking = nil }
    }
    .alert(model.offlinePinLock.message() ?? IOSProfilePIN.incorrect, isPresented: $rejected) {
      Button("OK") {}
    }
  }
}

/// A profile's downloads: Continue Watching, movies and series with their episodes.
private struct IOSOfflineSections: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let titles: [IOSOfflineTitle]
  @ObservedObject var store: IOSOfflineStore
  let play: (IOSOfflineTitle) -> Void

  var body: some View {
    let layout = IOSOfflineLayout(titles)
    if !layout.continueWatching.isEmpty {
      Section("Continue watching") {
        ForEach(layout.continueWatching) { row($0, series: true) }
      }
    }
    if !layout.movies.isEmpty {
      Section("Movies") {
        ForEach(layout.movies) { row($0) }
          .onDelete { offsets in offsets.map { layout.movies[$0].id }.forEach(store.remove) }
      }
    }
    ForEach(layout.series) { series in
      Section(series.title) {
        ForEach(series.episodes) { row($0) }
          .onDelete { offsets in offsets.map { series.episodes[$0].id }.forEach(store.remove) }
      }
    }
  }

  private func row(_ title: IOSOfflineTitle, series: Bool = false) -> some View {
    Button {
      play(title)
    } label: {
      HStack(spacing: 12) {
        if !dynamicTypeSize.isAccessibilitySize {
          IOSOfflinePicture(
            url: store.pictureURL(title, series: series && title.isEpisode)
              ?? store.pictureURL(title))
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(series && title.isEpisode ? title.playerTitle : episodeName(title))
            .font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
          Text(details(title)).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
          if title.isInProgress {
            IOSProgressBar(fraction: title.watchedShare, onArtwork: false).frame(width: 80)
          }
        }
        Spacer(minLength: 0)
        TarvenIcon("play.circle.fill", size: 24).foregroundStyle(.tarvenAccentText)
          .accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(IOSContentButtonStyle())
    .contextMenu {
      Button("Remove download", systemImage: "trash", role: .destructive) {
        store.remove(title.id)
      }
    }
    .accessibilityIdentifier("offline-title-\(title.id)")
  }

  private func episodeName(_ title: IOSOfflineTitle) -> String {
    guard let label = title.episodeLabel else { return title.title }
    return "\(label), \(title.title)"
  }

  private func details(_ title: IOSOfflineTitle) -> String {
    var parts: [String] = []
    if !title.isEpisode, let year = title.year { parts.append(String(year)) }
    if let quality = title.quality { parts.append(quality) }
    parts.append(title.bytes.formatted(.byteCount(style: .file)))
    if title.isCompleted { parts.append("Watched") }
    if title.progressDirty { parts.append("Progress not yet on the server") }
    return parts.joined(separator: ", ")
  }
}

private struct IOSPendingDownloadRow: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let entry: IOSOfflinePending
  @ObservedObject var store: IOSOfflineStore

  var body: some View {
    let title = entry.title.subtitle.map { "\(entry.title.title), \($0)" } ?? entry.title.title
    VStack(alignment: .leading, spacing: 6) {
      if dynamicTypeSize.isAccessibilitySize {
        Text(title).font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
        if entry.state == .downloading {
          Text("\(Int(entry.share * 100))%").font(IOSType.caption).monospacedDigit()
            .foregroundStyle(.tarvenTextMuted)
        }
      } else {
        HStack {
          Text(title).font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText).lineLimit(1)
          Spacer()
          if entry.state == .downloading {
            Text("\(Int(entry.share * 100))%").font(IOSType.caption).monospacedDigit()
              .foregroundStyle(.tarvenTextMuted)
          }
        }
      }
      if entry.state == .downloading {
        ProgressView(value: entry.share)
        Text(
          entry.converted.map { converted in
            "\(converted.quality), \(entry.receivedBytes.formatted(.byteCount(style: .file))) of about \(entry.title.bytes.formatted(.byteCount(style: .file))), converted by the server"
          }
            ?? "\(entry.receivedBytes.formatted(.byteCount(style: .file))) of \(entry.title.bytes.formatted(.byteCount(style: .file)))"
        )
        .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
      } else if entry.state == .waiting {
        Text("Starts when the download before it is done").font(IOSType.caption)
          .foregroundStyle(.tarvenTextMuted)
      } else {
        Label(entry.message ?? "The download stopped.", tarvenIcon: "exclamationmark.circle")
          .font(IOSType.caption).foregroundStyle(.tarvenWarningText)
        Button("Try again") { model.retryDownload(entry.id) }
          .buttonStyle(IOSPlainButtonStyle())
          .frame(minHeight: 44)
      }
    }
    .padding(.vertical, 2)
    .swipeActions {
      Button("Cancel", role: .destructive) { store.cancel(entry.id) }
    }
  }
}

/// A download's poster from this device, or a placeholder.
private struct IOSOfflinePicture: View {
  @Environment(\.tarvenCorners) private var corners
  let url: URL?

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    Group {
      if let url, let image = UIImage(contentsOfFile: url.path) {
        Image(uiImage: image).resizable().scaledToFill()
      } else {
        ZStack {
          Color.clear.background(.tarvenField)
          TarvenIcon("film", size: 20).foregroundStyle(.tarvenTextMuted)
        }
      }
    }
    .frame(width: 52, height: 78)
    .clipShape(shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .accessibilityHidden(true)
  }
}

/// Download, its progress, Try again or Remove download for one movie or episode.
struct IOSDownloadMenuItems: View {
  @EnvironmentObject private var model: IOSAppModel
  @ObservedObject private var store: IOSOfflineStore
  let item: IOSCatalogItem

  init(item: IOSCatalogItem, store: IOSOfflineStore) {
    self.item = item
    self.store = store
  }

  var body: some View {
    if item.kind == .movie || item.kind == .episode {
      if let entry = store.pending(item.id) {
        if entry.state == .failed {
          Button("Try download again", systemImage: "arrow.clockwise") {
            model.retryDownload(item.id)
          }
        }
        Button(
          entry.state == .downloading
            ? "Cancel download (\(Int(entry.share * 100))%)"
            : entry.state == .waiting ? "Cancel waiting download" : "Cancel download",
          systemImage: "xmark.circle"
        ) { store.cancel(item.id) }
      } else if store.preparing.contains(item.id) {
        Button("Preparing download…", systemImage: "arrow.down.circle") {}.disabled(true)
      } else if store.title(item.id) != nil {
        Button("Remove download", systemImage: "trash", role: .destructive) {
          store.remove(item.id)
        }
      } else {
        Button("Download", systemImage: "arrow.down.circle") { model.download(item) }
          .disabled(!IOSOfflineRules.canDownload(item))
      }
    }
  }
}

extension View {
  /// Plays a download full screen with the normal player.
  func iosOfflinePlayer(
    title: Binding<IOSOfflineTitle?>, profile: IOSOfflineSession?,
    onClosed: @escaping @MainActor () -> Void
  ) -> some View {
    modifier(IOSOfflinePlayerModifier(title: title, profile: profile, onClosed: onClosed))
  }
}

private struct IOSOfflinePlayerModifier: ViewModifier {
  @EnvironmentObject private var model: IOSAppModel
  @Binding var title: IOSOfflineTitle?
  let profile: IOSOfflineSession?
  let onClosed: @MainActor () -> Void

  func body(content: Content) -> some View {
    content.fullScreenCover(item: $title, onDismiss: onClosed) { title in
      if let profile, let connection = model.connection {
        IOSPlayerView(makeController: {
          model.offlinePlayback(title: title, profile: profile, connection: connection)
            .controller(
              title: title, connection: connection, preferences: model.environment.preferences,
              onClose: { self.title = nil })
        })
      }
    }
  }
}
