import AVKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PlayerView: View {
  @Environment(\.tarvenCorners) private var corners
  private let profile: StoredServerProfile
  @EnvironmentObject private var model: AppModel
  @StateObject private var controller: PlaybackController
  @StateObject private var sceneNotes: SceneNotesController
  @StateObject private var previews = ScrubPreviewController()
  @State private var hoverPosition: Double?
  @State private var notesPresented = false
  @State private var upNextMedia: CatalogItemSummary?
  @State private var notesNavigationRevision: UInt64 = 0
  @ObservedObject private var preferencesStore = PlaybackPreferencesStore.shared
  @State private var controlsVisible = true
  @State private var isScrubbing = false
  @State private var scrubPosition: Double = 0
  @State private var previewControlsHeight: CGFloat?
  @State private var hideTask: Task<Void, Never>?
  @State private var windowPresentation = PlayerWindowPresentation()
  @State private var fullScreenKeyboard = PlayerFullScreenKeyboard()
  @State private var isNativeFullScreen = false
  @State private var openedInFullScreen = false
  @State private var isPictureInPicture = false
  @State private var isAdjustingVolume = false
  @State private var controlsPolicy = PlayerControlsPolicy()
  @FocusState private var focusedControl: String?
  @StateObject private var cursor = PlayerCursorCoordinator()
  @State private var confirmProgressReplacement = false
  @State private var videoSize: CGSize = .zero
  /// Cinema mode's ad and trailers, shown before the film starts.
  @State private var preShow: CinemaPreShow?
  @State private var hudStatus: PlayerHUDStatus?
  @State private var hudTask: Task<Void, Never>?
  @State private var transitioningToNextTitle = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenReduceTransparency) private var reduceTransparency

  init(profile: StoredServerProfile, presentation: PlaybackPresentation) {
    self.profile = profile
    _sceneNotes = StateObject(
      wrappedValue: SceneNotesController(profile: profile, mediaId: presentation.mediaId))
    #if DEBUG
      if CinemaUITestFixture.playsSimulatedTitles {
        _controller = StateObject(
          wrappedValue: CinemaUITestFixture.player(profile: profile, presentation: presentation))
        return
      }
    #endif
    if let id = presentation.offlineID, let title = OfflineDownloads.shared.title(id) {
      // A download plays through the same player, with the file and progress on this Mac.
      let engine = VLCPlaybackEngine()
      engine.profileScope = profile.user?.id ?? profile.serverId
      _controller = StateObject(
        wrappedValue: PlaybackController(
          client: OfflinePlaybackClient(profile: profile, title: title),
          presentation: presentation, engine: engine,
          preferences: PlaybackPreferencesStore.shared.preferences,
          relayFactory: { _, _ in OfflineFileRelay(title: title) },
          previewRelayFactory: { _, _ in OfflineFileRelay(title: title) }))
      return
    }
    _controller = StateObject(
      wrappedValue: PlaybackController(profile: profile, presentation: presentation))
  }

  var body: some View {
    GeometryReader { geometry in
      let viewport = geometry.size
      ZStack {
        Color.black
          .frame(width: viewport.width, height: viewport.height)
        PlayerVideoSurface(
          controller: controller,
          onInteraction: {
            controller.noteViewerInput()
            revealControls()
          },
          onPointer: { inside, moved in
            if moved { controller.noteViewerInput() }
            updateCursorEnvironment()
            cursor.pointer(inside: inside, physicallyMoved: moved)
          },
          onKeyDown: handleKey,
          onPrimaryClick: handlePrimaryVideoClick,
          onDoubleClick: handleVideoDoubleClick
        )
        .frame(width: viewport.width, height: viewport.height)
        .onGeometryChange(for: CGSize.self) {
          $0.size
        } action: { size in
          videoSize = size
          controller.setVideoFill(preferencesStore.preferences.fillsScreen, size: size)
        }
        .onChange(of: preferencesStore.preferences.fillsScreen) { _, fills in
          controller.setVideoFill(fills, size: videoSize)
        }

        stageOverlays(in: viewport)
      }
      .frame(width: viewport.width, height: viewport.height)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .ignoresSafeArea()
    .background(
      PlayerWindowAccessor { window in
        guard !cursor.isRetired else { return }
        windowPresentation.apply(to: window)
        isNativeFullScreen = window.styleMask.contains(.fullScreen)
        // Settings › Playback › Open Player in Full Screen, once when the player opens.
        if !openedInFullScreen, preferencesStore.preferences.opensFullScreen {
          openedInFullScreen = true
          if !isNativeFullScreen { DispatchQueue.main.async { toggleFullScreen() } }
        }
        fullScreenKeyboard.install(
          on: window,
          isBlocked: {
            notesPresented || confirmProgressReplacement || model.isSettingsPresented
              || controlsPolicy.holds.contains("diagnostics-export")
              || controlsPolicy.holds.contains { $0.hasPrefix("menu-") }
          }, onToggle: toggleFullScreen)
        updateCursorEnvironment()
      }
    )
    // The player is always dark, whatever the app's theme (DESIGN.md).
    .environment(\.colorScheme, .dark)
    .focusedSceneObject(episodeShortcutController)
    .contextMenu {
      Button("Export playback diagnostics…") { exportPlaybackDiagnostics() }
        .accessibilityIdentifier("player-export-diagnostics")
    }
    .task {
      PlaybackShutdownCoordinator.shared.register(controller)
      if ProcessInfo.processInfo.environment["TARVEN_UI_TEST_MODE"] == nil {
        let loader = model.artworkLoader
        SystemMediaPlaybackCoordinator.shared.register(controller) { artwork in
          try await loader.image(for: artwork, profile: profile, width: 640)
        }
      }
      revealControls()
      sceneNotes.reload()
      await runPreShow()
      guard !Task.isCancelled else { return }
      await controller.start()
    }
    .onChange(of: controller.showsStartScreen) { _, waiting in
      if !waiting { preShow?.filmStarted() }
    }
    .onDisappear {
      preferencesStore.levelingChosenInPlayer = nil
      preShow?.stop()
      hideTask?.cancel()
      hudTask?.cancel()
      sceneNotes.stop()
      previews.reset()
      cursor.retire()
      fullScreenKeyboard.retire()
      PlaybackShutdownCoordinator.shared.unregister(controller)
      SystemMediaPlaybackCoordinator.shared.unregister(controller)
      if !transitioningToNextTitle { windowPresentation.restore() }
      model.reportPlayerPlaying(false)
      Task { await controller.shutdown() }
    }
    .modifier(
      PlayerWindowNotificationsModifier(
        windowProvider: { windowPresentation.window },
        onFullScreenChanged: { isNativeFullScreen = $0 },
        onSuspendCursor: suspendCursorHiding,
        onResumeCursor: updateCursorEnvironment,
        onWillClose: { cursor.retire() })
    )
    .modifier(
      PlayerPlaybackObserversModifier(
        controller: controller,
        model: model,
        preShowActive: preShow != nil,
        previewBucket: previewPosition.map { previews.bucket(for: Int64($0)) },
        onRevealControls: { revealControls(scheduleHide: $0) },
        onClosePlayer: closePlayer,
        onPlaySuggestion: { playSuggestion($0) },
        onLoadSuggestions: { await loadSuggestions() },
        onAdvanceSceneNotes: advanceSceneNotes,
        onMediaChanged: {
          sceneNotes.changeMedia(controller.presentation.mediaId)
          configurePreviews()
        },
        onConfigurePreviews: configurePreviews,
        onRequestPreview: {
          if let position = previewPosition { previews.request(at: Int64(position)) }
        },
        onReloadSceneNotes: { sceneNotes.reload() })
    )
    .onChange(of: notesPresented) { interaction("scene-notes", active: notesPresented) }
    .modifier(PlayerAudioPreferencesModifier(preferences: preferencesStore, controller: controller))
    .onChange(of: preferencesStore.preferences.controlsAutoHideDelay) {
      revealControls()
    }
    .onChange(of: focusedControl) { interaction("keyboard", active: focusedControl != nil) }
    .onChange(of: confirmProgressReplacement) {
      interaction("progress-confirmation", active: confirmProgressReplacement)
    }
    .alert("Replace the server playback position?", isPresented: $confirmProgressReplacement) {
      Button("Use current position") { Task { await controller.useCurrentProgress() } }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "Another device changed this title's progress. Use the position currently shown in this player instead? Your local draft remains saved if you cancel."
      )
    }
  }

  @ViewBuilder
  private func stageOverlays(in viewport: CGSize) -> some View {
    let isCompact = isCompactViewport(viewport)

    ZStack {
      if startScreenVisible {
        PlayerStartScreen(reduceMotion: reduceMotion)
          .frame(width: viewport.width, height: viewport.height)
          .transition(.opacity)
      }

      if let preShow {
        CinemaPreShowView(
          show: preShow, reduceMotion: reduceMotion, onClose: { closePlayer() }
        )
        .frame(width: viewport.width, height: viewport.height)
        .transition(.opacity)
        // Moving the pointer shows it again over the pre-show, and it hides after a while.
        .onContinuousHover { phase in
          updateCursorEnvironment()
          if case .active = phase {
            cursor.pointer(inside: true, physicallyMoved: true)
            revealControls()
          } else {
            cursor.pointer(inside: false, physicallyMoved: false)
          }
        }
      }

      if preShow == nil,
        controlsVisible || controller.isPreparing || controller.errorMessage != nil
      {
        Group {
          if isCompact {
            compactControls(in: viewport)
          } else {
            controls(in: viewport)
          }
        }
        .frame(width: viewport.width, height: viewport.height)
        .transition(.opacity)
      }

      if let upNext = controller.upNext, controller.errorMessage == nil {
        upNextCard(upNext, in: viewport)
          .padding(.trailing, isCompact ? 14 : 28)
          .padding(
            .bottom,
            controlsVisible
              ? (isCompact ? 74 : Self.overlayBottomWithControls) : (isCompact ? 16 : 40)
          )
          .frame(width: viewport.width, height: viewport.height, alignment: .bottomTrailing)
          .transition(.opacity)
      }

      if controller.showsSuggestionCard, let first = controller.suggestions.first,
        controller.errorMessage == nil
      {
        PlayerSuggestionCardOverlayView(
          suggestion: first,
          viewport: viewport,
          reduceTransparency: reduceTransparency,
          onPlay: { playSuggestion(first.item) },
          onWatchCredits: { controller.dismissSuggestionCard() },
          onDone: { finishWithoutSuggestion() },
          onHoverChanged: { interaction("suggestion-hover", active: $0) }
        )
        .padding(.trailing, isCompact ? 14 : 28)
        .padding(
          .bottom,
          controlsVisible
            ? (isCompact ? 74 : Self.overlayBottomWithControls) : (isCompact ? 16 : 40)
        )
        .frame(width: viewport.width, height: viewport.height, alignment: .bottomTrailing)
        .transition(.opacity)
      }

      if controller.showsSuggestionEndScreen, !controller.suggestions.isEmpty {
        PlayerSuggestionEndOverlayView(
          suggestions: controller.suggestions,
          viewport: viewport,
          onPlay: { playSuggestion($0) },
          onClose: { closePlayer() }
        )
        .frame(width: viewport.width, height: viewport.height)
        .transition(.opacity)
      }

      PlayerHUDAndCuesOverlayView(
        viewport: viewport,
        isCompact: isCompact,
        controlsVisible: controlsVisible,
        showsGoodNight: controller.showsGoodNight,
        lastTitleNote: controller.lastTitleNote,
        hudStatus: hudStatus,
        sceneNoteCueText: sceneNotes.cueText,
        reduceTransparency: reduceTransparency
      )

      if controller.asksStillWatching {
        PlayerStillWatchingOverlayView(
          reduceTransparency: reduceTransparency,
          onStop: { closePlayer() },
          onContinue: { controller.continueWatching() }
        )
        .frame(width: viewport.width, height: viewport.height)
        .transition(.opacity)
      }

      if controller.showsGoodNight {
        PlayerGoodNightOverlayView(
          profileName: profile.user?.shownName ?? "",
          isSleepTimer: controller.showsSleepTimerGoodNight,
          sleepTimerEndedStatus: controller.sleepTimerEndedStatus,
          screenTime: controller.screenTime,
          onDone: { goodNightDone() }
        )
        .frame(width: viewport.width, height: viewport.height)
        .transition(.opacity)
      }

      // Skip Intro stays in view while the intro plays, also after the controls have hidden.
      if controller.showsSkipIntro, controller.upNext == nil, controller.errorMessage == nil,
        preShow == nil
      {
        skipIntroButton
          .padding(.trailing, isCompact ? 14 : 28)
          .padding(
            .bottom,
            controlsVisible
              ? (isCompact ? 74 : Self.overlayBottomWithControls) : (isCompact ? 16 : 40)
          )
          .frame(width: viewport.width, height: viewport.height, alignment: .bottomTrailing)
          .transition(.opacity)
      }

      Color.clear
        .frame(width: 1, height: 1)
        .accessibilityElement()
        .accessibilityLabel("Native Player, \(controller.presentation.title)")
        .accessibilityIdentifier("native-player")
    }
    .frame(width: viewport.width, height: viewport.height)
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: startScreenVisible)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: controller.upNext != nil)
    .animation(
      reduceMotion ? nil : .easeOut(duration: 0.3), value: controller.showsSuggestionCard
    )
    .animation(
      reduceMotion ? nil : .easeOut(duration: 0.3), value: controller.showsSuggestionEndScreen
    )
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: controller.showsGoodNight)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.showsSkipIntro)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hudStatus)
  }

  private func isCompactViewport(_ viewport: CGSize) -> Bool {
    isPictureInPicture || viewport.width < 560 || viewport.height < 320
  }

  private func compactControls(in viewport: CGSize) -> some View {
    let horizontalPad: CGFloat = 14
    let timelineWidth = max(viewport.width - horizontalPad * 2, 0)
    return ZStack {
      LinearGradient(
        colors: [.black.opacity(0.45), .clear, .black.opacity(0.8)],
        startPoint: .top,
        endPoint: .bottom
      )

      VStack {
        HStack(spacing: 8) {
          controlButton("Back", systemImage: "chevron.left") { closePlayer() }
            .accessibilityIdentifier("player-back")
            .focused($focusedControl, equals: "back")
            .onHover { interaction("back-hover", active: $0) }
          Spacer(minLength: 8)
          HStack(spacing: 2) {
            if !isNativeFullScreen {
              Button {
                togglePictureInPicture()
              } label: {
                Image(systemName: isPictureInPicture ? "pip.exit" : "pip.enter")
                  .frame(width: 36, height: 36)
              }
              .buttonStyle(.plain)
              .accessibilityLabel(
                isPictureInPicture ? "Exit picture in picture" : "Enter picture in picture"
              )
              .accessibilityIdentifier("player-picture-in-picture")
              .help(isPictureInPicture ? "Exit picture in picture" : "Picture in picture")
            }
            Button {
              toggleFullScreen()
            } label: {
              Image(
                systemName: isNativeFullScreen
                  ? "arrow.down.right.and.arrow.up.left"
                  : "arrow.up.left.and.arrow.down.right"
              )
              .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isNativeFullScreen ? "Exit full screen" : "Enter full screen")
            .accessibilityIdentifier("player-fullscreen")
            .help(isNativeFullScreen ? "Exit full screen (F)" : "Full screen (F)")
          }
          .padding(4)
          .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
          .onHover { interaction("menus-hover", active: $0) }
        }
        .padding(.horizontal, horizontalPad)
        .padding(.top, isPictureInPicture ? 10 : (isNativeFullScreen ? 12 : 34))

        Spacer(minLength: 4)

        if !startScreenVisible {
          HStack(spacing: 8) {
            Text(formatTime(displayedPosition)).monospacedDigit()
              .accessibilityIdentifier("player-elapsed")
            PlayerTimeline(
              position: Binding(
                get: { displayedPosition },
                set: { handleTimelineValueChange($0) }),
              duration: max(Double(controller.durationMilliseconds), 1),
              chapters: controller.chapters,
              notes: sceneNotes.notes,
              hoverPosition: $hoverPosition,
              previewClearance: 36,
              preview: nil,
              valueDescription:
                "\(formatTime(displayedPosition)) of \(formatTime(max(Double(controller.durationMilliseconds), 1)))",
              onAdjustableStep: handleTimelineAdjustableStep,
              onEditingChanged: timelineEditingChanged
            )
            Text(
              PlaybackEndLabel.text(
                position: Int64(displayedPosition), duration: controller.durationMilliseconds,
                remaining: preferencesStore.preferences.showRemainingTime)
            )
            .monospacedDigit()
            .accessibilityIdentifier("player-end-time")
          }
          .font(.tarven(.caption2))
          .frame(width: timelineWidth)
          .padding(.horizontal, horizontalPad)
          .padding(.bottom, 10)
          .onHover { interaction("bottom-hover", active: $0) }
        }
      }

      if !controller.isPreparing, !startScreenVisible, controller.errorMessage == nil {
        HStack(spacing: 4) {
          seekButton(forward: false)
          Button {
            controller.togglePlayback()
            revealControls()
          } label: {
            Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 19, weight: .medium))
              .offset(x: controller.isPlaying ? 0 : 1)
              .frame(width: 44, height: 44)
              .background(.white, in: Circle())
              .foregroundStyle(.black)
          }
          .buttonStyle(PlayerPressButtonStyle(reduceMotion: reduceMotion))
          .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")
          .help(controller.isPlaying ? "Pause (Space)" : "Play (Space)")
          .accessibilityIdentifier("player-play-pause")
          .focused($focusedControl, equals: "play")
          seekButton(forward: true)
        }
        .padding(5)
        .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
        .onHover { interaction("transport-hover", active: $0) }
      }

      if controller.isPreparing, controller.errorMessage == nil,
        !startScreenVisible || controller.recoveryMessage != nil
      {
        ProgressView(controller.recoveryMessage ?? "Preparing playback…")
          .controlSize(.regular)
          .padding(14)
          .playerMaterial(
            reduceTransparency: reduceTransparency,
            shape: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
          )
          .accessibilityIdentifier("player-preparing")
      }

      if let error = controller.errorMessage {
        PlayerPlaybackErrorOverlayView(
          error: error,
          reduceTransparency: reduceTransparency,
          onBack: { closePlayer() },
          onRetry: { Task { await controller.retry() } },
          onExport: { exportPlaybackDiagnostics() }
        )
      }
    }
    .frame(width: viewport.width, height: viewport.height)
  }

  private func controls(in viewport: CGSize) -> some View {
    let controlWidth = max(viewport.width - 96, 0)
    let topInset: CGFloat = isNativeFullScreen ? 16 : 42
    let bottomInset: CGFloat = isNativeFullScreen ? 34 : 24

    return ZStack {
      LinearGradient(
        colors: [.black.opacity(0.42), .clear, .black.opacity(0.78)],
        startPoint: .top,
        endPoint: .bottom
      )

      HStack {
        controlButton("Back", systemImage: "chevron.left") { closePlayer() }
          .accessibilityIdentifier("player-back")
          .focused($focusedControl, equals: "back")
          .onHover { interaction("back-hover", active: $0) }
        Spacer(minLength: 24)
        playerMenus
      }
      .padding(.horizontal, 18)
      .frame(width: max(viewport.width - 36, 0), height: 52)
      .position(x: viewport.width / 2, y: topInset + 26)

      if !startScreenVisible {
        bottomControls
          .frame(width: controlWidth, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
          .position(
            x: viewport.width / 2,
            y: viewport.height - bottomInset - 56)
      }

      if let notice = controller.noticeMessage, controller.errorMessage == nil {
        HStack(spacing: 8) {
          Image(systemName: "info.circle")
          Text(notice).font(.tarven(.caption)).lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
        .frame(maxWidth: controlWidth)
        .allowsHitTesting(false)
        .position(
          x: viewport.width / 2,
          y: viewport.height - bottomInset - (controller.progressMessage == nil ? 142 : 186))
      }

      if let message = controller.progressMessage {
        HStack(spacing: 10) {
          Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
          Text(message).font(.tarven(.caption)).lineLimit(2)
          if controller.hasProgressConflict {
            Button("Use current position…") { confirmProgressReplacement = true }
              .buttonStyle(.bordered)
              .accessibilityIdentifier("player-resolve-progress-conflict")
          }
        }
        .padding(10)
        .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
        .frame(maxWidth: controlWidth)
        .onHover { interaction("progress-hover", active: $0) }
        .position(x: viewport.width / 2, y: viewport.height - bottomInset - 142)
      }

      if !controller.isPreparing, !startScreenVisible, controller.errorMessage == nil {
        HStack(spacing: 4) {
          Button {
            _ = controller.playPreviousFromSystemMedia()
            revealControls()
          } label: {
            Image(systemName: "backward.end.fill").frame(width: 36, height: 44)
          }
          .buttonStyle(.plain).disabled(!controller.canPlayPrevious)
          .accessibilityLabel("Previous episode").help("Previous episode (p)")
          .focused($focusedControl, equals: "previous")
          seekButton(forward: false)
          Button {
            controller.togglePlayback()
            revealControls()
          } label: {
            Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 21, weight: .medium))
              .offset(x: controller.isPlaying ? 0 : 1)
              .frame(width: 50, height: 50)
              .background(.white, in: Circle())
              .foregroundStyle(.black)
          }
          .buttonStyle(PlayerPressButtonStyle(reduceMotion: reduceMotion))
          .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")
          .help(controller.isPlaying ? "Pause (Space)" : "Play (Space)")
          .accessibilityIdentifier("player-play-pause")
          .focused($focusedControl, equals: "play")
          seekButton(forward: true)
          Button {
            _ = controller.playNextFromSystemMedia()
            revealControls()
          } label: {
            Image(systemName: "forward.end.fill").frame(width: 36, height: 44)
          }
          .buttonStyle(.plain).disabled(!controller.canPlayNext)
          .accessibilityLabel("Next episode").help("Next episode (n)")
          .focused($focusedControl, equals: "next")
        }
        .padding(6)
        .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
        .onHover { interaction("transport-hover", active: $0) }
        .position(x: viewport.width / 2, y: viewport.height / 2)
      }

      // The start screen has its own ring; reconnecting still explains itself here.
      if controller.isPreparing, controller.errorMessage == nil,
        !startScreenVisible || controller.recoveryMessage != nil
      {
        VStack(spacing: 12) {
          ProgressView(controller.recoveryMessage ?? "Preparing playback…")
            .controlSize(.large)
          if controller.recoveryMessage != nil {
            Button("Stop retrying") { controller.cancelRecovery() }
              .buttonStyle(.bordered)
              .accessibilityIdentifier("player-stop-recovery")
          }
        }
        .padding(20)
        .playerMaterial(
          reduceTransparency: reduceTransparency,
          shape: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
        )
        .accessibilityIdentifier("player-preparing")
      }

      if let error = controller.errorMessage {
        PlayerPlaybackErrorOverlayView(
          error: error,
          reduceTransparency: reduceTransparency,
          onBack: { closePlayer() },
          onRetry: { Task { await controller.retry() } },
          onExport: { exportPlaybackDiagnostics() }
        )
      }
    }
    .frame(width: viewport.width, height: viewport.height)
  }

  private var playerMenus: some View {
    HStack(spacing: 4) {
      trackedMenu(
        "Playback rate", id: "rate",
        options:
          PlaybackPreferences.supportedRates.map { rate in
            PlayerMenuOption(
              title:
                rate == 1 ? "Standard" : rateLabel(rate),
              selected: controller.playbackRate == rate
            ) {
              controller.setPlaybackRate(rate)
              revealControls()
            }
          }
      ) {
        PlayerControlLabel(height: 30, minWidth: 38) {
          Text(rateLabel(controller.playbackRate))
            .font(.system(size: 14, weight: .medium).monospacedDigit())
        }
      }
      .accessibilityValue(rateLabel(controller.playbackRate))

      let nightSoundActive = NightSound.isActive(
        for: preferencesStore.preferences,
        chosenInPlayer: preferencesStore.levelingChosenInPlayer)
      trackedMenu(
        "Audio", id: "audio",
        options: (controller.audioTracks.isEmpty
          ? [PlayerMenuOption(title: "No audio tracks available", enabled: false)]
          : controller.audioTracks.map { track in
            PlayerMenuOption(
              title: PlaybackTrackNames.menuTitle(for: track, in: controller.audioTracks),
              selected: controller.selectedAudioTrackID == track.id
            ) {
              controller.selectAudioTrack(track.id)
              revealControls()
            }
          })
          + [.divider, PlayerMenuOption(title: "Dialogue boost", enabled: false)]
          + DialogueBoost.allCases.map { mode in
            PlayerMenuOption(
              title: mode.title, selected: preferencesStore.preferences.dialogueBoost == mode
            ) {
              preferencesStore.preferences.dialogueBoost = mode
              showHUD("Dialogue boost: \(mode.title)", symbol: "waveform")
              revealControls()
            }
          }
          + [.divider, PlayerMenuOption(title: "Volume leveling", enabled: false)]
          + VolumeLeveling.allCases.map { mode in
            PlayerMenuOption(
              title: mode == .sleep && nightSoundActive ? "Sleep (night sound)" : mode.title,
              selected: preferencesStore.startingLeveling == mode
            ) {
              let changesSetting = preferencesStore.preferences.volumeLeveling != mode
              let changesSound = preferencesStore.startingLeveling != mode
              preferencesStore.levelingChosenInPlayer = mode
              preferencesStore.preferences.volumeLeveling = mode
              // In the night hours the sound can change while the setting already says so.
              if changesSound, !changesSetting { controller.reopenForAudioChange() }
              showHUD("Volume Leveling: \(mode.title)", symbol: "waveform")
              revealControls()
            }
          }
      ) {
        PlayerControlLabel { Image(systemName: "waveform") }
      }
      .accessibilityValue(
        controller.audioTracks.first(where: { $0.id == controller.selectedAudioTrackID })?.title
          ?? "Default"
      )

      trackedMenu("Subtitles", id: "subtitle", options: subtitleOptions) {
        PlayerControlLabel {
          Image(
            systemName: controller.selectedSubtitleTrackID == nil
              ? "captions.bubble" : "captions.bubble.fill")
        }
      }
      .accessibilityValue(
        controller.selectedSubtitleTrackID == nil
          ? "Off"
          : (controller.subtitleTracks.first(where: { $0.id == controller.selectedSubtitleTrackID }
          )?
          .title ?? "On")
      )

      trackedMenu("Sleep timer", id: "sleep", options: sleepOptions) {
        PlayerControlLabel {
          Image(systemName: controller.sleepTimer == .off ? "moon.zzz" : "moon.zzz.fill")
        }
      }
      .accessibilityValue(
        controller.sleepTimer == .off
          ? "Off"
          : (controller.sleepTimer == .endOfEpisode ? controller.sleepEndOfTitleLabel : "Active")
      )

      Button {
        if !notesPresented { sceneNotes.create(at: controller.currentTimeMilliseconds) }
        notesPresented.toggle()
      } label: {
        PlayerControlLabel { Image(systemName: "bookmark") }
      }
      .buttonStyle(.plain).accessibilityLabel("Scene notes")
      .help("Scene notes")
      .accessibilityIdentifier("player-notes")
      .focused($focusedControl, equals: "notes")
      .popover(isPresented: $notesPresented, arrowEdge: .bottom) {
        SceneNotesPopover(
          notes: sceneNotes, currentPosition: { controller.currentTimeMilliseconds },
          seek: { controller.seek(to: $0) })
      }

      PlayerControlLabel(height: 30, minWidth: 38) {
        AirPlayRoutePickerButton()
          .frame(width: 22, height: 22)
      }
      .accessibilityLabel("AirPlay")
      .help("AirPlay")
      .accessibilityIdentifier("player-airplay")

      Button {
        model.isKeyboardShortcutsPresented = true
        revealControls()
      } label: {
        PlayerControlLabel { Image(systemName: "questionmark.circle") }
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Keyboard shortcuts")
      .help("Keyboard shortcuts (?)")
      .accessibilityIdentifier("player-shortcuts")
      .focused($focusedControl, equals: "shortcuts")

    }
    .padding(4)
    .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
    .onHover { interaction("menus-hover", active: $0) }
  }

  private var subtitleOptions: [PlayerMenuOption] {
    [
      PlayerMenuOption(title: "Off", selected: controller.selectedSubtitleTrackID == nil) {
        controller.selectSubtitleTrack(nil)
        revealControls()
      }, .divider,
    ]
      + (controller.subtitleTracks.isEmpty
        ? [PlayerMenuOption(title: "No subtitles available", enabled: false)]
        : controller.subtitleTracks.map { track in
          PlayerMenuOption(
            title: PlaybackTrackNames.menuTitle(for: track, in: controller.subtitleTracks),
            selected: controller.selectedSubtitleTrackID == track.id
          ) {
            controller.selectSubtitleTrack(track.id)
            revealControls()
          }
        })
      + (controller.selectedSubtitleTrackID == nil
        ? []
        : [
          .divider,
          PlayerMenuOption(
            title: SubtitleTimingNudge.label(controller.subtitleTiming), enabled: false),
          PlayerMenuOption(title: "Earlier (−0.5 s)") {
            nudgeSubtitles(by: -SubtitleTimingNudge.step)
          },
          PlayerMenuOption(title: "Later (+0.5 s)") {
            nudgeSubtitles(by: SubtitleTimingNudge.step)
          },
          PlayerMenuOption(title: "Reset timing", enabled: controller.subtitleTiming != 0) {
            nudgeSubtitles(by: 0)
          },
        ])
  }

  private var sleepOptions: [PlayerMenuOption] {
    [
      PlayerMenuOption(title: "Off", selected: controller.sleepTimer == .off) {
        controller.setSleepTimer(.off)
        revealControls()
      }, .divider,
      PlayerMenuOption(
        title: controller.sleepEndOfTitleLabel, selected: controller.sleepTimer == .endOfEpisode
      ) {
        controller.setSleepTimer(.endOfEpisode)
        revealControls()
      },
    ]
      + [15, 30, 45, 60, 90].map { minutes in
        PlayerMenuOption(
          title: "\(minutes) minutes", selected: controller.sleepTimer == .minutes(minutes)
        ) {
          controller.setSleepTimer(.minutes(minutes))
          revealControls()
        }
      }
  }

  private func trackedMenu<Label: View>(
    _ title: String, id: String, options: [PlayerMenuOption],
    @ViewBuilder label: @escaping () -> Label
  ) -> some View {
    TrackedPlayerMenu(
      title: title, identifier: "player-\(id)-menu", options: options,
      onOpen: { interaction("menu-\(id)", active: $0) },
      onFocus: { interaction("focus-\(id)", active: $0) }, label: label)
  }

  private var bottomControls: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(alignment: .bottom, spacing: 24) {
        VStack(alignment: .leading, spacing: 2) {
          Text(controller.presentation.subtitle ?? "Now playing")
            .font(.tarven(.caption, emphasized: true))
            .foregroundStyle(.white.opacity(0.68))
            .accessibilityIdentifier("player-subtitle")
          Text(controller.presentation.title)
            .font(.tarven(.title3, emphasized: true))
            .lineLimit(2)
            .accessibilityIdentifier("player-title")
        }
        Spacer(minLength: 30)
        trailingControls
      }
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: { height in
        previewControlsHeight = height
      }

      HStack(spacing: 10) {
        Text(formatTime(displayedPosition)).monospacedDigit().frame(
          minWidth: 44, alignment: .trailing
        )
        .accessibilityIdentifier("player-elapsed")
        PlayerTimeline(
          position: Binding(
            get: { displayedPosition },
            set: { handleTimelineValueChange($0) }),
          duration: max(Double(controller.durationMilliseconds), 1),
          chapters: controller.chapters,
          notes: sceneNotes.notes,
          hoverPosition: $hoverPosition,
          previewClearance: (previewControlsHeight ?? 0) + 9,
          preview: previewPosition.flatMap { position -> PlayerTimelinePreview? in
            guard previewControlsHeight != nil else { return nil }
            return PlayerTimelinePreview(
              position: position, label: formatTime(position),
              image: previews.imageBucket == previews.bucket(for: Int64(position))
                ? previews.image : nil)
          },
          valueDescription:
            "\(formatTime(displayedPosition)) of \(formatTime(max(Double(controller.durationMilliseconds), 1)))",
          onAdjustableStep: handleTimelineAdjustableStep,
          onEditingChanged: timelineEditingChanged
        )
        .focused($focusedControl, equals: "timeline")
        Button {
          preferencesStore.preferences.showRemainingTime.toggle()
          revealControls()
        } label: {
          Text(
            PlaybackEndLabel.text(
              position: Int64(displayedPosition), duration: controller.durationMilliseconds,
              remaining: preferencesStore.preferences.showRemainingTime)
          )
          .monospacedDigit().frame(minWidth: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .help(preferencesStore.preferences.showRemainingTime ? "Show total time" : "Show time left")
        .accessibilityIdentifier("player-end-time")
      }
      .font(.tarven(.caption))

      if let endsAt = PlaybackEndTime.text(
        position: Int64(displayedPosition), duration: controller.durationMilliseconds,
        rate: controller.playbackRate, now: Date())
      {
        Text(endsAt)
          .font(.tarven(.caption2, emphasized: true))
          .foregroundStyle(.white.opacity(0.62))
          .monospacedDigit()
          .frame(maxWidth: .infinity, alignment: .trailing)
          .accessibilityIdentifier("player-ends-at")
      }
    }
    .frame(maxWidth: .infinity)
    .onHover { interaction("bottom-hover", active: $0) }
  }

  private var trailingControls: some View {
    HStack(spacing: 2) {
      if !controller.chapters.isEmpty {
        trackedMenu(
          "Chapters", id: "chapter",
          options:
            controller.chapters.map { chapter in
              PlayerMenuOption(
                title: "\(chapter.title)  \(formatTime(Double(chapter.timeOffsetMilliseconds)))",
                selected: controller.currentChapterIndex == chapter.index
              ) {
                controller.selectChapter(chapter)
                revealControls()
              }
            }
        ) {
          PlayerControlLabel { Image(systemName: "list.bullet.rectangle") }
        }
      }
      Button {
        controller.toggleMute()
        showHUD(
          controller.isMuted ? "Muted" : "Unmuted",
          symbol: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        revealControls()
      } label: {
        Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
          .frame(width: 42, height: 42)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(controller.isMuted ? "Unmute" : "Mute")
      .help(controller.isMuted ? "Unmute (M)" : "Mute (M)")
      .focused($focusedControl, equals: "mute")

      Slider(
        value: Binding(get: { controller.volume }, set: { controller.setVolume($0) }),
        in: 0...1,
        onEditingChanged: { editing in
          isAdjustingVolume = editing
          interaction("volume", active: editing)
        }
      )
      .frame(width: 96)
      .tint(.white)
      .frame(minHeight: 42)
      .help("Volume")
      .accessibilityLabel("Volume")
      .accessibilityValue("\(Int(controller.volume * 100)) percent")
      .focused($focusedControl, equals: "volume")

      Button {
        toggleVideoFill()
      } label: {
        Image(
          systemName: preferencesStore.preferences.fillsScreen
            ? "aspectratio.fill" : "aspectratio"
        )
        .frame(width: 42, height: 42)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(
        preferencesStore.preferences.fillsScreen ? "Original aspect ratio" : "Fill screen"
      )
      .accessibilityIdentifier("player-video-fill")
      .help(
        preferencesStore.preferences.fillsScreen
          ? "Original aspect ratio (Z)" : "Fill screen (Z)"
      )
      .focused($focusedControl, equals: "fill")

      if !isNativeFullScreen {
        Button {
          togglePictureInPicture()
        } label: {
          Image(systemName: isPictureInPicture ? "pip.exit" : "pip.enter")
            .frame(width: 42, height: 42)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
          isPictureInPicture ? "Exit picture in picture" : "Enter picture in picture"
        )
        .accessibilityIdentifier("player-picture-in-picture")
        .help(isPictureInPicture ? "Exit picture in picture" : "Picture in picture")
        .focused($focusedControl, equals: "pip")
      }

      Button {
        toggleFullScreen()
      } label: {
        Image(
          systemName: isNativeFullScreen
            ? "arrow.down.right.and.arrow.up.left"
            : "arrow.up.left.and.arrow.down.right"
        )
        .frame(width: 42, height: 42)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(isNativeFullScreen ? "Exit full screen" : "Enter full screen")
      .accessibilityIdentifier("player-fullscreen")
      .help(isNativeFullScreen ? "Exit full screen (F)" : "Full screen (F)")
      .focused($focusedControl, equals: "fullscreen")
    }
    .padding(7)
    .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
  }

  private func exportPlaybackDiagnostics() {
    interaction("diagnostics-export", active: true)
    defer { interaction("diagnostics-export", active: false) }
    let panel = NSSavePanel()
    panel.title = "Export playback diagnostics"
    panel.nameFieldStringValue = "Tarven Playback Diagnostics.json"
    panel.allowedContentTypes = [.json]
    panel.message =
      "Includes bounded playback events and positions, without media paths, titles, server addresses or credentials."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try controller.diagnostics.export().write(to: url, options: .atomic) } catch {
      let alert = NSAlert()
      alert.messageText = "Diagnostics could not be exported"
      alert.informativeText = "Check the destination and available disk space, then try again."
      alert.runModal()
    }
  }

  private func seekButton(forward: Bool) -> some View {
    let interval =
      forward
      ? preferencesStore.preferences.seekInterval : preferencesStore.preferences.seekBackInterval
    return Button {
      controller.skip(seconds: Int64(forward ? interval : -interval))
      revealControls()
    } label: {
      PlayerSeekGlyph(interval: interval, forward: forward)
        .frame(width: 42, height: 42)
    }
    .buttonStyle(PlayerPressButtonStyle(reduceMotion: reduceMotion))
    .accessibilityLabel("\(forward ? "Forward" : "Back") \(interval) Seconds")
    .help("\(forward ? "Forward" : "Back") \(interval) Seconds (\(forward ? "→" : "←"))")
    .focused($focusedControl, equals: forward ? "forward" : "backward")
  }

  private func controlButton(
    _ title: String,
    systemImage: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(.system(size: 18, weight: .medium))
        .frame(width: TarvenDesign.minimumControlSize, height: TarvenDesign.minimumControlSize)
        .playerMaterial(reduceTransparency: reduceTransparency, shape: Circle())
    }
    .buttonStyle(PlayerPressButtonStyle(reduceMotion: reduceMotion))
    .help(title)
    .accessibilityLabel(title)
  }

  /// Jumps past the intro the server found; Return or S does the same.
  /// Skip Intro and Up Next sit above the bottom controls while they show, never on them.
  static let overlayBottomWithControls: CGFloat = 200

  private var skipIntroButton: some View {
    Button {
      controller.skipIntro()
      revealControls()
    } label: {
      HStack(spacing: 12) {
        Image(systemName: "forward.end.fill")
        Text("Skip intro")
        // The key that skips without the mouse (S works too).
        Label("Return", systemImage: "return")
          .font(.tarven(.caption, emphasized: true))
          .foregroundStyle(.tarvenTextMuted)
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .overlay(
            RoundedRectangle(cornerRadius: (corners.control / 2))
              .strokeBorder(.secondary.opacity(0.6))
          )
          .accessibilityHidden(true)
      }
      .font(.tarven(.title3, emphasized: true))
      .padding(.horizontal, 26)
      .frame(minHeight: 58)
      .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
    }
    .buttonStyle(PlayerPressButtonStyle(reduceMotion: reduceMotion))
    .help("Jumps to the end of the intro. Return or S does the same.")
    .accessibilityLabel("Skip intro")
    .accessibilityHint("Jumps to the end of the intro. Return or S does the same.")
    .accessibilityIdentifier("player-skip-intro")
    .onHover { interaction("skip-intro-hover", active: $0) }
  }

  private func goodNightDone() {
    let wholeProfile =
      !controller.showsSleepTimerGoodNight && controller.screenTime?.lockScope == .wholeProfile
    if controller.showsSleepTimerGoodNight {
      controller.dismissSleepGoodNight()
    }
    closePlayer()
    if wholeProfile { Task { await model.switchWatchingProfile() } }
  }

  /// Asks the server once what follows a movie or a series' last episode.
  private func loadSuggestions() async {
    guard controller.wantsSuggestions, controller.suggestions.isEmpty,
      model.libraryCapabilities.contains(ServerFeatureNames.suggestions),
      model.profile?.sessionId == profile.sessionId, controller.presentation.offlineID == nil
    else { return }
    let mediaId = controller.presentation.mediaId
    guard
      let list = try? await APIClient(profile: profile).suggestions(mediaId: mediaId, limit: 3),
      !Task.isCancelled, controller.presentation.mediaId == mediaId
    else { return }
    controller.offerSuggestions(list)
  }

  /// Watch Now: this title counts as watched from its credits on, and the suggestion starts in
  /// a new player, from its own plan (a series at its next episode).
  private func playSuggestion(_ item: CatalogItemSummary) {
    guard !cursor.isRetired else { return }
    transitioningToNextTitle = true
    controller.finishForSuggestion()
    hideTask?.cancel()
    hudTask?.cancel()
    controlsPolicy.invalidate()
    cursor.retire()
    fullScreenKeyboard.retire()
    let presentation = windowPresentation
    model.dismissPlayback()
    Task {
      await controller.shutdown()
      model.startPlayback(item: item)
      for _ in 0..<40 {
        if model.playback != nil { return }
        if model.errorMessage != nil { break }
        try? await Task.sleep(for: .milliseconds(100))
      }
      if model.playback == nil {
        presentation.restore()
      }
    }
  }

  private func finishWithoutSuggestion() {
    controller.finishForSuggestion()
    closePlayer()
  }

  /// The next episode with a countdown: when the credits begin, or in this title's last seconds.
  private func upNextCard(_ upNext: PlaybackUpNext, in viewport: CGSize) -> some View {
    let cardWidth = min(320, max(viewport.width - 28, 220))
    return VStack(alignment: .leading, spacing: 10) {
      Text("Up next").font(.tarven(.caption, emphasized: true)).foregroundStyle(.tarvenTextMuted)
      Text(upNext.title).font(.tarven(.title3, emphasized: true)).lineLimit(2)
      if let subtitle = upNext.subtitle {
        Text(subtitle).font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted).lineLimit(1)
      }
      HStack(spacing: 10) {
        Button {
          controller.playNextNow()
        } label: {
          Label("Play Now, \(upNext.seconds)", systemImage: "play.fill")
            .monospacedDigit()
            .frame(minWidth: cardWidth < 280 ? 92 : 120)
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle())
        .accessibilityIdentifier("player-up-next-play")
        Button(upNext.duringCredits ? "Watch credits" : "Cancel") { controller.dismissUpNext() }
          .buttonStyle(.bordered)
          .accessibilityIdentifier("player-up-next-cancel")
      }
      .controlSize(cardWidth < 280 ? .regular : .large)
      .padding(.top, 4)
    }
    .padding(cardWidth < 280 ? 14 : 18)
    .frame(width: cardWidth, alignment: .leading)
    .playerMaterial(
      reduceTransparency: reduceTransparency,
      shape: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    )
    .onHover { interaction("up-next-hover", active: $0) }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("player-up-next")
    .modifier(
      PlayerUpNextActions(
        item: upNextMedia?.id == controller.nextQueueItem?.mediaId ? upNextMedia : nil,
        nextID: controller.nextQueueItem?.mediaId, seriesID: controller.presentation.trackScope,
        onPlay: { id in
          guard controller.nextQueueItem?.mediaId == id else { return }
          controller.playNextNow()
        },
        onResume: { id in
          guard controller.nextQueueItem?.mediaId == id else { return }
          _ = controller.resumeNextNow()
        },
        onGoToSeries: { id in
          closePlayer()
          model.requestedMediaDetail = id
        })
    )
    .task(id: controller.nextQueueItem?.mediaId) {
      upNextMedia = nil
      guard let next = controller.nextQueueItem,
        model.profile?.sessionId == profile.sessionId
      else { return }
      if let listed = model.listedItem(id: next.mediaId) {
        upNextMedia = listed
        return
      }
      do {
        let detail = try await model.catalogDetail(id: next.mediaId)
        guard !Task.isCancelled, model.profile?.sessionId == profile.sessionId,
          controller.nextQueueItem?.mediaId == next.mediaId
        else { return }
        upNextMedia = detail.item
      } catch {
        // Do not invent favorite/progress/permission state if the catalog request fails.
      }
    }
  }

  /// Cinema mode: the ad and trailers before a film, when it gets them. The film starts behind
  /// the curtain, which opens once its picture moves.
  private func runPreShow() async {
    #if DEBUG
      if CinemaUITestFixture.playsSimulatedTitles { return }
    #endif
    guard
      let show = await CinemaPreShow.prepare(
        profile: profile, presentation: controller.presentation,
        preferences: preferencesStore.preferences, capabilities: model.libraryCapabilities),
      !Task.isCancelled
    else { return }
    show.onFeature = { [controller] in Task { await controller.start() } }
    preShow = show
    await show.run()
    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { preShow = nil }
  }

  private var startScreenVisible: Bool {
    controller.showsStartScreen && controller.errorMessage == nil
  }

  /// Previews belong to the open title; the next one discards them from memory.
  private func configurePreviews() {
    let isOffline = controller.presentation.offlineID != nil
    let useServer =
      !isOffline
      && model.libraryCapabilities.contains(
        ScrubPreviewController.serverScrubPreviewsFeature)
    let client = APIClient(profile: profile)
    var fetcher: (@MainActor (UUID, Int64) async -> Data?)?
    if useServer {
      fetcher = { mediaId, seconds in
        try? await client.scrubPreviewFrame(mediaId: mediaId, seconds: Int(seconds))
      }
    }
    previews.configure(
      mediaID: controller.presentation.mediaId, source: controller.previewSourceURL,
      duration: controller.durationMilliseconds,
      parallel: isOffline
        || model.libraryCapabilities.contains(ScrubPreviewController.serverFeature),
      serverFrameFetcher: fetcher)
  }

  private var displayedPosition: Double {
    isScrubbing ? scrubPosition : Double(controller.currentTimeMilliseconds)
  }

  /// Where a live preview frame is wanted: the dragged knob, else the pointer over the timeline.
  private var previewPosition: Double? {
    guard controller.previewSourceURL != nil, controller.durationMilliseconds > 0 else {
      return nil
    }
    return isScrubbing ? scrubPosition : hoverPosition
  }

  private func advanceSceneNotes() {
    if notesNavigationRevision != controller.navigationRevision {
      notesNavigationRevision = controller.navigationRevision
      sceneNotes.seek()
    }
    sceneNotes.advance(
      position: controller.currentTimeMilliseconds, playing: controller.isPlaying,
      preparing: controller.isPreparing)
  }

  private func handleTimelineValueChange(_ newValue: Double) {
    switch PlayerTimelineSeekPolicy.valueChanged(
      to: newValue, isScrubbing: isScrubbing, duration: controller.durationMilliseconds)
    {
    case .updateScrub(let clamped):
      scrubPosition = clamped
    case .seekImmediately(let target):
      scrubPosition = Double(target)
      controller.seek(to: target)
      revealControls()
    }
  }

  private func handleTimelineAdjustableStep(_ direction: AccessibilityAdjustmentDirection) {
    let increment: Bool
    switch direction {
    case .increment: increment = true
    case .decrement: increment = false
    @unknown default: return
    }
    let target = PlayerTimelineSeekPolicy.adjustableTarget(
      current: Int64(displayedPosition.rounded()),
      duration: controller.durationMilliseconds,
      seekIntervalSeconds: increment
        ? preferencesStore.preferences.seekInterval
        : preferencesStore.preferences.seekBackInterval,
      increment: increment)
    scrubPosition = Double(target)
    controller.seek(to: target)
    revealControls()
  }

  private func timelineEditingChanged(_ editing: Bool) {
    isScrubbing = editing
    controlsPolicy.hold("scrubbing", active: editing)
    if editing {
      scrubPosition = Double(controller.currentTimeMilliseconds)
      revealControls(scheduleHide: false)
    } else {
      controller.seek(to: Int64(scrubPosition.rounded()))
      revealControls()
    }
  }

  private var episodeShortcutController: PlaybackController? {
    let blocked =
      notesPresented || confirmProgressReplacement
      || controlsPolicy.holds.contains("diagnostics-export")
      || controlsPolicy.holds.contains { $0.hasPrefix("menu-") }
    return blocked ? nil : controller
  }

  private func handleKey(_ event: NSEvent) -> Bool {
    controller.noteViewerInput()
    // Settings opened over the player take the keyboard: Esc closes them (instead of the
    // player), and every other key belongs to them.
    if model.isSettingsPresented {
      if event.keyCode == 53 {
        model.isSettingsPresented = false
        return true
      }
      return false
    }
    if controller.showsGoodNight {
      if controller.showsSleepTimerGoodNight,
        !event.isARepeat,
        event.modifierFlags.intersection([.command, .control, .option]).isEmpty
      {
        goodNightDone()
        return true
      }
      return false
    }
    if controller.asksStillWatching {
      guard !event.isARepeat,
        event.modifierFlags.intersection([.command, .control, .option]).isEmpty
      else { return false }
      switch event.keyCode {
      case 36, 76, 49:
        controller.continueWatching()
        return true
      case 53:
        closePlayer()
        return true
      default:
        return true
      }
    }
    if controller.showsSuggestionEndScreen {
      guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
        return false
      }
      if event.keyCode == 53 {
        closePlayer()
        return true
      }
      return true
    }
    if let preShow, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
      switch event.keyCode {
      case 36, 76: preShow.startFilm()
      case 124: preShow.skip()
      case 53: closePlayer()
      default: break
      }
      return true
    }
    revealControls()
    guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
      return false
    }
    // Only the video surface calls this handler, so text fields keep their normal typing behavior.
    if let command = SystemMediaCommand.episodeShortcut(
      characters: event.charactersIgnoringModifiers, modified: false, isRepeat: event.isARepeat)
    {
      if command == .previousEpisode {
        _ = controller.playPreviousFromSystemMedia()
      } else {
        _ = controller.playNextFromSystemMedia()
      }
      return true
    }
    guard
      let action = PlayerKeyboardShortcutPolicy.action(
        keyCode: event.keyCode, characters: event.charactersIgnoringModifiers,
        isRepeat: event.isARepeat, showsSkipIntro: controller.showsSkipIntro,
        showsUpNext: controller.errorMessage == nil
          && (controller.upNext != nil
            || (controller.showsSuggestionCard && !controller.suggestions.isEmpty))
      )
    else { return false }
    switch action {
    case .togglePlayback:
      controller.togglePlayback()
    case .toggleMute:
      controller.toggleMute()
      showHUD(
        controller.isMuted ? "Muted" : "Unmuted",
        symbol: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
    case .toggleVideoFill:
      toggleVideoFill()
      return true
    case .showShortcuts:
      model.isKeyboardShortcutsPresented = true
      return true
    case .skipIntro:
      controller.skipIntro()
      return true
    case .playUpNext:
      if controller.upNext != nil {
        controller.playNextNow()
      } else if let first = controller.suggestions.first {
        playSuggestion(first.item)
      }
      return true
    case .subtitleEarlier:
      nudgeSubtitles(by: -SubtitleTimingNudge.step)
      return true
    case .subtitleLater:
      nudgeSubtitles(by: SubtitleTimingNudge.step)
      return true
    case .subtitleReset:
      nudgeSubtitles(by: 0)
      return true
    case .seekBackward:
      controller.skip(seconds: -Int64(preferencesStore.preferences.seekBackInterval))
    case .seekForward:
      controller.skip(seconds: Int64(preferencesStore.preferences.seekInterval))
    case .escape:
      if isPictureInPicture {
        togglePictureInPicture()
      } else if isNativeFullScreen {
        toggleFullScreen()
      } else {
        closePlayer()
      }
    case .consume:
      return true
    }
    revealControls()
    return true
  }

  private func showHUD(_ text: String, symbol: String) {
    hudTask?.cancel()
    let next = PlayerHUDStatus(text: text, symbol: symbol)
    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { hudStatus = next }
    hudTask = Task {
      try? await Task.sleep(for: .milliseconds(1_200))
      guard !Task.isCancelled else { return }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { hudStatus = nil }
    }
  }

  private func nudgeSubtitles(by delta: Double) {
    guard controller.selectedSubtitleTrackID != nil else {
      showHUD("Subtitles off", symbol: "captions.bubble")
      revealControls()
      return
    }
    controller.moveSubtitles(by: delta)
    showHUD(SubtitleTimingNudge.label(controller.subtitleTiming), symbol: "captions.bubble.fill")
    revealControls()
  }

  private func handlePrimaryVideoClick() {
    guard preShow == nil, !controller.showsGoodNight, !controller.asksStillWatching,
      !controller.showsSuggestionEndScreen, !controller.isPreparing,
      controller.errorMessage == nil, !notesPresented, !model.isSettingsPresented,
      !confirmProgressReplacement, !controlsPolicy.holds.contains(where: { $0.hasPrefix("menu-") })
    else { return }
    controller.togglePlayback()
    revealControls()
  }

  private func handleVideoDoubleClick() {
    guard preShow == nil, !controller.showsGoodNight, !controller.asksStillWatching,
      !controller.showsSuggestionEndScreen, !notesPresented, !model.isSettingsPresented,
      !confirmProgressReplacement
    else { return }
    toggleFullScreen()
  }

  private func toggleVideoFill() {
    preferencesStore.preferences.fillsScreen.toggle()
    showHUD(
      preferencesStore.preferences.fillsScreen ? "Fill screen" : "Original aspect ratio",
      symbol: preferencesStore.preferences.fillsScreen ? "aspectratio.fill" : "aspectratio")
    revealControls()
  }

  private func toggleFullScreen() {
    guard let window = windowPresentation.window, fullScreenKeyboard.beginToggle(on: window)
    else { return }
    if isPictureInPicture {
      _ = windowPresentation.togglePictureInPicture()
      isPictureInPicture = false
    }
    window.toggleFullScreen(nil)
    revealControls()
  }

  private func togglePictureInPicture() {
    isPictureInPicture = windowPresentation.togglePictureInPicture()
    revealControls()
  }

  private func revealControls(scheduleHide: Bool = true) {
    guard !cursor.isRetired else { return }
    hideTask?.cancel()
    let generation = controlsPolicy.invalidate()
    showCursor()
    let controlsWereHidden = !controlsVisible
    if controlsWereHidden {
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { controlsVisible = true }
    }
    guard scheduleHide, canAutoHide else { return }
    let delay = preferencesStore.preferences.controlsAutoHideDelay
    hideTask = Task {
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled, canAutoHide,
        controlsPolicy.permitsHide(
          generation, preparing: filmPreparing, error: controller.errorMessage != nil,
          playing: isActivelyPlaying)
      else { return }
      withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { controlsVisible = false }
      updateCursorEnvironment()
      // An ad, a trailer or the curtain plays like the film itself.
      cursor.hideIfPermitted(playing: isActivelyPlaying, blocked: !canAutoHide)
    }
  }

  /// The film is loading in view; behind cinema mode's curtain it loads out of sight.
  private var filmPreparing: Bool { controller.isPreparing && preShow == nil }

  private var isActivelyPlaying: Bool {
    (controller.isPlaying && !controller.endHandled) || preShow != nil
  }

  private var canAutoHide: Bool {
    !cursor.isRetired && !filmPreparing && controller.errorMessage == nil && isActivelyPlaying
      && !isScrubbing
      && !isAdjustingVolume
      && controlsPolicy.holds.isEmpty
  }

  private func interaction(_ reason: String, active: Bool) {
    // Dismantled native menu buttons report focus-end even without prior focus.
    // Cleanup must not resurrect the overlay that just removed those buttons.
    guard controlsPolicy.hold(reason, active: active), active || controlsVisible else { return }
    revealControls(scheduleHide: !active)
  }

  private func updateCursorEnvironment() {
    cursor.environment(
      active: NSApplication.shared.isActive,
      keyWindow: windowPresentation.window?.isKeyWindow == true)
  }

  private func suspendCursorHiding() {
    hideTask?.cancel()
    controlsPolicy.invalidate()
    cursor.environment(active: false, keyWindow: false)
  }

  private func showCursor() {
    cursor.show()
  }

  private func closePlayer() {
    guard !cursor.isRetired else { return }
    hideTask?.cancel()
    controlsPolicy.invalidate()
    cursor.retire()
    fullScreenKeyboard.retire()
    let retiringProfile = model.profile
    model.dismissPlayback()
    Task {
      await controller.shutdown()
      await OfflineDownloads.shared.removeWatched(profile: retiringProfile)
      if model.profile?.sessionId == retiringProfile?.sessionId { await model.refreshHome() }
    }
  }

  private func rateLabel(_ rate: Double) -> String {
    rate == rate.rounded()
      ? "\(Int(rate))x"
      : "\(String(format: "%g", locale: Locale(identifier: "en_US_POSIX"), rate))x"
  }

  private func formatTime(_ milliseconds: Double) -> String {
    let seconds = max(0, Int(milliseconds / 1_000))
    let hours = seconds / 3_600
    let minutes = (seconds % 3_600) / 60
    let remainder = seconds % 60
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
      : String(format: "%d:%02d", minutes, remainder)
  }
}

