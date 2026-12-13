import AVKit
import SwiftUI
import UIKit

/// The touch player: plain white transport symbols over the picture, small glass buttons at the
/// top and a short sheet for tracks, speed and the sleep timer, like Apple's own player.
/// A hardware keyboard works too: Space plays or pauses, the arrows skip, Escape goes back.
@MainActor
struct IOSPlayerView: View {
  @StateObject private var controller: IOSPlaybackController
  @StateObject private var previews = IOSScrubPreviews()
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.scenePhase) private var scenePhase
  @FocusState private var keyboard: Bool
  /// Brief indicator for skips made while the controls are hidden.
  @State private var skip: IOSSkipIndicator?
  /// Cinema mode's ad, trailers and curtain before a film.
  @State private var preShow: IOSCinemaPreShow?
  /// The playing title's scene notes; nil for downloads played without the server.
  @State private var notes: IOSSceneNotesModel?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenAppearance) private var appearance

  init(makeController: @escaping @MainActor () -> IOSPlaybackController) {
    _controller = StateObject(wrappedValue: makeController())
  }

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      IOSVideoSurface(engine: controller.engine).ignoresSafeArea().accessibilityIdentifier(
        "player-surface")
      // Receives hardware keyboard presses; it lies beneath everything a finger touches.
      Color.clear.focusable().focusEffectDisabled().focused($keyboard)
        .iosPlayPauseCommand { controller.togglePlayPause() }
        .iosBackCommand { controller.back() }
        .iosMoveCommand { direction in
          switch direction {
          case .left where controller.canSeek: skip(by: -controller.seekBackInterval)
          case .right where controller.canSeek: skip(by: controller.seekInterval)
          default: controller.userInteracted()
          }
        }
        .accessibilityHidden(true)
      if controller.isStarting && controller.errorMessage == nil {
        startScreen.transition(.opacity)
      }
      if let reason = controller.systemPhase.reason {
        systemPlaybackNote(reason)
      }
      if !controller.controlsVisible || controller.isStarting {
        Color.clear.contentShape(Rectangle()).ignoresSafeArea()
          .onTapGesture { controller.userInteracted() }
          .accessibilityAddTraits(.isButton)
          .accessibilityLabel("Show playback controls").accessibilityIdentifier(
            "player-wake-surface")
      }
      if !controller.showsSuggestionEndScreen,
        (controller.controlsVisible && !controller.isStarting) || controller.errorMessage != nil
      {
        controls
      }
      if let skip, !controller.controlsVisible { skipIndicator(skip) }
      // With controls shown, loading is drawn in place of Play instead of behind it.
      if controller.isLoading && controller.errorMessage == nil && !controller.controlsVisible
        && !controller.isStarting
      {
        ProgressView().tint(.white).controlSize(.large).accessibilityIdentifier("player-loading")
      }
      if let upNext = controller.upNext, !controller.controlsVisible, controller.trackMenu == nil {
        upNextCard(upNext)
      }
      if controller.showsSuggestion, let first = controller.suggestions.first,
        !controller.controlsVisible, controller.trackMenu == nil
      {
        suggestionCard(first)
      }
      if controller.showsSuggestionEndScreen, !controller.suggestions.isEmpty {
        suggestionEndScreen.transition(.opacity)
      }
      if let note = controller.lastTitleNote, controller.controlsVisible { lastTitleNote(note) }
      if controller.asksStillWatching { stillWatchingCard.transition(.opacity) }
      if controller.showsGoodNight { goodNightScreen.transition(.opacity) }
      // Skip Intro while the intro plays; above the bottom controls while they show.
      if controller.showsSkipIntro, controller.upNext == nil, controller.trackMenu == nil,
        controller.errorMessage == nil, !controller.isStarting
      {
        skipIntroButton
      }
      if let preShow {
        ZStack {
          IOSCinemaPreShowView(show: preShow, reduceMotion: reduceMotion)
          VStack {
            HStack {
              Button {
                preShow.stop()
                controller.close()
              } label: {
                TarvenIcon("xmark", size: 18)
              }
              .buttonStyle(IOSButtonStyle(kind: .icon))
              .accessibilityLabel("Close")
              Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 8)
            Spacer()
          }
        }
        .transition(.opacity)
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: controller.isStarting)
    .persistentSystemOverlays(controller.controlsVisible ? .automatic : .hidden)
    // The iPad keeps the status bar in every orientation; time and date stay out of the picture.
    .statusBarHidden(true)
    .preferredColorScheme(.dark)
    .environment(\.colorScheme, .dark)
    .sheet(item: $controller.trackMenu) { menu in
      if menu == .notes, let notes {
        IOSSceneNotesSheet(notes: notes, position: controller.position) { target in
          controller.trackMenu = nil
          controller.seek(to: target)
        }
      } else {
        menuSheet(menu)
      }
    }
    .overlay(alignment: .topTrailing) {
      if let notes, preShow == nil, controller.errorMessage == nil {
        IOSSceneNoteCue(notes: notes, position: controller.position)
          .padding(.top, controller.controlsVisible ? 68 : 16).padding(.trailing, 16)
      }
    }
    .onChange(of: controller.suggestionToStart) { _, item in
      if let item { model.suggestedPlaybackItem = item }
    }
    .task(id: controller.currentMediaID) {
      if notes == nil { notes = controller.makeSceneNotes() }
      await notes?.show(mediaID: controller.currentMediaID)
    }
    .onAppear {
      keyboard = true
      if !controller.isOffline { model.playerOpened(controller) }
      configurePreviews()
    }
    .task { await startWithPreShow() }
    .onChange(of: controller.isStarting) { _, starting in
      if !starting { preShow?.filmStarted() }
    }
    .onDisappear {
      preShow?.stop()
      previews.reset()
      model.playerClosed(controller)
      controller.close()
    }
    .onChange(of: controller.previewSourceURL) { _, _ in configurePreviews() }
    .onChange(of: controller.duration) { _, _ in configurePreviews() }
    .onChange(of: controller.currentMediaID) { _, _ in configurePreviews() }
    .onChange(of: controller.previewsParallel) { _, _ in configurePreviews() }
    .onChange(of: controller.supportsServerScrubPreviews) { _, _ in configurePreviews() }
    .onChange(of: controller.scrubPosition) { _, position in
      if let position { previews.request(at: position) }
    }
    .onChange(of: scenePhase) { _, phase in if phase == .background { controller.background() } }
  }

  private var controls: some View {
    GeometryReader { geometry in
      ZStack {
        LinearGradient(
          stops: [
            .init(color: IOSPalette.darkScrim.opacity(0.6), location: 0),
            .init(color: .clear, location: 0.3),
            .init(color: .clear, location: 0.55),
            .init(color: IOSPalette.darkScrim.opacity(0.82), location: 1),
          ], startPoint: .top, endPoint: .bottom
        ).ignoresSafeArea()
          // A tap on the picture hides the controls again.
          .contentShape(Rectangle()).onTapGesture { controller.hideControls() }
          .accessibilityHidden(true)
        VStack(spacing: 0) {
          topBar(availableWidth: geometry.size.width)
          Spacer(minLength: 12)
          if controller.errorMessage == nil { transport }
          Spacer(minLength: 12)
          bottomBar
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)
      }
    }
    .disabled(controller.isClosing)
  }

  private var trailingTopBarCount: Int {
    var count = 3  // rate, audio, sleep
    if !controller.chapters.isEmpty { count += 1 }
    if notes != nil { count += 1 }
    if !controller.isOffline { count += 1 }  // AirPlay
    if controller.canPictureInPicture { count += 1 }
    return count
  }

  private func topBar(availableWidth: CGFloat) -> some View {
    let compact = IOSLayoutMetrics.playerUsesOverflowMenu(
      availableWidth: availableWidth, trailingItemCount: trailingTopBarCount)
    return HStack(spacing: 8) {
      chromeButton("Close", symbol: "xmark", id: "close") { controller.close() }
      Spacer(minLength: 8)
      HStack(spacing: 8) {
        if compact {
          chromeButton(
            "Audio and subtitles",
            symbol: controller.selectedSubtitle < 0 ? "captions.bubble" : "captions.bubble.fill",
            id: "audio"
          ) { open(.audio) }
          .disabled(controller.audioTracks.isEmpty && controller.subtitleTracks.isEmpty)
          if controller.canPictureInPicture {
            chromeButton("Picture in Picture", symbol: "pip.enter", id: "pip") {
              controller.startPictureInPicture()
            }
          }
          if !controller.isOffline {
            IOSAirPlayButton(accent: appearance.accent)
              .frame(width: 44, height: 44)
              .background(IOSPalette.darkWindowColor.opacity(0.82), in: Circle())
              .overlay { Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
              .accessibilityLabel("AirPlay").accessibilityIdentifier("player-airplay")
          }
          overflowMenu
        } else {
          rateButton
          chromeButton(
            "Audio and subtitles",
            symbol: controller.selectedSubtitle < 0 ? "captions.bubble" : "captions.bubble.fill",
            id: "audio"
          ) { open(.audio) }
          .disabled(controller.audioTracks.isEmpty && controller.subtitleTracks.isEmpty)
          chromeButton(
            "Sleep timer", symbol: controller.sleepTimer == .off ? "moon.zzz" : "moon.zzz.fill",
            id: "sleep", value: controller.sleepTimer.title(isEpisode: controller.isEpisode)
          ) { open(.sleep) }
          if !controller.chapters.isEmpty {
            chromeButton("Chapters", symbol: "list.bullet", id: "chapters") { open(.chapters) }
          }
          if notes != nil {
            chromeButton("Scene notes", symbol: "bookmark", id: "notes") { open(.notes) }
          }
          if controller.canPictureInPicture {
            chromeButton("Picture in Picture", symbol: "pip.enter", id: "pip") {
              controller.startPictureInPicture()
            }
          }
          if !controller.isOffline {
            IOSAirPlayButton(accent: appearance.accent)
              .frame(width: 44, height: 44)
              .background(IOSPalette.darkWindowColor.opacity(0.82), in: Circle())
              .overlay { Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
              .accessibilityLabel("AirPlay").accessibilityIdentifier("player-airplay")
          }
        }
      }
    }
  }

  private var rateButton: some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    return Button {
      open(.rate)
    } label: {
      Text(rateTitle(controller.playbackRate)).font(IOSType.captionEmphasis)
        .foregroundStyle(IOSPalette.heroText)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .monospacedDigit().padding(.horizontal, 12).frame(minHeight: 44)
        .background(IOSPalette.darkWindowColor.opacity(0.82), in: shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
    }
    .buttonStyle(IOSContentButtonStyle())
    .accessibilityIdentifier("player-rate")
    .accessibilityLabel("Playback speed")
    .accessibilityValue(rateTitle(controller.playbackRate))
  }

  private var overflowMenu: some View {
    Menu {
      Button {
        open(.rate)
      } label: {
        Label(
          "Playback speed (\(rateTitle(controller.playbackRate)))", systemImage: "gauge.with.needle"
        )
      }
      Button {
        open(.sleep)
      } label: {
        Label(
          controller.sleepTimer == .off
            ? "Sleep timer"
            : "Sleep timer (\(controller.sleepTimer.title(isEpisode: controller.isEpisode)))",
          systemImage: controller.sleepTimer == .off ? "moon.zzz" : "moon.zzz.fill")
      }
      if !controller.chapters.isEmpty {
        Button {
          open(.chapters)
        } label: {
          Label("Chapters", systemImage: "list.bullet")
        }
      }
      if notes != nil {
        Button {
          open(.notes)
        } label: {
          Label("Scene notes", systemImage: "bookmark")
        }
      }
    } label: {
      TarvenIcon("ellipsis", size: 18)
        .foregroundStyle(IOSPalette.heroText)
        .frame(width: 44, height: 44)
        .background(IOSPalette.darkWindowColor.opacity(0.82), in: Circle())
        .overlay { Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
        .contentShape(Circle())
    }
    .buttonStyle(IOSContentButtonStyle())
    .accessibilityLabel("More playback controls")
    .accessibilityIdentifier("player-more")
  }

  private var transport: some View {
    HStack(spacing: 48) {
      transportButton(
        "Back \(controller.seekBackInterval / 1_000) seconds",
        symbol: skipSymbol("gobackward", interval: controller.seekBackInterval),
        size: 26, id: "backward"
      ) { controller.seek(by: -controller.seekBackInterval) }.disabled(!controller.canSeek)
      Button {
        controller.togglePlayPause()
      } label: {
        Group {
          if controller.isLoading {
            ProgressView().tint(.white).controlSize(.large)
              .accessibilityIdentifier("player-loading")
          } else {
            TarvenIcon(controller.isPlaying ? "pause.fill" : "play.fill", size: 40)
          }
        }
        .frame(width: 64, height: 64).contentShape(Rectangle())
      }
      .buttonStyle(IOSPlayerSymbolStyle())
      .disabled(controller.isLoading).accessibilityIdentifier("player-play")
      .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")
      transportButton(
        "Forward \(controller.seekInterval / 1_000) seconds",
        symbol: skipSymbol("goforward", interval: controller.seekInterval),
        size: 26, id: "forward"
      ) { controller.seek(by: controller.seekInterval) }.disabled(!controller.canSeek)
    }
  }

  private var bottomBar: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(controller.title).font(IOSType.bodyEmphasis).foregroundStyle(IOSPalette.heroText)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
      if let error = controller.errorMessage {
        Text(error).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        HStack(spacing: 10) {
          if controller.canRetry {
            Button("Try again") { controller.retry() }
              .buttonStyle(IOSButtonStyle(kind: .primary))
          }
          Button("Back to library") { controller.close() }
            .buttonStyle(IOSButtonStyle(kind: .secondary))
        }.padding(.top, 4)
      } else {
        timeline
      }
      if controller.audioSelectionPending || controller.subtitleSelectionPending {
        Label(
          controller.audioSelectionPending ? "Switching audio…" : "Switching subtitles…",
          tarvenIcon: "arrow.triangle.2.circlepath"
        ).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          .accessibilityIdentifier("player-track-pending")
      }
      if let message = controller.progressMessage {
        Text(message).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          .accessibilityIdentifier("player-progress-status")
      }
    }
  }

  /// Skips with hidden controls: the picture stays clear, so further presses
  /// keep skipping. Only a slim position bar appears for a moment.
  private func skip(by offset: Int64) {
    controller.seek(by: offset, revealControls: false)
    let indicator = IOSSkipIndicator(offset: offset)
    skip = indicator
    Task {
      try? await Task.sleep(for: .seconds(2))
      if skip?.id == indicator.id { skip = nil }
    }
  }

  private func skipIndicator(_ indicator: IOSSkipIndicator) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    return VStack(alignment: .leading, spacing: 6) {
      Label(
        "\(indicator.offset > 0 ? "+" : "−")\(abs(indicator.offset) / 1_000) s",
        tarvenIcon: indicator.offset > 0 ? "goforward" : "gobackward"
      ).font(IOSType.captionEmphasis).foregroundStyle(.tarvenText)
      IOSProgressBar(fraction: fraction)
      HStack {
        Text(IOSPlayerPolicy.timeLabel(milliseconds: controller.position))
        Spacer()
        Text(IOSPlayerPolicy.timeLabel(milliseconds: controller.duration))
      }.font(IOSType.monoCompact).foregroundStyle(.tarvenTextMuted)
    }
    .padding(.horizontal, 14).padding(.vertical, 10)
    .frame(maxWidth: 420)
    .background(IOSPalette.darkWindowColor.opacity(0.92), in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .padding(.horizontal, 16).padding(.bottom, 12)
    .frame(maxHeight: .infinity, alignment: .bottom)
    .accessibilityElement(children: .ignore).accessibilityIdentifier("player-skip")
    .accessibilityValue(
      "\(IOSPlayerPolicy.timeLabel(milliseconds: controller.position)) of \(IOSPlayerPolicy.timeLabel(milliseconds: controller.duration))"
    )
    .allowsHitTesting(false)
  }

  private var timeline: some View {
    VStack(spacing: 6) {
      GeometryReader { geometry in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.white.opacity(0.28))
          Capsule().fill(.tarvenAccentText).frame(width: geometry.size.width * fraction)
          // Where each chapter begins.
          ForEach(
            IOSChapterPolicy.markers(controller.chapters, duration: controller.duration), id: \.self
          ) { marker in
            Rectangle().fill(IOSPalette.darkScrim.opacity(0.7)).frame(width: 2, height: 8)
              .offset(x: geometry.size.width * marker - 1)
              .accessibilityHidden(true)
          }
          if controller.scrubPosition != nil {
            // Where playback is now, while the bar shows where lifting the finger would jump.
            Capsule().fill(Color.white.opacity(0.45))
              .frame(width: 2, height: 12)
              .offset(x: geometry.size.width * playedFraction - 1)
          }
        }
        .frame(height: controller.isScrubbing ? 8 : 4)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
          if let scrub = controller.scrubPosition {
            scrubPreview(at: scrub, width: geometry.size.width)
          }
        }
        // Drag along the bar (or tap a place) to choose a position; lifting jumps there.
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              controller.scrub(toFraction: value.location.x / max(geometry.size.width, 1))
            }
            .onEnded { _ in
              controller.commitScrub()
              controller.setScrubbing(false)
            })
      }
      .frame(height: 44)
      .animation(reduceMotion ? nil : IOSMotion.quick, value: controller.isScrubbing)
      let endsAt = IOSPlayerPolicy.endTimeLabel(
        position: controller.position, duration: controller.duration,
        rate: controller.playbackRate, now: Date())
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 2) {
          HStack {
            Text(
              IOSPlayerPolicy.timeLabel(
                milliseconds: controller.scrubPosition ?? controller.position))
            Spacer()
            endTimeButton
          }
          if let endsAt {
            Text(endsAt).accessibilityIdentifier("player-ends-at")
          }
        }
        .font(IOSType.monoCompact).foregroundStyle(.tarvenTextMuted)
      } else {
        HStack {
          Text(
            IOSPlayerPolicy.timeLabel(
              milliseconds: controller.scrubPosition ?? controller.position))
          Spacer()
          if let endsAt {
            Text(endsAt).accessibilityIdentifier("player-ends-at")
            Spacer()
          }
          endTimeButton
        }
        .font(IOSType.monoCompact).foregroundStyle(.tarvenTextMuted)
      }
    }
    .disabled(!controller.canSeek)
    .accessibilityElement(children: .ignore)
    .accessibilityIdentifier("player-timeline").accessibilityLabel("Playback position")
    .accessibilityValue(
      "\(IOSPlayerPolicy.timeLabel(milliseconds: controller.scrubPosition ?? controller.position)) of \(IOSPlayerPolicy.timeLabel(milliseconds: controller.duration))"
    )
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: controller.seek(by: controller.seekInterval)
      case .decrement: controller.seek(by: -controller.seekBackInterval)
      @unknown default: break
      }
    }
  }

  private var fraction: Double {
    controller.duration > 0
      ? min(
        1,
        max(
          0, Double(controller.scrubPosition ?? controller.position) / Double(controller.duration)))
      : 0
  }

  private var playedFraction: Double {
    controller.duration > 0
      ? min(1, max(0, Double(controller.position) / Double(controller.duration))) : 0
  }

  private func configurePreviews() {
    let fetcher: (@MainActor (UUID, Int64) async -> Data?)?
    if controller.supportsServerScrubPreviews {
      fetcher = { [weak controller] id, sec in
        await controller?.fetchScrubPreviewFrame(mediaID: id, seconds: Int(sec))
      }
    } else {
      fetcher = nil
    }
    previews.configure(
      mediaID: controller.currentMediaID, source: controller.previewSourceURL,
      duration: controller.duration, parallel: controller.previewsParallel,
      serverFrameFetcher: fetcher)
  }

  /// The frame at the scrub position above the timeline; it never leaves memory.
  private func scrubPreview(at position: Int64, width: CGFloat) -> some View {
    let size = CGSize(width: 160, height: 90)
    let shape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    let center =
      controller.duration > 0 ? width * Double(position) / Double(controller.duration) : 0
    let x = min(max(center - size.width / 2, 0), max(width - size.width, 0))
    return VStack(spacing: 4) {
      ZStack {
        Color.black
        if previews.imageBucket == previews.bucket(for: position), let image = previews.image {
          Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
        } else {
          ProgressView().tint(.white)
        }
      }
      .frame(width: size.width, height: size.height)
      .clipShape(shape)
      .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
      Text(IOSPlayerPolicy.timeLabel(milliseconds: position))
        .font(IOSType.monoCompact)
        .foregroundStyle(IOSPalette.heroText)
    }
    .offset(x: x, y: -22)
    .allowsHitTesting(false)
    .accessibilityElement(children: .ignore)
    .accessibilityIdentifier("player-scrub-preview")
    .accessibilityLabel("Jump to \(IOSPlayerPolicy.timeLabel(milliseconds: position))")
  }

  /// Black with a turning ring until the picture moves; reconnecting still explains itself.
  private var startScreen: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      VStack(spacing: 14) {
        IOSStartRing().frame(width: 36, height: 36)
        if let message = controller.progressMessage {
          Text(message).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(controller.progressMessage ?? "Loading")
    .accessibilityIdentifier("player-start-screen")
  }

  /// Cinema mode: the ad and trailers before a film, when it gets them. The film starts behind
  /// the curtain, which opens once its picture moves.
  private func startWithPreShow() async {
    guard
      let show = await controller.cinemaPreShow(
        capabilities: model.capabilities?.capabilities ?? []),
      !Task.isCancelled
    else {
      controller.start()
      return
    }
    show.onFeature = { [controller] in controller.start() }
    preShow = show
    await show.run()
    controller.start()
    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { preShow = nil }
  }

  private var skipIntroButton: some View {
    Button {
      controller.skipIntro()
    } label: {
      Label("Skip intro", tarvenIcon: "forward.end.fill")
    }
    .buttonStyle(IOSButtonStyle(kind: .secondary))
    .accessibilityHint("Jumps to the end of the intro")
    .accessibilityIdentifier("player-skip-intro")
    .padding(.trailing, 16)
    .padding(
      .bottom,
      controller.controlsVisible ? (dynamicTypeSize.isAccessibilitySize ? 180 : 132) : 16
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .animation(reduceMotion ? nil : IOSMotion.standard, value: controller.controlsVisible)
  }

  /// After a movie or a series' last episode, from the credits on: the server's suggestion,
  /// without a countdown.
  private func suggestionCard(_ suggestion: IOSMediaSuggestion) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    let actionLayout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 8))
    return VStack(alignment: .leading, spacing: 8) {
      Text("Up next").font(IOSType.caption)
        .foregroundStyle(.tarvenTextMuted)
      Text(suggestion.item.title).font(IOSType.bodyEmphasis)
        .foregroundStyle(.tarvenText)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      Text(IOSPlayerPolicy.suggestionCaption(suggestion)).font(IOSType.caption)
        .foregroundStyle(.tarvenTextMuted)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      actionLayout {
        Button {
          controller.playSuggestion(suggestion.item)
        } label: {
          Label("Watch now", tarvenIcon: "play.fill")
        }
        .buttonStyle(IOSButtonStyle(kind: .primary))
        // Return on a keyboard presses it, like Play now in the Mac app.
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("player-suggestion-play")
        Button("Credits") { controller.dismissSuggestion() }
          .buttonStyle(IOSButtonStyle(kind: .secondary))
          .accessibilityLabel("Watch credits")
          .accessibilityHint("Keeps playing the credits")
          .accessibilityIdentifier("player-suggestion-credits")
        Button("Done") { controller.doneWithSuggestions() }
          .buttonStyle(IOSButtonStyle(kind: .secondary))
          .accessibilityHint("Closes the player")
          .accessibilityIdentifier("player-suggestion-done")
      }
    }
    .padding(14)
    .frame(maxWidth: 340, alignment: .leading)
    .background(IOSPalette.darkWindowColor.opacity(0.94), in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .padding(.horizontal, 16).padding(.bottom, 16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("player-suggestion")
  }

  /// When the file ended: the suggestion and two more, and Done.
  /// Screen time is over (docs/server/SCREEN_TIME.md): a calm moon, the profile's name and when Tarven
  /// opens again. Done closes the player; a whole-profile lock then returns to "Who's watching?".
  private var goodNightScreen: some View {
    let profileName = model.session?.user.shownName ?? ""
    let words =
      controller.showsSleepTimerGoodNight
      ? IOSScreenTimeText.goodNight(
        sleepTimerStatus: controller.sleepTimerEndedStatus, name: profileName)
      : IOSScreenTimeText.goodNight(controller.screenTime, name: profileName)
    return ZStack {
      IOSPalette.darkWindowColor.ignoresSafeArea()
      IOSCenteredScrollView {
        VStack(spacing: 16) {
          TarvenIcon("moon.stars.fill", size: 64)
            .foregroundStyle(.tarvenAccentText)
            .accessibilityHidden(true)
          Text(words.title).font(IOSType.hero).foregroundStyle(.tarvenText)
          if !words.text.isEmpty {
            Text(words.text).font(IOSType.body).foregroundStyle(.tarvenTextMuted)
          }
          Button("Done") { goodNightDone() }
            .buttonStyle(IOSButtonStyle(kind: .primary))
            .padding(.top, 8)
            .accessibilityIdentifier("player-good-night-done")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 520)
        .padding(32)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture {
      if controller.showsSleepTimerGoodNight {
        goodNightDone()
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("player-good-night")
  }

  /// "Still watching?" after two titles nobody touched: Continue watching or Stop.
  private var stillWatchingCard: some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    return VStack(spacing: 12) {
      Text("Still watching?").font(IOSType.section).foregroundStyle(.tarvenText)
      Text("Two episodes played without anyone touching the player, so Tarven waits here.")
        .font(IOSType.body).foregroundStyle(.tarvenTextMuted)
      HStack(spacing: 12) {
        Button("Stop") { controller.close() }
          .buttonStyle(IOSButtonStyle(kind: .secondary))
          .accessibilityIdentifier("still-watching-stop")
        Button {
          controller.continueWatching()
        } label: {
          Label("Continue watching", tarvenIcon: "play.fill")
        }
        .buttonStyle(IOSButtonStyle(kind: .primary))
        .accessibilityIdentifier("still-watching-continue")
      }
      .padding(.top, 4)
    }
    .multilineTextAlignment(.center)
    .padding(24)
    .frame(maxWidth: 420)
    .background(IOSPalette.darkWindowColor.opacity(0.94), in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("still-watching")
  }

  private func goodNightDone() {
    let wholeProfile = IOSSleepTimerGoodNightPolicy.shouldCloseWholeProfile(
      closesWholeProfile: controller.screenTime?.closesWholeProfile == true,
      showsSleepTimerGoodNight: controller.showsSleepTimerGoodNight)
    controller.dismissSleepGoodNight()
    if wholeProfile { Task { await model.switchProfile() } }
  }

  private func lastTitleNote(_ note: String) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    return Label(note, tarvenIcon: "moon.fill")
      .font(IOSType.captionEmphasis).foregroundStyle(IOSPalette.heroText)
      .padding(.horizontal, 14).padding(.vertical, 8)
      .background(IOSPalette.darkWindowColor.opacity(0.9), in: shape)
      .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
      .frame(maxHeight: .infinity, alignment: .top)
      .padding(.top, 72)
      .allowsHitTesting(false)
      .accessibilityIdentifier("player-last-title-note")
  }

  private var suggestionEndScreen: some View {
    let list = Array(controller.suggestions.prefix(3))
    let columns = [
      GridItem(
        .adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 150 : 108, maximum: 180),
        spacing: 16, alignment: .top)
    ]
    return ZStack {
      IOSPalette.darkWindowColor.opacity(0.94).ignoresSafeArea()
      ScrollView {
        VStack(spacing: 20) {
          Text("What's next").font(IOSType.pageTitle).foregroundStyle(.tarvenText)
            .accessibilityAddTraits(.isHeader)
          LazyVGrid(columns: columns, spacing: 16) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, suggestion in
              Button {
                controller.playSuggestion(suggestion.item)
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  IOSPosterLabel(item: suggestion.item)
                  Text(IOSPlayerPolicy.suggestionCaption(suggestion)).font(IOSType.caption)
                    .foregroundStyle(.tarvenTextMuted)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                }
              }
              .buttonStyle(IOSContentButtonStyle())
              .accessibilityHint("Watch now")
              .accessibilityIdentifier("player-end-suggestion-\(index)")
            }
          }
          .frame(maxWidth: 560)
          Button("Done") { controller.doneWithSuggestions() }
            .buttonStyle(IOSButtonStyle(kind: .secondary))
            .accessibilityIdentifier("player-end-suggestions-done")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .accessibilityIdentifier("player-end-suggestions")
  }

  private func upNextCard(_ upNext: IOSUpNext) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    let actionLayout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 8))
    return VStack(alignment: .leading, spacing: 8) {
      Text("Up next").font(IOSType.caption)
        .foregroundStyle(.tarvenTextMuted)
      Text(upNext.title).font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      actionLayout {
        Button {
          controller.playNextNow()
        } label: {
          Label("Play, \(upNext.seconds)", tarvenIcon: "play.fill").monospacedDigit()
        }
        .buttonStyle(IOSButtonStyle(kind: .primary))
        // Return on a keyboard presses it, like Play now in the Mac app.
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("player-up-next-play")
        Button(upNext.duringCredits ? "Watch credits" : "Cancel") { controller.dismissUpNext() }
          .buttonStyle(IOSButtonStyle(kind: .secondary))
          .accessibilityHint(
            upNext.duringCredits
              ? "Keeps playing the credits; the next episode follows at the end"
              : "Stops at the end instead of playing the next episode"
          )
          .accessibilityIdentifier("player-up-next-cancel")
      }
    }
    .padding(14)
    .frame(maxWidth: 320, alignment: .leading)
    .background(IOSPalette.darkWindowColor.opacity(0.94), in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .padding(.horizontal, 16).padding(.bottom, 16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("player-up-next")
  }

  // MARK: Choices

  private func open(_ menu: IOSPlaybackController.TrackMenu) {
    controller.userInteracted()
    controller.trackMenu = menu
  }

  private struct MenuSection {
    let title: String?
    let rows: [MenuRow]
  }

  private struct MenuRow: Identifiable {
    let id: String
    let title: String
    var trailing: String? = nil
    let selected: Bool
    let action: @MainActor () -> Void
  }

  private func sections(_ menu: IOSPlaybackController.TrackMenu) -> [MenuSection] {
    switch menu {
    case .chapters:
      let current = IOSChapterPolicy.current(controller.chapters, position: controller.position)
      return [
        MenuSection(
          title: nil,
          rows: controller.chapters.map { chapter in
            MenuRow(
              id: "chapter-\(chapter.index)",
              title: chapter.title,
              trailing: IOSPlayerPolicy.timeLabel(milliseconds: chapter.timeOffsetMilliseconds),
              selected: current == chapter
            ) { controller.selectChapter(chapter) }
          })
      ]
    case .notes:
      return []
    case .audio:
      var result: [MenuSection] = []
      if !controller.audioTracks.isEmpty {
        result.append(
          MenuSection(
            title: "Audio",
            rows: controller.audioTracks.map { track in
              MenuRow(
                id: "audio-\(track.id)", title: track.title,
                selected: controller.selectedAudio == track.id
              ) { controller.selectAudio(track.id) }
            }))
      }
      result.append(
        MenuSection(
          title: "Subtitles",
          rows: [
            MenuRow(id: "subtitle--1", title: "Off", selected: controller.selectedSubtitle < 0) {
              controller.selectSubtitle(-1)
            }
          ]
            + controller.subtitleTracks.map { track in
              MenuRow(
                id: "subtitle-\(track.id)", title: track.title,
                selected: controller.selectedSubtitle == track.id
              ) { controller.selectSubtitle(track.id) }
            }))
      if controller.selectedSubtitle >= 0 {
        // Subtitles › Earlier or Later, kept on this device for this title.
        result.append(
          MenuSection(
            title: IOSSubtitleTiming.label(controller.subtitleTiming),
            rows: [
              MenuRow(id: "subtitle-earlier", title: "Earlier (−0.5 s)", selected: false) {
                controller.moveSubtitles(by: -IOSSubtitleTiming.step)
              },
              MenuRow(id: "subtitle-later", title: "Later (+0.5 s)", selected: false) {
                controller.moveSubtitles(by: IOSSubtitleTiming.step)
              },
            ]
              + (controller.subtitleTiming == 0
                ? []
                : [
                  MenuRow(id: "subtitle-timing-reset", title: "Reset timing", selected: false) {
                    controller.moveSubtitles(by: 0)
                  }
                ])))
      }
      result.append(
        MenuSection(
          title: "Dialogue boost",
          rows: DialogueBoost.allCases.map { mode in
            MenuRow(
              id: "dialogue-\(mode.rawValue)", title: mode.title,
              selected: controller.dialogueBoost == mode
            ) {
              controller.setDialogueBoost(mode)
            }
          }))
      result.append(
        MenuSection(
          title: "Volume leveling",
          rows: VolumeLeveling.allCases.map { mode in
            MenuRow(
              id: "leveling-\(mode.rawValue)", title: mode.title,
              selected: controller.volumeLeveling == mode
            ) {
              controller.setVolumeLeveling(mode)
            }
          }))
      return result
    case .rate:
      return [
        MenuSection(
          title: nil,
          rows: IOSPlaybackPreferences.supportedRates.map { rate in
            MenuRow(
              id: "rate-\(rate)", title: rate == 1 ? "Normal" : rateTitle(rate),
              selected: controller.playbackRate == rate
            ) { controller.setPlaybackRate(rate) }
          })
      ]
    case .sleep:
      return [
        MenuSection(
          title: nil,
          rows: [0, -1, 15, 30, 45, 60, 90].map { value in
            let timer: IOSSleepTimer =
              value == 0 ? .off : value == -1 ? .endOfEpisode : .minutes(value)
            return MenuRow(
              id: "sleep-\(value)", title: timer.title(isEpisode: controller.isEpisode),
              selected: controller.sleepTimer == timer
            ) { controller.setSleepTimer(timer) }
          })
      ]
    }
  }

  /// A short sheet with checkmarks, sized to its rows up to a scrolling limit. While it is open
  /// the controller keeps the controls shown.
  private func menuSheet(_ menu: IOSPlaybackController.TrackMenu) -> some View {
    let sections = sections(menu)
    let rows = sections.reduce(0) { $0 + $1.rows.count }
    let height = min(
      CGFloat(rows) * 44 + CGFloat(sections.filter { $0.title != nil }.count) * 34 + 84, 520)
    return VStack(spacing: 0) {
      HStack {
        Text(menuTitle(menu)).font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
        Spacer()
        Button {
          controller.trackMenu = nil
        } label: {
          TarvenIcon("xmark", size: 16)
            .foregroundStyle(.tarvenText)
            .frame(width: 44, height: 44)
            .background(.tarvenField, in: Circle())
            .overlay { Circle().strokeBorder(.tarvenLine, lineWidth: 1) }
            .contentShape(Circle())
        }
        .buttonStyle(IOSContentButtonStyle())
        .accessibilityLabel("Done").accessibilityIdentifier("player-tracks-done")
      }
      .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 4)
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
            if let title = section.title {
              Text(title).font(IOSType.captionEmphasis).foregroundStyle(.tarvenTextMuted)
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(section.rows) { row in
              Button {
                row.action()
              } label: {
                HStack(spacing: 10) {
                  TarvenIcon("checkmark", size: 15)
                    .foregroundStyle(.tarvenAccentText)
                    .opacity(row.selected ? 1 : 0).frame(width: 16)
                    .accessibilityHidden(true)
                  Text(row.title)
                    .font(IOSType.body)
                    .foregroundStyle(.tarvenText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
                  Spacer(minLength: 8)
                  if let trailing = row.trailing {
                    Text(trailing)
                      .font(IOSType.monoCompact)
                      .foregroundStyle(.tarvenTextMuted)
                  }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(minHeight: 44).contentShape(Rectangle())
              }
              .buttonStyle(IOSContentButtonStyle())
              .accessibilityIdentifier("player-option-\(row.id)")
              .accessibilityAddTraits(row.selected ? .isSelected : [])
            }
            if index < sections.count - 1 {
              Rectangle().fill(.tarvenLine).frame(height: 1).padding(.top, 4)
            }
          }
        }
        .padding(.bottom, 12)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .background(IOSPalette.darkWindowColor.ignoresSafeArea())
    .presentationDetents(
      dynamicTypeSize.isAccessibilitySize ? [.medium, .large] : [.height(height), .large]
    )
    .presentationDragIndicator(.visible)
    .accessibilityIdentifier("player-tracks")
  }

  private func menuTitle(_ menu: IOSPlaybackController.TrackMenu) -> String {
    switch menu {
    case .audio: "Audio and subtitles"
    case .rate: "Playback speed"
    case .sleep: "Sleep timer"
    case .chapters: "Chapters"
    case .notes: "Scene notes"
    }
  }

  /// The length, or what is left; a tap switches it and the choice is kept (Settings › Playback).
  private var endTimeButton: some View {
    Button {
      controller.toggleRemainingTime()
      controller.userInteracted()
    } label: {
      Text(
        IOSHomeFilter.endLabel(
          position: controller.scrubPosition ?? controller.position,
          duration: controller.duration, remaining: controller.showsRemainingTime))
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("player-end-time")
  }

  private func rateTitle(_ rate: Double) -> String { String(format: "%gx", rate) }
  /// The skip arrows show their seconds where SF Symbols has that number.
  private func skipSymbol(_ base: String, interval: Int64) -> String {
    let seconds = interval / 1_000
    return [5, 10, 15, 30, 45, 60, 75, 90].contains(seconds) ? "\(base).\(seconds)" : base
  }

  /// While Apple's player has the title: where it plays, and that its sound and subtitles are
  /// the stream's own.
  private func systemPlaybackNote(_ reason: IOSSystemPlaybackReason) -> some View {
    VStack(spacing: 8) {
      TarvenIcon(reason == .airPlay ? "tv" : "pip.enter", size: 34)
        .foregroundStyle(.tarvenText)
      Text(reason == .airPlay ? "Playing on AirPlay" : "Playing in Picture in Picture")
        .font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
      Text("The server's stream plays with the title's default sound and without subtitles.")
        .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
    }
    .padding(24)
    .frame(maxWidth: 360)
    .allowsHitTesting(false)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("player-system-playback")
  }

  private func chromeButton(
    _ title: String, symbol: String, id: String, value: String? = nil,
    action: @escaping () -> Void
  ) -> some View {
    Button {
      controller.userInteracted()
      action()
    } label: {
      TarvenIcon(symbol, size: 18)
        .foregroundStyle(IOSPalette.heroText)
        .frame(width: 44, height: 44)
        .background(IOSPalette.darkWindowColor.opacity(0.82), in: Circle())
        .overlay { Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
        .contentShape(Circle())
    }
    .buttonStyle(IOSContentButtonStyle())
    .accessibilityLabel(title)
    .accessibilityValue(value ?? "")
    .accessibilityIdentifier("player-\(id)")
  }

  private func transportButton(
    _ title: String, symbol: String, size: CGFloat, id: String, action: @escaping () -> Void
  ) -> some View {
    Button {
      controller.userInteracted()
      action()
    } label: {
      TarvenIcon(symbol, size: size)
        .font(IOSType.fixed(size, emphasized: true))
        .frame(width: 52, height: 52).contentShape(Rectangle())
    }
    .buttonStyle(IOSPlayerSymbolStyle())
    .accessibilityLabel(title).accessibilityIdentifier("player-\(id)")
  }
}

/// White symbols over the video; pressing dims to 85 % without scaling (DESIGN.md › Motion).
extension IOSPlaybackController.TrackMenu: Identifiable {
  var id: Self { self }
}

private struct IOSPlayerSymbolStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.foregroundStyle(.white)
      .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.35)
      .animation(reduceMotion ? nil : IOSMotion.press, value: configuration.isPressed)
  }
}

private struct IOSVideoSurface: UIViewRepresentable {
  let engine: any IOSPlaybackEngine
  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.backgroundColor = .black
    view.isUserInteractionEnabled = false
    engine.attach(to: view)
    return view
  }
  func updateUIView(_ uiView: UIView, context: Context) {}
}

