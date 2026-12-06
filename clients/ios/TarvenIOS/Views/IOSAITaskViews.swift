import SwiftUI

/// A title menu's Subtitles with AI › Translate Subtitles… or Write Subtitles from Speech…
/// ("ai-tasks-v1"), as the Mac's AITaskStartSheet: for a movie, an episode, a season or a whole
/// series. The work waits its turn on the server and is followed in Settings › AI Subtitles.
struct IOSAITaskStartSheet: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.dismiss) private var dismiss
  @StateObject private var admin = IOSAdministrationModel()
  let target: IOSAITaskTarget
  /// Whether this profile sees Settings › AI Subtitles, where the tasks are followed.
  let canOpenSettings: Bool
  @State private var language = IOSAITaskText.preferredLanguage()
  @State private var source = "en"
  @State private var anySource = false
  @State private var quality = IOSAITaskQuality.fast
  @State private var again = false
  @State private var working = false
  @State private var problem: String?
  @State private var queued: IOSStartAITaskResponse?

  private var canStart: Bool {
    IOSAITaskText.canStart(
      kind: target.kind, anySource: anySource, source: source, language: language)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(target.title).font(.headline)
        }
        if let queued {
          Section {
            Label(IOSAITaskText.queued(queued), systemImage: "checkmark.circle.fill")
              .accessibilityIdentifier("ai-task-queued")
            if canOpenSettings {
              Button("Open AI Subtitles") {
                model.requestedSettingsPage = .aiSubtitles
                dismiss()
              }
              .accessibilityIdentifier("ai-task-open-settings")
            }
          }
        } else {
          if target.kind == .translate {
            Section {
              Toggle("Translate from Any Language", isOn: $anySource)
              if !anySource {
                IOSAITaskLanguagePicker(title: "From", selection: $source)
              }
              IOSAITaskLanguagePicker(title: "Into", selection: $language)
            } footer: {
              Text(
                "Uses the title's own subtitles in that language, full ones before forced or hearing-impaired ones."
              )
            }
            Section {
              IOSAITaskQualityPicker(selection: $quality)
            } footer: {
              Text("Accurate keeps names and forms of address the same, at about half the speed.")
            }
          } else {
            Section {
              IOSAITaskLanguagePicker(title: "Spoken Language", selection: $language)
            }
          }
          Section {
            Toggle("Also Titles That Have These Subtitles", isOn: $again)
          } footer: {
            Text(
              target.isSeries
                ? "Each episode waits its turn. The work pauses while anyone watches."
                : "The work waits its turn and pauses while anyone watches.")
          }
        }
        if let problem {
          Section {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
              .foregroundStyle(.orange)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(IOSDesign.canvas.ignoresSafeArea())
      .navigationTitle(target.kind == .translate ? "Translate Subtitles" : "Subtitles from Speech")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if queued == nil {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { dismiss() }.disabled(working)
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          if working {
            ProgressView().accessibilityLabel("Starting…")
          } else if queued != nil {
            Button("Done") { dismiss() }
          } else {
            Button("Start") { Task { await start() } }
              .disabled(!canStart)
              .accessibilityIdentifier("ai-task-start")
          }
        }
      }
    }
    .tint(.blue)
    .interactiveDismissDisabled(working)
    .task {
      admin.attach(model)
      if target.kind == .translate {
        language = IOSAITaskText.translationTarget(language, from: source)
      }
    }
    .sheet(isPresented: $admin.unlockRequested, onDismiss: cancelUnlock) {
      IOSManagementUnlockSheet(admin: admin, serverName: model.connection?.name ?? "Tarven")
    }
  }

  private func cancelUnlock() { admin.cancelUnlock() }

  private func start() async {
    guard canStart, !working else { return }
    working = true
    defer { working = false }
    let request = IOSAITaskText.startRequest(
      target: target, language: language, anySource: anySource, source: source, again: again,
      quality: quality)
    do {
      queued = try await admin.run { try await $0.startAITask(request) }
      problem = nil
    } catch is CancellationError {
    } catch {
      problem = IOSAdministrationModel.message(error)
    }
  }
}

struct IOSAITaskLanguagePicker: View {
  let title: String
  @Binding var selection: String

