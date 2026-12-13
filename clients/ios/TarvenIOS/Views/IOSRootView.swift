import SwiftUI

private enum IOSLibraryTab: Hashable { case home, movies, shows, search, profile }

struct IOSRootView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.scenePhase) private var scenePhase
  @State private var tab: IOSLibraryTab = .home
  @State private var introductionReplay = false
  @StateObject private var securityAlerts = IOSSecurityAlertCenter()

  private var guide: IOSSetupGuide { model.setupGuide }

  /// Settings › Interface › Start Screen.
  private var startTab: IOSLibraryTab {
    switch model.interface.startScreen {
    case .home: .home
    case .movies: .movies
    case .shows: .shows
    case .search: .search
    }
  }
  private var tabIndex: Binding<Int> {
    let order: [IOSLibraryTab] = [.home, .movies, .shows, .search, .profile]
    return Binding(
      get: { order.firstIndex(of: tab) ?? 0 },
      set: { tab = order[min(max($0, 0), order.count - 1)] })
  }

  var body: some View {
    Group {
      if introductionReplay {
        IOSSetupIntroductionView(guide: guide, replay: true) { introductionReplay = false }
      } else if model.offlineMode != nil {
        IOSOfflineModeView(store: model.offline)
      } else if model.phase == .connection, model.connection == nil, !guide.introSeen {
        IOSSetupIntroductionView(guide: guide)
      } else if model.phase == .library, guide.isGuiding {
        IOSSetupDoneView(guide: guide).safeAreaInset(edge: .top, spacing: 0) { stepBar(.done) }
      } else {
        phaseView
      }
    }
    .background(IOSDesign.canvas.ignoresSafeArea())
    .onReceive(
      NotificationCenter.default.publisher(for: .iosShowIntroduction).receive(
        on: DispatchQueue.main)
    ) { _ in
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

  @ViewBuilder
  private func stepBar(_ step: IOSSetupStep) -> some View {
    if guide.isGuiding {
      IOSSetupStepBar(current: step).padding(.top, 4).padding(.bottom, 8)
    }
  }

  @ViewBuilder
  private var phaseView: some View {
    Group {
      switch model.phase {
      case .connection:
        IOSConnectionView(browser: model.browser).safeAreaInset(edge: .top, spacing: 0) {
          stepBar(.connect)
        }
      case .trust: IOSServerTrustView().safeAreaInset(edge: .top, spacing: 0) { stepBar(.approve) }
      case .pairing:
        Group {
          if let request = model.deviceRequest {
            IOSDeviceRequestView(controller: request)
          } else {
            IOSPairingView()
          }
        }
        .safeAreaInset(edge: .top, spacing: 0) { stepBar(.approve) }
      case .setup: IOSServerSetupView()
      case .profiles: IOSProfilesView().safeAreaInset(edge: .top, spacing: 0) { stepBar(.profile) }
      case .library:
        VStack(spacing: 0) {
          IOSSecurityAlertBanner(center: securityAlerts)
          IOSDeviceRequestBanner(requests: model.waitingDevices)
          TabView(selection: $tab) {
            NavigationStack { IOSHomeView() }.tabItem { Label("Home", systemImage: "house.fill") }
              .badge(model.supportsWishes ? model.wishBadgeCount : 0)
              .tag(
                IOSLibraryTab.home)
            NavigationStack { IOSLibraryGrid(listing: model.movies, title: "Movies") }
              .tabItem { Label("Movies", systemImage: "film") }.tag(IOSLibraryTab.movies)
            NavigationStack { IOSLibraryGrid(listing: model.shows, title: "TV shows") }
              .tabItem { Label("TV shows", systemImage: "tv.fill") }.tag(IOSLibraryTab.shows)
            NavigationStack { IOSBrowseDestination(section: .search) }.tabItem {
              Label("Search", systemImage: "magnifyingglass")
            }.tag(IOSLibraryTab.search)
            IOSSettingsTab()
              .tabItem { Label("Settings", systemImage: "gearshape") }
              .tag(IOSLibraryTab.profile)
          }
          .modifier(IOSDownloadQualityDialog())
          .sheet(isPresented: $model.wishesPresented) {
            NavigationStack {
              IOSWishesView()
                .toolbar {
                  ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { model.wishesPresented = false }
                  }
                }
            }
          }
          .overlay {
            if guide.tourPending, !guide.isGuiding {
              IOSLibraryTour(tab: tabIndex) { guide.tourShown() }.transition(.opacity)
            }
          }
          .task(id: "\(model.session?.sessionId.uuidString ?? "")-\(scenePhase)") {
            if scenePhase == .active {
              securityAlerts.start(model: model)
            } else {
              securityAlerts.stop()
            }
          }
          .task(id: "devices-\(model.session?.sessionId.uuidString ?? "")-\(scenePhase)") {
            // The owner sees devices waiting to be let in, read every few seconds in front.
            guard
              IOSDeviceRequestNotice.shouldPoll(
                capabilities: model.capabilities, role: model.session?.user.role,
                active: scenePhase == .active)
            else { return }
            while !Task.isCancelled {
              if let client = model.client {
                await model.waitingDevices.reload { try await client.pendingDevicePairings() }
              }
              do { try await Task.sleep(for: IOSPendingDeviceRequests.interval) } catch { return }
            }
          }
          .onDisappear { securityAlerts.stop() }
          .onChange(of: model.requestedSettingsPage) { _, requested in
            if requested != nil { tab = .profile }
          }
          #if DEBUG
            .onAppear {
              switch IOSShowcasePage.current {
              case "movies": tab = .movies
              case "shows": tab = .shows
              default: break
              }
              if IOSUITestScenario.current == .admin { tab = .profile }
            }
          #endif
        }
      }
    }
  }
}