private struct IOSSkipIndicator {
  let id = UUID()
  let offset: Int64
}

/// A white arc that turns and gently grows and shrinks while a title starts.
private struct IOSStartRing: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    if reduceMotion {
      ProgressView().tint(.white).controlSize(.large)
    } else {
      TimelineView(.animation) { context in
        let time = context.date.timeIntervalSinceReferenceDate
        let rotation = time.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360
        let length = 0.42 + 0.26 * sin(time * 2 * .pi / 1.8)
        ZStack {
          Circle().stroke(.white.opacity(0.12), lineWidth: 4)
          Circle()
            .trim(from: 0, to: length)
            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .rotationEffect(.degrees(rotation - 90))
        }
      }
    }
  }
}

/// A note's text at its moment, top right, while the title plays on.
private struct IOSSceneNoteCue: View {
  @Environment(\.tarvenCorners) private var corners
  @ObservedObject var notes: IOSSceneNotesModel
  let position: Int64

  var body: some View {
    if let note = notes.cue(at: position) {
      let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
      Text(note.text).font(IOSType.body).foregroundStyle(.tarvenText).lineLimit(6).padding(12)
        .frame(maxWidth: 280, alignment: .leading)
        .background(IOSPalette.darkWindowColor.opacity(0.92), in: shape)
        .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
        .allowsHitTesting(false)
        .accessibilityIdentifier("scene-note-cue")
        .transition(.opacity)
    }
  }
}

