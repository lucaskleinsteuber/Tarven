import SwiftUI

/// The owner's own model file and own home-network service, for speech and translation.
struct IOSAdminOwnModelSection: View {
  let hint: String
  let download: (String) -> Void
  @State private var address = ""

  var body: some View {
    Section {
      TextField("https://huggingface.co/…", text: $address)
        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
        .accessibilityLabel("Model file address")
      Button("Download model file") {
        download(address.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    } header: {
      Text("Your own model file")
    } footer: {
      Text("\(hint) Tarven checks only that it is a model file; it replaces the model above.")
    }
  }
}

struct IOSAdminServiceSection: View {
  let service: IOSAIServiceSettings
  let hint: String
  let modelPlaceholder: String
  let save: (IOSUpdateAIServiceRequest) -> Void
  @State private var useService = false
  @State private var address = ""
  @State private var modelName = ""
  @State private var key = ""
  @State private var loaded = false

  var body: some View {
    Section {
      Toggle("Use your own service", isOn: $useService)
      TextField("http://192.168.1.20:11434", text: $address)
        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
        .accessibilityLabel("Service address")
      TextField(modelPlaceholder, text: $modelName)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .accessibilityLabel("Model name")
      SecureField(service.hasKey ? "Key saved; type to replace" : "Key (optional)", text: $key)
      Button("Save service") {
        save(
          .from(
            useService: useService, address: address, model: modelName, key: key, removeKey: false))
      }
      if service.hasKey {
        Button("Forget key", role: .destructive) {
          save(
            .from(
              useService: useService, address: address, model: modelName, key: "", removeKey: true))
        }
      }
    } header: {
      Text("Your own service")
    } footer: {
      Text(
        "\(hint) Only addresses in your home network are used: this computer, another one at home, or one reached through Tailscale. The key stays on the server."
      )
    }
    .onAppear {
      guard !loaded else { return }
      loaded = true
      useService = service.usesService
      address = service.address ?? ""
      modelName = service.model ?? ""
    }
  }
}

/// Settings › AI Subtitles › Translation: llama.cpp with a small Qwen model, an own model file or service.
struct IOSAdminTranslationView: View {
  var body: some View {
    IOSAdminLoader {
      try await $0.serverTranslation()
    } content: { translation, reload in
      IOSAdminTranslationForm(translation: translation, reload: reload)
    }
    .navigationTitle("Translation")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminTranslationForm: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  let translation: IOSServerTranslation
  let reload: @MainActor @Sendable () async -> Void
  @State private var confirmation: IOSAdminConfirmation?

  var body: some View {
    Form {
      IOSAdminHardwareSection(hardware: translation.hardware, advice: translation.advice)
      Section {
        if translation.service.usesService {
          Text(
            "Using your own service at \(translation.service.address ?? "")\(translation.service.model.map { ", \($0)" } ?? "")."
          )
        } else if !translation.available {
          Text(
            "llama.cpp isn't beside this server. Servers from now on bring their own; until then you can use your own service below."
          )
          .foregroundStyle(.tarvenTextMuted)
        } else if let model = translation.model {
          LabeledContent(
            "Model",
            value:
              "\(model == "own" ? "Your own model file" : translation.models.first { $0.name == model }?.label ?? model), \(IOSAdminText.bytes(translation.modelBytes))"
          )
          Button("Remove model…", role: .destructive) {
            confirmation = IOSAdminConfirmation(
              title: "Remove the translation model?",
              message:
                "Subtitles already translated stay. Download a model again to translate new ones.",
              action: "Remove"
            ) {
              Task {
                await admin.perform("Removing…") { _ = try await $0.removeTranslationModel() }
              }
            }
          }
        } else if let download = translation.downloading {
          ProgressView(
            value: Double(download.receivedBytes), total: Double(max(download.totalBytes, 1))
          ) {
            Text(download.name == "own" ? "Downloading the model file…" : "Downloading the model…")
          }
        } else {
          ForEach(translation.models) { choice in
            Button {
              let name = choice.name
              Task {
                await admin.perform("Starting the download…") {
                  _ = try await $0.downloadTranslationModel(name: name)
                }
              }
            } label: {
              IOSAdminModelChoiceLabel(choice: choice)
            }
          }
        }
        if let error = translation.downloadError { Text(error).foregroundStyle(.tarvenWarningText) }
      } footer: {
        Text(
          "The server translates subtitles with a small Qwen model and llama.cpp, the same on every system, and pauses while anyone watches. Text stays in memory; only finished subtitles are stored, as “Translated”."
        )
      }
      if translation.available, !translation.service.usesService, translation.downloading == nil {
        IOSAdminOwnModelSection(
          hint:
            "The address of a GGUF model file for llama.cpp, such as another Qwen from Hugging Face."
        ) { address in
          Task {
            await admin.perform("Starting the download…") {
              _ = try await $0.downloadTranslationModel(name: nil, address: address)
            }
          }
        }
      }
      IOSAdminAIPlaceLink()
      IOSAdminServiceSection(
        service: translation.service,
        hint:
          "An OpenAI-compatible service such as Ollama, LM Studio or llama.cpp's server, for example http://192.168.1.20:11434 with the model qwen3.5:2b.",
        modelPlaceholder: "qwen3.5:2b"
      ) { request in
        Task { await admin.perform("Saving…") { _ = try await $0.saveTranslationService(request) } }
      }
      if !translation.jobs.isEmpty {
        Section("Now") {
          ForEach(translation.jobs, id: \.mediaId) { job in
            VStack(alignment: .leading, spacing: 4) {
              Text(job.title)
              ProgressView(value: job.progress)
              Text(job.statusText).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
            }
          }
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
    .adminConfirmation($confirmation)
    .adminPolling(
      every: 2,
      while: translation.downloading != nil || translation.jobs.contains(where: \.isRunning),
      reload: reload)
  }
}

/// Edit… › Subtitles › Translate: one of the title's subtitle tracks into another language, on
/// the server in the background; saved as "… · Translated".
struct IOSTitleTranslationSection: View {
  let mediaID: UUID
  @ObservedObject var admin: IOSAdministrationModel
  let reloadSubtitles: () async -> Void
  @State private var info: IOSMediaTranslationInfo?
  @State private var tracks: [IOSLiveSubtitleTrack]?
  @State private var track = -1
  @State private var target = Locale.current.language.languageCode?.identifier ?? "en"
  @State private var error: String?

  var body: some View {
    Section {
      if let info, !info.available || !info.ready {
        Text(
          info.available
            ? "Download a translation model first: Settings › AI subtitles › Translation."
            : "This server has no translation engine yet. The owner can use their own service in Settings › AI subtitles › Translation."
        )
        .foregroundStyle(.tarvenTextMuted)
      } else if let job = info?.job, job.isRunning {
        VStack(alignment: .leading, spacing: 6) {
          Text("Translating subtitles")
          ProgressView(value: job.progress)
          Text(job.statusText).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        }
        Button("Stop", role: .destructive) { Task { await cancel() } }
      } else if let tracks {
        if let job = info?.job {
          Label(
            job.statusText,
            tarvenIcon: job.state == "failed" ? "exclamationmark.triangle" : "checkmark.circle")
        }
        if tracks.isEmpty {
          Text("This title has no subtitles to translate.").foregroundStyle(.tarvenTextMuted)
        } else {
          Picker("Subtitles", selection: $track) {
            ForEach(tracks, id: \.index) { track in
              Text(
                track.title ?? track.language.map(IOSSubtitleLanguages.name)
                  ?? "Track \(track.index + 1)"
              )
              .tag(track.index)
            }
          }
          Picker("Translate into", selection: $target) {
            ForEach(IOSSubtitleLanguages.choices, id: \.self) {
              Text(IOSSubtitleLanguages.name($0)).tag($0)
            }
          }
          Button("Translate") { Task { await start() } }
            .disabled(!tracks.contains { $0.index == track })
            .accessibilityIdentifier("subtitles-translate")
        }
      } else {
        Button("Translate subtitles…") { Task { await loadTracks() } }
          .accessibilityIdentifier("subtitles-translate-open")
      }
      if let error { Text(error).foregroundStyle(.tarvenWarningText) }
    } header: {
      Text("Translate")
    } footer: {
      Text(
        "The server translates in the background and pauses while anyone watches. The translation keeps the original's times and is saved beside it; the original stays."
      )
    }
    .task { await load() }
    .task(id: info?.job?.isRunning == true) {
      let id = mediaID
      while info?.job?.isRunning == true, !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        info = try? await admin.run { try await $0.mediaTranslation(id: id) }
        if info?.job?.isRunning != true { await reloadSubtitles() }
      }
    }
  }

  private func load() async {
    let id = mediaID
    info = try? await admin.run { try await $0.mediaTranslation(id: id) }
    if !IOSSubtitleLanguages.choices.contains(target) { target = "en" }
  }

  private func loadTracks() async {
    let id = mediaID
    do {
      let all = try await admin.run { try await $0.speechTracks(id: id) }.subtitles
      tracks = all.filter { $0.supported != false }
      track = tracks?.first?.index ?? -1
    } catch is CancellationError {
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func start() async {
    let id = mediaID
    let source = IOSSubtitleLanguages.code(forTrack: tracks?.first { $0.index == track }?.language)
    let request = IOSStartTranslationRequest(
      subtitleIndex: track, targetLanguage: target, sourceLanguage: source)
    do {
      info = try await admin.run { try await $0.startMediaTranslation(id: id, request) }
      tracks = nil
      error = nil
    } catch is CancellationError {
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func cancel() async {
    let id = mediaID
    try? await admin.run { try await $0.cancelMediaTranslation(id: id) }
    info = try? await admin.run { try await $0.mediaTranslation(id: id) }
  }
}
