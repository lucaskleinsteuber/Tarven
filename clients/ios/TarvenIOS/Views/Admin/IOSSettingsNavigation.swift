import SwiftUI

/// The Settings tab. On iPhone a list whose rows open each page; on iPad the Mac's layout, with
/// the pages in a sidebar and the chosen one beside it in its own navigation stack, so links
/// inside a page (a storage location, a profile, Library Health) open and go back as expected.
struct IOSSettingsTab: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @StateObject private var admin = IOSAdministrationModel()
  @State private var selection: IOSSettingsPage?
  @State private var phonePath: [IOSSettingsPage] = []

  var body: some View {
    Group {
      if sizeClass == .regular {
        NavigationSplitView {
          IOSSettingsRoot(selection: $selection)
            .navigationSplitViewColumnWidth(min: 300, ideal: 340)
        } detail: {
          NavigationStack {
            if let selection {
              IOSSettingsDestination(page: selection)
            } else {
              ContentUnavailableView(
                "Settings", systemImage: "gearshape",
                description: Text("Choose a page on the left."))
            }
          }
          // A new page starts at its top level instead of inside the previous page.
          .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
      } else {
        NavigationStack(path: $phonePath) {
          IOSSettingsRoot(selection: nil)
            .navigationDestination(for: IOSSettingsPage.self) {
              IOSSettingsDestination(page: $0).toolbar(.hidden, for: .tabBar)
            }
        }
      }
    }
    .environmentObject(admin)
    .onAppear {
      admin.attach(model)
      #if DEBUG
        // Simulator screenshots open a page directly; tests and normal use never set this.
        if IOSUITestScenario.current != nil,
          let raw = ProcessInfo.processInfo.environment["TARVEN_IOS_SETTINGS_PAGE"]
        {
          let path = raw.split(separator: "/").compactMap { IOSSettingsPage(rawValue: String($0)) }
          if sizeClass == .regular { selection = path.first ?? .general } else { phonePath = path }
          return
        }
      #endif
      if sizeClass == .regular, selection == nil {
        selection = .general
      }
    }
    .onChange(of: sizeClass) { _, updated in
      if updated == .regular {
        if let active = phonePath.last {
          selection = active
        } else if selection == nil {
          selection = .general
        }
      } else if updated == .compact {
        if let active = selection, phonePath.last != active {
          phonePath = [active]
        }
      }
    }
    .onChange(of: model.session?.sessionId) { _, _ in
      admin.attach(model)
      phonePath = []
      selection = .general
    }
    // A page asked for elsewhere, such as AI Subtitles from a title's Subtitles with AI.
    .onChange(of: model.requestedSettingsPage, initial: true) { _, requested in
      admin.attach(model)
      guard let requested else { return }
      if sizeClass == .regular { selection = requested } else { phonePath = [requested] }
      // Cleared afterwards, so the tab bar has switched to Settings first.
      Task { @MainActor in model.requestedSettingsPage = nil }
    }
    .sheet(isPresented: $admin.unlockRequested, onDismiss: { admin.cancelUnlock() }) {
      IOSManagementUnlockSheet(admin: admin, serverName: model.connection?.name ?? "Tarven")
    }
    .alert(
      "Server administration",
      isPresented: Binding(get: { admin.alert != nil }, set: { if !$0 { admin.alert = nil } })
    ) {
      Button("OK") { admin.alert = nil }
    } message: {
      Text(admin.alert ?? "")
    }
    .overlay(alignment: .bottom) {
      if let activity = admin.activity {
        HStack(spacing: 10) {
          ProgressView()
          Text(activity).font(IOSType.captionEmphasis).foregroundStyle(.tarvenText)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(
          .tarvenField, in: RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
            .strokeBorder(.tarvenLine, lineWidth: 1)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .combine)
      }
    }
    .animation(
      IOSMotion.resolved(IOSMotion.standard, reduceMotion: reduceMotion), value: admin.activity)
  }
}

/// The list of pages: your profile, the server (for its owner and administrators), this device
/// and the connection. The same list is the iPhone's first screen and the iPad's sidebar.
struct IOSSettingsRoot: View {
  @EnvironmentObject private var model: IOSAppModel
  @EnvironmentObject private var admin: IOSAdministrationModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// Bound on iPad, where rows choose the page beside the list.
  var selection: Binding<IOSSettingsPage?>?

  private var visibility: IOSSettingsPage.Visibility {
    IOSSettingsPage.Visibility(
      permissions: admin.permissions,
      supportsSecurity: model.capabilities?.capabilities?.contains("security-v1") == true,
      supportsAI: model.capabilities?.supportsTranslation == true
        || model.capabilities?.supportsServerSpeech == true
        || model.capabilities?.supportsAITasks == true)
  }

  var body: some View {
    let visibility = visibility
    list {
      Section {
        let profileLayout =
          dynamicTypeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
          : AnyLayout(HStackLayout(spacing: 14))
        profileLayout {
          IOSProfilePicture(
            id: model.session?.user.id, name: model.session?.user.shownName ?? "Profile",
            size: 52, pictureKey: model.session?.user.pictureKey,
            pictureRevision: model.session?.user.pictureRevision ?? 0)
          VStack(alignment: .leading, spacing: 2) {
            Text(model.session?.user.shownName ?? "Profile").font(IOSType.bodyEmphasis)
              .foregroundStyle(.tarvenText)
            Text(Self.roleLine(model.session?.user.role, server: model.connection?.name))
              .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          }
        }
        .padding(.vertical, 4)
        Button {
          Task { await model.switchProfile() }
        } label: {
          Label("Switch profile", tarvenIcon: "person.2.circle")
        }
        .accessibilityIdentifier("settings-switch-profile")
      }
      Section("You") {
        ForEach(visibility.pages(in: .you)) { row($0) }
      }
      if visibility.permissions.administrator {
        Section {
          ForEach(visibility.pages(in: .server)) { row($0) }
          if admin.isUnlocked {
            Button {
              Task { await admin.lock() }
            } label: {
              Label("Lock server management", tarvenIcon: "lock")
            }
            .accessibilityIdentifier("admin-lock")
          }
        } header: {
          Text("Server")
        } footer: {
          Text(
            admin.isUnlocked
              ? "Server management is unlocked on this \(IOSDesign.deviceName) for a few minutes."
              : "Changes ask once for the Server Password (or \(IOSSecureEnclaveSigner.biometryName)), which unlocks management for ten minutes."
          )
        }
      }
      if IOSTestEdition.isActive { IOSTestToolsSection() }
      Section {
        row(.connection)
      } footer: {
        Text(
          "Tarven \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))"
        )
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle("Settings")
  }

  @ViewBuilder
  private func list<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    if let selection {
      List(selection: selection) { content() }
        .listStyle(.sidebar)
    } else {
      List { content().listRowBackground(IOSDesign.groupedRowBackground) }
    }
  }

  private func row(_ page: IOSSettingsPage) -> some View {
    NavigationLink(value: page) {
      IOSSettingsRowLabel(page: page)
    }
    .accessibilityIdentifier("settings-\(page.rawValue)")
  }

  static func roleLine(_ role: String?, server: String?) -> String {
    let name = server ?? "Tarven server"
    switch role {
    case "owner": return "Owner of \(name)"
    case "admin": return "Administrator on \(name)"
    default: return name
    }
  }
}

/// A row with a monochrome icon, the page's name and one line about what it does.
struct IOSSettingsRowLabel: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  let page: IOSSettingsPage

  private var subtitleText: String {
    if page == .security {
      return "Sign-in log, \(IOSSecureEnclaveSigner.biometryName) and blocked devices"
    }
    return page.subtitle
  }

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 12))
    layout {
      TarvenIcon(page.systemImage, size: 16)
        .foregroundStyle(.tarvenTextMuted)
        .frame(width: 30, height: 30)
        .background(
          .tarvenField, in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: corners.control, style: .continuous)
            .strokeBorder(.tarvenLine, lineWidth: 1)
        }
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(page.title).font(IOSType.body).foregroundStyle(.tarvenText)
        Text(subtitleText).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      }
    }
    .padding(.vertical, 2)
  }
}

