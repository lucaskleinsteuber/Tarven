import SwiftUI

private enum TVLibraryTab: Hashable { case home, movies, shows, search, wishes, profile }

struct TVRootView: View {
  @EnvironmentObject private var model: TVAppModel
  @State private var tab: TVLibraryTab = .home
  @State private var introductionReplay = false
  @StateObject private var securityAlerts = TVSecurityAlertCenter()

  private var guide: TVSetupGuide { model.setupGuide }

  /// Settings › Interface › Start screen.
  private var startTab: TVLibraryTab {
    switch model.interface.startScreen {
    case .home: .home
    case .movies: .movies
    case .shows: .shows
    case .search: .search
    }
  }
  private var tabIndex: Binding<Int> {
    let order: [TVLibraryTab] = [.home, .movies, .shows, .search, .profile]
    return Binding(
      get: { order.firstIndex(of: tab) ?? 0 },
      set: { tab = order[min(max($0, 0), order.count - 1)] })
  }

  var body: some View {
    Group {
      if introductionReplay {
        TVSetupIntroductionView(guide: guide, replay: true) { introductionReplay = false }
      } else if model.phase == .connection, model.connection == nil, !guide.introSeen {
        TVSetupIntroductionView(guide: guide)
      } else if model.phase == .library, guide.isGuiding {
        TVSetupDoneView(guide: guide).safeAreaInset(edge: .top, spacing: 0) { stepBar(.done) }
      } else {
        phaseView
      }
    }
    .background(TVDesign.canvas.ignoresSafeArea())
    .onReceive(NotificationCenter.default.publisher(for: .tvShowIntroduction)) { _ in
      introductionReplay = true
    }
    .onChange(of: model.session?.sessionId) { _, _ in tab = startTab }
    .alert(
      "Playback progress",
      isPresented: Binding(
        get: { model.progressWarning != nil }, set: { if !$0 { model.progressWarning = nil } }
      )
    ) {
      Button("OK") { model.progressWarning = nil }
    } message: {
      Text(model.progressWarning ?? "")
    }
  }

  /// Above the page, not over it: as an overlay it covered the Tarven mark on Connect.
  @ViewBuilder
  private func stepBar(_ step: TVSetupStep) -> some View {
    if guide.isGuiding {
      TVSetupStepBar(current: step).padding(.top, 30)
    }
  }