struct PlayerTimelinePreview: Equatable {
  let position: Double
  let label: String
  let image: CGImage?
}

private struct PlayerTimeline: View {
  @Environment(\.tarvenPalette) private var palette
  @Binding var position: Double
  let duration: Double
  let chapters: [PlaybackChapter]
  let notes: [SceneNote]
  @Binding var hoverPosition: Double?
  let previewClearance: CGFloat
  let preview: PlayerTimelinePreview?
  let valueDescription: String
  let onAdjustableStep: (AccessibilityAdjustmentDirection) -> Void
  let onEditingChanged: (Bool) -> Void

  var body: some View {
    GeometryReader { proxy in
      ZStack {
        ForEach(chapters) { chapter in
          Rectangle()
            .fill(.white.opacity(0.62))
            .frame(width: 1, height: 7)
            .position(
              x: proxy.size.width
                * min(max(Double(chapter.timeOffsetMilliseconds) / duration, 0), 1),
              y: proxy.size.height / 2
            )
            .accessibilityHidden(true)
        }
        Slider(value: $position, in: 0...duration, onEditingChanged: onEditingChanged)
          .tint(palette.color(.accentText))
          .accessibilityHidden(true)
        ForEach(notes) { note in
          let start = min(max(Double(note.startMilliseconds) / duration, 0), 1) * proxy.size.width
          let end =
            min(max(Double(note.endMilliseconds ?? note.startMilliseconds) / duration, 0), 1)
            * proxy.size.width
          Capsule().fill(.white.opacity(0.65)).frame(width: max(3, end - start), height: 3)
            .position(x: (start + end) / 2, y: proxy.size.height / 2 + 9)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .onContinuousHover { phase in
        switch phase {
        case .active(let location):
          let fraction = min(max(location.x / max(proxy.size.width, 1), 0), 1)
          hoverPosition = fraction * duration
        case .ended:
          hoverPosition = nil
        }
      }
      .overlay(alignment: .topLeading) {
        if let preview {
          let width = PlayerPreviewPlacement.width(in: proxy.size.width)
          let x = PlayerPreviewPlacement.leading(
            timelineWidth: proxy.size.width, position: preview.position, duration: duration,
            previewWidth: width)
          let bubbleHeight = width * 9 / 16 + 32
          let y = PlayerPreviewPlacement.verticalOffset(
            previewHeight: bubbleHeight, controlsHeight: previewClearance)
          PlayerPreviewBubble(preview: preview, width: width)
            .offset(x: x, y: y)
            .allowsHitTesting(false)
        }
      }
    }
    .frame(minHeight: 44)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Playback position")
    .accessibilityValue(valueDescription)
    .accessibilityAdjustableAction(onAdjustableStep)
    .accessibilityIdentifier("player-timeline")
  }
}

/// A live frame above the timeline while hovering or dragging; it never leaves memory.
private struct PlayerPreviewBubble: View {
  @Environment(\.tarvenCorners) private var corners
  let preview: PlayerTimelinePreview
  let width: CGFloat
  @Environment(\.tarvenContrast) private var contrast
  @Environment(\.tarvenReduceTransparency) private var reduceTransparency

  var body: some View {
    VStack(spacing: 6) {
      ZStack {
        Color.black
        if let image = preview.image {
          Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
        } else {
          ProgressView().controlSize(.small)
        }
      }
      .frame(width: width, height: width * 9 / 16)
      .clipShape(RoundedRectangle(cornerRadius: corners.control))
      .overlay {
        RoundedRectangle(cornerRadius: corners.control)
          .stroke(
            TarvenDesign.controlBorder(for: contrast),
            lineWidth: contrast == .increased ? 1.5 : 1)
      }
      .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
      Text(preview.label)
        .font(.tarven(.caption, emphasized: true)).monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(
          reduceTransparency ? TarvenDesign.canvas : .black.opacity(0.6), in: Capsule())
    }
    .accessibilityHidden(true)
  }
}

private struct PlayerPressButtonStyle: ButtonStyle {
  let reduceMotion: Bool

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
      .opacity(configuration.isPressed ? 0.82 : 1)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: configuration.isPressed)
  }
}

