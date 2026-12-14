import SwiftUI

struct RootView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject private var appearanceStore = TarvenAppearanceStore.shared
  @AppStorage(GeneralPreferenceKeys.reduceHeroMotion) private var appReduceMotion = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @State private var introductionReplay: UUID?

  private var guide: SetupGuide { model.setupGuide }

  /// Power, Languages and AI Subtitles follow Your Media while this Mac's server is set up.
  private var showsHostExtras: Bool {
    model.profile != nil
      && guide.showsHostExtras(
        hosting: model.isLocalHost, isOwner: model.profile?.user?.role == .owner)
  }

  /// Which of the screens below is showing; a change fades from one to the next.
  private var phase: String {
    if model.isImportPreviewUITest { return "fixture" }
    if model.offlineMode != nil { return "offline" }
    if model.isStarting { return "starting" }
    if model.operatingMode == nil { return guide.introSeen ? "mode" : "intro" }
    if model.operatingMode == .host && model.profile == nil { return "host-setup" }
    if model.isSwitchingProfile { return "switching" }
    if model.requiresProfileSelection { return "profiles" }
    if model.needsInitialLibrarySetup, model.canManageStorage { return "first-library" }
    if showsHostExtras { return "host-extras" }
    if model.profile == nil { return "connect" }
    if guide.isGuiding && model.isLocalHost { return "finish" }
    return "library"
  }

  var body: some View {
    let _ = StartupTrace.mark("root.body")
    ZStack {
      TarvenBackdrop()

      Group {
        if model.isImportPreviewUITest {
          #if DEBUG
            ImportPreviewView.uiTestFixture
          #endif
        } else if model.offlineMode != nil {
          OfflineModeView()
        } else if model.isStarting {
          // Opening Tarven usually finishes before anything could be read: the progress appears
          // only when it takes longer, or at once while a sleeping server is woken.
          DelayedStartupProgress(immediate: model.connectionStatus?.isWaking == true) {
            TarvenIcon("play.rectangle.on.rectangle.fill")
              .font(.system(size: 46, weight: .medium))
              .symbolRenderingMode(.hierarchical)
              .foregroundStyle(.white.opacity(0.86))
            ServerConnectionStatusText(
              status: model.connectionStatus, serverName: model.profile?.name)
            ProgressView()
              .controlSize(.small)
            HStack(spacing: 12) {
              if case .waking = model.connectionStatus {
                Button("Stop waiting") { model.stopWaitingForServer() }
                  .accessibilityIdentifier("server-stop-waiting")
              }
              WatchOfflineButton()
            }
          }
        } else if model.operatingMode == nil {
          if guide.introSeen {
            OperatingModeView()
          } else {
            SetupIntroductionView(guide: guide)
          }
        } else if model.operatingMode == .host && model.profile == nil {
          NativeHostSetupView().setupStep(.secure, guide: guide, hosting: true)
        } else if model.isSwitchingProfile {
          ProgressView("Switching profile…")
            .accessibilityIdentifier("profile-switch-progress")
        } else if model.requiresProfileSelection {
          ProfilePickerView()
            .setupStep(
              model.isLocalHost ? .pin : .profile, guide: guide, hosting: model.isLocalHost)
        } else if model.needsInitialLibrarySetup, model.canManageStorage {
          InitialLibrarySetupView().setupStep(.media, guide: guide, hosting: true)
        } else if showsHostExtras {
          HostSetupExtrasView(guide: guide)
        } else if model.profile == nil {
          ConnectionView().setupStep(.connect, guide: guide, hosting: false)
        } else if guide.isGuiding && model.isLocalHost {
          SetupFinishView(
            guide: guide, offersPeople: SetupFinishView.offersPeople(model: model, guide: guide))
        } else {
          LibraryShellView()
        }
      }
      // Moving between starting, choosing a profile and the library fades instead of cutting.
      .id(phase)
      // A Mac that joins a server someone already set up asks nothing more after "Who's
      // watching?": the library opens and the tour is offered once (owner, 30.11.2026).
      .task(id: phase) {
        if phase == "library", guide.isGuiding, !model.isLocalHost { guide.finish() }
      }
      .transition(.opacity)
      // Under Settings the library isn't drawn: its hero and blurred sidebar no longer redraw
      // with every frame of Settings (audit M3). It keeps its state and shows again at once.
      .opacity(
        model.isSettingsPresented && model.playback == nil && model.offlineMode == nil
          && model.wrappedLaunch == nil ? 0 : 1
      )
      .accessibilityHidden(
        model.playback != nil || model.isSettingsPresented || model.wrappedLaunch != nil)

      if let replay = introductionReplay {
        SetupIntroductionView(guide: guide, replay: true) { introductionReplay = nil }
          .id(replay)
          .transition(.opacity)
          .zIndex(6)
      }

      if model.isSettingsPresented, model.offlineMode == nil {
        // Settings appear at once, as System Settings does. Building the whole window of text and
        // controls while it faded and slid made every frame redraw and stutter (audit M3).
        AppSettingsView(initialCategory: model.requestedSettingsCategory)
          .transition(.identity)
          // Opened while a title plays or during Wrapped (⌘, or the menu), Settings
          // cover the full-window overlay too; Done or Esc returns to it.
          .zIndex(
            AppMenuCommandPolicy.settingsCoversFullWindowOverlay(
              isPlaying: model.playback != nil,
              isInWrapped: model.wrappedLaunch != nil) ? 11 : 5)
      }

      // Wrapped takes the whole window, over the library and Settings.
      if model.playback == nil, !model.requiresProfileSelection, let launch = model.wrappedLaunch {
        WrappedStoryView(launch: launch)
          .id(launch.id)
          .transition(.opacity)
          .zIndex(9)
      }

      if let profile = model.profile, let playback = model.playback {
        PlayerView(profile: profile, presentation: playback)
          // Each title gets its own player.
          .id(playback.id)
          .transition(.opacity)
          .zIndex(10)
      }

      if model.profile != nil, model.playback == nil, !model.requiresProfileSelection,
        model.offlineMode == nil
      {
        DeviceRequestBanner(requests: model.pendingDeviceRequests)
          .padding(.horizontal, 24)
          .padding(.bottom, 24)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
          .zIndex(8)
      }

      if model.isResting || model.isLeavingRest {
        TarvenRestView()
          .transition(.opacity)
          .zIndex(20)
      }
    }
    .background(TarvenWindowChrome(theme: appearanceStore.appearance.theme))
    .environment(\.tarvenAppReduceMotion, appReduceMotion)
    .tarvenFullWindowCanvas()
    .tarvenRemoveEmptyWindowToolbar()
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.playback)
    .animation(nil, value: model.isSettingsPresented)
    .onChange(of: model.isSettingsPresented) { _, presented in
      if !presented, model.playback != nil {
        NotificationCenter.default.post(name: .tarvenPlayerReclaimKeyboard, object: nil)
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.isResting)
    .tarvenAnimation(TarvenMotion.page, value: model.wrappedLaunch)
    .tarvenAnimation(TarvenMotion.standard, value: phase)
    .tarvenAppearanceRoot(appearanceStore.appearance)
    .onChange(of: appearanceStore.appearance.mark, initial: true) { _, mark in
      TarvenDockIcon.apply(mark)
    }
    // While playing, the window may shrink to a 16:9 picture-in-picture size; a library minimum
    // combined with the 16:9 ratio would leave macOS no valid size when the edge is dragged.
    .frame(
      minWidth: model.playback == nil ? 760 : 320, minHeight: model.playback == nil ? 560 : 180
    )
    // Switching profile or server from Settings shows that screen instead.
    .onChange(of: model.requiresProfileSelection) { _, selecting in
      if selecting { model.isSettingsPresented = false }
    }
    .onChange(of: model.profile?.serverId) { _, _ in model.isSettingsPresented = false }
    // The tour's pages come first after the first connection; the spotlight tour follows them.
    .onChange(of: guide.tourPending, initial: true) { _, pending in
      if pending, !guide.isGuiding, model.profile != nil { model.isGuidePresented = true }
    }
    .sheet(isPresented: $model.isGuidePresented) {
      TarvenGuideSheet(
        pages: TarvenGuide.pages(owner: model.profile?.user?.role == .owner),
        onSkip: { guide.tourShown() }
      )
      .environmentObject(model)
    }
    .sheet(isPresented: $model.isKeyboardShortcutsPresented) {
      KeyboardShortcutsSheet()
    }
    .sheet(item: $model.downloadChoice) { choice in
      DownloadQualitySheet(choice: choice).environmentObject(model)
    }
    .onReceive(NotificationCenter.default.publisher(for: .tarvenShowIntroduction)) { _ in
      model.isSettingsPresented = false
      introductionReplay = UUID()
    }
    // Focusing Tarven starts an idle hosted server again; AppModel handles leaving rest once.
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      Task {
        await model.resumeIdleHost()
      }
    }
    .task { await model.resumeIdleHost() }
    // The owner sees devices waiting to be let in ("device-requests-v1").
    .task(id: deviceRequestWatch) {
      guard deviceRequestWatch != nil else {
        model.pendingDeviceRequests.clear()
        return
      }
      await model.watchDeviceRequests()
    }
    // This Mac does the server's AI subtitles while the owner turned it on ("ai-helper-v1").
    .task(id: aiHelperRun) {
      guard aiHelperRun != nil, let device = model.aiHelperConnection else { return }
      await model.aiHelper.run(
        transport: ServerAIHelperTransport(client: APIClient(profile: device))
      ) {
        AIHelperController.Conditions(
          power: .current(),
          onlyWhilePluggedIn: UserDefaults.standard.object(
            forKey: AIHelperController.onlyWhilePluggedInKey) as? Bool ?? true,
          playing: model.playback != nil, hours: .chosen(),
          lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
          thermalState: ProcessInfo.processInfo.thermalState)
      }
    }
  }

  @AppStorage(AIHelperController.enabledKey) private var aiHelperEnabled = false

  private var deviceRequestWatch: String? {
    guard !model.isResting, !model.isSystemAsleep, model.offlineMode == nil,
      let profile = model.profile, profile.user?.role == .owner,
      model.libraryCapabilities.contains(ServerFeatureNames.deviceRequests)
    else { return nil }
    return "\(profile.serverId)/\(profile.sessionId)"
  }

  private var aiHelperRun: String? {
    guard aiHelperEnabled, !model.isResting, !model.isSystemAsleep, model.offlineMode == nil,
      model.libraryCapabilities.contains(ServerFeatureNames.aiHelper),
      let device = model.aiHelperConnection
    else { return nil }
    return "\(device.serverId)/\(device.sessionId)"
  }
}

