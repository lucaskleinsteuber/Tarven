import AppKit
import SwiftUI

struct StorageLocationDraft: Identifiable, Equatable, Sendable {
  let id = UUID()
  let path: String
  var libraryName: String = ""
  var kind: LibraryKind = .automatic

  var suggestedName: String {
    let value = URL(fileURLWithPath: path, isDirectory: true).lastPathComponent
    return value.isEmpty ? URL(fileURLWithPath: path, isDirectory: true).path : value
  }

  var resolvedName: String? {
    let value = libraryName.trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }
}

struct OperatingModeView: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @Environment(\.tarvenContrast) private var contrast

  var body: some View {
    ScrollView {
      VStack(spacing: 26) {
        Spacer(minLength: 24)
        Image(systemName: "play.rectangle.on.rectangle.fill")
          .font(.system(size: 58, weight: .medium))
          .symbolRenderingMode(.hierarchical)
        VStack(spacing: 8) {
          Text("Welcome to Tarven").font(TarvenType.size(34, emphasized: true))
          Text("Choose where your private media server should run.")
            .foregroundStyle(.tarvenTextMuted)
        }

        VStack(spacing: 14) {
          Button {
            Task { await model.selectHostMode() }
          } label: {
            setupChoice(
              title: "Set up this Mac",
              detail: "Recommended, Tarven starts and stops the server for you.",
              symbol: "macstudio.fill",
              primary: true)
          }
          .buttonStyle(TarvenPressableButtonStyle())
          .disabled(model.isWorking)
          .accessibilityIdentifier("choose-host")

          Button {
            model.selectClientMode()
          } label: {
            setupChoice(
              title: "Connect to an existing server",
              detail: "For a server you run separately on another Mac or computer.",
              symbol: "network",
              primary: false)
          }
          .buttonStyle(TarvenPressableButtonStyle())
          .disabled(model.isWorking)
          .accessibilityIdentifier("choose-client")
        }
        .frame(maxWidth: 560)
        Spacer(minLength: 24)
      }
      .padding(40)
      .frame(maxWidth: .infinity, minHeight: 520)
    }
    .scrollIndicators(.hidden)
    .background(TarvenBackdrop())
  }

  private func setupChoice(
    title: String,
    detail: String,
    symbol: String,
    primary: Bool
  ) -> some View {
    HStack(spacing: 16) {
      Image(systemName: symbol)
        .font(.system(size: 23, weight: .medium))
        .symbolRenderingMode(.hierarchical)
        .frame(width: 44, height: 44)
        .background(
          primary ? Color.white.opacity(0.94) : TarvenDesign.raisedSurface,
          in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
        )
        .foregroundStyle(primary ? Color.black : Color.primary)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.tarven(.headline))
        Text(detail)
          .font(.tarven(.callout))
          .foregroundStyle(.tarvenTextMuted)
          .multilineTextAlignment(.leading)
      }
      Spacer(minLength: 12)
      Image(systemName: "chevron.right")
        .font(.tarven(.callout, emphasized: true))
        .foregroundStyle(.tarvenTextMuted)
    }
    .padding(18)
    .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
    .background(
      primary ? TarvenDesign.raisedSurface : TarvenDesign.surface,
      in: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
        .stroke(
          primary
            ? (contrast == .increased ? Color.white.opacity(0.65) : Color.white.opacity(0.18))
            : TarvenDesign.cardStroke(for: contrast),
          lineWidth: TarvenDesign.strokeWidth(for: contrast))
    }
  }
}