/// Stable hit target for a control inside one shared glass capsule. Hover only
/// changes opacity, so the pointer can never move in and out because the
/// control scaled underneath it.
private struct PlayerControlLabel<Content: View>: View {
  @State private var isHovering = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  let height: CGFloat
  let minWidth: CGFloat
  private let content: Content

  init(
    height: CGFloat = 30,
    minWidth: CGFloat = 30,
    @ViewBuilder content: () -> Content
  ) {
    self.height = height
    self.minWidth = minWidth
    self.content = content()
  }

  var body: some View {
    content
      .font(.system(size: 14, weight: .medium))
      .frame(minWidth: minWidth, minHeight: height)
      .background(.white.opacity(isHovering ? 0.12 : 0), in: Capsule())
      .contentShape(Capsule())
      .onHover { isHovering = $0 }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovering)
  }
}

private struct PlayerMaterialModifier<S: InsettableShape>: ViewModifier {
  @Environment(\.tarvenContrast) private var contrast
  let reduceTransparency: Bool
  let shape: S

  func body(content: Content) -> some View {
    content
      .background {
        if reduceTransparency {
          shape.fill(TarvenDesign.canvas.opacity(0.98))
        } else {
          shape.fill(.ultraThinMaterial)
        }
      }
      .clipShape(shape)
      .overlay {
        shape.strokeBorder(
          .white.opacity(contrast == .increased ? 0.56 : 0.12),
          lineWidth: contrast == .increased ? 1.5 : 1)
      }
  }
}

