import SwiftUI

/// Chooses a folder on the connected server when it runs on another computer, such as a Linux
/// server without a screen. Like the Finder (owner, 30.11.2026): the server's drives and places on
/// the left, the open folder's folders with how many videos each holds, a search in their names
/// and Enter a Path. It shows the server's folders, never this Mac's, and only reads their names.
struct ServerFolderPicker: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  /// The folder to open first, such as the one a storage location used to be in. When it
  /// can't be opened, its parent folders are tried, then the server's usual start.
  var startPath: String? = nil
  let onChoose: (String) -> Void
  @State private var listing: ServerFolderListing?
  @State private var errorMessage: String?
  @State private var isLoading = false
  @State private var drives: [ServerDrive] = []
  @State private var find = ""
  @State private var typedPath = ""

  var body: some View {
    VStack(spacing: 0) {
      header
      HStack(spacing: 0) {
        places
        Divider()
        VStack(spacing: 8) {
          TarvenSearchField(
            prompt: "Find in this folder", text: $find, identifier: "server-folder-find",
            compact: true
          )
          .padding(.horizontal, 12).padding(.top, 8)
          folders
        }
      }
      Divider()
      HStack(spacing: 8) {
        Text("Enter a path").font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
        TextField("/path/on/the/server", text: $typedPath)
          .textFieldStyle(.roundedBorder)
          .font(TarvenType.mono)
          .onSubmit { Task { await load(typedPath.trimmingCharacters(in: .whitespaces)) } }
          .accessibilityIdentifier("server-folder-path")
        Button("Go") { Task { await load(typedPath.trimmingCharacters(in: .whitespaces)) } }
          .disabled(typedPath.trimmingCharacters(in: .whitespaces).isEmpty || isLoading)
      }
      .padding(.horizontal, 16).padding(.vertical, 10)
      Divider()
      HStack {
        Text("Folders are listed from the server. Their media files are only read.")
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
        Spacer()
        Button("Cancel") { dismiss() }
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .keyboardShortcut(.cancelAction)
        Button(chooseTitle) {
          if let path = listing?.path {
            onChoose(path)
            dismiss()
          }
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .disabled(listing?.path == nil || isLoading)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("server-folder-choose")
      }
      .padding(16)
    }
    .tarvenSheetFrame(minWidth: 640, idealWidth: 780, minHeight: 460, idealHeight: 560)
    .background(TarvenBackdrop())
    .task {
      drives = await model.serverDrives()
      await openStart()
    }
  }

  /// The server's drives with their free space, then the usual places.
  private var places: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 2) {
        ForEach(drives, id: \.path) { drive in
          Button {
            Task { await load(drive.path) }
          } label: {
            VStack(alignment: .leading, spacing: 1) {
              Label(drive.name, systemImage: "externaldrive.fill").lineLimit(1)
              Text(
                "\(ByteCountFormatter.string(fromByteCount: drive.freeBytes, countStyle: .file)) free of \(ByteCountFormatter.string(fromByteCount: drive.totalBytes, countStyle: .file))"
              )
              .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .contentShape(Rectangle())
          }
          .buttonStyle(TarvenPressableButtonStyle())
          .disabled(isLoading)
          .accessibilityIdentifier("server-drive-\(drive.name)")
        }
        Button {
          Task { await load(nil) }
        } label: {
          Label("Places", systemImage: "folder")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(TarvenPressableButtonStyle())
        .disabled(isLoading)
      }
      .padding(8)
    }
    .frame(width: 200)
  }

  private var shownFolders: [ServerFolder] {
    let words = find.trimmingCharacters(in: .whitespaces)
    let all = listing?.folders ?? []
    return words.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(words) }
  }

  private var chooseTitle: String {
    guard let path = listing?.path else { return "Choose" }
    let name = URL(fileURLWithPath: path, isDirectory: true).lastPathComponent
    return name.isEmpty || name == "/" ? "Choose This Folder" : "Choose “\(name)”"
  }

  private var header: some View {
    HStack(spacing: 12) {
      Button {
        Task { await load(listing?.parent) }
      } label: {
        Image(systemName: "chevron.left")
          .frame(width: 24, height: 24)
      }
      .buttonStyle(TarvenPressableButtonStyle())
      .disabled(listing?.path == nil || isLoading)
      .accessibilityLabel("Up")
      .accessibilityIdentifier("server-folder-up")
      VStack(alignment: .leading, spacing: 2) {
        Text("Folders on \(model.profile?.name ?? "the Server")")
          .font(.tarven(.headline))
        Text(listing?.path ?? "Places")
          .font(TarvenType.mono)
          .foregroundStyle(.tarvenTextMuted)
          .lineLimit(1)
          .truncationMode(.middle)
          .textSelection(.enabled)
      }
      Spacer()
      if isLoading {
        ProgressView().controlSize(.small)
      }
    }
    .padding(16)
  }

  @ViewBuilder
  private var folders: some View {
    if let errorMessage {
      ErrorBanner(
        message: errorMessage, retry: { Task { await load(listing?.path) } },
        retryDisabled: isLoading, inline: true
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(24)
    } else if listing != nil, shownFolders.isEmpty {
      Text(find.isEmpty ? "No folders here." : "No folder here matches.")
        .foregroundStyle(.tarvenTextMuted)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(shownFolders, id: \.path) { folder in
            Button {
              Task { await load(folder.path) }
            } label: {
              HStack(spacing: 12) {
                Image(systemName: listing?.path == nil ? "externaldrive.fill" : "folder.fill")
                  .foregroundStyle(.tarvenTextMuted)
                  .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                  Text(folder.name)
                  if listing?.path == nil {
                    Text(folder.path)
                      .font(TarvenType.mono)
                      .foregroundStyle(.tarvenTextMuted)
                  }
                }
                Spacer()
                Text(folder.countText).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
                Image(systemName: "chevron.right")
                  .foregroundStyle(.tarvenTextMuted)
              }
              .padding(.horizontal, 16)
              .frame(minHeight: TarvenDesign.minimumControlSize)
              .contentShape(Rectangle())
            }
            .buttonStyle(TarvenPressableButtonStyle())
            .disabled(isLoading)
            .opacity(folder.readable == false ? 0.55 : 1)
            .accessibilityIdentifier("server-folder-\(folder.name)")
            Divider().padding(.leading, 50)
          }
        }
      }
    }
  }

  private func openStart() async {
    isLoading = true
    for candidate in ServerFolderStart.candidates(startPath) {
      if let found = try? await model.serverFolders(at: candidate) {
        listing = found
        typedPath = found.path ?? ""
        find = ""
        errorMessage = nil
        isLoading = false
        return
      }
    }
    isLoading = false
    await load(nil)
  }

  private func load(_ path: String?) async {
    isLoading = true
    defer { isLoading = false }
    do {
      listing = try await model.serverFolders(at: path)
      typedPath = listing?.path ?? ""
      find = ""
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

/// Where the folder browser opens: the given folder, then each folder above it, up to two
/// levels below the root (so "/mnt/media/Movies" tries itself, "/mnt/media" and "/mnt").
enum ServerFolderStart {
  static func candidates(_ path: String?) -> [String] {
    guard var current = path?.trimmingCharacters(in: .whitespacesAndNewlines),
      current.hasPrefix("/")
    else { return [] }
    while current.count > 1 && current.hasSuffix("/") { current.removeLast() }
    var result: [String] = []
    while current != "/" && !current.isEmpty {
      result.append(current)
      current = (current as NSString).deletingLastPathComponent
    }
    return result
  }
}