struct NativeHostSetupView: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @Environment(\.tarvenContrast) private var contrast
  @State private var serverName = "Tarven on \(TarvenDeviceName.current)"
  @State private var username = NSUserName().count >= 3 ? NSUserName() : "owner"
  @State private var password = ""
  @State private var passwordRepeat = ""
  @State private var showsPassword = false
  @State private var showsAdvancedSetup = false
  @State private var lanPort = AppEdition.defaultLanPort
  @State private var showsMove = false

  var body: some View {
    ScrollView {
      VStack(spacing: 24) {
        Spacer(minLength: 24)
        Image(systemName: statusSymbol)
          .font(.system(size: 50, weight: .medium))
          .symbolRenderingMode(.hierarchical)
          .foregroundStyle(statusColor)
        switch model.hostSnapshot.state {
        case .starting, .restarting:
          ProgressView().controlSize(.large)
          Text(
            model.hostSnapshot.state == .starting
              ? "Starting your server" : "Restarting your server"
          )
          .font(.tarven(.title, emphasized: true))
        case .setupRequired:
          ownerSetup
        case .running:
          localLogin
        case .failed:
          Text("Server host needs attention").font(.tarven(.title, emphasized: true))
          Text(model.hostSnapshot.message ?? "The server could not start.")
            .foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
          Button("Try again") { Task { await model.restartNativeHost() } }
            .buttonStyle(TarvenPrimaryActionButtonStyle())
            .disabled(model.isWorking)
            .accessibilityIdentifier("retry-server-start")
        case .idle:
          Text("Starting your server").font(.tarven(.title, emphasized: true))
          Text("It stopped because nobody used it.").foregroundStyle(.tarvenTextMuted)
          ProgressView().controlSize(.large)
            .task { await model.resumeIdleHost() }
        case .stopping, .stopped:
          Text("Server stopped").font(.tarven(.title, emphasized: true))
          Button("Start server") { Task { await model.selectHostMode() } }
            .buttonStyle(TarvenPrimaryActionButtonStyle())
            .disabled(model.isWorking)
        }
        if let error = model.errorMessage {
          ErrorBanner(message: error, inline: true)
            .accessibilityIdentifier("host-setup-error")
        }
        if model.hostSnapshot.state != .starting && model.hostSnapshot.state != .restarting {
          Button("Connect to another server") {
            Task { await model.switchToClientMode() }
          }
          .buttonStyle(.link)
          .disabled(model.isWorking)
          .accessibilityIdentifier("switch-to-client")
        }
        Spacer(minLength: 24)
      }
      .frame(maxWidth: 520)
      .frame(maxWidth: .infinity, minHeight: 520)
      .padding(36)
    }
    .scrollIndicators(.hidden)
    .background(TarvenBackdrop())
    .sheet(isPresented: $showsMove) { HostSetupMoveView() }
  }

  private var ownerSetup: some View {
    VStack(spacing: 18) {
      VStack(spacing: 6) {
        Text("Set up this Mac").font(.tarven(.title, emphasized: true))
        Button("Moving from another Tarven server? Take it over…") { showsMove = true }
          .buttonStyle(.link)
          .disabled(model.isWorking)
          .accessibilityIdentifier("host-setup-move")
        Text("Choose a Server Password. Tarven takes care of the server details.")
          .foregroundStyle(.tarvenTextMuted)
          .multilineTextAlignment(.center)
        Text(
          "The Server Password unlocks server administration, restoring backups and setting up Touch ID. It can't be recovered, so keep it somewhere safe."
        )
        .font(.tarven(.callout))
        .foregroundStyle(.tarvenTextMuted)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
          Group {
            if showsPassword {
              TextField("Server Password (at least 12 characters)", text: $password)
            } else {
              SecureField("Server Password (at least 12 characters)", text: $password)
            }
          }
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("host-owner-password")
          Button {
            showsPassword.toggle()
          } label: {
            Image(systemName: showsPassword ? "eye.slash" : "eye")
              .frame(width: 24)
          }
          .buttonStyle(.borderless)
          .accessibilityLabel(showsPassword ? "Hide password" : "Show password")
        }
        HStack(spacing: 8) {
          Group {
            if showsPassword {
              TextField("Repeat password", text: $passwordRepeat)
            } else {
              SecureField("Repeat password", text: $passwordRepeat)
            }
          }
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("host-owner-password-repeat")
          Color.clear.frame(width: 24, height: 1).accessibilityHidden(true)
        }
        if !password.isEmpty && password.count < 12 {
          Text("Use at least 12 characters.")
            .font(.tarven(.caption))
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if !passwordRepeat.isEmpty && passwordRepeat != password {
          Text("The passwords don't match.")
            .font(.tarven(.caption))
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Divider().padding(.top, 2)
        Button {
          showsAdvancedSetup.toggle()
        } label: {
          HStack {
            Text("Advanced")
            Spacer()
            Image(systemName: "chevron.right")
              .rotationEffect(.degrees(showsAdvancedSetup ? 90 : 0))
              .foregroundStyle(.tarvenTextMuted)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(TarvenPressableButtonStyle())
        .accessibilityIdentifier("host-advanced")

        if showsAdvancedSetup {
          Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
              Text("Server name")
              TextField("Server name", text: $serverName)
                .accessibilityIdentifier("host-server-name")
            }
            GridRow {
              Text("Owner name")
              TextField("Owner", text: $username)
                .accessibilityIdentifier("host-owner-name")
            }
            GridRow {
              Text("HTTPS port")
              TextField(
                String(AppEdition.defaultLanPort), value: $lanPort,
                format: .number.grouping(.never))
            }
          }
          .textFieldStyle(.roundedBorder)
          .padding(.top, 6)
        }
      }
      .padding(18)
      .background(
        TarvenDesign.surface,
        in: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
          .strokeBorder(
            TarvenDesign.hairline(for: contrast),
            lineWidth: TarvenDesign.strokeWidth(for: contrast))
      }
      Button("Continue") {
        Task {
          _ = await model.setupLocalOwner(
            serverName: serverName,
            username: username,
            password: password,
            confirmation: passwordRepeat,
            lanPort: lanPort)
        }
      }
      .buttonStyle(TarvenPrimaryActionButtonStyle())
      .controlSize(.large)
      .keyboardShortcut(.defaultAction)
      .disabled(
        serverName.trimmingCharacters(in: .whitespaces).isEmpty
          || username.trimmingCharacters(in: .whitespaces).count < 3
          || password.count < 12 || passwordRepeat != password || model.isWorking
      )
      .accessibilityIdentifier("create-local-server")
    }
  }

  private var localLogin: some View {
    VStack(spacing: 18) {
      Text("Welcome back").font(.tarven(.title, emphasized: true))
      Text("Sign in to the Tarven server already stored on this Mac.")
        .foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
      TextField("Owner name", text: $username).textFieldStyle(.roundedBorder)
      SecureField("Server password", text: $password).textFieldStyle(.roundedBorder)
      Button("Sign in") {
        Task { _ = await model.loginToLocalServer(username: username, password: password) }
      }
      .buttonStyle(TarvenPrimaryActionButtonStyle())
      .keyboardShortcut(.defaultAction)
      .disabled(username.isEmpty || password.isEmpty || model.isWorking)
      .accessibilityIdentifier("local-server-sign-in")
    }
  }

  private var statusSymbol: String {
    model.hostSnapshot.state == .failed ? "exclamationmark.triangle.fill" : "server.rack"
  }

  private var statusColor: Color {
    model.hostSnapshot.state == .failed ? .orange : .accentColor
  }
}