extension View {
  func playerMaterial<S: InsettableShape>(reduceTransparency: Bool, shape: S) -> some View {
    modifier(PlayerMaterialModifier(reduceTransparency: reduceTransparency, shape: shape))
  }
}

private struct PlayerHUDStatus: Equatable {
  let text: String
  let symbol: String
}

private struct PlayerHUDAndCuesOverlayView: View {
  @Environment(\.tarvenCorners) private var corners
  let viewport: CGSize
  let isCompact: Bool
  let controlsVisible: Bool
  let showsGoodNight: Bool
  let lastTitleNote: String?
  let hudStatus: PlayerHUDStatus?
  let sceneNoteCueText: String?
  let reduceTransparency: Bool

  var body: some View {
    ZStack {
      if let note = lastTitleNote, controlsVisible, !showsGoodNight {
        Label(note, systemImage: "moon.fill")
          .font(.tarven(.callout, emphasized: true))
          .padding(.horizontal, 14).padding(.vertical, 8)
          .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
          .padding(.top, isCompact ? 54 : 96)
          .frame(width: viewport.width, height: viewport.height, alignment: .top)
          .allowsHitTesting(false)
          .accessibilityIdentifier("player-last-title-note")
      }

      if let hudStatus, !showsGoodNight {
        Label(hudStatus.text, systemImage: hudStatus.symbol)
          .font(.tarven(.callout, emphasized: true))
          .padding(.horizontal, 16).padding(.vertical, 9)
          .playerMaterial(reduceTransparency: reduceTransparency, shape: Capsule())
          .padding(.top, isCompact ? 52 : (lastTitleNote != nil && controlsVisible ? 144 : 96))
          .frame(width: viewport.width, height: viewport.height, alignment: .top)
          .allowsHitTesting(false)
          .transition(.opacity)
          .accessibilityIdentifier("player-hud-status")
      }

      if let note = sceneNoteCueText {
        VStack {
          HStack {
            Spacer()
            Text(note).font(.tarven(.callout)).lineLimit(6).padding(12).frame(
              maxWidth: min(320, max(viewport.width - 40, 180)), alignment: .leading
            )
            .playerMaterial(
              reduceTransparency: reduceTransparency,
              shape: RoundedRectangle(cornerRadius: corners.control)
            )
            .accessibilityIdentifier("scene-note-hint")
          }
          Spacer()
        }
        .padding(.trailing, isCompact ? 14 : 26)
        .padding(.top, controlsVisible ? (isCompact ? 54 : 96) : 32)
        .allowsHitTesting(false)
      }
    }
  }
}

