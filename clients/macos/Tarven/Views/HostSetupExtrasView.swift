import SwiftUI

/// Three short, skippable steps after Your Media while this Mac's server is set up: what the
/// server does when unused, the household's languages, and AI subtitles. Each one keeps a
/// sensible default when skipped; everything stays in Settings afterwards.
struct HostSetupExtrasView: View {
  @Environment(\.tarvenCorners) private var corners
  enum Page: CaseIterable {
    case power, languages, ai

    var step: SetupStep {
      switch self {
      case .power: .power
      case .languages: .languages
      case .ai: .ai
      }
    }
  }

  @EnvironmentObject private var model: AppModel
  @ObservedObject var guide: SetupGuide
  @Environment(\.tarvenContrast) private var contrast
  @State private var page: Page = .power
  @State private var working = false
  @State private var problem: String?

  // Power
  @State private var power: ServerPowerSettings?
  @State private var powerMode = "off"
  @State private var powerLoaded = false
  // Languages
  @State private var audio = PlaybackPreferencesStore.shared.preferences.defaultAudioLanguage
  @State private var subtitles = PlaybackPreferencesStore.shared.preferences.defaultSubtitleLanguage
  // AI subtitles
  @State private var translation: ServerTranslationSettings?
  @State private var speech: ServerSpeechSettings?
  @State private var aiLoaded = false