  @ViewBuilder
  private var phaseView: some View {
    Group {
      switch model.phase {
      case .connection:
        TVConnectionView(browser: model.browser).safeAreaInset(edge: .top, spacing: 0) {
          stepBar(.connect)
        }
      case .trust: TVServerTrustView().safeAreaInset(edge: .top, spacing: 0) { stepBar(.approve) }
      case .pairing:
        Group {
          if let request = model.deviceRequest {
            TVDeviceRequestView(controller: request)
          } else {
            TVPairingView()
          }
        }.safeAreaInset(edge: .top, spacing: 0) { stepBar(.approve) }
      case .profiles: TVProfilesView().safeAreaInset(edge: .top, spacing: 0) { stepBar(.profile) }
      case .library:
        TabView(selection: $tab) {
          NavigationStack { TVHomeView() }.tabItem { Label("Home", systemImage: "house.fill") }.tag(
            TVLibraryTab.home)
          NavigationStack { TVLibraryGrid(listing: model.movies, title: "Movies") }
            .tabItem { Label("Movies", systemImage: "film") }.tag(TVLibraryTab.movies)
          NavigationStack { TVLibraryGrid(listing: model.shows, title: "TV shows") }
            .tabItem { Label("TV shows", systemImage: "tv.fill") }.tag(TVLibraryTab.shows)
          NavigationStack { TVBrowseDestination(section: .search) }.tabItem {
            Label("Search", systemImage: "magnifyingglass")
          }.tag(TVLibraryTab.search)
          if model.supportsWishes {
            NavigationStack { TVWishesView() }
              .tabItem { Label("Wishes", systemImage: "sparkles") }
              .tag(TVLibraryTab.wishes)
          }
          NavigationStack { TVConnectionMenu() }
            .tabItem {
              Label(model.session?.user.shownName ?? "Profile", systemImage: "person.crop.circle")
            }
            .tag(TVLibraryTab.profile)
        }
        .task(id: model.session?.sessionId) {
          await model.refreshWishSummary()
          if model.capabilities?.supportsSecurity == true, model.session?.user.role == "owner" {
            securityAlerts.start { [model] in model.client }
          } else {
            securityAlerts.stop()
          }
        }
        .alert(
          "A new device signed in",
          isPresented: Binding(
            get: {
              securityAlerts.device != nil && !model.playerPresented && !guide.tourPending
                && !guide.isGuiding
            },
            set: { if !$0, let id = securityAlerts.device?.id { securityAlerts.handled(id) } })
        ) {
          if let device = securityAlerts.device {
            Button("That was me") {
              securityAlerts.handled(device.id)
              Task { try? await model.client?.acknowledgeDevice(id: device.id) }
            }
            if device.canBlock {
              Button("Block", role: .destructive) {
                securityAlerts.handled(device.id)
                Task { _ = try? await model.client?.blockDevice(id: device.id) }
              }
            }
            Button("Later", role: .cancel) { securityAlerts.handled(device.id) }
          }
        } message: {
          if let device = securityAlerts.device {
            Text(
              "\(device.deviceName) opened \(device.userName) on \(model.connection?.name ?? "the server"). "
                + TVSecurityText.deviceLine(platform: device.platform, ipAddress: device.ipAddress))
          }
        }
        .overlay {
          if guide.tourPending, !guide.isGuiding {
            // Back on Home afterwards: left on the profile tab, the tab bar still marked Home.
            TVLibraryTour(tab: tabIndex) {
              guide.tourShown()
              tab = .home
            }
          }
        }
      }
    }
  }
}

struct TVConnectionView: View {
  @EnvironmentObject private var model: TVAppModel
  @ObservedObject var browser: TVBonjourBrowser
  @State private var address = ""
  @State private var choosingOtherServer = false
  /// A server found on the network takes the focus when it appears; otherwise the address field
  /// had it and the first press opened the keyboard instead of connecting.
  @FocusState private var focusedServer: String?

  /// A saved server that is being reached, or is off, gets its own calm screen instead of the
  /// manual connection form.
  private var showsSavedServer: Bool {
    guard model.connection != nil, !choosingOtherServer else { return false }
    return model.savedServerUnreachable || (model.isBusy && model.error == nil)
  }

  var body: some View {
    Group {
      if showsSavedServer, let saved = model.connection {
        TVSavedServerView(name: saved.name) {
          model.stopReconnecting()
          choosingOtherServer = true
        }
      } else {
        connectionForm
      }
    }
    .onChange(of: browser.servers.contains { $0.serverID == model.connection?.serverID }) {
      _, found in
      // The saved server announced itself again, so it is awake: connect right away.
      if found, model.savedServerUnreachable, !model.isBusy, !choosingOtherServer {
        Task { await model.reconnect() }
      }
    }
  }