private struct PlayerPlaybackErrorOverlayView: View {
  @Environment(\.tarvenCorners) private var corners
  let error: String
  let reduceTransparency: Bool
  let onBack: () -> Void
  let onRetry: () -> Void
  let onExport: () -> Void

  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: "exclamationmark.triangle").font(.tarven(.largeTitle))
      Text("Playback unavailable").font(.tarven(.title2, emphasized: true))
      Text(error).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
      HStack {
        Button("Back", action: onBack)
        Button("Try again", action: onRetry)
          .buttonStyle(TarvenPrimaryActionButtonStyle())
      }
      Button("Export playback diagnostics…", action: onExport)
        .font(.tarven(.caption)).accessibilityIdentifier("player-error-diagnostics")
    }
    .padding(26)
    .frame(maxWidth: 440)
    .playerMaterial(
      reduceTransparency: reduceTransparency,
      shape: RoundedRectangle(cornerRadius: corners.panel, style: .continuous))
  }
}

private struct PlayerStillWatchingOverlayView: View {
  @Environment(\.tarvenCorners) private var corners
  let reduceTransparency: Bool
  let onStop: () -> Void
  let onContinue: () -> Void

  var body: some View {
    VStack(spacing: 12) {
      Text("Still watching?").font(.tarven(.title2, emphasized: true))
      Text("Two episodes played without anyone touching the player, so Tarven waits here.")
        .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
      HStack(spacing: 12) {
        Button("Stop", action: onStop)
          .accessibilityIdentifier("still-watching-stop")
        Button(action: onContinue) {
          Label("Continue watching", systemImage: "play.fill")
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("still-watching-continue")
      }
      .padding(.top, 4)
    }
    .padding(24)
    .frame(maxWidth: 380)
    .playerMaterial(
      reduceTransparency: reduceTransparency,
      shape: RoundedRectangle(cornerRadius: corners.control)
    )
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("still-watching")
  }
}

private struct PlayerSuggestionCardOverlayView: View {
  @Environment(\.tarvenCorners) private var corners
  let suggestion: MediaSuggestion
  let viewport: CGSize
  let reduceTransparency: Bool
  let onPlay: () -> Void
  let onWatchCredits: () -> Void
  let onDone: () -> Void
  let onHoverChanged: (Bool) -> Void