  private var client: APIClient? { model.profile.map(APIClient.init(profile:)) }

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(spacing: 24) {
          switch page {
          case .power: powerPage
          case .languages: languagesPage
          case .ai: aiPage
          }
          if let problem {
            ErrorBanner(message: problem, inline: true).frame(maxWidth: 560)
          }
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, 40)
        .padding(.top, 70)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
      }
      .scrollIndicators(.hidden)
    }
    .background(TarvenBackdrop())
    .setupStep(page.step, guide: guide, hosting: true)
    .disabled(working)
    .accessibilityIdentifier("setup-host-extras")
    .onChange(of: page) { _, _ in problem = nil }
  }

  // MARK: Power

  private var powerPage: some View {
    VStack(spacing: 22) {
      header(
        "leaf.fill", "When nobody uses Tarven",
        "A Mac that is also your desktop usually keeps the server running. You can change this anytime in Settings › Power."
      )
      if let power, power.available {
        VStack(alignment: .leading, spacing: 10) {
          Picker("When unused", selection: $powerMode) {
            ForEach(ServerPowerEditor.modes(hostedByApp: power.hostedByApp), id: \.self) { mode in
              Text(ServerPowerEditor.label(mode: mode, hostedByApp: power.hostedByApp)).tag(mode)
            }
          }
          .pickerStyle(.radioGroup)
          .labelsHidden()
          .accessibilityIdentifier("setup-power-mode")
          Text(
            ServerPowerEditor.explanation(
              powerMode, hostedByApp: power.hostedByApp, hostName: power.hostName)
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(card)
      } else if powerLoaded {
        Text("This server follows its computer's own energy settings.")
          .foregroundStyle(.tarvenTextMuted)
      } else {
        ProgressView().controlSize(.small)
      }
      buttons(continueTitle: "Continue", continueAction: savePower, skip: { page = .languages })
    }
    .task { await loadPower() }
  }

  private func loadPower() async {
    guard !powerLoaded, let client else { return }
    let loaded = try? await model.currentAdministration { try await client.serverPower() }
    power = loaded
    powerMode = loaded?.mode ?? "off"
    powerLoaded = true
  }

  private func savePower() {
    guard let client, var settings = power, settings.available, settings.mode != powerMode else {
      page = .languages
      return
    }
    settings.mode = powerMode
    run {
      _ = try await model.currentAdministration { try await client.saveServerPower(settings) }
      page = .languages
    }
  }

  // MARK: Languages

  private var languagesPage: some View {
    VStack(spacing: 22) {
      header(
        "character.bubble.fill", "Languages at home",
        "The sound and subtitles every new device starts with. Each person can still choose in the player."
      )
      VStack(alignment: .leading, spacing: 12) {
        Picker("Audio", selection: $audio) {
          Text("Original sound").tag("original")
          ForEach(PlaybackLanguage.choices, id: \.self) {
            Text(PlaybackLanguage.title($0)).tag($0)
          }
        }
        .accessibilityIdentifier("setup-audio-language")
        Picker("Subtitles", selection: $subtitles) {
          Text("Off").tag("off")
          ForEach(PlaybackLanguage.choices, id: \.self) {
            Text(PlaybackLanguage.title($0)).tag($0)
          }
        }
        .accessibilityIdentifier("setup-subtitle-language")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(18)
      .background(card)
      buttons(continueTitle: "Continue", continueAction: saveLanguages, skip: { page = .ai })
    }
    .task { await loadLanguages() }
  }

  private var supportsHouseholdLanguages: Bool {
    model.libraryCapabilities.contains(ServerFeatureNames.householdLanguages)
  }

  private func loadLanguages() async {
    guard supportsHouseholdLanguages, let client,
      let saved = try? await client.householdLanguages()
    else { return }
    if saved.audio != nil || saved.subtitles != nil {
      let defaults = saved.playbackDefaults
      audio = defaults.audio
      subtitles = defaults.subtitles
    }
  }

  private func saveLanguages() {
    let (chosenAudio, chosenSubtitles) = (audio, subtitles)
    // This Mac starts with them too.
    PlaybackPreferencesStore.shared.chooseLanguages(audio: chosenAudio, subtitles: chosenSubtitles)
    guard supportsHouseholdLanguages, let client else {
      page = .ai
      return
    }
    run {
      _ = try await model.currentAdministration {
        try await client.saveHouseholdLanguages(
          HouseholdLanguages.from(audio: chosenAudio, subtitles: chosenSubtitles))
      }
      page = .ai
    }
  }

  // MARK: AI subtitles

  private var recommended: [SpeechModelChoice] {
    [translation?.models, speech?.models].compactMap { models in
      models.flatMap { SpeechModelChoice.recommended(in: $0) }
    }
  }

  private var aiPage: some View {
    VStack(spacing: 22) {
      header(
        "sparkles", "AI subtitles",
        "Tarven can write subtitles from what is said and translate subtitles into your language with small AI models on this Mac. Nothing leaves your home."
      )
      if aiLoaded {
        VStack(alignment: .leading, spacing: 12) {
          ServerHardwareNote(
            hardware: translation?.hardware ?? speech?.hardware,
            advice: translation?.advice ?? speech?.advice)
          if recommended.isEmpty {
            Text("You can download models later in Settings › AI Subtitles.")
              .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
          }
          ForEach(recommended) { choice in
            HStack(alignment: .firstTextBaseline) {
              Text(choice.label).font(.tarven(.headline))
              Spacer()
              Text(ByteCountFormatter.string(fromByteCount: choice.bytes, countStyle: .file))
                .font(.tarven(.callout).monospacedDigit()).foregroundStyle(.tarvenTextMuted)
            }
            if let estimate = choice.estimate {
              Text(estimate).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            }
          }
          Text(
            "The models come from Hugging Face (Qwen by Alibaba Cloud, Apache 2.0; Whisper by OpenAI, MIT) and stay in the server's data folder, where Settings › AI Subtitles shows their size and removes them."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(card)
      } else {
        ProgressView().controlSize(.small)
      }
      VStack(spacing: 10) {
        Button {
          downloadRecommended()
        } label: {
          Text("Download the recommended models").frame(minWidth: 170)
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle())
        .keyboardShortcut(.defaultAction)
        .disabled(recommended.isEmpty)
        .accessibilityIdentifier("setup-ai-download")
        Button("Not now") { guide.finishHostExtras() }
          .buttonStyle(.link)
          .accessibilityIdentifier("setup-ai-not-now")
      }
    }
    .task { await loadAI() }
  }

  private func loadAI() async {
    guard !aiLoaded, let client else { return }
    if model.libraryCapabilities.contains(ServerFeatureNames.subtitleTranslation) {
      translation = try? await model.currentAdministration { try await client.serverTranslation() }
    }
    if model.libraryCapabilities.contains(ServerFeatureNames.serverSpeech) {
      speech = try? await model.currentAdministration { try await client.serverSpeech() }
    }
    aiLoaded = true
  }

  private func downloadRecommended() {
    guard let client else { return }
    let translationModel =
      translation?.model == nil && translation?.downloading == nil
      ? translation.flatMap { SpeechModelChoice.recommended(in: $0.models)?.name } : nil
    let speechModel =
      speech?.model == nil && speech?.downloading == nil
      ? speech.flatMap { SpeechModelChoice.recommended(in: $0.models)?.name } : nil
    run {
      if let translationModel {
        _ = try await model.currentAdministration {
          try await client.downloadTranslationModel(name: translationModel)
        }
      }
      if let speechModel {
        _ = try await model.currentAdministration {
          try await client.downloadSpeechModel(speechModel)
        }
      }
      // The server downloads them in the background; Settings › Server shows how far.
      guide.finishHostExtras()
    }
  }

  // MARK: Shared

  private func run(_ action: @escaping @MainActor () async throws -> Void) {
    working = true
    problem = nil
    Task {
      defer { working = false }
      do { try await action() } catch is CancellationError {
      } catch { problem = error.localizedDescription }
    }
  }

  private var card: some View {
    RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
      .fill(TarvenDesign.surface)
      .overlay {
        RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
          .strokeBorder(
            TarvenDesign.hairline(for: contrast), lineWidth: TarvenDesign.strokeWidth(for: contrast)
          )
      }
  }

  private func header(_ symbol: String, _ title: String, _ detail: String) -> some View {
    VStack(spacing: 12) {
      Image(systemName: symbol).font(.system(size: 44)).symbolRenderingMode(.hierarchical)
      Text(title).font(TarvenType.size(32, emphasized: true)).multilineTextAlignment(.center)
      Text(detail).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func buttons(
    continueTitle: String, continueAction: @escaping () -> Void, skip: @escaping () -> Void
  ) -> some View {
    VStack(spacing: 10) {
      Button(action: continueAction) {
        Text(continueTitle).frame(minWidth: 170)
      }
      .buttonStyle(TarvenPrimaryActionButtonStyle())
      .keyboardShortcut(.defaultAction)
      .accessibilityIdentifier("setup-extras-continue")
      Button("Skip", action: skip)
        .buttonStyle(.link)
        .accessibilityIdentifier("setup-extras-skip")
    }
  }
}