  var body: some View {
    Picker(title, selection: $selection) {
      ForEach(IOSSubtitleLanguages.choices, id: \.self) { code in
        Text(IOSSubtitleLanguages.name(code)).tag(code)
      }
    }
  }
}

struct IOSAITaskQualityPicker: View {
  @Binding var selection: IOSAITaskQuality

  var body: some View {
    Picker("Quality", selection: $selection) {
      ForEach(IOSAITaskQuality.allCases, id: \.self) { Text($0.title).tag($0) }
    }
    .pickerStyle(.segmented)
    .accessibilityLabel("Quality")
  }
}

/// Settings › AI Subtitles › Tasks, as on the Mac: what the server or the AI helper is working on,
/// title by title with its progress, Pause All, and for the owner rules for new titles.
struct IOSAITasksSection: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @State private var tasks: IOSAITasksResponse?
  @State private var rules: IOSAITaskRules?
  @State private var message: String?
  @State private var addingRule = false

  var body: some View {
    Section {
      if let tasks {
        LabeledContent {
          Button(tasks.paused ? "Resume" : "Pause All") {
            Task { await setPaused(!tasks.paused) }
          }
          .buttonStyle(.borderless)
          .accessibilityIdentifier("ai-tasks-pause")
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text("Speech: \(IOSAITaskText.worker(tasks.speechWorker))")
            Text("Translation: \(IOSAITaskText.worker(tasks.translationWorker))")
          }
          .font(.caption).foregroundStyle(.secondary)
        }
        if tasks.paused {
          Label(
            "Paused: nothing is worked on until you choose Resume.", systemImage: "pause.circle"
          )
          .foregroundStyle(.orange)
        }
        if tasks.preparing > 0 {
          Label {
            Text(
              tasks.preparing == 1 ? "Looking at 1 title…" : "Looking at \(tasks.preparing) titles…"
            )
          } icon: {
            ProgressView()
          }
          .foregroundStyle(.secondary)
        }
        if tasks.items.isEmpty && tasks.preparing == 0 {
          Text("Nothing to do right now.").foregroundStyle(.secondary)
        }
        ForEach(tasks.items) { row($0) }
        if tasks.items.contains(where: { !$0.isActive }) {
          Button("Clear Finished") { Task { await clearFinished(tasks.items) } }
        }
      } else if let message {
        IOSAdminSectionProblem(message: message) { await load() }
      } else {
        ProgressView().frame(maxWidth: .infinity)
      }
    } header: {
      Text("Tasks")
    } footer: {
      Text(
        "Give a movie, a season or a whole series subtitles from its speech or a translation: open its menu and choose Subtitles with AI. Each title waits its turn here and pauses while anyone watches."
      )
    }
    .task(id: admin.revision) { await keepLoading() }
    if admin.permissions.owner {
      Section {
        ForEach(Array((rules?.rules ?? []).enumerated()), id: \.offset) { index, rule in
          Label(
            IOSAITaskText.rule(rule),
            systemImage: rule.kind == .speech ? "waveform" : "character.book.closed")
        }
        .onDelete { offsets in
          var remaining = rules?.rules ?? []
          remaining.remove(atOffsets: offsets)
          Task { await save(remaining) }
        }
        Button("Add Rule…") { addingRule = true }
          .disabled((rules?.rules.count ?? 0) >= 10)
          .accessibilityIdentifier("ai-tasks-add-rule")
      } header: {
        Text("For New Titles")
      } footer: {
        Text(
          "Rules give movies and episodes that arrive from now on their subtitles by themselves. Swipe a rule to remove it."
        )
      }
      .task { await loadRules() }
      .sheet(isPresented: $addingRule) {
        IOSAITaskRuleSheet { rule in
          Task { await save((rules?.rules ?? []) + [rule]) }
        }
      }
    }
  }

  private func row(_ item: IOSAITaskItem) -> some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: IOSAITaskText.symbol(item))
        .foregroundStyle(item.state == "failed" ? Color.orange : Color.secondary)
        .frame(width: 22)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(item.title).lineLimit(2)
        Text("\(IOSAITaskText.what(item)) · \(IOSAITaskText.state(item))")
          .font(.caption).foregroundStyle(.secondary)
        if item.state == "working" || item.state == "saving" {
          ProgressView(value: min(max(item.progress, 0), 1)).progressViewStyle(.linear)
        }
        if let detail = IOSAITaskText.detail(item) {
          Text(detail).font(.caption)
            .foregroundStyle(item.state == "failed" ? Color.orange : .secondary)
            .lineLimit(3)
        }
      }
      Spacer(minLength: 8)
      Button {
        Task { await cancel(item) }
      } label: {
        Image(systemName: item.isActive ? "xmark.circle.fill" : "minus.circle")
          .frame(minWidth: 44, minHeight: 44)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(item.isActive ? "Stop \(item.title)" : "Remove \(item.title)")
    }
  }

  private func keepLoading() async {
    await load()
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(tasks?.refreshSeconds ?? 15))
      if Task.isCancelled { return }
      await load()
    }
  }

  private func load() async {
    do {
      tasks = try await admin.run { try await $0.aiTasks() }
      message = nil
    } catch is CancellationError {
    } catch {
      message = IOSAdministrationModel.message(error)
    }
  }

  private func loadRules() async {
    rules = try? await admin.run { try await $0.aiTaskRules() }
  }

  private func setPaused(_ paused: Bool) async {
    let answer = await admin.value { try await $0.setAITasksPaused(paused) }
    if let answer { tasks = answer }
  }

  private func save(_ list: [IOSAITaskRule]) async {
    let answer = await admin.value { try await $0.saveAITaskRules(IOSAITaskRules(rules: list)) }
    if let answer { rules = answer }
  }

  private func cancel(_ item: IOSAITaskItem) async {
    await admin.perform { try await $0.cancelAITask(mediaId: item.mediaId, kind: item.kind) }
    await load()
  }

  private func clearFinished(_ items: [IOSAITaskItem]) async {
    let finished = items.filter { !$0.isActive }
    await admin.perform { client in
      for item in finished {
        try? await client.cancelAITask(mediaId: item.mediaId, kind: item.kind)
      }
    }
    await load()
  }
}