  var body: some View {
    let cardWidth = min(400, max(viewport.width - 28, 240))
    VStack(alignment: .leading, spacing: 10) {
      Text("Up next").font(.tarven(.caption, emphasized: true)).foregroundStyle(.tarvenTextMuted)
      HStack(alignment: .top, spacing: 12) {
        AuthenticatedArtwork(
          artwork: suggestion.item.poster, symbol: suggestion.item.kind == .movie ? "film" : "tv"
        )
        .frame(width: 54, height: 80)
        .clipShape(RoundedRectangle(cornerRadius: (corners.control / 2), style: .continuous))
        VStack(alignment: .leading, spacing: 4) {
          Text(suggestion.item.title).font(.tarven(.title3, emphasized: true)).lineLimit(2)
          Text(SuggestionPolicy.caption(suggestion)).font(.tarven(.callout)).foregroundStyle(
            .tarvenTextMuted
          )
          .lineLimit(2)
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) { buttons }
        VStack(alignment: .leading, spacing: 8) { buttons }
      }
      .controlSize(cardWidth < 340 ? .regular : .large)
      .padding(.top, 4)
    }
    .padding(cardWidth < 340 ? 14 : 18)
    .frame(width: cardWidth, alignment: .leading)
    .playerMaterial(
      reduceTransparency: reduceTransparency,
      shape: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    )
    .onHover(perform: onHoverChanged)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("player-suggestion")
  }

