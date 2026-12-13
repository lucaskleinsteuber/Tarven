import SwiftUI

/// Server settings › Speech Recognition for the owner: whether whisper.cpp is there, the model to
/// download or remove (kept in the server's data folder, with its size), and the jobs running.
struct ServerSpeechEditor: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var settings: ServerSpeechSettings?
  @State private var choice = "large-v3-turbo-q5_0"
  @State private var message: String?
  @State private var confirmRemove = false
  @State private var working = false

  var body: some View {
    Group {
      if let settings {
        TarvenSettingsSection(
          "Speech recognition", symbol: "waveform",
          description:
            "The server writes subtitles from what is said, and moves existing subtitles so they fit the speech, with whisper.cpp on the server. Sound stays in memory; only the finished subtitles are kept."
        ) {
          VStack(alignment: .leading, spacing: 12) {
            ServerHardwareNote(hardware: settings.hardware, advice: settings.advice)
            if settings.service?.mode == .service {
              Text(
                "Using your own speech service at \(settings.service?.address ?? "")\(settings.service?.model.map { ", \($0)" } ?? "")."
              )
            } else if !settings.available {
              Text(
                "whisper.cpp isn't beside this server. Servers from now on bring their own; an older one can use your own speech service below, and this Mac still writes subtitles itself."
              )
              .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted).fixedSize(
                horizontal: false, vertical: true)
            } else if let download = settings.downloading {
              ProgressView(
                value: Double(download.receivedBytes), total: Double(max(download.totalBytes, 1))
              ) {
                Text("Downloading the \(download.name) model…")
              } currentValueLabel: {
                Text(
                  "\(ByteCountFormatter.string(fromByteCount: download.receivedBytes, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: download.totalBytes, countStyle: .file))"
                )
              }
              Button("Stop download") { Task { await remove() } }
                .disabled(working)
                .help("Stops the download and removes what was downloaded.")
            } else if let current = settings.model {
              LabeledContent(
                "Model",
                value:
                  "\(current == "own" ? "Your own model file" : settings.models.first { $0.name == current }?.label ?? current), \(ByteCountFormatter.string(fromByteCount: settings.modelBytes, countStyle: .file))"
              )
              Button("Remove model…", role: .destructive) { confirmRemove = true }
                .disabled(working)
                .help(
                  "Deletes the model from the server's data folder. Subtitles already written stay."
                )
            } else {
              Picker("Model", selection: $choice) {
                ForEach(settings.models) { option in
                  ModelChoiceText.text(option).tag(option.name)
                }
              }
              .pickerStyle(.radioGroup)
              Button("Download model") { Task { await download() } }
                .disabled(working)
                .help(
                  "Downloads the chosen model once from whisper.cpp's model page into the server's data folder."
                )
                .accessibilityIdentifier("server-speech-download")
            }
            if let error = settings.downloadError { ErrorBanner(message: error, inline: true) }
            if let service = settings.service {
              if settings.available, service.mode == .builtIn, settings.downloading == nil {
                OwnModelFileForm(
                  hint:
                    "The address of a whisper.cpp model file (ggml-….bin), such as one from Hugging Face."
                ) { address in
                  await act { try await client.downloadOwnSpeechModel(address: address) }
                }
              }
              AIServiceForm(
                service: service,
                hint:
                  "An OpenAI-compatible speech service such as faster-whisper-server or a whisper.cpp server, at an address in your home network. It gets the sound in memory, never the file.",
                modelPlaceholder: "whisper-1"
              ) { request in
                await act { try await client.saveSpeechService(request) }
              }
            }
            ForEach(settings.jobs.filter(\.isRunning), id: \.mediaId) { job in
              ServerSpeechJobRow(job: job, disabled: working) { Task { await cancel(job) } }
            }
            if let message { ErrorBanner(message: message, inline: true) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Remove the speech model?", isPresented: $confirmRemove) {
          Button("Remove model", role: .destructive) { Task { await remove() } }
        } message: {
          Text("Subtitles from speech then stay off until a model is downloaded again.")
        }
      } else if let message {
        // Loading failed: the section says so instead of staying away.
        TarvenSettingsSection("Speech recognition", symbol: "waveform") {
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

  private func load() async {
    do {
      let loaded = try await model.currentAdministration { try await client.serverSpeech() }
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

  private func download() async {
    await act { try await client.downloadSpeechModel(choice) }
  }

  private func remove() async {
    await act { try await client.removeSpeechModel() }
  }

  private func cancel(_ job: ServerSpeechJob) async {
    guard !working else { return }
    working = true
    defer { working = false }
    do {
      try await model.currentAdministration {
        try await client.cancelServerSpeech(mediaId: job.mediaId)
      }
      await load()
    } catch {
      message = error.localizedDescription
    }
  }

  private func act(_ action: @escaping @MainActor () async throws -> ServerSpeechSettings) async {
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

/// One server job: what it does, how far it is, and Cancel.
struct ServerSpeechJobRow: View {
  let job: ServerSpeechJob
  var disabled = false
  let cancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(job.kind == .sync ? "Syncing \(job.title)" : "Listening to \(job.title)").lineLimit(1)
        Spacer()
        Button("Cancel", action: cancel)
          .disabled(disabled)
          .help("Stops listening; nothing is saved.")
      }
      ProgressView(value: job.progress)
      Text(
        job.pausedForPlayback
          ? "Paused while someone watches."
          : job.state == .waiting
            ? "Waiting for the server…"
            : "\(Int((job.progress * 100).rounded())) % heard"
      )
      .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
    }
  }
}