/// Adds a rule: what to do for new titles, in which language, for movies, episodes or both.
struct IOSAITaskRuleSheet: View {
  @Environment(\.dismiss) private var dismiss
  let onAdd: (IOSAITaskRule) -> Void
  @State private var kind = IOSAITaskKind.translate
  @State private var language = IOSAITaskText.preferredLanguage()
  @State private var source = "en"
  @State private var quality = IOSAITaskQuality.fast
  @State private var movies = true
  @State private var episodes = true

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Do", selection: $kind) {
            Text("Translate Subtitles").tag(IOSAITaskKind.translate)
            Text("Write Subtitles from Speech").tag(IOSAITaskKind.speech)
          }
          if kind == .translate {
            IOSAITaskLanguagePicker(title: "From", selection: $source)
            IOSAITaskLanguagePicker(title: "Into", selection: $language)
          } else {
            IOSAITaskLanguagePicker(title: "Spoken Language", selection: $language)
          }
        }
        if kind == .translate {
          Section {
            IOSAITaskQualityPicker(selection: $quality)
          } footer: {
            Text("Accurate keeps names and forms of address the same, at about half the speed.")
          }
        }
        Section {
          Toggle("New Movies", isOn: $movies)
          Toggle("New Episodes", isOn: $episodes)
        } footer: {
          Text("Titles that have subtitles in that language already are left out.")
        }
      }
      .scrollContentBackground(.hidden)
      .background(IOSDesign.canvas.ignoresSafeArea())
      .navigationTitle("Add Rule")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add Rule") {
            onAdd(
              IOSAITaskRule(
                kind: kind, language: language,
                sourceLanguage: kind == .translate ? source : nil, movies: movies,
                episodes: episodes, quality: kind == .translate ? quality : .fast))
            dismiss()
          }
          .disabled((!movies && !episodes) || (kind == .translate && source == language))
        }
      }
      .onChange(of: kind, initial: true) { _, kind in
        if kind == .translate {
          language = IOSAITaskText.translationTarget(language, from: source)
        }
      }
    }
    .tint(.blue)
  }
}
