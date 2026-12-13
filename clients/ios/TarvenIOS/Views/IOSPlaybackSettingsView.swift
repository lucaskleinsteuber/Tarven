import SwiftUI

/// Playback settings of this profile on this device, as a native iOS form. Subtitles and
/// skipping intros have their own page, Subtitles & Intros (owner, 30.11.2026).
struct IOSPlaybackSettingsView: View {
  enum Part { case playback, subtitles }
  var part: Part = .playback
  @EnvironmentObject private var model: IOSAppModel
  @EnvironmentObject private var admin: IOSAdministrationModel
  @State private var value = IOSPlaybackPreferences.defaultValue
  @State private var error: String?
  @State private var loaded = false
  @State private var confirmForget = false
  @State private var confirmDefaults = false

  var body: some View {
    Form {
      if part == .playback {
        Section {
          Toggle("Automatic resume", isOn: $value.automaticResume)
            .accessibilityIdentifier("settings-resume")
          Toggle("Play next episode automatically", isOn: $value.automaticallyPlayNextEpisode)
            .accessibilityIdentifier("settings-next")
          Toggle(
            "Show Good night when the sleep timer ends", isOn: $value.showGoodNightOnSleepTimer
          )
          .accessibilityIdentifier("settings-sleep-good-night")
          Picker("Dialogue boost", selection: $value.dialogueBoost) {
            ForEach(DialogueBoost.allCases, id: \.self) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-dialogue-boost")
          Picker("Volume leveling", selection: $value.volumeLeveling) {
            ForEach(VolumeLeveling.allCases, id: \.self) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-volume-leveling")
        } footer: {
          Text(
            "Emphasize speech and reduce differences between quiet and loud passages. Sleep applies stronger volume leveling."
          )
        }
        Section {
          Toggle("Night sound at set hours", isOn: $value.nightSoundAtHours)
            .accessibilityIdentifier("settings-night-sound")
          if value.nightSoundAtHours {
            Picker("From", selection: $value.nightSoundFrom) {
              ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
            }.accessibilityIdentifier("settings-night-sound-from")
            Picker("Until", selection: $value.nightSoundUntil) {
              ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
            }.accessibilityIdentifier("settings-night-sound-until")
          }
        } footer: {
          Text(
            "A title you start in these hours plays with Sleep leveling. Your Volume leveling setting stays as it is."
          )
        }
        if model.capabilities?.supportsSuggestions == true {
          Section {
            Toggle("Play suggestions automatically", isOn: $value.playSuggestionsAutomatically)
              .accessibilityIdentifier("settings-play-suggestions")
          } footer: {
            Text(
              "When a movie or a series' last episode reaches its credits, your server suggests what to watch next, with Watch now, Watch credits and Done. Turned on, the suggestion starts by itself when the title ends; otherwise an end screen shows it with two more."
            )
          }
        }
        if model.capabilities?.supportsCinema == true {
          Section {
            Toggle("Cinema mode", isOn: $value.cinemaMode)
              .accessibilityIdentifier("settings-cinema")
            if value.cinemaMode {
              Toggle("Ads", isOn: $value.cinemaAds).accessibilityIdentifier("settings-cinema-ads")
              Picker("Trailers", selection: $value.cinemaTrailers) {
                Text("None").tag(0)
                Text("1 trailer").tag(1)
                Text("2 trailers").tag(2)
                Text("3 trailers").tag(3)
              }.accessibilityIdentifier("settings-cinema-trailers")
            }
          } footer: {
            Text(
              "Before a film that starts from the beginning: one of Tarven's made-up ads (nothing is for sale), trailers of films nobody has watched yet, and the curtain."
            )
          }
        }
        if model.supportsAdaptiveStreaming {
          Section {
            Picker("Streaming quality", selection: $value.streamingQuality) {
              ForEach(IOSStreamingQuality.allCases) { Text($0.title).tag($0) }
            }.accessibilityIdentifier("settings-streaming-quality")
          } footer: {
            Text(
              "Original plays the file itself. The other choices let the server convert the title while it plays, in the quality your connection carries, which helps away from home."
            )
          }
        }
        Section {
          Picker("Playback speed", selection: $value.defaultPlaybackRate) {
            ForEach(IOSPlaybackPreferences.supportedRates, id: \.self) { rate in
              Text(rate == 1 ? "Normal" : String(format: "%gx", rate)).tag(rate)
            }
          }.accessibilityIdentifier("settings-rate")
          Picker("Skip back", selection: $value.seekBackInterval) {
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { Text("\($0) seconds").tag($0) }
          }.accessibilityIdentifier("settings-seek-back")
          Picker("Skip forward", selection: $value.seekInterval) {
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { Text("\($0) seconds").tag($0) }
          }.accessibilityIdentifier("settings-seek")
          Toggle("Show time left", isOn: $value.showRemainingTime)
            .accessibilityIdentifier("settings-show-remaining-time")
          Picker("Hide controls after", selection: $value.controlsDelay) {
            ForEach([2.0, 4, 6, 8], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
          }.accessibilityIdentifier("settings-delay")
        }
      }
      if part == .subtitles {
        Section {
          Picker("Default audio language", selection: $value.defaultAudioLanguage) {
            ForEach([IOSPlaybackLanguage.original] + IOSPlaybackLanguage.choices, id: \.self) {
              Text(IOSPlaybackLanguage.title($0)).tag($0)
            }
          }.accessibilityIdentifier("settings-audio-language")
          Picker("Default subtitle language", selection: $value.defaultSubtitleLanguage) {
            ForEach([IOSPlaybackLanguage.off] + IOSPlaybackLanguage.choices, id: \.self) {
              Text(IOSPlaybackLanguage.title($0)).tag($0)
            }
          }.accessibilityIdentifier("settings-subtitle-language")
          Picker("Subtitle size", selection: $value.subtitleSize) {
            ForEach(IOSSubtitleSize.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-size")
          Picker("Subtitle background", selection: $value.subtitleBackground) {
            ForEach(IOSSubtitleBackground.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-background")
          Picker("Subtitle color", selection: $value.subtitleColor) {
            ForEach(IOSSubtitleColor.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-color")
          Picker("Subtitle edge", selection: $value.subtitleEdge) {
            ForEach(IOSSubtitleEdge.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-edge")
          Picker("Subtitle position", selection: $value.subtitlePosition) {
            ForEach(IOSSubtitlePosition.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-position")
        } header: {
          Text("Audio & subtitles")
        } footer: {
          Text(
            "The default languages apply until you choose tracks in the player; a series keeps its own choice. The subtitle look applies from the next title you open; Raised keeps subtitles clear of text in the picture."
          )
        }
        Section {
          Picker("Intros", selection: $value.introSkipping) {
            ForEach(IOSIntroSkipping.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-intros")
          if value.introSkipping != .off {
            Picker("Land before the intro ends", selection: $value.introLandingLead) {
              ForEach(IOSPlaybackPreferences.introLandingChoices, id: \.seconds) { choice in
                Text(choice.label).tag(choice.seconds)
              }
            }.accessibilityIdentifier("settings-intro-landing")
            if value.introSkipping == .automatic {
              Picker("Skip automatically after", selection: $value.introSkipDelay) {
                ForEach(IOSPlaybackPreferences.introDelayChoices, id: \.seconds) { choice in
                  Text(choice.label).tag(choice.seconds)
                }
              }.accessibilityIdentifier("settings-intro-delay")
            }
            Toggle("Soft skip", isOn: $value.softIntroSkip)
              .accessibilityIdentifier("settings-intro-soft")
          }
          Toggle("Offer next episode when credits begin", isOn: $value.upNextAtCredits)
            .disabled(!value.automaticallyPlayNextEpisode)
            .accessibilityIdentifier("settings-up-next-credits")
        } footer: {
          Text(
            "Your server finds where an episode's intro and credits are. Show Skip intro offers a button while the intro plays; Skip automatically jumps past it once per episode, but never when you go back into it yourself. Soft skip fades the sound down before jumping and back up after. Up next appears when the credits begin, with Watch credits."
          )
        }
        // How the server finds them, for its owner, on this page as on the Mac.
        if admin.permissions.owner,
          model.capabilities?.capabilities?.contains("media-segments-v2") == true
        {
          Section {
            NavigationLink {
              IOSAdminSegmentsView()
            } label: {
              IOSAdminToggleLabel(
                "Intros and credits on the server", "Finds them so players can offer Skip intro.")
            }
            .accessibilityIdentifier("settings-server-segments")
          }
        }
      }
      Section {
        if part == .subtitles {
          Button("Forget audio and subtitle choices") { confirmForget = true }
            .accessibilityIdentifier("settings-forget-tracks")
        }
        Button(
          part == .playback ? "Restore playback defaults" : "Restore subtitle defaults",
          role: .destructive
        ) {
          confirmDefaults = true
        }
        .accessibilityIdentifier("settings-defaults")
      } footer: {
        if let error {
          Text(error).foregroundStyle(.tarvenWarningText)
        } else {
          Text("These settings apply to this profile on this device.")
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle(part == .playback ? "Playback" : "Subtitles & intros")
    .confirmationDialog(
      part == .playback
        ? "Restore Playback settings to their defaults?"
        : "Restore Subtitles & intros settings to their defaults?",
      isPresented: $confirmDefaults, titleVisibility: .visible
    ) {
      Button("Restore defaults", role: .destructive) {
        value =
          part == .playback
          ? value.resettingPlaybackDefaults()
          : value.resettingSubtitleDefaults()
      }
    }
    .confirmationDialog(
      "Forget the sound and subtitle choices Tarven remembered for each series?",
      isPresented: $confirmForget, titleVisibility: .visible
    ) {
      Button("Forget choices", role: .destructive) {
        value.preferredAudioTrack = nil
        value.preferredSubtitleTrack = nil
        value.subtitleTrackChosen = false
        if let server = model.connection?.serverID, let profile = model.session?.user.id {
          model.environment.preferences.forgetSeriesChoices(serverID: server, profileID: profile)
        }
      }
    }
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
}