  private var connectionForm: some View {
    ScrollView {
      VStack(spacing: 30) {
        TVMarkShape()
          .fill(.tarvenText, style: FillStyle(eoFill: true))
          .frame(width: 68, height: 68)
          .accessibilityHidden(true)
        Text("Tarven")
          .font(TVType.pageTitle)
          .foregroundStyle(.tarvenText)
        Text("Connect to your server")
          .font(TVType.section)
          .foregroundStyle(.tarvenTextMuted)
        if let error = model.error { TVErrorText(message: error) }
        if let saved = model.connection {
          Button("Reconnect to \(saved.name)") {
            choosingOtherServer = false
            Task { await model.reconnect(userInitiated: true) }
          }
          .buttonStyle(TVButtonStyle(kind: .primary))
          .disabled(model.isBusy)
        }
        ForEach(browser.servers) { server in
          Button {
            model.inspect(address: server.baseURL.absoluteString)
          } label: {
            Label(server.name, tarvenIcon: "desktopcomputer").frame(minWidth: 400)
          }
          .buttonStyle(TVButtonStyle())
          .focused($focusedServer, equals: server.id)
          .disabled(model.isBusy)
        }
        if browser.servers.isEmpty {
          Text(browser.errorMessage ?? "Looking for Tarven servers…")
            .font(TVType.body)
            .foregroundStyle(.tarvenTextMuted)
        }
        VStack(spacing: 18) {
          TextField("HTTPS server address", text: $address)
            .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never)
            .autocorrectionDisabled().submitLabel(.go)
            .onSubmit { model.inspect(address: address) }
          Button("Connect") { model.inspect(address: address) }
            .buttonStyle(TVButtonStyle())
            .disabled(model.isBusy || address.trimmingCharacters(in: .whitespaces).isEmpty)
        }.frame(width: 700).padding(.top, 18)
        if model.isBusy { ProgressView("Connecting…") }
      }.padding(70).frame(maxWidth: .infinity)
        .onChange(of: browser.servers.first?.id) { before, first in
          guard before == nil, let first, address.isEmpty else { return }
          Task { @MainActor in focusedServer = first }
        }
        .onAppear {
          if let first = browser.servers.first?.id, address.isEmpty { focusedServer = first }
        }
    }
  }
}

/// Connecting to the saved server, or telling plainly that it is off. While the hint shows, this
/// Apple TV keeps trying, so turning the server on or opening Tarven on a Mac is enough.
struct TVSavedServerView: View {
  @EnvironmentObject private var model: TVAppModel
  let name: String
  let chooseOtherServer: () -> Void

  var body: some View {
    VStack(spacing: 34) {
      if model.savedServerUnreachable {
        TarvenIcon("power", size: 72)
          .foregroundStyle(.tarvenTextMuted)
        TimelineView(.periodic(from: .now, by: 1)) { context in
          if let sent = model.wakeSignalSentAt,
            TVWakeOnLan.Waking.isWaking(since: sent, now: context.date)
          {
            // Like the Mac: this Apple TV woke the server, how long that takes, the seconds so far.
            VStack(spacing: 18) {
              Text("Waking “\(name)”…")
                .font(TVType.pageTitle)
                .foregroundStyle(.tarvenText)
                .multilineTextAlignment(.center)
              Text(TVWakeOnLan.Waking.hint)
                .font(TVType.body).foregroundStyle(.tarvenTextMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1100)
              Text(TVWakeOnLan.Waking.elapsed(since: sent, now: context.date))
                .font(TVType.body).monospacedDigit().foregroundStyle(.tarvenTextMuted)
            }
          } else {
            VStack(spacing: 18) {
              Text(
                model.savedServerAppHost.map { "Start Tarven on your \($0)" }
                  ?? "The server is off"
              )
              .font(TVType.pageTitle)
              .foregroundStyle(.tarvenText)
              Text(
                model.savedServerAppHost.map {
                  "“\(name)” runs inside the Tarven app on a \($0). Open Tarven there, or wake the \($0), and this Apple TV connects by itself."
                }
                  ?? "“\(name)” isn’t answering. Turn on the computer the server runs on, or open Tarven there to wake it."
              )
              .font(TVType.body).foregroundStyle(.tarvenTextMuted)
              .multilineTextAlignment(.center)
              .frame(maxWidth: 1100)
              Text("This Apple TV connects by itself as soon as the server is on.")
                .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
                .multilineTextAlignment(.center)
            }
          }
        }
        ZStack {
          if model.isBusy {
            ProgressView("Waiting for the server…")
          } else {
            Button("Try again") { Task { await model.reconnect(userInitiated: true) } }
              .buttonStyle(TVButtonStyle(kind: .primary))
              .accessibilityIdentifier("tv-server-retry")
          }
        }.frame(minHeight: 110)
      } else {
        ProgressView().frame(height: 90)
        Text("Connecting to \(name)…")
          .font(TVType.section)
          .foregroundStyle(.tarvenText)
      }
      HStack(spacing: 30) {
        Button("Connect to another server", action: chooseOtherServer)
          .buttonStyle(TVButtonStyle())
          .accessibilityIdentifier("tv-other-server")
      }.padding(.top, 20)
    }
    .padding(TVDesign.pagePadding).frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityIdentifier("tv-server-asleep")
    .task(id: model.savedServerUnreachable) {
      // Tries again every 20 seconds while the hint is shown.
      guard model.savedServerUnreachable else { return }
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(20)) } catch { return }
        if !model.isBusy { await model.reconnect() }
      }
    }
  }
}

