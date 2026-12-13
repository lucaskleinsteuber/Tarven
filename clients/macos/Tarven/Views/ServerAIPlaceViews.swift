import SwiftUI

/// Settings › AI Subtitles › Where AI Runs, for the owner ("ai-helper-v1"): speech recognition and
/// translation on the server itself, or on a Mac or Linux PC with Tarven that fetches the work.
struct ServerAIPlaceEditor: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var stored: AIPlaceSettings?
  @State private var draft: AIPlaceSettings?
  @State private var working = false
  @State private var message: String?

  var body: some View {
    Group {
      if let stored, let draft {
        TarvenSettingsSection(
          "Where AI runs", symbol: "cpu",
          description:
            "Speech recognition and translation run on this server, or on a Mac or Linux PC with Tarven, which is often much faster. That computer fetches the work while Tarven is open there and its Settings › AI Subtitles › This Computer is on; text and sound stay in memory."
        ) {
          VStack(alignment: .leading, spacing: 12) {
            Picker("Speech recognition", selection: binding(\.speechPlace)) {
              ForEach(AIPlace.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("server-ai-speech-place")
            Picker("Translation", selection: binding(\.translationPlace)) {
              ForEach(AIPlace.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("server-ai-translation-place")
            if draft.speechPlace == .helper || draft.translationPlace == .helper {
              Picker("Computer", selection: binding(\.helperDeviceId)) {
                Text("Any that is on").tag(UUID?.none)
                ForEach(draft.helpers) { helper in
                  Text(helper.name).tag(UUID?.some(helper.deviceId))
                }
                if let chosen = draft.helperDeviceId,
                  !draft.helpers.contains(where: { $0.deviceId == chosen })
                {
                  Text("A computer that isn't there now").tag(UUID?.some(chosen))
                }
              }
              .accessibilityIdentifier("server-ai-helper")
              Toggle(
                "If the computer is away for a day, the server does it",
                isOn: binding(\.serverFallback)
              )
              .accessibilityIdentifier("server-ai-fallback")
              Text(
                "Until then, work waits for the computer. The server can only take over when it has its own model."
              )
              .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text("Mac and Linux PCs that offered to help").font(.tarven(.headline))
            if draft.helpers.isEmpty {
              Text(
                "None yet. Open Tarven on a Mac or Linux PC, connect it as the owner and turn on Help the Server with Subtitles in its settings."
              )
              .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
              .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(draft.helpers) { helper in
              HStack(spacing: 10) {
                Circle().fill(helper.online ? Color.green : Color.secondary.opacity(0.5))
                  .frame(width: 8, height: 8)
                  .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                  Text(helper.name)
                  Text(helper.summary(labels: modelLabels))
                    .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
                }
              }
              .accessibilityElement(children: .combine)
            }
            if let message { ErrorBanner(message: message, inline: true) }
            HStack {
              Text(draft.update == stored.update ? "Saved on the server." : "Not saved yet.")
                .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              Spacer()
              if working { ProgressView().controlSize(.small) }
              Button("Save") { save(draft) }
                .buttonStyle(TarvenPrimaryActionButtonStyle())
                .disabled(draft.update == stored.update || working)
                .accessibilityIdentifier("server-ai-save")
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } else if let message {
        TarvenSettingsSection("Where AI runs", symbol: "cpu") {
          ErrorBanner(message: message, retry: { Task { await load() } }, inline: true)
        }
      }
    }
    .task(id: model.administrationGeneration) {
      while !Task.isCancelled {
        await load()
        try? await Task.sleep(for: .seconds(15))
      }
    }
  }

  /// Model labels for the helper list: from the catalog this Mac saw, else the known names.
  private var modelLabels: [String: String] {
    var labels = AIModelNames.labels
    for entry in model.aiHelper.catalog { labels[entry.name] = entry.label }
    return labels
  }

  private func binding<Value>(_ path: WritableKeyPath<AIPlaceSettings, Value>) -> Binding<Value> {
    Binding(
      get: { draft?[keyPath: path] ?? stored![keyPath: path] },
      set: { draft?[keyPath: path] = $0 })
  }

  private func load() async {
    do {
      let loaded = try await model.currentAdministration { try await client.aiPlaces() }
      // The helper list refreshes; unsaved choices stay.
      if let draft, let stored, draft.update != stored.update {
        var kept = draft
        kept.helpers = loaded.helpers
        self.draft = kept
      } else {
        draft = loaded
      }
      stored = loaded
      message = nil
    } catch is CancellationError {
    } catch {
      message = error.localizedDescription
    }
  }

  private func save(_ value: AIPlaceSettings) {
    working = true
    Task {
      defer { working = false }
      do {
        let saved = try await model.currentAdministration {
          try await client.saveAIPlaces(value.update)
        }
        stored = saved
        draft = saved
        message = nil
      } catch is CancellationError {
      } catch {
        message = error.localizedDescription
      }
    }
  }
}

/// The models' names as the server lists them ("Large Turbo", "Qwen 3.5 Large").
enum AIModelNames {
  static let labels: [String: String] = [
    "base": "Base", "small": "Small", "medium": "Medium", "large-v3-turbo-q5_0": "Large Turbo",
    "qwen3.5-0.8b": "Qwen 3.5 Small", "qwen3.5-2b": "Qwen 3.5 Standard",
    "qwen3.5-4b": "Qwen 3.5 Large",
  ]
}