struct IOSConnectionView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.tarvenAppearance) private var appearance
  @ObservedObject var browser: IOSBonjourBrowser
  @State private var address = ""
  @State private var choosingOtherServer = false

  /// A saved server that is being reached, or is off, gets its own calm screen instead of the
  /// manual connection form.
  private var showsSavedServer: Bool {
    guard model.connection != nil, !choosingOtherServer else { return false }
    return model.savedServerUnreachable || (model.isBusy && model.error == nil)
  }

  var body: some View {
    Group {
      if showsSavedServer, let saved = model.connection {
        IOSSavedServerView(name: saved.name) {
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
    NavigationStack {
      List {
        Section {
          VStack(spacing: 10) {
            IOSMarkShape(mark: appearance.mark)
              .fill(.tarvenText, style: FillStyle(eoFill: true))
              .frame(width: 48, height: 48)
              .accessibilityHidden(true)
            Text("Tarven").font(IOSType.hero).foregroundStyle(.tarvenText)
            Text("Connect to the Tarven server on your home network.")
              .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(
                .center)
          }
          .frame(maxWidth: .infinity).padding(.vertical, 12)
          .listRowBackground(Color.clear)
        }
        if let error = model.error {
          Section { IOSErrorText(message: error).frame(maxWidth: .infinity) }
            .listRowBackground(Color.clear)
        }
        if let saved = model.connection {
          Section {
            Button {
              choosingOtherServer = false
              Task { await model.reconnect(userInitiated: true) }
            } label: {
              Label("Reconnect to \(saved.name)", tarvenIcon: "arrow.clockwise")
            }.disabled(model.isBusy)
          }
          .listRowBackground(IOSDesign.groupedRowBackground)
        }
        Section {
          ForEach(browser.servers) { server in
            Button {
              model.inspect(address: server.baseURL.absoluteString)
            } label: {
              HStack {
                Label(server.name, tarvenIcon: "server.rack").foregroundStyle(.tarvenText)
                Spacer()
                TarvenIcon("chevron.right", size: 15)
                  .foregroundStyle(.tarvenTextMuted)
                  .accessibilityHidden(true)
              }
            }.disabled(model.isBusy)
          }
          if browser.servers.isEmpty {
            HStack(spacing: 10) {
              if browser.errorMessage == nil { ProgressView() }
              Text(browser.errorMessage ?? "Looking for servers…").foregroundStyle(.tarvenTextMuted)
            }
          }
        } header: {
          Text("On this network")
        }
        .listRowBackground(IOSDesign.groupedRowBackground)
        Section {
          TextField(
            "Server address", text: $address,
            prompt: Text(verbatim: "tarven.local or 192.168.1.20").foregroundStyle(.tarvenTextMuted)
          )
          .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never)
          .autocorrectionDisabled().submitLabel(.go)
          .onSubmit { model.inspect(address: address) }
          Button("Connect") { model.inspect(address: address) }
            .disabled(model.isBusy || address.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: {
          Text("Server address")
        } footer: {
          if model.isBusy {
            HStack(spacing: 8) {
              ProgressView()
              Text("Connecting…")
            }
          } else {
            Text(
              "Usually tarven.local. The server also shows its address on its setup page and in its install output."
            )
          }
        }
        .listRowBackground(IOSDesign.groupedRowBackground)
      }
      .scrollDismissesKeyboard(.interactively)
      .scrollContentBackground(.hidden)
      .frame(maxWidth: IOSLayoutMetrics.readableContentMaxWidth)
      .frame(maxWidth: .infinity)
      .background(IOSDesign.canvas.ignoresSafeArea())
    }
  }
}

/// Connecting to the saved server, or telling plainly that it is off. While the hint shows, this
/// Apple TV keeps trying, so turning the server on or opening Tarven on a Mac is enough.
struct IOSSavedServerView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let name: String
  let chooseOtherServer: () -> Void

  var body: some View {
    IOSSetupScrollView {
      VStack(spacing: 20) {
        Spacer()
        if model.savedServerUnreachable {
          TarvenIcon("power", size: 44)
            .foregroundStyle(.tarvenTextMuted)
            .accessibilityHidden(true)
          TimelineView(.periodic(from: .now, by: 1)) { context in
            if let sent = model.wakeSignalSentAt,
              IOSWakeOnLan.Waking.isWaking(since: sent, now: context.date)
            {
              // Like the Mac: Tarven woke the server, how long that takes, and the seconds so far.
              VStack(spacing: 10) {
                Text("Waking “\(name)”…").font(IOSType.pageTitle).foregroundStyle(.tarvenText)
                  .multilineTextAlignment(.center)
                Text(IOSWakeOnLan.Waking.hint)
                  .font(IOSType.body).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(
                    .center)
                Text(IOSWakeOnLan.Waking.elapsed(since: sent, now: context.date))
                  .font(IOSType.caption).monospacedDigit().foregroundStyle(.tarvenTextMuted)
              }
              .frame(maxWidth: 420)
            } else {
              VStack(spacing: 10) {
                Text(
                  model.savedServerAppHost.map { "Start Tarven on your \($0)" }
                    ?? "The server is off"
                )
                .font(IOSType.pageTitle)
                .foregroundStyle(.tarvenText)
                .multilineTextAlignment(.center)
                Text(
                  model.savedServerAppHost.map {
                    "“\(name)” runs inside the Tarven app on a \($0). Open Tarven there, or wake the \($0), and Tarven connects by itself."
                  }
                    ?? "“\(name)” isn’t answering. Turn on the computer the server runs on, or wake it from another device."
                )
                .font(IOSType.body).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(
                  .center)
                Text("Tarven connects by itself as soon as the server is on.")
                  .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(
                    .center)
              }
              .frame(maxWidth: 420)
            }
          }
          ZStack {
            if model.isWakingServer {
              ProgressView("Wake signal sent. Waiting for the server…")
            } else if model.isBusy {
              ProgressView("Waiting for the server…")
            } else if dynamicTypeSize.isAccessibilitySize {
              VStack(spacing: 12) {
                wakeActions(fullWidth: true)
              }
            } else {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { wakeActions(fullWidth: false) }
                VStack(spacing: 12) { wakeActions(fullWidth: true) }
              }
            }
          }.frame(minHeight: 56)
        } else {
          ProgressView().controlSize(.large)
          Text("Connecting to \(name)…").font(IOSType.section).foregroundStyle(.tarvenText)
            .multilineTextAlignment(.center)
        }
        Spacer()
        if model.canWatchOffline {
          Button {
            model.enterOfflineMode()
          } label: {
            Label("Watch downloads", tarvenIcon: "arrow.down.circle")
          }
          .buttonStyle(IOSButtonStyle(kind: .secondary))
          .accessibilityIdentifier("server-watch-downloads")
        }
        Button("Connect to another server", action: chooseOtherServer)
          .buttonStyle(IOSPlainButtonStyle())
          .frame(minHeight: 44)
          .accessibilityIdentifier("tv-other-server")
      }
    }
    .accessibilityIdentifier("tv-server-asleep")
    .task(id: "\(model.savedServerUnreachable)-\(scenePhase)") {
      // Tries again every 20 seconds while the hint is shown.
      guard model.savedServerUnreachable, scenePhase == .active else { return }
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(20)) } catch { return }
        guard !Task.isCancelled, scenePhase == .active else { return }
        if !model.isBusy { await model.reconnect() }
      }
    }
  }

  @ViewBuilder
  private func wakeActions(fullWidth: Bool) -> some View {
    if model.wakeOnLanStatus.canWake {
      Button {
        Task { await model.wakeServerNow() }
      } label: {
        Label("Wake server", tarvenIcon: "power")
      }
      .buttonStyle(IOSButtonStyle(kind: .primary, fullWidth: fullWidth))
      .accessibilityIdentifier("server-wake")
    }
    Button("Try again") { Task { await model.reconnect(userInitiated: true) } }
      .buttonStyle(
        IOSButtonStyle(
          kind: model.wakeOnLanStatus.canWake ? .secondary : .primary, fullWidth: fullWidth)
      )
      .accessibilityIdentifier("tv-server-retry")
  }
}

