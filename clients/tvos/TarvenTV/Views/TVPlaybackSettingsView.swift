import SwiftUI

/// Playback settings of this profile on this Apple TV. Languages, the subtitle look and skipping
/// intros have their own page, Subtitles & Intros (owner, 30.11.2026).
struct TVPlaybackSettingsView: View {
  enum Part { case playback, subtitles }
  var part: Part = .playback
  @EnvironmentObject private var model: TVAppModel
  @State private var value = TVPlaybackPreferences.defaultValue
  @State private var error: String?
  @State private var statusMessage: String?
  @State private var loaded = false
  var body: some View {
    HStack(alignment: .top, spacing: 90) {
      VStack(spacing: 26) {
        TarvenIcon(part == .playback ? "play.rectangle.fill" : "captions.bubble.fill", size: 120)
          .foregroundStyle(.tarvenAccentText)
        Text(part == .playback ? "Playback" : "Subtitles & intros")
          .font(TVType.pageTitle)
          .foregroundStyle(.tarvenText)
        Text("These settings apply to this profile on this Apple TV.")
          .font(TVType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
      }.frame(width: 560).padding(.top, 140)
      // One row style for every setting, like the player menus: Select toggles a
      // switch or moves to the next value. No nested system form styling.
      ScrollView {
        VStack(spacing: 14) {
          if part == .playback {
            row(
              "Automatic resume", value: value.automaticResume ? "On" : "Off", id: "settings-resume"
            ) { value.automaticResume.toggle() }
            row(
              "Automatically play next episode",
              value: value.automaticallyPlayNextEpisode ? "On" : "Off",
              id: "settings-next"
            ) { value.automaticallyPlayNextEpisode.toggle() }
            row(
              "Show Good night when the sleep timer ends",
              value: value.showGoodNightOnSleepTimer ? "On" : "Off",
              id: "settings-sleep-good-night"
            ) { value.showGoodNightOnSleepTimer.toggle() }
            if model.capabilities?.supportsSuggestions == true {
              row(
                "Play suggestions automatically",
                value: value.playSuggestionsAutomatically ? "On" : "Off",
                id: "settings-play-suggestions"
              ) { value.playSuggestionsAutomatically.toggle() }
            }
            if model.capabilities?.supportsCinema == true {
              Spacer().frame(height: 18)
              row("Cinema mode", value: value.cinemaMode ? "On" : "Off", id: "settings-cinema") {
                value.cinemaMode.toggle()
              }
              if value.cinemaMode {
                row("Ads", value: value.cinemaAds ? "On" : "Off", id: "settings-cinema-ads") {
                  value.cinemaAds.toggle()
                }
                row(
                  "Trailers",
                  value: value.cinemaTrailers == 0
                    ? "None"
                    : value.cinemaTrailers == 1 ? "1 trailer" : "\(value.cinemaTrailers) trailers",
                  id: "settings-cinema-trailers"
                ) { value.cinemaTrailers = (value.cinemaTrailers + 1) % 4 }
                Text(
                  "Before a film that starts from the beginning: one of Tarven's made-up ads (nothing is for sale), trailers of films nobody has watched yet, and the curtain."
                )
                .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
              }
            }
            row("Dialogue boost", value: value.dialogueBoost.title, id: "settings-dialogue-boost") {
              value.dialogueBoost = Self.next(
                after: value.dialogueBoost, in: DialogueBoost.allCases)
            }
            row(
              "Night sound at set hours",
              value: value.nightSoundAtHours
                ? String(format: "%02d:00–%02d:00", value.nightSoundFrom, value.nightSoundUntil)
                : "Off",
              id: "settings-night-sound"
            ) { value.nightSoundAtHours.toggle() }
            if value.nightSoundAtHours {
              row(
                "Night sound from", value: String(format: "%02d:00", value.nightSoundFrom),
                id: "settings-night-sound-from"
              ) { value.nightSoundFrom = (value.nightSoundFrom + 1) % 24 }
              row(
                "Night sound until", value: String(format: "%02d:00", value.nightSoundUntil),
                id: "settings-night-sound-until"
              ) { value.nightSoundUntil = (value.nightSoundUntil + 1) % 24 }
            }
            row(
              "Volume leveling", value: value.volumeLeveling.title, id: "settings-volume-leveling"
            ) {
              value.volumeLeveling = Self.next(
                after: value.volumeLeveling, in: VolumeLeveling.allCases)
            }
            if model.supportsAdaptiveStreaming {
              row(
                "Streaming quality", value: value.streamingQuality.title,
                id: "settings-streaming-quality"
              ) {
                value.streamingQuality = Self.next(
                  after: value.streamingQuality, in: TVStreamingQuality.allCases)
              }
            }
            Spacer().frame(height: 18)
            row(
              "Default playback rate", value: String(format: "%gx", value.defaultPlaybackRate),
              id: "settings-rate"
            ) {
              value.defaultPlaybackRate = Self.next(
                after: value.defaultPlaybackRate, in: TVPlaybackPreferences.supportedRates)
            }
            row(
              "Controls auto-hide delay", value: "\(Int(value.controlsDelay)) seconds",
              id: "settings-delay"
            ) { value.controlsDelay = Self.next(after: value.controlsDelay, in: [2.0, 4, 6, 8]) }
            row("Skip back", value: "\(value.seekBackInterval) seconds", id: "settings-seek-back") {
              value.seekBackInterval = Self.next(
                after: value.seekBackInterval, in: [5, 10, 15, 30, 45, 60])
            }
            row("Skip forward", value: "\(value.seekInterval) seconds", id: "settings-seek") {
              value.seekInterval = Self.next(
                after: value.seekInterval, in: [5, 10, 15, 30, 45, 60])
            }
            row(
              "Show time left", value: value.showRemainingTime ? "On" : "Off",
              id: "settings-show-remaining-time"
            ) { value.showRemainingTime.toggle() }
          }
          if part == .subtitles {
            row(
              "Default audio language", value: TVPlaybackLanguage.title(value.defaultAudioLanguage),
              id: "settings-audio-language"
            ) {
              value.defaultAudioLanguage = Self.next(
                after: value.defaultAudioLanguage,
                in: [TVPlaybackLanguage.original] + TVPlaybackLanguage.choices)
            }
            row(
              "Default subtitle language",
              value: TVPlaybackLanguage.title(value.defaultSubtitleLanguage),
              id: "settings-subtitle-language"
            ) {
              value.defaultSubtitleLanguage = Self.next(
                after: value.defaultSubtitleLanguage,
                in: [TVPlaybackLanguage.off] + TVPlaybackLanguage.choices)
            }
            row("Subtitle size", value: value.subtitleSize.title, id: "settings-subtitle-size") {
              value.subtitleSize = Self.next(after: value.subtitleSize, in: TVSubtitleSize.allCases)
            }
            row(
              "Subtitle background", value: value.subtitleBackground.title,
              id: "settings-subtitle-background"
            ) {
              value.subtitleBackground = Self.next(
                after: value.subtitleBackground, in: TVSubtitleBackground.allCases)
            }
            row("Subtitle color", value: value.subtitleColor.title, id: "settings-subtitle-color") {
              value.subtitleColor = Self.next(
                after: value.subtitleColor, in: TVSubtitleColor.allCases)
            }
            row("Subtitle edge", value: value.subtitleEdge.title, id: "settings-subtitle-edge") {
              value.subtitleEdge = Self.next(after: value.subtitleEdge, in: TVSubtitleEdge.allCases)
            }
            row(
              "Subtitle position", value: value.subtitlePosition.title,
              id: "settings-subtitle-position"
            ) {
              value.subtitlePosition = Self.next(
                after: value.subtitlePosition, in: TVSubtitlePosition.allCases)
            }
            Text(
              "The default languages apply until you choose tracks in the player; a series keeps its own choice. The subtitle look applies from the next title; Raised keeps subtitles clear of text in the picture."
            )
            .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
            Spacer().frame(height: 18)
            row("Intros", value: value.introSkipping.title, id: "settings-intros") {
              value.introSkipping = Self.next(
                after: value.introSkipping, in: TVIntroSkipping.allCases)
            }
            if value.introSkipping != .off {
              row(
                "Land before the intro ends",
                value: TVPlaybackPreferences.introLandingLabel(value.introLandingLead),
                id: "settings-intro-landing"
              ) {
                value.introLandingLead = Self.next(
                  after: value.introLandingLead,
                  in: TVPlaybackPreferences.introLandingChoices.map(\.seconds))
              }
              if value.introSkipping == .automatic {
                row(
                  "Skip automatically after",
                  value: TVPlaybackPreferences.introDelayLabel(value.introSkipDelay),
                  id: "settings-intro-delay"
                ) {
                  value.introSkipDelay = Self.next(
                    after: value.introSkipDelay,
                    in: TVPlaybackPreferences.introDelayChoices.map(\.seconds))
                }
              }
              row(
                "Soft skip", value: value.softIntroSkip ? "On" : "Off", id: "settings-intro-soft"
              ) { value.softIntroSkip.toggle() }
            }
            row(
              "Offer next episode when credits begin", value: value.upNextAtCredits ? "On" : "Off",
              id: "settings-up-next-credits"
            ) { value.upNextAtCredits.toggle() }
            .disabled(!value.automaticallyPlayNextEpisode)
            .opacity(value.automaticallyPlayNextEpisode ? 1 : 0.45)
            Text(
              "Your server finds where an episode's intro and credits are. Soft skip fades the sound down before jumping and back up after."
            )
            .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
          }
          Spacer().frame(height: 18)
          if part == .subtitles {
            row("Forget audio & subtitle preferences", value: nil, id: "settings-forget-tracks") {
              value.preferredAudioTrack = nil
              value.preferredSubtitleTrack = nil
              value.subtitleTrackChosen = false
              if let server = model.connection?.serverID, let profile = model.session?.user.id {
                model.environment.preferences.forgetSeriesChoices(
                  serverID: server, profileID: profile)
              }
              statusMessage = "Audio and subtitle choices were cleared."
            }
          }
          row(
            part == .playback ? "Restore playback defaults" : "Restore subtitle defaults",
            value: nil, id: "settings-defaults"
          ) {
            value =
              part == .playback
              ? value.resettingPlaybackDefaults()
              : value.resettingSubtitleDefaults()
            statusMessage =
              part == .playback
              ? "Playback settings restored to defaults."
              : "Subtitle and intro settings restored to defaults."
          }
          if let statusMessage {
            Text(statusMessage)
              .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
              .accessibilityIdentifier("settings-status")
          }
          if let error { TVErrorText(message: error).padding(.top, 10) }
        }.padding(.vertical, 30).padding(.horizontal, 20)
      }.frame(maxWidth: .infinity).focusSection()
    }.padding(.horizontal, TVDesign.pagePadding).padding(.top, 20)
      .background(TVDesign.canvas.ignoresSafeArea())
      .onAppear {
        guard let server = model.connection?.serverID, let profile = model.session?.user.id else {
          return
        }
        value = model.environment.preferences.preferences(serverID: server, profileID: profile)
        loaded = true
      }
      .onChange(of: value) { _, value in
        guard loaded, let server = model.connection?.serverID, let profile = model.session?.user.id
        else { return }
        if !model.environment.preferences.save(value, serverID: server, profileID: profile) {
          error = "Preferences could not be saved."
        } else {
          error = nil
          model.scheduleLibraryRefresh()
        }
      }
  }

  private func row(_ title: String, value: String?, id: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      HStack(spacing: 20) {
        Text(title).font(TVType.body).foregroundStyle(.tarvenText)
        Spacer(minLength: 20)
        if let value {
          Text(value).font(TVType.body).foregroundStyle(.tarvenTextMuted).monospacedDigit()
        }
      }.padding(.horizontal, 30).frame(maxWidth: .infinity, minHeight: 72)
    }
    .buttonStyle(TVButtonStyle(kind: .row)).focusEffectDisabled().accessibilityIdentifier(id)
    .accessibilityValue(value ?? "")
  }

  private static func next<Value: Equatable>(after current: Value, in values: [Value]) -> Value {
    guard let index = values.firstIndex(of: current) else { return values[0] }
    return values[(index + 1) % values.count]
  }
}
