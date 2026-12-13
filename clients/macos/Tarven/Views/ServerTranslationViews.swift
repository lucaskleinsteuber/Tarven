import SwiftUI

/// The owner's own model file for speech or translation: an address the server downloads from.
struct OwnModelFileForm: View {
  let hint: String
  let download: (String) async -> Void
  @State private var address = ""
  @State private var working = false

  var body: some View {
    // Always shown as a titled group (owner, 30.11.2026: nothing hides behind a disclosure).
    VStack(alignment: .leading, spacing: 8) {
      Text("Use your own model file").font(.tarven(.headline))
      Text("\(hint) Tarven checks only that it is a model file; it replaces the model above.")
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).fixedSize(
          horizontal: false, vertical: true)
      HStack {
        TextField("https://huggingface.co/…", text: $address)
          .textFieldStyle(.roundedBorder)
          .accessibilityLabel("Model file address")
          .disabled(working)
        Button(working ? "Starting…" : "Download Model File") {
          guard !working else { return }
          let url = address.trimmingCharacters(in: .whitespacesAndNewlines)
          working = true
          Task {
            defer { working = false }
            await download(url)
          }
        }
        .disabled(working || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    .padding(.top, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The owner's own OpenAI-compatible service in the home network, for speech or translation.
struct AIServiceForm: View {
  let service: AIServiceSettings
  let hint: String
  let modelPlaceholder: String
  let save: (UpdateAIServiceRequest) async -> Void
  @State private var useService = false
  @State private var address = ""
  @State private var modelName = ""
  @State private var key = ""
  @State private var loaded = false
  @State private var working = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Use your own service").font(.tarven(.headline))
      Text(hint).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        .fixedSize(horizontal: false, vertical: true)
      Toggle("Use this service instead of Tarven's model", isOn: $useService)
      LabeledContent("Address") {
        TextField("http://192.168.1.20:11434", text: $address).textFieldStyle(.roundedBorder)
      }
      LabeledContent("Model") {
        TextField(modelPlaceholder, text: $modelName).textFieldStyle(.roundedBorder)
      }
      LabeledContent("Key") {
        SecureField(service.hasKey ? "Saved; type to replace" : "Optional", text: $key)
          .textFieldStyle(.roundedBorder)
      }
      Text(
        "Only addresses in your home network are used: this computer, another one at home, or one reached through Tailscale. The key stays on the server."
      )
      .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).fixedSize(
        horizontal: false, vertical: true)
      HStack {
        Button(working ? "Saving…" : "Save Service") {
          guard !working else { return }
          let payload = request(removeKey: false)
          working = true
          Task {
            defer { working = false }
            await save(payload)
            key = ""
          }
        }
        .disabled(working)
        if service.hasKey {
          Button("Forget key") {
            guard !working else { return }
            let payload = request(removeKey: true)
            working = true
            Task {
              defer { working = false }
              await save(payload)
              key = ""
            }
          }
          .disabled(working)
        }
      }
    }
    .disabled(working)
    .padding(.top, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear {
      guard !loaded else { return }
      loaded = true
      applyService(service)
    }
    .onChange(of: service) { oldService, newService in
      guard !working else { return }
      if useService == (oldService.mode == .service)
        && address == (oldService.address ?? "")
        && modelName == (oldService.model ?? "")
      {
        applyService(newService)
      }
    }
  }

  private func applyService(_ value: AIServiceSettings) {
    useService = value.mode == .service
    address = value.address ?? ""
    modelName = value.model ?? ""
  }

  private func request(removeKey: Bool) -> UpdateAIServiceRequest {
    let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
    return UpdateAIServiceRequest(
      mode: useService ? .service : .builtIn,
      address: trimmedAddress.isEmpty ? nil : trimmedAddress,
      model: trimmedModel.isEmpty ? nil : trimmedModel,
      apiKey: removeKey || trimmedKey.isEmpty ? nil : trimmedKey, removeKey: removeKey)
  }
}

/// Server settings › Translation for the owner: llama.cpp with a small Qwen model downloaded once,
/// the owner's own model file, or the owner's own service; and the translations running.
struct ServerTranslationEditor: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var settings: ServerTranslationSettings?
  @State private var choice = "qwen3.5-2b"
  @State private var message: String?
  @State private var confirmRemove = false
  @State private var working = false

  var body: some View {
    Group {
      if let settings {
        TarvenSettingsSection(
          "Translation", symbol: "character.bubble",
          description:
            "The server translates subtitles into another language with a small Qwen model and llama.cpp, the same on every system. Text stays in memory; only the finished subtitles are kept, as “Translated”."
        ) {
          VStack(alignment: .leading, spacing: 12) {
            ServerHardwareNote(hardware: settings.hardware, advice: settings.advice)
            content(settings)
            if let error = settings.downloadError { ErrorBanner(message: error, inline: true) }
            if settings.available, settings.service.mode == .builtIn, settings.downloading == nil {
              OwnModelFileForm(
                hint:
                  "The address of a GGUF model file for llama.cpp, such as another Qwen from Hugging Face."
              ) { address in
                await act { try await client.downloadTranslationModel(name: nil, address: address) }
              }
            }
            AIServiceForm(
              service: settings.service,
              hint:
                "An OpenAI-compatible service such as Ollama, LM Studio or llama.cpp's server, at an address in your home network, for example http://192.168.1.20:11434 with the model qwen3.5:2b.",
              modelPlaceholder: "qwen3.5:2b"
            ) { request in
              await act { try await client.saveTranslationService(request) }
            }
            ForEach(settings.jobs.filter(\.isRunning), id: \.mediaId) { job in
              TranslationJobRow(job: job, disabled: working) { Task { await cancel(job) } }
            }
            if let message { ErrorBanner(message: message, inline: true) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Remove the translation model?", isPresented: $confirmRemove) {
          Button("Remove model", role: .destructive) {
            Task { await act { try await client.removeTranslationModel() } }
          }
        } message: {
          Text(
            "Translation stays off until a model is downloaded again. Subtitles already translated stay."
          )
        }
      } else if let message {
        TarvenSettingsSection("Translation", symbol: "character.bubble") {
          ErrorBanner(message: message, retry: { Task { await load() } }, inline: true)
        }
      }
    }
    .task(id: model.administrationGeneration) {
      while !Task.isCancelled {
        await load()
        try? await Task.sleep(
          for: .seconds(
            settings?.downloading != nil || settings?.jobs.contains(where: \.isRunning) == true
              ? 2 : 10))
      }
    }
  }

  @ViewBuilder
  private func content(_ settings: ServerTranslationSettings) -> some View {
    if settings.service.mode == .service {
      Text(
        "Using your own service at \(settings.service.address ?? "")\(settings.service.model.map { ", \($0)" } ?? "")."
      )
    } else if !settings.available {
      Text(
        "llama.cpp isn't beside this server. Servers from now on bring their own; until then you can use your own service below."
      )
      .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted).fixedSize(
        horizontal: false, vertical: true)
    } else if let download = settings.downloading {
      ProgressView(
        value: Double(download.receivedBytes), total: Double(max(download.totalBytes, 1))
      ) {
        Text(download.name == "own" ? "Downloading the model file…" : "Downloading the model…")
      } currentValueLabel: {
        Text(ByteCountFormatter.string(fromByteCount: download.receivedBytes, countStyle: .file))
      }
      Button("Stop download") { Task { await act { try await client.removeTranslationModel() } } }
        .disabled(working)
    } else if let current = settings.model {
      LabeledContent(
        "Model",
        value:
          "\(current == "own" ? "Your own model file" : settings.models.first { $0.name == current }?.label ?? current), \(ByteCountFormatter.string(fromByteCount: settings.modelBytes, countStyle: .file))"
      )
      Button("Remove model…", role: .destructive) { confirmRemove = true }
        .disabled(working)
    } else {
      Picker("Model", selection: $choice) {
        ForEach(settings.models) { option in
          ModelChoiceText.text(option).tag(option.name)
        }
      }
      .pickerStyle(.radioGroup)
      Button("Download model") {
        Task { await act { try await client.downloadTranslationModel(name: choice) } }
      }
      .disabled(working)
      .help("Downloads the chosen model once into the server's data folder.")
      .accessibilityIdentifier("server-translation-download")
    }
  }

  private func load() async {
    do {
      let loaded = try await model.currentAdministration { try await client.serverTranslation() }
      // The model that suits this server is chosen until the owner picks another.
      if settings == nil, loaded.model == nil,
        let recommended = SpeechModelChoice.recommended(in: loaded.models)
      {
        choice = recommended.name
      }
      settings = loaded
      message = nil
    } catch is CancellationError {
    } catch {
      message = error.localizedDescription
    }
  }

  private func cancel(_ job: TranslationJob) async {
    guard !working else { return }
    working = true
    defer { working = false }
    do {
      try await model.currentAdministration {
        try await client.cancelTranslation(mediaId: job.mediaId)
      }
      await load()
    } catch {
      message = error.localizedDescription
    }
  }

  private func act(_ action: @escaping @MainActor () async throws -> ServerTranslationSettings)
    async
  {
    guard !working else { return }
    working = true
    defer { working = false }
    do {
      settings = try await model.currentAdministration { try await action() }
      message = nil
    } catch {
      message = error.localizedDescription
    }
  }
}

struct TranslationJobRow: View {
  let job: TranslationJob
  var disabled = false
  let cancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text("Translating \(job.title)").lineLimit(1)
        Spacer()
        Button("Cancel", action: cancel)
          .disabled(disabled)
          .help("Stops translating; nothing is saved.")
      }
      ProgressView(value: job.progress)
      Text(TranslationJobText.text(job)).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
    }
  }
}