/// Watch Downloads Offline: offered while Tarven looks for, wakes or waits for its server, when
/// this Mac has downloads of it.
struct WatchOfflineButton: View {
  @EnvironmentObject private var model: AppModel
  var prominent = false

  var body: some View {
    if model.canOfferOfflineMode {
      if prominent {
        button.buttonStyle(TarvenPrimaryActionButtonStyle())
      } else {
        button.buttonStyle(.bordered)
      }
    }
  }

  private var button: some View {
    Button {
      model.openOfflineMode()
    } label: {
      Label("Watch downloads offline", tarvenIcon: "arrow.down.circle")
    }
    .help("Stop looking for the server and show only the titles downloaded to this Mac")
    .accessibilityIdentifier("open-offline-mode")
  }
}

extension Notification.Name {
  /// Settings › About › Show Introduction.
  static let tarvenShowIntroduction = Notification.Name("TarvenShowIntroduction")
}

extension View {
  /// Puts the guided setup's step bar above a setup screen while the assistant guides.
  func setupStep(_ step: SetupStep, guide: SetupGuide, hosting: Bool) -> some View {
    modifier(SetupStepModifier(step: step, guide: guide, hosting: hosting))
  }
}

private struct SetupStepModifier: ViewModifier {
  let step: SetupStep
  @ObservedObject var guide: SetupGuide
  let hosting: Bool

