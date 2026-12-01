import SwiftUI

/// Playback settings of this profile on this device, as a native iOS form. Subtitles and
/// skipping intros have their own page, Subtitles & Intros (owner, 30.11.2026).
struct IOSPlaybackSettingsView: View {
  enum Part { case playback, subtitles }
  var part: Part = .playback
  @EnvironmentObject private var model: IOSAppModel
  @EnvironmentObject private var admin: IOSAdministrationModel
  @State private var value = IOSPlaybackPreferences.defaultValue
  @AppStorage(IOSRemoveWatchedDownloads.key) private var removeWatchedDownloads = false
  @AppStorage(IOSDownloadQualityPreference.key) private var downloadQuality =
    IOSDownloadQualityPreference.ask
  @State private var error: String?
  @State private var loaded = false
  @State private var confirmForget = false

  var body: some View {
    Form {
      if part == .playback {
        Section {
          Toggle("Automatic Resume", isOn: $value.automaticResume)
            .accessibilityIdentifier("settings-resume")
          Toggle("Play Next Episode Automatically", isOn: $value.automaticallyPlayNextEpisode)
            .accessibilityIdentifier("settings-next")
          Toggle(
            "Show Good Night When the Sleep Timer Ends", isOn: $value.showGoodNightOnSleepTimer
          )
          .accessibilityIdentifier("settings-sleep-good-night")
          Picker("Dialogue Boost", selection: $value.dialogueBoost) {
            ForEach(DialogueBoost.allCases, id: \.self) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-dialogue-boost")
          Picker("Volume Leveling", selection: $value.volumeLeveling) {
            ForEach(VolumeLeveling.allCases, id: \.self) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-volume-leveling")
        } footer: {
          Text(
            "Emphasize speech and reduce differences between quiet and loud passages. Sleep applies stronger volume leveling."
          )
        }
        Section {
          Toggle("Night Sound at Set Hours", isOn: $value.nightSoundAtHours)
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
            "A title you start in these hours plays with Sleep leveling. Your Volume Leveling setting stays as it is."
          )
        }
        if model.capabilities?.supportsSuggestions == true {
          Section {
            Toggle("Play Suggestions Automatically", isOn: $value.playSuggestionsAutomatically)
              .accessibilityIdentifier("settings-play-suggestions")
          } footer: {
            Text(
              "When a movie or a series' last episode reaches its credits, your server suggests what to watch next, with Watch Now, Watch Credits and Done. Turned on, the suggestion starts by itself when the title ends; otherwise an end screen shows it with two more."
            )
          }
        }
        if model.capabilities?.supportsCinema == true {
          Section {
            Toggle("Cinema Mode", isOn: $value.cinemaMode)
              .accessibilityIdentifier("settings-cinema")
            if value.cinemaMode {
              Toggle("Ads", isOn: $value.cinemaAds).accessibilityIdentifier("settings-cinema-ads")
              Picker("Trailers", selection: $value.cinemaTrailers) {
                Text("None").tag(0)
                Text("1 Trailer").tag(1)
                Text("2 Trailers").tag(2)
                Text("3 Trailers").tag(3)
              }.accessibilityIdentifier("settings-cinema-trailers")
            }
          } footer: {
            Text(
              "Before a film that starts from the beginning: one of Tarven's made-up ads (nothing is for sale), trailers of films nobody has watched yet, and the curtain."
            )
          }
        }
        if model.supportsConvertedDownloads {
          Section {
            Picker("Download Quality", selection: $downloadQuality) {
              ForEach(IOSDownloadQualityPreference.choices, id: \.id) { Text($0.title).tag($0.id) }
            }.accessibilityIdentifier("settings-download-quality")
          } footer: {
            Text(
              "Original keeps the file itself. A smaller quality has the server convert a copy while it downloads, which saves space on this device; a title that is already small keeps its original."
            )
          }
        }
        Section {
          Toggle("Remove Watched Downloads", isOn: $removeWatchedDownloads)
            .accessibilityIdentifier("settings-remove-watched-downloads")
        } footer: {
          Text(
            "A download you watched to the end leaves this device when the player closes. What you watched reaches the server first, so nothing is lost."
          )
        }
        if model.supportsAdaptiveStreaming {
          Section {
            Picker("Streaming Quality", selection: $value.streamingQuality) {
              ForEach(IOSStreamingQuality.allCases) { Text($0.title).tag($0) }
            }.accessibilityIdentifier("settings-streaming-quality")
          } footer: {
            Text(
              "Original plays the file itself. The other choices let the server convert the title while it plays, in the quality your connection carries, which helps away from home."
            )
          }
        }
        Section {
          Picker("Playback Rate", selection: $value.defaultPlaybackRate) {
            ForEach(IOSPlaybackPreferences.supportedRates, id: \.self) { rate in
              Text(rate == 1 ? "Normal" : String(format: "%gx", rate)).tag(rate)
            }
          }.accessibilityIdentifier("settings-rate")
          Picker("Skip Back", selection: $value.seekBackInterval) {
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { Text("\($0) seconds").tag($0) }
          }.accessibilityIdentifier("settings-seek-back")
          Picker("Skip Forward", selection: $value.seekInterval) {
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { Text("\($0) seconds").tag($0) }
          }.accessibilityIdentifier("settings-seek")
          Toggle("Show Time Left", isOn: $value.showRemainingTime)
            .accessibilityIdentifier("settings-show-remaining-time")
          Picker("Hide Controls After", selection: $value.controlsDelay) {
            ForEach([2.0, 4, 6, 8], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
          }.accessibilityIdentifier("settings-delay")
        }
      }
      if part == .subtitles {
        // For the owner, the server's side of subtitles and intros is right here too.
        if model.session?.user.role == "owner" {
          Section {
            if model.capabilities?.capabilities?.contains("server-speech-v1") == true {
              NavigationLink {
                IOSAdminSpeechView(platform: nil)
              } label: {
                IOSAdminToggleLabel("Speech Recognition", "Writes and syncs subtitles from speech.")
              }
            }
            if model.capabilities?.supportsTranslation == true {
              NavigationLink {
                IOSAdminTranslationView()
              } label: {
                IOSAdminToggleLabel("Translation", "Translates subtitles into another language.")
              }
            }
            if model.capabilities?.capabilities?.contains("ai-helper-v1") == true {
              NavigationLink {
                IOSAdminAIPlaceView()
              } label: {
                IOSAdminToggleLabel("Where the Work Runs", "The server or a Mac or Linux PC.")
              }
            }
            if model.capabilities?.capabilities?.contains("media-segments-v2") == true {
              NavigationLink {
                IOSAdminSegmentsView()
              } label: {
                IOSAdminToggleLabel(
                  "Intros and Credits", "Finds them so players can offer Skip Intro.")
              }
            }
          } header: {
            Text("On the Server")
          } footer: {
            Text(
              "Tarven can write subtitles from speech, translate subtitles and find intros and credits. It works in the background and pauses while anyone watches."
            )
          }
        }
        Section {
          Picker("Default Audio Language", selection: $value.defaultAudioLanguage) {
            ForEach([IOSPlaybackLanguage.original] + IOSPlaybackLanguage.choices, id: \.self) {
              Text(IOSPlaybackLanguage.title($0)).tag($0)
            }
          }.accessibilityIdentifier("settings-audio-language")
          Picker("Default Subtitle Language", selection: $value.defaultSubtitleLanguage) {
            ForEach([IOSPlaybackLanguage.off] + IOSPlaybackLanguage.choices, id: \.self) {
              Text(IOSPlaybackLanguage.title($0)).tag($0)
            }
          }.accessibilityIdentifier("settings-subtitle-language")
          Picker("Subtitle Size", selection: $value.subtitleSize) {
            ForEach(IOSSubtitleSize.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-size")
          Picker("Subtitle Background", selection: $value.subtitleBackground) {
            ForEach(IOSSubtitleBackground.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-background")
          Picker("Subtitle Color", selection: $value.subtitleColor) {
            ForEach(IOSSubtitleColor.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-color")
          Picker("Subtitle Edge", selection: $value.subtitleEdge) {
            ForEach(IOSSubtitleEdge.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-edge")
          Picker("Subtitle Position", selection: $value.subtitlePosition) {
            ForEach(IOSSubtitlePosition.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-subtitle-position")
        } header: {
          Text("Audio & Subtitles")
        } footer: {
          Text(
            "The default languages apply until you choose tracks in the player; a series keeps its own choice. The subtitle look applies from the next title you open; Raised keeps subtitles clear of text in the picture."
          )
        }
        Section {
          Picker("Intros", selection: $value.introSkipping) {
            ForEach(IOSIntroSkipping.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("settings-intros")
          Toggle("Offer Next Episode When Credits Begin", isOn: $value.upNextAtCredits)
            .disabled(!value.automaticallyPlayNextEpisode)
            .accessibilityIdentifier("settings-up-next-credits")
        } footer: {
          Text(
            "Your server finds where an episode's intro and credits are. Show Skip Intro offers a button while the intro plays; Skip Automatically jumps past it once per episode, but never when you go back into it yourself. Up Next appears when the credits begin, with Watch Credits."
          )
        }
        // How the server finds them, for its owner, on this page as on the Mac.
        if admin.permissions.owner {
          Section {
            NavigationLink {
              IOSAdminSegmentsView()
            } label: {
              IOSAdminToggleLabel(
                "Intros and Credits on the Server", "Finds them so players can offer Skip Intro.")
            }
            .accessibilityIdentifier("settings-server-segments")
          }
        }
      }
      Section {
        Button("Forget Audio and Subtitle Choices") { confirmForget = true }
          .accessibilityIdentifier("settings-forget-tracks")
        Button("Restore Defaults", role: .destructive) { value = .defaultValue }
          .accessibilityIdentifier("settings-defaults")
      } footer: {
        if let error {
          Text(error).foregroundStyle(.orange)
        } else {
          Text("These settings apply to this profile on this device.")
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle(part == .playback ? "Playback" : "Subtitles & Intros")
    .confirmationDialog(
      "Forget the sound and subtitle choices Tarven remembered for each series?",
      isPresented: $confirmForget, titleVisibility: .visible
    ) {
      Button("Forget Choices", role: .destructive) {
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