struct IOSServerTrustView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.tarvenCorners) private var corners

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    IOSSetupScrollView {
      VStack(spacing: 22) {
        Spacer()
        TarvenIcon("lock.shield", size: 44).foregroundStyle(.tarvenTextMuted)
          .accessibilityHidden(true)
        VStack(spacing: 6) {
          Text(model.inspected?.info.name ?? "Tarven server").font(IOSType.pageTitle)
            .foregroundStyle(.tarvenText)
            .multilineTextAlignment(.center)
          Text(model.inspected?.baseURL.host ?? "").font(IOSType.caption)
            .foregroundStyle(.tarvenTextMuted)
            .multilineTextAlignment(.center)
        }
        VStack(spacing: 10) {
          Text(
            "Compare it with the fingerprint on the server's setup page (tarven.local in a browser) or in its install output."
          )
          .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
          Text(IOSServerIdentity.display(model.inspected?.fingerprint ?? ""))
            .font(IOSType.monoCompact)
            .foregroundStyle(.tarvenText)
            .multilineTextAlignment(.center).textSelection(.enabled)
            .padding(14).frame(maxWidth: .infinity)
            .background(.tarvenField, in: shape)
            .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
        }
        if let error = model.error { IOSErrorText(message: error) }
        Spacer()
        VStack(spacing: 10) {
          Button("Trust and continue") { model.beginPairing() }
            .buttonStyle(IOSButtonStyle(kind: .primary, fullWidth: true))
          Button("Back") { model.cancelPairing() }
            .buttonStyle(IOSButtonStyle(kind: .secondary, fullWidth: true))
        }.disabled(model.isBusy)
      }
    }
    .iosBackCommand { model.cancelPairing() }
  }
}