/// The page shown for a row.
struct IOSSettingsDestination: View {
  @EnvironmentObject private var model: IOSAppModel
  let page: IOSSettingsPage

  var body: some View {
    switch page {
    case .general: IOSInterfaceSettingsView(part: .general)
    case .appearance: IOSAppearanceSettingsView()
    case .home: IOSInterfaceSettingsView(part: .home)
    case .activity: IOSActivitySettingsView()
    case .playback: IOSPlaybackSettingsView()
    case .subtitles: IOSPlaybackSettingsView(part: .subtitles)
    case .downloads: IOSDownloadsView(store: model.offline)
    case .profile: IOSProfileSettingsView()
    case .about: IOSAboutView()
    case .storageLocations: IOSAdminLibraryView()
    case .profilesAndDevices: IOSAdminPeopleView()
    case .security: IOSAdminSecurityView()
    case .power: IOSAdminPowerView()
    case .serverUpdates: IOSAdminUpdatesView()
    case .move: IOSAdminServerMoveView()
    case .server, .maintenance, .aiSubtitles, .backups, .network, .performance, .diagnostics:
      IOSAdminServerView(page: page)
    case .connection: IOSConnectionSettingsView()
    }
  }
}

/// Notifications and the artwork kept on this device, under Settings › General as on the Mac.
struct IOSDeviceSettingsSections: View {
  @EnvironmentObject private var model: IOSAppModel
  @State private var artworkBytes: Int?