  @ViewBuilder private var buttons: some View {
    Button(action: onPlay) {
      Label("Watch now", systemImage: "play.fill").frame(minWidth: 110)
    }
    .buttonStyle(TarvenPrimaryActionButtonStyle())
    .help("Starts \(suggestion.item.title); this title counts as watched.")
    .accessibilityIdentifier("player-suggestion-play")
    Button("Watch credits", action: onWatchCredits)
      .buttonStyle(.bordered)
      .help("Hides the suggestion and plays the credits to the end.")
      .accessibilityIdentifier("player-suggestion-credits")
    Button("Done", action: onDone)
      .buttonStyle(.bordered)
      .help("Closes the player; this title counts as watched.")
      .accessibilityIdentifier("player-suggestion-done")
  }
}

private struct PlayerGoodNightOverlayView: View {
  let profileName: String
  let isSleepTimer: Bool
  let sleepTimerEndedStatus: SleepTimerEndedResponse?
  let screenTime: ScreenTimeStatus?
  let onDone: () -> Void

  var body: some View {
    let words =
      isSleepTimer
      ? ScreenTimeText.goodNight(sleepTimerStatus: sleepTimerEndedStatus, name: profileName)
      : ScreenTimeText.goodNight(screenTime, name: profileName)
    ZStack {
      RadialGradient(
        colors: [
          Color(red: 0.16, green: 0.2, blue: 0.38), Color(red: 0.02, green: 0.02, blue: 0.06),
        ],
        center: .init(x: 0.5, y: 0.35), startRadius: 20, endRadius: 700
      )
      .opacity(0.96)
      .ignoresSafeArea()
      VStack(spacing: 18) {
        Image(systemName: "moon.stars.fill")
          .font(.system(size: 72))
          .foregroundStyle(Color(red: 0.95, green: 0.89, blue: 0.66))
          .shadow(color: Color(red: 0.95, green: 0.89, blue: 0.66).opacity(0.45), radius: 24)
          .accessibilityHidden(true)
        Text(words.title).font(.tarven(.largeTitle, emphasized: true))
        Text(words.text).font(.tarven(.title3)).foregroundStyle(.tarvenTextMuted)
        Button("Done", action: onDone)
          .buttonStyle(TarvenPrimaryActionButtonStyle())
          .controlSize(.large)
          .keyboardShortcut(.defaultAction)
          .padding(.top, 8)
          .accessibilityIdentifier("player-good-night-done")
      }
      .multilineTextAlignment(.center)
      .padding(40)
    }
    .contentShape(Rectangle())
    .onTapGesture { if isSleepTimer { onDone() } }
    .focusable(isSleepTimer)
    .onKeyPress(phases: .down) { press in
      guard isSleepTimer,
        press.modifiers.intersection([.command, .control, .option]).isEmpty
      else { return .ignored }
      onDone()
      return .handled
    }
    .onExitCommand { if isSleepTimer { onDone() } }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("player-good-night")
  }
}

private struct PlayerSuggestionEndOverlayView: View {
  @Environment(\.tarvenCorners) private var corners
  let suggestions: [MediaSuggestion]
  let viewport: CGSize
  let onPlay: (CatalogItemSummary) -> Void
  let onClose: () -> Void

  var body: some View {
    let list = Array(suggestions.prefix(3))
    let compact = viewport.width < 660 || viewport.height < 480
    let primaryWidth: CGFloat = compact ? 132 : 200
    let secondaryWidth: CGFloat = compact ? 108 : 150
    ZStack {
      Color.black.opacity(0.78).ignoresSafeArea()
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: compact ? 14 : 22) {
          Text("What's next").font(compact ? .title2.weight(.bold) : .largeTitle.weight(.bold))
          ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: compact ? 16 : 28) {
              ForEach(Array(list.enumerated()), id: \.element.id) { index, suggestion in
                card(suggestion, index: index, width: index == 0 ? primaryWidth : secondaryWidth)
              }
            }
            VStack(spacing: 14) {
              ForEach(Array(list.enumerated()), id: \.element.id) { index, suggestion in
                card(suggestion, index: index, width: min(max(viewport.width - 64, 160), 220))
              }
            }
          }
          Button("Done", action: onClose)
            .buttonStyle(.bordered)
            .controlSize(compact ? .regular : .large)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("player-end-suggestions-done")
        }
        .padding(compact ? 20 : 40)
        .frame(maxWidth: .infinity, minHeight: viewport.height, alignment: .center)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("player-end-suggestions")
  }

  private func card(_ suggestion: MediaSuggestion, index: Int, width: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      AuthenticatedArtwork(
        artwork: suggestion.item.poster,
        symbol: suggestion.item.kind == .movie ? "film" : "tv"
      )
      .frame(width: width, height: width * 1.5)
      .clipShape(
        RoundedRectangle(cornerRadius: corners.control, style: .continuous))
      Text(suggestion.item.title).font(index == 0 ? .title3.weight(.semibold) : .headline)
        .lineLimit(2)
      Text(SuggestionPolicy.caption(suggestion)).font(.tarven(.callout)).foregroundStyle(
        .tarvenTextMuted
      )
      .lineLimit(2)
      let watchNow = Button {
        onPlay(suggestion.item)
      } label: {
        Label("Watch now", systemImage: "play.fill")
      }
      Group {
        if index == 0 {
          watchNow.buttonStyle(TarvenPrimaryActionButtonStyle())
        } else {
          watchNow.buttonStyle(.bordered)
        }
      }
      .controlSize(.large)
      .accessibilityIdentifier("player-end-suggestion-\(index)")
    }
    .frame(width: width, alignment: .leading)
  }
}

private struct PlayerVideoSurface: NSViewRepresentable {
  let controller: PlaybackController
  let onInteraction: () -> Void
  let onPointer: (Bool, Bool) -> Void
  let onKeyDown: (NSEvent) -> Bool
  let onPrimaryClick: () -> Void
  let onDoubleClick: () -> Void

  func makeNSView(context: Context) -> PlayerTrackingView {
    let view = PlayerTrackingView()
    view.onInteraction = onInteraction
    view.onPointer = onPointer
    view.onKeyDown = onKeyDown
    view.onPrimaryClick = onPrimaryClick
    view.onDoubleClick = onDoubleClick
    controller.attachVideoView(view)
    return view
  }

  func updateNSView(_ nsView: PlayerTrackingView, context: Context) {
    nsView.onInteraction = onInteraction
    nsView.onPointer = onPointer
    nsView.onKeyDown = onKeyDown
    nsView.onPrimaryClick = onPrimaryClick
    nsView.onDoubleClick = onDoubleClick
  }
}

private final class PlayerTrackingView: NSView {
  var onInteraction: (() -> Void)?
  var onPointer: ((Bool, Bool) -> Void)?
  var onKeyDown: ((NSEvent) -> Bool)?
  var onPrimaryClick: (() -> Void)?
  var onDoubleClick: (() -> Void)?
  private var trackingArea: NSTrackingArea?
  private var pointerActivity = PlayerPointerActivity(position: NSEvent.mouseLocation)
  private var pendingClickWorkItem: DispatchWorkItem?

  override var acceptsFirstResponder: Bool { true }

  private var reclaimObserver: NSObjectProtocol?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.window?.makeFirstResponder(self)
    }
    // Settings shown over the player leave their search field's editor behind; the player takes
    // the keyboard back when they close, so Space, the arrows and F work again at once.
    if reclaimObserver == nil {
      reclaimObserver = NotificationCenter.default.addObserver(
        forName: .tarvenPlayerReclaimKeyboard, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self, let window = self.window else { return }
          window.makeFirstResponder(self)
        }
      }
    }
  }

  isolated deinit {
    pendingClickWorkItem?.cancel()
    if let reclaimObserver { NotificationCenter.default.removeObserver(reclaimObserver) }
  }

  override func updateTrackingAreas() {
    // inVisibleRect follows the viewport; keep the area across overlay/layout changes.
    if trackingArea == nil {
      let trackingArea = NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
        owner: self)
      addTrackingArea(trackingArea)
      self.trackingArea = trackingArea
    }
    super.updateTrackingAreas()
  }

  override func mouseMoved(with event: NSEvent) {
    guard pointerActivity.moved(to: NSEvent.mouseLocation) else { return }
    onPointer?(bounds.contains(convert(event.locationInWindow, from: nil)), true)
    onInteraction?()
  }
  override func mouseEntered(with event: NSEvent) { onPointer?(true, false) }
  override func mouseExited(with event: NSEvent) { onPointer?(false, false) }
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    onInteraction?()
    if event.clickCount >= 2 {
      pendingClickWorkItem?.cancel()
      pendingClickWorkItem = nil
      onDoubleClick?()
    } else if event.clickCount == 1 {
      pendingClickWorkItem?.cancel()
      let item = DispatchWorkItem { [weak self] in
        self?.pendingClickWorkItem = nil
        self?.onPrimaryClick?()
      }
      pendingClickWorkItem = item
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: item)
    }
    super.mouseDown(with: event)
  }
  override func keyDown(with event: NSEvent) {
    if onKeyDown?(event) != true { super.keyDown(with: event) }
  }
}

private struct PlayerWindowAccessor: NSViewRepresentable {
  let configure: (NSWindow) -> Void

  func makeNSView(context: Context) -> AccessorView {
    let view = AccessorView()
    view.onWindow = configure
    return view
  }

  func updateNSView(_ nsView: AccessorView, context: Context) {
    nsView.onWindow = configure
    nsView.configureIfNeeded()
  }

  final class AccessorView: NSView {
    var onWindow: ((NSWindow) -> Void)?
    private weak var configuredWindow: NSWindow?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      configureIfNeeded()
    }

    func configureIfNeeded() {
      guard let window, window !== configuredWindow else { return }
      configuredWindow = window
      onWindow?(window)
    }
  }
}

@MainActor
private final class PlayerWindowPresentation {
  private struct WindowBaseline {
    let styleMask: NSWindow.StyleMask
    let titleVisibility: NSWindow.TitleVisibility
    let titlebarAppearsTransparent: Bool
    let titlebarSeparatorStyle: NSTitlebarSeparatorStyle
    let backgroundColor: NSColor
    let title: String
    let toolbarVisibility: Bool?
    let frame: NSRect?
    let level: NSWindow.Level
    let collectionBehavior: NSWindow.CollectionBehavior
    let aspectRatio: NSSize
  }

  private static var savedBaselines: [ObjectIdentifier: WindowBaseline] = [:]