struct TVServerTrustView: View {
  @EnvironmentObject private var model: TVAppModel
  /// Trust and continue takes the focus first, as the main action does on iPhone and iPad.
  @FocusState private var trustFocused: Bool

  var body: some View {
    VStack(spacing: 30) {
      Text(model.inspected?.info.name ?? "Tarven server")
        .font(TVType.pageTitle)
        .foregroundStyle(.tarvenText)
      Text(
        "Compare it with the fingerprint on the server's setup page (tarven.local in a browser) or in its install output."
      )
      .font(TVType.body).foregroundStyle(.tarvenTextMuted)
      .multilineTextAlignment(.center).frame(maxWidth: 1100)
      Text(TVServerIdentity.display(model.inspected?.fingerprint ?? ""))
        .font(TVType.mono(size: 25))
        .foregroundStyle(.tarvenText)
        .multilineTextAlignment(.center).frame(maxWidth: 980)
      Text(model.inspected?.baseURL.host ?? "")
        .font(TVType.caption)
        .foregroundStyle(.tarvenTextMuted)
      if let error = model.error { TVErrorText(message: error) }
      HStack(spacing: 32) {
        Button("Trust and continue") { model.beginPairing() }
          .buttonStyle(TVButtonStyle(kind: .primary))
          .focused($trustFocused)
        Button("Back") { model.cancelPairing() }.buttonStyle(TVButtonStyle())
      }.disabled(model.isBusy)
    }.padding(TVDesign.pagePadding).frame(maxWidth: .infinity, maxHeight: .infinity)
      .defaultFocus($trustFocused, true)
      .onExitCommand { model.cancelPairing() }
  }
}

struct TVPairingView: View {
  @EnvironmentObject private var model: TVAppModel
  @State private var code = ""
  /// The code field takes the focus first, so the first OK press opens the keyboard.
  @FocusState private var codeFocused: Bool

  var body: some View {
    VStack(spacing: 28) {
      Text("Enter the code")
        .font(TVType.pageTitle)
        .foregroundStyle(.tarvenText)
      Text("Another Tarven app or the browser shows the code; you type it here.")
        .font(TVType.body)
        .foregroundStyle(.tarvenTextMuted)
      VStack(alignment: .leading, spacing: 10) {
        Text(
          "1. In another Tarven app or the browser, open Settings › Profiles and devices › Add a device."
        )
        Text("2. Create a code there. On a server without a screen, run tarven pair.")
        Text("3. Type the 8 digits here. A code works once and for five minutes.")
      }
      .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
      .frame(maxWidth: 1100, alignment: .leading)
      TextField("8-digit code", text: $code)
        .keyboardType(.numberPad)
        .font(TVType.mono(size: 48))
        .multilineTextAlignment(.center)
        .frame(maxWidth: 560)
        .onChange(of: code) { _, value in
          let digits = String(value.filter(\.isNumber).prefix(8))
          if digits != value { code = digits }
        }
        .onSubmit { model.pair(code: code) }
        .accessibilityLabel("Pairing code")
        .accessibilityIdentifier("pairing-code")
        .focused($codeFocused)
      if let error = model.error { TVErrorText(message: error) }
      HStack(spacing: 32) {
        Button("Cancel") { model.cancelPairing() }.buttonStyle(TVButtonStyle())
        Button {
          model.pair(code: code)
        } label: {
          if model.isBusy { ProgressView() } else { Text("Pair this Apple TV") }
        }
        .buttonStyle(TVButtonStyle(kind: .primary))
        .disabled(code.count != 8 || model.isBusy)
      }
    }.padding(TVDesign.pagePadding).frame(maxWidth: .infinity, maxHeight: .infinity)
      .defaultFocus($codeFocused, true)
      // A text field does not take the default focus on tvOS; ask for it once the page is shown.
      .task { codeFocused = true }
      .onExitCommand { model.cancelPairing() }
  }
}