  var body: some View {
    Group {
      if model.supportsWishes {
        Section {
          Toggle(
            isOn: Binding(
              get: { model.wishNotificationsEnabled },
              set: { enabled in Task { await model.setWishNotificationsEnabled(enabled) } }
            )
          ) {
            IOSAdminToggleLabel(
              "Family wish notifications",
              "Tells you when a wish arrives in the library or someone adds “Me too”.")
          }
          .accessibilityIdentifier("settings-wish-notifications")
        } header: {
          Text("Notifications")
        } footer: {
          Text("Alerts arrive while Tarven is open or briefly in the background.")
        }
      }
      Section {
        LabeledContent {
          Text(artworkBytes.map { $0.formatted(.byteCount(style: .file)) } ?? "…")
        } label: {
          Label("Stored artwork", tarvenIcon: "photo.stack")
        }
        Button("Clear stored artwork") {
          Task {
            await model.artwork.removeStored()
            artworkBytes = await model.artwork.storedBytes()
          }
        }
        .disabled((artworkBytes ?? 0) == 0)
        .accessibilityIdentifier("settings-clear-artwork")
      } header: {
        Text("Storage")
      } footer: {
        Text(
          "Posters and backdrops are kept on this \(IOSDesign.deviceName) so they appear at once; clearing them only means they load again. Videos are stored only when you download them."
        )
      }
    }
    .task { artworkBytes = await model.artwork.storedBytes() }
  }
}

/// The server this device uses: its name and version, waking it, and disconnecting.
struct IOSConnectionSettingsView: View {
  @EnvironmentObject private var model: IOSAppModel
  @State private var serverVersion: String?
  @State private var confirmingDisconnect = false

  var body: some View {
    IOSAdminForm(title: "Connection") {
      IOSAdminPageHeader(
        page: .connection,
        text:
          "The server this \(IOSDesign.deviceName) uses. Everyone on it shares the library; each profile keeps its own progress."
      )
      Section("Server") {
        LabeledContent("Name", value: model.connection?.name ?? "Tarven server")
        LabeledContent("Version", value: serverVersion ?? "…")
      }
      Section {
        IOSWakeOnLanRows()
      } header: {
        Text("Wake-on-LAN")
      } footer: {
        Text(
          "When the server sleeps or is turned off, this \(IOSDesign.deviceName) can wake it over the home network. It only works on the same network and when the server computer allows waking."
        )
      }
      Section {
        Button(role: .destructive) {
          confirmingDisconnect = true
        } label: {
          Label("Disconnect this \(IOSDesign.deviceName)", tarvenIcon: "xmark.circle")
            .foregroundStyle(.tarvenDangerText)
        }
        .accessibilityIdentifier("settings-disconnect")
      } footer: {
        Text(
          "Signs this \(IOSDesign.deviceName) out of the server. Connecting again needs a code from the owner."
        )
      }
    }
    .task { serverVersion = (try? await model.client?.serverInfo())?.version ?? "—" }
    .confirmationDialog(
      "Disconnect from this server?", isPresented: $confirmingDisconnect,
      titleVisibility: .visible
    ) {
      Button("Disconnect", role: .destructive) { Task { await model.disconnect() } }
      Button("Cancel", role: .cancel) {}
    } message: {
      if model.canWatchOffline {
        Text("Downloads from this server are removed from this \(IOSDesign.deviceName) too.")
      }
    }
  }
}