struct IOSPairingView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.tarvenAppearance) private var appearance
  @Environment(\.tarvenCorners) private var corners
  @State private var code = ""
  @FocusState private var focused: Bool
  @ScaledMetric(relativeTo: .largeTitle) private var codeFontSize: CGFloat = 34

  var body: some View {
    let fieldShape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    ScrollView {
      VStack(spacing: 20) {
        if !focused {
          TarvenIcon(
            IOSDesign.isPad ? "ipad.badge.checkmark" : "iphone.badge.checkmark", size: 44
          )
          .foregroundStyle(.tarvenTextMuted)
          .accessibilityHidden(true)
        }
        VStack(spacing: 6) {
          Text("Enter the code").font(IOSType.pageTitle).foregroundStyle(.tarvenText)
            .multilineTextAlignment(.center)
          Text("Another Tarven app or the browser shows the code; you type it here.")
            .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
        }
        VStack(alignment: .leading, spacing: 6) {
          IOSPairingStep(
            number: 1,
            text:
              "In another Tarven app or the browser, open Settings › Profiles and devices › Add a device."
          )
          IOSPairingStep(
            number: 2,
            text: "Create a code there. On a server without a screen, run tarven pair.")
          IOSPairingStep(
            number: 3, text: "Type the 8 digits below. A code works once and for five minutes.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        TextField("8-digit code", text: $code)
          .keyboardType(.numberPad).textContentType(.oneTimeCode)
          .font(IOSType.mono(size: min(codeFontSize, 42), relativeTo: .largeTitle))
          .foregroundStyle(.tarvenText)
          .minimumScaleFactor(0.6)
          .multilineTextAlignment(.center)
          .padding(.vertical, 12).padding(.horizontal, 12).frame(maxWidth: .infinity)
          .background(.tarvenField, in: fieldShape)
          .overlay { fieldShape.strokeBorder(.tarvenLine, lineWidth: 1) }
          .focused($focused)
          .onChange(of: code) { _, value in
            let digits = String(value.filter(\.isNumber).prefix(8))
            if digits != value { code = digits }
          }
          .onSubmit { model.pair(code: code) }
          .accessibilityLabel("Pairing code")
          .accessibilityIdentifier("pairing-code")
        if let error = model.error { IOSErrorText(message: error) }
        VStack(spacing: 10) {
          Button {
            focused = false
            model.pair(code: code)
          } label: {
            if model.isBusy {
              ProgressView()
                .tint(IOSPalette.onAccent(for: appearance.accent).color)
                .accessibilityLabel("Pairing")
            } else {
              Text("Pair this \(IOSDesign.deviceName)")
            }
          }
          .buttonStyle(IOSButtonStyle(kind: .primary, fullWidth: true))
          .disabled(code.count != 8 || model.isBusy)
          Button("Cancel") { model.cancelPairing() }
            .buttonStyle(IOSButtonStyle(kind: .secondary, fullWidth: true))
        }
        .padding(.top, 4)
      }
      .padding(.horizontal, IOSDesign.margin(for: sizeClass))
      .padding(.top, focused ? 12 : 24)
      .padding(.bottom, 24)
      .frame(maxWidth: 420)
      .frame(maxWidth: .infinity)
    }
    .clipped()
    .background(IOSDesign.canvas.ignoresSafeArea())
    .scrollDismissesKeyboard(.interactively)
    .iosNumberPadDone { focused = false }
    .onAppear {
      if !IOSDesign.isPad { focused = true }
    }
    .iosBackCommand { model.cancelPairing() }
  }
}

private struct IOSPairingStep: View {
  let number: Int
  let text: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text("\(number).").monospacedDigit().foregroundStyle(.tarvenTextMuted)
      Text(text).foregroundStyle(.tarvenText).fixedSize(horizontal: false, vertical: true)
    }
    .font(IOSType.caption)
  }
}

struct IOSErrorText: View {
  let message: String
  var body: some View {
    Text(message).font(IOSType.caption).foregroundStyle(.tarvenDangerText).multilineTextAlignment(
      .center
    )
    .accessibilityAddTraits(.updatesFrequently)
  }
}

/// Keeps setup actions reachable when the keyboard, rotation or larger text reduces the space.
struct IOSSetupScrollView<Content: View>: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @ViewBuilder let content: Content

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        content
          .padding(IOSDesign.margin(for: sizeClass))
          .frame(maxWidth: 520)
          .frame(maxWidth: .infinity, minHeight: geometry.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
      .scrollDismissesKeyboard(.interactively)
    }
  }
}