struct InitialLibrarySetupView: View {
  @EnvironmentObject private var model: AppModel
  @State private var locations: [StorageLocationDraft] = []

  var body: some View {
    ScrollView {
      VStack(spacing: 22) {
        Spacer(minLength: 24)
        Image(systemName: "externaldrive.fill.badge.plus")
          .font(.system(size: 48)).symbolRenderingMode(.hierarchical)
        Text("Choose storage locations").font(.tarven(.title, emphasized: true))
        Text("Select a drive or folder. Tarven will recognize movies and TV shows for you.")
          .foregroundStyle(.tarvenTextMuted)
          .multilineTextAlignment(.center)
        StorageLocationList(locations: $locations).frame(maxWidth: 620)
        Button("Choose storage locations…") { chooseStorageLocations(into: &locations) }
          .disabled(model.isWorking)
          .accessibilityIdentifier("initial-add-media-folder")
        HStack(spacing: 12) {
          Button("Skip for now") { model.completeInitialLibrarySetup() }
            .buttonStyle(TarvenSecondaryActionButtonStyle())
            .disabled(model.isWorking)
            .accessibilityIdentifier("skip-library-setup")
          Button("Analyze and preview") {
            Task {
              if await model.createStorageLocations(locations) { locations = [] }
            }
          }
          .buttonStyle(TarvenPrimaryActionButtonStyle())
          .disabled(locations.isEmpty || model.isWorking)
          .accessibilityIdentifier("start-storage-scan")
        }
        ForEach(model.libraries.filter { $0.importPreviewRequired == true }) { library in
          HStack {
            Text(library.name).font(.tarven(.headline))
            Spacer()
            Button("Review import…") { model.importPreviewLibrary = library }
          }.frame(maxWidth: 620)
        }
        if !model.activeScans.isEmpty { ProgressView("Scanning in the background…") }
        if let error = model.errorMessage {
          ErrorBanner(message: error, inline: true)
            .frame(maxWidth: 620)
        }
        Spacer(minLength: 24)
      }
      .padding(36)
      .frame(maxWidth: .infinity, minHeight: 520)
    }
    .scrollIndicators(.hidden)
    .background(TarvenBackdrop())
    .sheet(item: $model.importPreviewLibrary) { library in
      ImportPreviewView(library: library).environmentObject(model)
    }
  }
}