  func body(content: Content) -> some View {
    content.overlay(alignment: .top) {
      if guide.isGuiding {
        let steps = guide.steps(hosting: hosting)
        SetupStepBar(steps: steps, current: step) {
          guide.skip()
        }
        .padding(.top, 14)
      }
    }
  }
}

/// Readable elapsed time and guidance on the server wake screen.
enum ServerWakeStatusPresentation {
  static func elapsedText(seconds: Int) -> String {
    let clamped = max(0, seconds)
    if clamped < 60 { return "\(clamped) s" }
    let hours = clamped / 3_600
    let minutes = (clamped % 3_600) / 60
    let remainingSeconds = clamped % 60
    if hours > 0 {
      return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h"
    }
    return remainingSeconds > 0 ? "\(minutes) min \(remainingSeconds) s" : "\(minutes) min"
  }

  static func guidance(elapsedSeconds: Int) -> String {
    if elapsedSeconds >= 120 {
      return
        "This is taking longer than usual. Check that the server computer is turned on and Wake-on-LAN is enabled, or choose Stop Waiting."
    }
    return
      "From sleep it usually answers within half a minute. If it was turned off, the computer needs one to two minutes to start."
  }
}

/// The startup progress, shown only after a moment, so a quick start shows no flash of text.
private struct DelayedStartupProgress<Content: View>: View {
  let immediate: Bool
  @ViewBuilder let content: () -> Content
  @State private var visible = false