enum TranslationJobText {
  static func text(_ job: TranslationJob) -> String {
    let percent = Int((job.progress * 100).rounded())
    switch job.state {
    case .waiting: return "Waiting for the server…"
    case .translating:
      return job.pausedForPlayback
        ? "Paused while someone watches, \(percent) % translated" : "Translating… \(percent) %"
    case .saving: return "Saving the subtitles…"
    case .done: return job.message ?? "Saved."
    case .failed: return job.message ?? "The server couldn't translate these subtitles."
    case .cancelled: return "Stopped."
    }
  }
}

/// Edit Metadata › Subtitles › Translate: one of the title's subtitle tracks into another language,
/// on the server in the background. The result is saved as "…, Translated".
struct SubtitleTranslationPanel: View {
  @EnvironmentObject private var model: AppModel
  let mediaId: UUID
  @State private var info: MediaTranslationInfo?
  @State private var tracks: [LiveSubtitleTrack] = []
  @State private var track = -1
  @State private var target = Locale.current.language.languageCode?.identifier ?? "en"
  @State private var quality = TranslationQuality.fast
  @State private var working = false
  @State private var errorText: String?

  private var client: APIClient? { model.profile.map(APIClient.init(profile:)) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Translate subtitles").font(.tarven(.headline))
      if let info {
        if !info.available {
          Text(
            "This server has no translation engine yet. The owner can use their own service in Settings › AI Subtitles › Translation."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        } else if !info.ready {
          Text("Download a translation model first: Settings › AI Subtitles › Translation.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        } else if let job = info.job, job.isRunning {
          ProgressView(value: job.progress)
          HStack {
            Text(TranslationJobText.text(job)).font(.tarven(.caption)).foregroundStyle(
              .tarvenTextMuted)
            Spacer()
            Button("Stop") {
              guard !working else { return }
              working = true
              Task {
                defer { working = false }
                await cancel()
              }
            }
            .disabled(working)
          }
        } else {
          if let job = info.job {
            Text(TranslationJobText.text(job)).font(.tarven(.caption))
              .foregroundStyle(job.state == .failed ? .orange : .secondary)
          }
          HStack {
            Picker("Subtitles", selection: $track) {
              if tracks.isEmpty { Text("No subtitles to translate").tag(-1) }
              ForEach(tracks) { track in
                Text([track.title, track.language].filter { !$0.isEmpty }.joined(separator: ", "))
                  .tag(track.index)
              }
            }
            Picker("Into", selection: $target) {
              ForEach(SubtitleLanguages.choices, id: \.self) {
                Text(SubtitleLanguages.name($0)).tag($0)
              }
            }
            .frame(maxWidth: 200)
            Picker("Quality", selection: $quality) {
              ForEach(TranslationQuality.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .fixedSize()
            .help("Accurate keeps names and forms of address the same, at about half the speed.")
            Button("Translate") {
              guard !working else { return }
              working = true
              Task {
                defer { working = false }
                await start()
              }
            }
            .disabled(track < 0 || working)
            .accessibilityIdentifier("subtitle-translate")
          }
          Text(
            "The server translates in the background and pauses while anyone watches. The translation keeps the original's times and is saved beside it; the original stays."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).fixedSize(
            horizontal: false, vertical: true)
        }
      }
      if let errorText {
        ErrorBanner(message: errorText, retry: { Task { await load() } }, inline: true)
      }
    }
    .task(id: mediaId) { await load() }
    .task(id: info?.job?.isRunning == true) {
      while info?.job?.isRunning == true, !Task.isCancelled {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, let client else { return }
        do {
          info = try await client.mediaTranslation(mediaId: mediaId)
          errorText = nil
        } catch is CancellationError {
          return
        } catch {
          errorText = error.localizedDescription
        }
      }
    }
  }

  private func load() async {
    guard let client else { return }
    do {
      let current = try await client.mediaTranslation(mediaId: mediaId)
      info = current
      guard current.available, current.ready else { return }
      let ticket = try await client.createPlayback(mediaId: mediaId)
      defer { Task { try? await client.revokePlayback(id: ticket.id) } }
      tracks = ((try? await client.streamSubtitles(ticket: ticket.id)) ?? []).filter(\.supported)
      track = tracks.first?.index ?? -1
      if !SubtitleLanguages.choices.contains(target) { target = "en" }
    } catch {
      errorText = error.localizedDescription
    }
  }

  private func start() async {
    guard let client else { return }
    let source = tracks.first { $0.index == track }?.language
    let code = source.flatMap { SpeechLanguages.code(forTrack: $0) }
    do {
      info = try await model.currentAdministration {
        try await client.startTranslation(
          mediaId: mediaId,
          StartTranslationRequest(
            subtitleIndex: track, targetLanguage: target, sourceLanguage: code, quality: quality))
      }
      errorText = nil
    } catch {
      errorText = error.localizedDescription
    }
  }

  private func cancel() async {
    guard let client else { return }
    do {
      try await model.currentAdministration { try await client.cancelTranslation(mediaId: mediaId) }
      info = try await client.mediaTranslation(mediaId: mediaId)
    } catch {
      errorText = error.localizedDescription
    }
  }
}

/// A model's line in the server's lists: what it is, and with "server-hardware-v1" whether it is
/// the one that suits this server and how long it takes there (a warning color when too big).
enum ModelChoiceText {
  static func text(_ option: SpeechModelChoice) -> Text {
    let base = Text("\(option.label), \(option.description)")
    guard let summary = option.fitSummary else { return base }
    let note = Text("\n\(summary)").font(.tarven(.caption))
      .foregroundStyle(option.modelFit == .tooBig ? Color.orange : Color.secondary)
    return Text("\(base)\(note)")
  }
}

/// What the server runs on, and the hint when a Mac or Linux PC would do AI subtitles better.
struct ServerHardwareNote: View {
  let hardware: ServerHardwareInfo?
  let advice: String?

  var body: some View {
    if hardware != nil || advice != nil {
      VStack(alignment: .leading, spacing: 6) {
        if let hardware {
          Label(
            hardware.summary, systemImage: hardware.acceleration == "metal" ? "cpu.fill" : "cpu"
          )
          .font(.tarven(.callout))
          .accessibilityIdentifier("server-hardware-summary")
        }
        if let advice {
          Label(advice, systemImage: "lightbulb")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("server-hardware-advice")
        }
      }
    }
  }
}