/// This Apple TV asked to be let in and waits ("device-requests-v1"): the code to compare large,
/// so nothing is typed with the remote, and a way to type a code made by the owner instead.
struct TVDeviceRequestView: View {
  @EnvironmentObject private var model: TVAppModel
  @ObservedObject var controller: TVDeviceRequestController
  /// "Enter a code instead" takes the focus first; nothing else here needs the remote.
  @FocusState private var codeInsteadFocused: Bool

  var body: some View {
    VStack(spacing: 30) {
      content
      if let error = model.error { TVErrorText(message: error) }
      HStack(spacing: 32) {
        if controller.phase != .approved {
          Button("Enter a code instead") { model.enterCodeInstead() }
            .buttonStyle(TVButtonStyle())
            .focused($codeInsteadFocused)
            .accessibilityIdentifier("device-request-enter-code")
        }
        Button("Cancel") { model.cancelPairing() }.buttonStyle(TVButtonStyle())
      }
    }
    .padding(TVDesign.pagePadding).frame(maxWidth: .infinity, maxHeight: .infinity)
    .defaultFocus($codeInsteadFocused, true)
    .onChange(of: controller.phase, initial: true) { _, phase in
      if case .waiting = phase { codeInsteadFocused = true }
    }
    .task(id: controller.phase) {
      guard case .waiting = controller.phase else { return }
      await Task.yield()
      if !Task.isCancelled { codeInsteadFocused = true }
    }
    .onExitCommand { model.cancelPairing() }
    .accessibilityIdentifier("device-request-waiting")
  }

  @ViewBuilder
  private var content: some View {
    switch controller.phase {
    case .requesting:
      ProgressView("Asking \(model.inspected?.info.name ?? "the server")…")
    case .waiting(let code, _):
      let shape = RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
      VStack(spacing: 26) {
        Text("Allow this Apple TV")
          .font(TVType.pageTitle)
          .foregroundStyle(.tarvenText)
        Text("Allow this Apple TV on tarven.local or in another Tarven app.")
          .font(TVType.body)
          .foregroundStyle(.tarvenTextMuted)
        Text(TVDeviceCodeText.grouped(code))
          .font(TVType.mono(size: 120))
          .foregroundStyle(.tarvenText)
          .minimumScaleFactor(0.5).lineLimit(1)
          .padding(.vertical, 24).padding(.horizontal, 60)
          .background(.tarvenField, in: shape)
          .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
          .accessibilityLabel("Code \(TVDeviceCodeText.spoken(code))")
          .accessibilityIdentifier("device-request-code")
        Text(
          "Open tarven.local in a browser, or Tarven on another device signed in as the owner. “\(model.deviceName)” asks to connect there; allow it if it shows this code. A new code follows every five minutes."
        )
        .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 1100)
        HStack(spacing: 16) {
          ProgressView()
          Text("Waiting for the owner…").font(TVType.caption).foregroundStyle(.tarvenTextMuted)
        }
        .accessibilityElement(children: .combine)
      }
    case .approved:
      ProgressView("Allowed. Opening your library…")
    case .denied:
      outcome("The owner didn't allow this Apple TV.", symbol: "hand.raised.fill")
    case .cancelled:
      outcome("The request was withdrawn.", symbol: "xmark.circle")
    case .failed(let message):
      outcome(message, symbol: "exclamationmark.triangle.fill")
    }
  }

  private func outcome(_ text: String, symbol: String) -> some View {
    VStack(spacing: 26) {
      Label(text, tarvenIcon: symbol)
        .font(TVType.bodyEmphasis).foregroundStyle(.tarvenWarningText)
        .multilineTextAlignment(.center)
      Button("Ask again") { model.retryDeviceRequest() }
        .buttonStyle(TVButtonStyle(kind: .primary))
        .accessibilityIdentifier("device-request-retry")
    }
  }
}