  var body: some View {
    VStack(spacing: 22) { content() }
      .opacity(visible || immediate ? 1 : 0)
      .accessibilityIdentifier("startup-progress")
      .task {
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.25)) { visible = true }
      }
  }
}

/// Says what opening Tarven is doing: reaching the server, waking it, loading the library.
struct ServerConnectionStatusText: View {
  @Environment(\.tarvenContrast) private var contrast
  let status: ServerConnectionStatus?
  let serverName: String?

  var body: some View {
    VStack(spacing: 8) {
      switch status {
      case .waking(let since):
        Text("Waking \(name)…")
          .font(.tarven(.title2, emphasized: true))
        TimelineView(.periodic(from: since, by: 1)) { context in
          let elapsed = max(0, Int(context.date.timeIntervalSince(since)))
          VStack(spacing: 8) {
            Text(ServerWakeStatusPresentation.guidance(elapsedSeconds: elapsed))
              .font(.tarven(.callout))
              .foregroundStyle(TarvenDesign.mutedText(for: contrast))
              .fixedSize(horizontal: false, vertical: true)
            Text(ServerWakeStatusPresentation.elapsedText(seconds: elapsed))
              .font(.tarven(.footnote).monospacedDigit())
              .foregroundStyle(TarvenDesign.subtleText(for: contrast))
          }
        }
      case .loading:
        Text("Opening Tarven")
          .font(.tarven(.title2, emphasized: true))
        Text("Loading your library from \(name)…")
          .font(.tarven(.callout))
          .foregroundStyle(TarvenDesign.mutedText(for: contrast))
          .fixedSize(horizontal: false, vertical: true)
      case .connecting:
        Text("Opening Tarven")
          .font(.tarven(.title2, emphasized: true))
        Text("Connecting to \(name)…")
          .font(.tarven(.callout))
          .foregroundStyle(TarvenDesign.mutedText(for: contrast))
          .fixedSize(horizontal: false, vertical: true)
      case nil:
        Text("Opening Tarven")
          .font(.tarven(.title2, emphasized: true))
        Text("Preparing your private library…")
          .font(.tarven(.callout))
          .foregroundStyle(TarvenDesign.mutedText(for: contrast))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: 420)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("server-connection-status")
  }

  private var name: String { serverName ?? "your server" }
}
