import SwiftUI

/// What the server runs on ("server-hardware-v1"), and the server's hint when it is slow for AI.
struct IOSAdminHardwareSection: View {
  let hardware: IOSServerHardware?
  let advice: String?

  var body: some View {
    if hardware != nil || advice != nil {
      Section {
        if let hardware {
          LabeledContent("Runs on") {
            Text(hardware.summary).multilineTextAlignment(.trailing)
          }
        }
        if let advice {
          Label(advice, tarvenIcon: "lightbulb")
            .font(IOSType.caption)
            .fixedSize(horizontal: false, vertical: true)
        }
      } header: {
        Text("This server")
      }
    }
  }
}

/// A model to download, with how well it suits the server: "Recommended here", the time per
/// episode, or a warning when it needs more memory than the server has.
struct IOSAdminModelChoiceLabel: View {
  let choice: IOSSpeechModelChoice

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Text("Download \(choice.label), \(IOSAdminText.bytes(choice.bytes))")
        if choice.modelFit == .recommended {
          TarvenIcon("star.fill", size: 13).foregroundStyle(.tarvenAccentText)
            .accessibilityHidden(true)
        }
      }
      Text(choice.description).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
      if let summary = choice.fitSummary {
        Label(
          summary,
          tarvenIcon: choice.modelFit == .tooBig ? "exclamationmark.triangle.fill" : "speedometer"
        )
        .font(IOSType.caption)
        .foregroundStyle(
          choice.modelFit == .tooBig
            ? AnyShapeStyle(.tarvenWarningText) : AnyShapeStyle(.tarvenTextMuted))
      }
    }
  }
}

/// A link to Where AI Runs from the speech recognition and translation pages.
struct IOSAdminAIPlaceLink: View {
  @EnvironmentObject private var model: IOSAppModel

  var body: some View {
    if model.capabilities?.supportsAIHelper == true {
      Section {
        NavigationLink {
          IOSAdminAIPlaceView()
        } label: {
          IOSAdminToggleLabel(
            "Where AI runs",
            "This server, or a Mac or Linux PC with Tarven, which is often much faster.")
        }
      }
    }
  }
}

/// Settings › Server › Where AI Runs, for the owner ("ai-helper-v1"): speech recognition and
/// translation on the server itself, or on a Mac or Linux PC with Tarven that fetches the work.
/// This iPhone or iPad only chooses; it never runs a model itself.
struct IOSAdminAIPlaceView: View {
  var body: some View {
    IOSAdminLoader {
      try await $0.aiPlaces()
    } content: { places, reload in
      IOSAdminAIPlaceForm(loaded: places, reload: reload)
    }
    .navigationTitle("Where AI runs")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminAIPlaceForm: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  let loaded: IOSAIPlaceSettings
  let reload: @MainActor @Sendable () async -> Void
  @State private var saved: IOSAIPlaceSettings?
  @State private var draft: IOSAIPlaceSettings?
  @State private var working = false
  @State private var message: String?

  private var current: IOSAIPlaceSettings { draft ?? loaded }
  private var changed: Bool { current.update != (saved ?? loaded).update }

  var body: some View {
    Form {
      Section {
        Picker("Speech recognition", selection: binding(\.speechPlace)) {
          ForEach(IOSAIPlace.allCases) { Text($0.label).tag($0) }
        }
        .accessibilityIdentifier("admin-ai-speech-place")
        Picker("Translation", selection: binding(\.translationPlace)) {
          ForEach(IOSAIPlace.allCases) { Text($0.label).tag($0) }
        }
        .accessibilityIdentifier("admin-ai-translation-place")
      } footer: {
        Text(
          "A Mac or Linux PC with Tarven is often much faster. It fetches the work while Tarven is open there and AI helper is on in its Settings › AI subtitles; text and sound stay in memory."
        )
      }
      if current.usesHelper {
        Section {
          Picker("Computer", selection: binding(\.helperDeviceId)) {
            Text("Any that is on").tag(UUID?.none)
            ForEach(current.helpers) { helper in
              Text(helper.name).tag(UUID?.some(helper.deviceId))
            }
            if let missing = current.missingHelper {
              Text("A computer that isn't there now").tag(UUID?.some(missing))
            }
          }
          .accessibilityIdentifier("admin-ai-helper")
          Toggle(
            "If the computer is away for a day, the server does it",
            isOn: binding(\.serverFallback)
          )
          .accessibilityIdentifier("admin-ai-fallback")
        } footer: {
          Text(
            "Until then, work waits for the computer. The server can only take over when it has its own model."
          )
        }
      }
      Section {
        if current.helpers.isEmpty {
          Text(
            "None yet. Open Tarven on a Mac or Linux PC, connect it as the owner and turn on AI helper in its Settings › AI subtitles."
          )
          .foregroundStyle(.tarvenTextMuted)
        }
        ForEach(current.helpers) { helper in
          HStack(spacing: 10) {
            Circle().fill(
              helper.online
                ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenTextMuted.opacity(0.5))
            )
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
              Text(helper.name)
              Text(helper.summary).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
            }
          }
          .accessibilityElement(children: .combine)
        }
      } header: {
        Text("Mac and Linux PCs that offered to help")
      }
      Section {
        Button(working ? "Saving…" : "Save") { save() }
          .disabled(!changed || working)
          .accessibilityIdentifier("admin-ai-save")
      } footer: {
        if let message {
          Text(message).foregroundStyle(.tarvenWarningText)
        } else {
          Text(changed ? "Not saved yet." : "Saved on the server.")
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
    // The helpers' online state changes by itself; unsaved choices stay while it refreshes.
    .adminPolling(every: 15, while: true, reload: reload)
    .onChange(of: loaded) { _, fresh in
      draft = draft?.keepingChoices(over: fresh, saved: saved) ?? fresh
      saved = fresh
    }
    .onAppear {
      if saved == nil { saved = loaded }
    }
  }

  private func binding<Value>(_ path: WritableKeyPath<IOSAIPlaceSettings, Value>) -> Binding<Value>
  {
    Binding(
      get: { current[keyPath: path] },
      set: { value in
        var changed = current
        changed[keyPath: path] = value
        draft = changed
      })
  }

  private func save() {
    let request = current.update
    working = true
    message = nil
    Task {
      defer { working = false }
      do {
        let stored = try await admin.run { try await $0.saveAIPlaces(request) }
        saved = stored
        draft = stored
      } catch is CancellationError {
      } catch {
        message = IOSAdministrationModel.message(error)
      }
    }
  }
}