struct StorageLocationList: View {
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenContrast) private var contrast
  @Binding var locations: [StorageLocationDraft]

  var body: some View {
    VStack(spacing: 8) {
      ForEach(locations) { location in
        HStack {
          Image(systemName: "externaldrive.fill")
          VStack(alignment: .leading, spacing: 2) {
            Text(location.resolvedName ?? location.suggestedName).font(.tarven(.headline))
            Text(location.path).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).lineLimit(
              1)
          }
          Spacer()
          Button(role: .destructive) {
            locations.removeAll { $0.id == location.id }
          } label: {
            Image(systemName: "minus.circle.fill")
          }
          .buttonStyle(TarvenPressableButtonStyle())
          .help("Remove this folder")
          .accessibilityLabel("Remove \(location.suggestedName)")
        }
        .padding(14)
        .background(
          TarvenDesign.surface,
          in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: corners.control, style: .continuous)
            .stroke(
              TarvenDesign.cardStroke(for: contrast),
              lineWidth: TarvenDesign.strokeWidth(for: contrast))
        }
      }
    }
  }
}

@MainActor
func chooseStorageLocations(into locations: inout [StorageLocationDraft]) {
  #if DEBUG
    let environment = ProcessInfo.processInfo.environment
    let injected =
      environment["TARVEN_UI_TEST_FOLDERS"]
      ?? environment["TARVEN_UI_TEST_FOLDER"]
    if let injected {
      let paths = injected.split(separator: "\n").map(String.init).filter { $0.hasPrefix("/") }
      for path in paths where !locations.contains(where: { $0.path == path }) {
        locations.append(StorageLocationDraft(path: path))
      }
      return
    }
  #endif
  let panel = NSOpenPanel()
  panel.canChooseDirectories = true
  panel.canChooseFiles = false
  panel.allowsMultipleSelection = true
  panel.prompt = "Choose storage locations"
  guard panel.runModal() == .OK else { return }
  for url in panel.urls where !locations.contains(where: { $0.path == url.path }) {
    locations.append(StorageLocationDraft(path: url.path))
  }
}