  weak var window: NSWindow?
  private var originalStyleMask: NSWindow.StyleMask?
  private var originalTitleVisibility: NSWindow.TitleVisibility?
  private var originalTitlebarAppearsTransparent: Bool?
  private var originalTitlebarSeparatorStyle: NSTitlebarSeparatorStyle?
  private var originalBackgroundColor: NSColor?
  private var originalTitle: String?
  private var originalToolbarVisibility: Bool?
  private var originalFrame: NSRect?
  private var originalLevel: NSWindow.Level?
  private var originalCollectionBehavior: NSWindow.CollectionBehavior?
  private var originalAspectRatio: NSSize?
  private var originalMinSize: NSSize?
  private var pictureInPictureFrame: NSRect?
  private var fullscreenExitObserver: NSObjectProtocol?
  private(set) var isPictureInPicture = false

  isolated deinit {
    if let fullscreenExitObserver {
      NotificationCenter.default.removeObserver(fullscreenExitObserver)
    }
  }

  func apply(to window: NSWindow) {
    guard self.window == nil else { return }
    self.window = window
    let key = ObjectIdentifier(window)
    let baseline: WindowBaseline
    if let existing = Self.savedBaselines[key] {
      baseline = existing
    } else {
      baseline = WindowBaseline(
        styleMask: window.styleMask,
        titleVisibility: window.titleVisibility,
        titlebarAppearsTransparent: window.titlebarAppearsTransparent,
        titlebarSeparatorStyle: window.titlebarSeparatorStyle,
        backgroundColor: window.backgroundColor,
        title: window.title,
        toolbarVisibility: window.toolbar?.isVisible,
        frame: window.styleMask.contains(.fullScreen) ? nil : window.frame,
        level: window.level,
        collectionBehavior: window.collectionBehavior,
        aspectRatio: window.contentAspectRatio)
      Self.savedBaselines[key] = baseline
    }
    originalStyleMask = baseline.styleMask
    originalTitleVisibility = baseline.titleVisibility
    originalTitlebarAppearsTransparent = baseline.titlebarAppearsTransparent
    originalTitlebarSeparatorStyle = baseline.titlebarSeparatorStyle
    originalBackgroundColor = baseline.backgroundColor
    originalTitle = baseline.title
    originalToolbarVisibility = baseline.toolbarVisibility
    originalFrame = baseline.frame
    originalLevel = baseline.level
    originalCollectionBehavior = baseline.collectionBehavior
    originalAspectRatio = baseline.aspectRatio
    window.styleMask.insert(.fullSizeContentView)
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.backgroundColor = .black
    window.title = "\u{2060}"
    window.toolbar?.isVisible = false
    TarvenWindowControls.revealIfWindowed(window)
  }

  @discardableResult
  func togglePictureInPicture() -> Bool {
    guard let window, !window.styleMask.contains(.fullScreen) else { return false }
    if isPictureInPicture {
      if let originalLevel { window.level = originalLevel }
      if let originalCollectionBehavior { window.collectionBehavior = originalCollectionBehavior }
      restoreAspectRatio(of: window)
      if let pictureInPictureFrame {
        window.setFrame(pictureInPictureFrame, display: true, animate: true)
      }
      if let originalMinSize { window.contentMinSize = originalMinSize }
      isPictureInPicture = false
      return false
    }

    pictureInPictureFrame = window.frame
    let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? window.frame
    let width = min(max(visibleFrame.width * 0.3, 420), 560)
    let height = width * 9 / 16
    let frame = NSRect(
      x: visibleFrame.maxX - width - 24,
      y: visibleFrame.minY + 24,
      width: width,
      height: height)
    window.level = .floating
    window.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
    // The minimum must fit the 16:9 ratio, or resizing the small window has no valid size.
    originalMinSize = window.contentMinSize
    window.contentMinSize = NSSize(width: 320, height: 180)
    window.contentAspectRatio = NSSize(width: 16, height: 9)
    window.setFrame(frame, display: true, animate: true)
    isPictureInPicture = true
    return true
  }

  /// Undoes the 16:9 picture-in-picture ratio. A zero ratio is not "no ratio": assigning it made
  /// every later edge drag compute an invalid frame and abort, so free resizing is restored
  /// through the resize increments, as AppKit documents.
  private func restoreAspectRatio(of window: NSWindow) {
    if let originalAspectRatio, originalAspectRatio.width > 0, originalAspectRatio.height > 0 {
      window.contentAspectRatio = originalAspectRatio
    } else {
      window.contentResizeIncrements = NSSize(width: 1, height: 1)
    }
  }

  func restore() {
    guard let window else { return }
    if isPictureInPicture { _ = togglePictureInPicture() }
    if TarvenWindowRestorePolicy.shouldExitFullScreen(
      original: originalStyleMask, current: window.styleMask)
    {
      if fullscreenExitObserver == nil {
        fullscreenExitObserver = NotificationCenter.default.addObserver(
          forName: NSWindow.didExitFullScreenNotification,
          object: window,
          queue: .main
        ) { [weak self] _ in
          MainActor.assumeIsolated { self?.restoreWindowPresentation() }
        }
      }
      window.toggleFullScreen(nil)
      return
    }
    restoreWindowPresentation()
  }

  private func restoreWindowPresentation() {
    guard let window else { return }
    Self.savedBaselines.removeValue(forKey: ObjectIdentifier(window))
    if let originalStyleMask {
      window.styleMask = TarvenWindowRestorePolicy.restoredStyle(
        original: originalStyleMask, current: window.styleMask)
    }
    if let originalTitleVisibility { window.titleVisibility = originalTitleVisibility }
    if let originalTitlebarAppearsTransparent {
      window.titlebarAppearsTransparent = originalTitlebarAppearsTransparent
    }
    if let originalTitlebarSeparatorStyle {
      window.titlebarSeparatorStyle = originalTitlebarSeparatorStyle
    }
    if let originalBackgroundColor { window.backgroundColor = originalBackgroundColor }
    if let originalTitle { window.title = originalTitle }
    if let originalToolbarVisibility { window.toolbar?.isVisible = originalToolbarVisibility }
    TarvenWindowControls.revealIfWindowed(window)
    if let originalLevel { window.level = originalLevel }
    if let originalCollectionBehavior { window.collectionBehavior = originalCollectionBehavior }
    if let originalFrame, !window.styleMask.contains(.fullScreen) {
      window.setFrame(originalFrame, display: true)
      DispatchQueue.main.async { [weak window] in
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        window.setFrame(originalFrame, display: true)
      }
    }
    if let fullscreenExitObserver {
      NotificationCenter.default.removeObserver(fullscreenExitObserver)
      self.fullscreenExitObserver = nil
    }
    self.window = nil
  }
}

/// Up Next shares the catalog's real item menu without manufacturing state from a queue label.
private struct PlayerUpNextActions: ViewModifier {
  let item: CatalogItemSummary?
  let nextID: UUID?
  let seriesID: UUID?
  let onPlay: (UUID) -> Void
  let onResume: (UUID) -> Void
  let onGoToSeries: (UUID) -> Void

  @ViewBuilder func body(content: Content) -> some View {
    if let item {
      content.mediaActions(
        item: item, onPlay: { onPlay(item.id) }, onResume: { onResume(item.id) },
        onGoToSeries: onGoToSeries)
    } else {
      content.contextMenu {
        if let nextID { Button("Play", systemImage: "play.fill") { onPlay(nextID) } }
        if let seriesID { Button("Go to series", systemImage: "tv") { onGoToSeries(seriesID) } }
      }
    }
  }
}

struct AirPlayRoutePickerButton: NSViewRepresentable {
  func makeNSView(context: Context) -> AVRoutePickerView {
    let picker = AVRoutePickerView()
    picker.isRoutePickerButtonBordered = false
    return picker
  }

  func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}

@MainActor
private struct PlayerWindowNotificationsModifier: ViewModifier {
  let windowProvider: () -> NSWindow?
  let onFullScreenChanged: (Bool) -> Void
  let onSuspendCursor: () -> Void
  let onResumeCursor: () -> Void
  let onWillClose: () -> Void

  func body(content: Content) -> some View {
    content
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification))
    { notification in
      guard let window = notification.object as? NSWindow, window === windowProvider() else {
        return
      }
      onFullScreenChanged(true)
    }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification))
    { notification in
      guard let window = notification.object as? NSWindow, window === windowProvider() else {
        return
      }
      onFullScreenChanged(false)
    }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
      ) { _ in
        onSuspendCursor()
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in
        onResumeCursor()
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
        notification in
        if notification.object as? NSWindow === windowProvider() { onSuspendCursor() }
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
        notification in
        if notification.object as? NSWindow === windowProvider() { onWillClose() }
      }
  }
}

@MainActor
private struct PlayerPlaybackObserversModifier: ViewModifier {
  @ObservedObject var controller: PlaybackController
  @ObservedObject var model: AppModel
  let preShowActive: Bool
  let previewBucket: Int64?
  let onRevealControls: (Bool) -> Void
  let onClosePlayer: () -> Void
  let onPlaySuggestion: (CatalogItemSummary) -> Void
  let onLoadSuggestions: () async -> Void
  let onAdvanceSceneNotes: () -> Void
  let onMediaChanged: () -> Void
  let onConfigurePreviews: () -> Void
  let onRequestPreview: () -> Void
  let onReloadSceneNotes: () -> Void

  func body(content: Content) -> some View {
    content
      .onChange(of: controller.isPreparing) {
        onRevealControls(!controller.isPreparing)
      }
      .onChange(of: controller.errorMessage) {
        onRevealControls(controller.errorMessage == nil)
      }
      .onChange(of: controller.sleepTimerFinished) { _, finished in
        if finished { onClosePlayer() }
      }
      .onChange(of: controller.suggestionToStart) { _, suggestion in
        if let suggestion { onPlaySuggestion(suggestion.item) }
      }
      .task(id: controller.wantsSuggestions) { await onLoadSuggestions() }
      .onChange(of: controller.isPlaying) {
        model.reportPlayerPlaying(controller.isPlaying)
        if controller.isPlaying {
          onRevealControls(true)
        } else if !preShowActive {
          onRevealControls(false)
        }
        onAdvanceSceneNotes()
      }
      .onChange(of: controller.endHandled) { _, ended in
        if ended { onRevealControls(false) }
      }
      .onChange(of: controller.currentTimeMilliseconds) { onAdvanceSceneNotes() }
      .onChange(of: controller.navigationRevision) { onAdvanceSceneNotes() }
      .onChange(of: controller.presentation.mediaId) { onMediaChanged() }
      .onAppear { onConfigurePreviews() }
      .onChange(of: controller.previewSourceURL) { onConfigurePreviews() }
      .onChange(of: controller.durationMilliseconds) { onConfigurePreviews() }
      .onChange(of: model.libraryCapabilities) { onConfigurePreviews() }
      .onChange(of: previewBucket) { onRequestPreview() }
      .onReceive(model.$sceneNotesVersion.dropFirst()) { _ in onReloadSceneNotes() }
      .onChange(of: model.catalogVisibilityRevision) { onReloadSceneNotes() }
  }
}

@MainActor
private struct PlayerAudioPreferencesModifier: ViewModifier {
  @ObservedObject var preferences: PlaybackPreferencesStore
  let controller: PlaybackController

  func body(content: Content) -> some View {
    content
      .onChange(of: preferences.preferences.dialogueBoost) { old, new in
        if !controller.setDialogueBoost(new) { preferences.preferences.dialogueBoost = old }
      }
      .onChange(of: preferences.preferences.volumeLeveling) { controller.reopenForAudioChange() }
  }
}

extension Notification.Name {
  /// Asks the open player to take the keyboard back, for example after Settings over it closed.
  static let tarvenPlayerReclaimKeyboard = Notification.Name("TarvenPlayerReclaimKeyboard")
}
