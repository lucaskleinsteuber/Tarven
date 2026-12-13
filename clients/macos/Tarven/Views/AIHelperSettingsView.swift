import SwiftUI

/// Settings › AI Subtitles › This Computer (once "AI Helper"): this Mac does the server's
/// speech recognition and translation while
/// Tarven is open ("ai-helper-v1"), off until the owner turns it on, with its own models.
struct AIHelperSettingsSections: View {
  @ObservedObject var helper: AIHelperController
  @ObservedObject var store: AIHelperModelStore
  @AppStorage(AIHelperController.enabledKey) private var enabled = false
  @AppStorage(AIHelperController.onlyWhilePluggedInKey) private var onlyWhilePluggedIn = true
  @AppStorage(AIHelperController.onlyBetweenHoursKey) private var onlyBetweenHours = false
  @AppStorage(AIHelperController.hoursFromKey) private var hoursFrom = 22
  @AppStorage(AIHelperController.hoursToKey) private var hoursTo = 7
  @AppStorage(AIHelperController.maximumCoresKey) private var maximumCores = 0
  @State private var power = PowerSourceState.current()
  @State private var modelToRemove: AIHelperModel?

  init(helper: AIHelperController) {
    self.helper = helper
    self.store = helper.models
  }

  var body: some View {
    TarvenSettingsSection(
      "This computer", symbol: "cpu",
      description:
        "This Mac can write subtitles from speech and translate subtitles for the server with Tarven's own whisper.cpp and llama.cpp, often much faster than a small server. The work comes over this Mac's connection while Tarven is open. Text and sound stay in memory; only the server keeps the finished subtitles."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        Toggle("Help the server with subtitles", isOn: $enabled)
          .accessibilityIdentifier("ai-helper-enabled")
        Text("The server sends this Mac speech recognition and translation while Tarven is open.")
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        if power.hasBattery {
          Toggle("Only while plugged in", isOn: $onlyWhilePluggedIn)
            .accessibilityIdentifier("ai-helper-plugged-in")
          Text("On battery, the work waits for another computer or until this Mac is plugged in.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
        Toggle("Only between certain hours", isOn: $onlyBetweenHours)
          .accessibilityIdentifier("ai-helper-hours")
        if onlyBetweenHours {
          HStack(spacing: 12) {
            Text("From").foregroundStyle(.tarvenTextMuted)
            TarvenSettingPicker("From", selection: $hoursFrom) {
              ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
            }
            Text("To").foregroundStyle(.tarvenTextMuted)
            TarvenSettingPicker("To", selection: $hoursTo) {
              ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
            }
          }
          Text("Outside these hours the work waits; 22:00 to 07:00 lets it run at night.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
        LabeledContent("Processor cores") {
          TarvenSettingPicker("Processor cores", selection: $maximumCores) {
            Text("Automatic").tag(0)
            ForEach(1...max(1, ProcessInfo.processInfo.activeProcessorCount), id: \.self) {
              Text("At most \($0)").tag($0)
            }
          }
          .accessibilityIdentifier("ai-helper-cores")
        }
        Text("Fewer cores leave more for everything else on this Mac; the work takes longer.")
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        if enabled {
          Divider()
          status
        }
        if !AIHelperTools.available {
          Text(
            "This build of Tarven has no whisper.cpp or llama.cpp. Tarven's releases bring both."
          )
          .font(.tarven(.caption)).foregroundStyle(.orange)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task {
      while !Task.isCancelled {
        power = PowerSourceState.current()
        try? await Task.sleep(for: .seconds(30))
      }
    }
    if enabled {
      models
    }
  }

  private var status: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        switch helper.activity {
        case .translating, .listening, .starting:
          ProgressView().controlSize(.small)
        case .notAllowed, .failed:
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .waiting:
          Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        default:
          Image(systemName: "pause.circle").foregroundStyle(.tarvenTextMuted)
        }
        Text(helper.activity.text)
          .foregroundStyle(helper.activity.isProblem ? Color.orange : Color.primary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("ai-helper-status")
      if helper.completed > 0 {
        Text(
          helper.completed == 1
            ? "One piece of work done since Tarven opened."
            : "\(helper.completed) pieces of work done since Tarven opened."
        )
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      }
    }
  }

  private var models: some View {
    TarvenSettingsSection(
      "Models on this Mac", symbol: "square.stack.3d.down.right",
      description:
        "Downloaded once from the same pinned files the server uses, checked by their size and SHA-256, and kept in Tarven's own data folder on this Mac. Remove them at any time."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if helper.catalog.isEmpty {
          Text("The server's models appear here once it answers.")
            .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
        }
        ForEach([AIHelperModel.Kind.speech, .translation], id: \.self) { kind in
          let entries = helper.catalog.filter { $0.kind == kind }
          if !entries.isEmpty {
            Text(kind == .speech ? "Speech recognition" : "Translation").font(.tarven(.headline))
            if !helper.wanted.contains(kind.rawValue) {
              Text("The server doesn't send this work to a Mac or Linux PC now.")
                .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            }
            ForEach(entries) { entry in row(entry) }
          }
        }
        if store.totalBytes > 0 {
          Text(
            "The models take \(ByteCountFormatter.string(fromByteCount: store.totalBytes, countStyle: .file)) on this Mac."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .confirmationDialog(
      "Remove \(modelToRemove?.label ?? "the model")?",
      isPresented: Binding(get: { modelToRemove != nil }, set: { if !$0 { modelToRemove = nil } }),
      titleVisibility: .visible
    ) {
      if let entry = modelToRemove {
        Button("Remove model", role: .destructive) {
          store.remove(entry)
          modelToRemove = nil
        }
      }
    } message: {
      Text("This Mac can't take that work until the model is downloaded again.")
    }
  }

  private func row(_ entry: AIHelperModel) -> some View {
    let suggested = AIHelperModel.suggestedNames(acceleration: AIHelperTools.acceleration)
      .contains(entry.name)
    return HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(entry.label)
          if suggested {
            Text("Recommended on this Mac")
              .font(.tarven(.caption2, emphasized: true))
              .padding(.horizontal, 6).padding(.vertical, 2)
              .background(Color.accentColor.opacity(0.25), in: Capsule())
          }
        }
        Text(entry.description).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
        if let problem = store.problems[entry.id] {
          Text(problem).font(.tarven(.caption)).foregroundStyle(.orange)
        }
        if let share = store.downloads[entry.id] {
          ProgressView(value: share).frame(maxWidth: 260)
        }
      }
      Spacer(minLength: 12)
      Text(ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file))
        .font(.tarven(.callout).monospacedDigit()).foregroundStyle(.tarvenTextMuted)
      if store.downloads[entry.id] != nil {
        Button("Stop") { store.cancelDownload(entry) }
      } else if store.isInstalled(entry) {
        Button("Remove…", role: .destructive) { modelToRemove = entry }
      } else {
        Button("Download") { store.download(entry) }
          .accessibilityIdentifier("ai-helper-download-\(entry.name)")
      }
    }
  }
}