/// Scene notes of this title: tap one to jump there, add one at the current moment or as a range
/// from it, edit the text, swipe to delete.
private struct IOSSceneNotesSheet: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var notes: IOSSceneNotesModel
  let position: Int64
  let jump: (Int64) -> Void
  @State private var draft = ""
  @State private var range = false
  @State private var rangeSeconds = 30
  @State private var editing: IOSSceneNote?
  @State private var editText = ""

  var body: some View {
    NavigationStack {
      List {
        Section {
          TextField(
            "Note at \(IOSPlayerPolicy.timeLabel(milliseconds: position))", text: $draft,
            axis: .vertical
          )
          .lineLimit(1...4)
          .accessibilityIdentifier("scene-note-text")
          Toggle("Time range", isOn: $range)
          if range {
            Stepper("Lasts \(rangeSeconds) seconds", value: $rangeSeconds, in: 5...600, step: 5)
          }
          Button("Add note") {
            let end = range ? position + Int64(rangeSeconds) * 1_000 : nil
            Task { if await notes.add(text: draft, start: position, end: end) { draft = "" } }
          }
          .disabled(IOSSceneNotePolicy.cleaned(draft) == nil || notes.working)
          .accessibilityIdentifier("scene-note-add")
        } footer: {
          Text(
            "Notes are private to your profile. A moment shows for six seconds, a range for as long as it lasts."
          )
        }
        Section {
          if notes.sorted.isEmpty {
            Text("No notes yet.").foregroundStyle(.tarvenTextMuted)
          }
          ForEach(notes.sorted) { note in
            Button {
              jump(note.startMilliseconds)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(IOSSceneNotePolicy.label(note)).font(IOSType.monoCompact)
                  .foregroundStyle(.tarvenTextMuted)
                Text(note.text).foregroundStyle(.tarvenText).lineLimit(4)
              }
            }
            .swipeActions {
              Button("Delete", role: .destructive) { Task { await notes.delete(note) } }
              Button("Edit") {
                editText = note.text
                editing = note
              }
            }
            .accessibilityHint("Jumps to this note. Swipe to edit or delete.")
          }
        } footer: {
          if let message = notes.message { Text(message).foregroundStyle(.tarvenWarningText) }
        }
      }
      .scrollContentBackground(.hidden)
      .background(IOSPalette.darkWindowColor.ignoresSafeArea())
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle("Scene notes")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("Reload") { Task { await notes.reload() } }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .alert(
        "Edit note",
        isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
      ) {
        TextField("Note", text: $editText)
        Button("Cancel", role: .cancel) { editing = nil }
        Button("Save") {
          if let note = editing { Task { _ = await notes.update(note, text: editText) } }
          editing = nil
        }
      }
    }
    .presentationDetents([.medium, .large])
  }
}

/// The system's AirPlay button: choosing an Apple TV moves the title to Apple's player, which
/// sends the picture there (IOSHandoffEngine).
struct IOSAirPlayButton: UIViewRepresentable {
  var accent: IOSRGB = .fjordBlue

  func makeUIView(context: Context) -> AVRoutePickerView {
    let picker = AVRoutePickerView()
    picker.prioritizesVideoDevices = true
    picker.tintColor = .white
    picker.activeTintColor = IOSPalette.accentText(for: accent, dark: true).uiColor
    return picker
  }

  func updateUIView(_ view: AVRoutePickerView, context: Context) {
    view.activeTintColor = IOSPalette.accentText(for: accent, dark: true).uiColor
  }
}