struct TVConnectionMenu: View {
  @EnvironmentObject private var model: TVAppModel
  @State private var confirmingDisconnect = false

  var body: some View {
    ScrollView {
      VStack(spacing: 44) {
        VStack(spacing: 18) {
          TVProfilePicture(
            id: model.session?.user.id, name: model.session?.user.shownName ?? "Profile", size: 150,
            pictureKey: model.session?.user.pictureKey,
            pictureRevision: model.session?.user.pictureRevision ?? 0)
          Text(model.session?.user.shownName ?? "Profile")
            .font(TVType.pageTitle)
            .foregroundStyle(.tarvenText)
          Text(model.connection?.name ?? "Tarven server")
            .font(TVType.caption)
            .foregroundStyle(.tarvenTextMuted)
        }
        // Only what the remote needs (owner, 01.12.2026): playback, subtitles, switching profiles
        // and disconnecting. Home, the sidebar, the PIN and the server are set in the other apps.
        VStack(spacing: 22) {
          NavigationLink {
            TVAppearanceSettingsView()
          } label: {
            Label("Appearance", tarvenIcon: "paintpalette").frame(width: 560)
          }.accessibilityIdentifier("profile-appearance-settings")
          NavigationLink {
            TVPlaybackSettingsView()
          } label: {
            Label("Playback", tarvenIcon: "play.rectangle").frame(width: 560)
          }.accessibilityIdentifier("profile-playback-settings")
          NavigationLink {
            TVPlaybackSettingsView(part: .subtitles)
          } label: {
            Label("Subtitles & intros", tarvenIcon: "captions.bubble").frame(width: 560)
          }.accessibilityIdentifier("profile-subtitle-settings")
          NavigationLink {
            TVWatchHistoryView()
          } label: {
            Label("Watch history", tarvenIcon: "clock.arrow.circlepath").frame(width: 560)
          }.accessibilityIdentifier("profile-history")
          NavigationLink {
            TVStatisticsView()
          } label: {
            Label("Statistics and Wrapped", tarvenIcon: "chart.bar").frame(width: 560)
          }.accessibilityIdentifier("profile-statistics")
          NavigationLink {
            TVAboutView()
          } label: {
            Label("About Tarven", tarvenIcon: "info.circle").frame(width: 560)
          }.accessibilityIdentifier("profile-about")
          Button {
            Task { await model.switchProfile() }
          } label: {
            Label("Switch profile", tarvenIcon: "person.2").frame(width: 560)
          }
          Button(role: .destructive) {
            confirmingDisconnect = true
          } label: {
            Label("Disconnect Apple TV", tarvenIcon: "xmark.circle").frame(width: 560)
          }
        }.buttonStyle(TVButtonStyle()).focusSection()
        if TVTestEdition.isActive {
          TVTestToolsSection()
        }
        Text(
          "Tarven \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))"
        )
        .font(TVType.size(23))
        .foregroundStyle(.tarvenTextMuted)
      }.padding(.vertical, 40).frame(maxWidth: .infinity)
    }
    .background(TVDesign.canvas.ignoresSafeArea())
    .confirmationDialog(
      "Disconnect from this server?", isPresented: $confirmingDisconnect,
      titleVisibility: .visible
    ) {
      Button("Disconnect", role: .destructive) { Task { await model.disconnect() } }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("To connect again, approve this Apple TV from another Tarven app or enter a new code.")
    }
  }
}

struct TVErrorText: View {
  let message: String
  var body: some View {
    Text(message)
      .font(TVType.caption)
      .foregroundStyle(.tarvenDangerText)
      .multilineTextAlignment(.center)
      .frame(maxWidth: 1000)
      .accessibilityAddTraits(.updatesFrequently)
  }
}
