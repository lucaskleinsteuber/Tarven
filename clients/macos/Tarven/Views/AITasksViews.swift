import SwiftUI

/// Settings › AI Subtitles › Tasks (owner, 30.11.2026: "I want to give it tasks, with a progress
/// bar"): what the server or the AI helper is working on, title by title with its progress, what
/// was left out and why, and rules that give new titles subtitles by themselves. Tasks are given
/// from a title's menu (Subtitles with AI) or here with Add Rule.
struct AITasksSection: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var tasks: AITasksResponse?
  @State private var rules: AITaskRules?
  @State private var message: String?
  @State private var addingRule = false
  @State private var working = false
  @State private var busyTaskKeys: Set<String> = []

  private var isOwner: Bool { model.profile?.user?.role == .owner }

  var body: some View {
    TarvenSettingsSection(
      "Tasks", symbol: "list.bullet.rectangle",
      description:
        "Give a movie, a season or a whole series subtitles from its speech or a translation: right-click it and choose Subtitles with AI. Each title waits its turn here and pauses while anyone watches."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if let tasks {
          HStack {
            workers(tasks)
            Spacer()
            Button(
              tasks.paused ? "Resume" : "Pause all",
              systemImage: tasks.paused ? "play.fill" : "pause.fill"
            ) {
              Task { await setPaused(!tasks.paused) }
            }
            .disabled(working)
            .accessibilityIdentifier("ai-tasks-pause")
          }
          if tasks.paused {
            Label(
              "Paused: nothing is worked on until you choose Resume.", systemImage: "pause.circle"
            )
            .font(.tarven(.callout)).foregroundStyle(.orange)
          }
          if tasks.preparing > 0 {
            HStack(spacing: 8) {
              ProgressView().controlSize(.small)
              Text(
                tasks.preparing == 1
                  ? "Looking at 1 title…" : "Looking at \(tasks.preparing) titles…"
              )
              .foregroundStyle(.tarvenTextMuted)
            }
          }
          if tasks.items.isEmpty && tasks.preparing == 0 {
            Text("Nothing to do right now.").foregroundStyle(.tarvenTextMuted)
          } else {
            list(tasks.items)
          }
        } else if message == nil {
          TarvenDelayedProgress(controlSize: .small)
        }
        if let message {
          ErrorBanner(message: message, retry: { Task { await load() } }, inline: true)
        }
        if isOwner {
          Divider()
          rulesView
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: model.administrationGeneration) { await keepLoading() }
    .sheet(isPresented: $addingRule) {
      AITaskRuleSheet { rule in
        await save((rules?.rules ?? []) + [rule])
      }
    }
  }

  private func workers(_ tasks: AITasksResponse) -> some View {
    HStack(spacing: 18) {
      Label("Speech: \(AITaskText.worker(tasks.speechWorker))", systemImage: "waveform")
      Label(
        "Translation: \(AITaskText.worker(tasks.translationWorker))",
        systemImage: "character.book.closed")
    }
    .font(.tarven(.caption))
    .foregroundStyle(.tarvenTextMuted)
  }

  private func list(_ items: [AITaskItem]) -> some View {
    VStack(spacing: 0) {
      HStack {
        Spacer()
        if items.contains(where: { !$0.isActive }) {
          Button("Clear finished") { Task { await clearFinished(items) } }
            .controlSize(.small)
            .disabled(working)
        }
      }
      ForEach(items) { item in
        row(item)
        if item.id != items.last?.id { Divider() }
      }
    }
  }

  private func row(_ item: AITaskItem) -> some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: AITaskText.symbol(item))
        .foregroundStyle(AITaskText.isProblem(item) ? Color.orange : Color.secondary)
        .frame(width: 20)
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(item.title).lineLimit(1).truncationMode(.middle)
          Text(AITaskText.what(item)).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .fixedSize()
        }
        if item.state == "working" || item.state == "saving" {
          ProgressView(value: min(max(item.progress, 0), 1))
            .progressViewStyle(.linear)
        }
        if let detail = AITaskText.detail(item) {
          Text(detail).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).lineLimit(2)
        }
      }
      Spacer(minLength: 8)
      Text(AITaskText.state(item)).font(.tarven(.caption, emphasized: true)).fixedSize()
      let busy = busyTaskKeys.contains(item.id)
      Button {
        Task { await cancel(item) }
      } label: {
        Image(systemName: item.isActive ? "xmark.circle.fill" : "minus.circle")
      }
      .buttonStyle(.borderless)
      .disabled(busy || working)
      .help(item.isActive ? "Stop" : "Remove from the list")
      .accessibilityLabel(item.isActive ? "Stop \(item.title)" : "Remove \(item.title)")
    }
    .padding(.vertical, 8)
  }

  @ViewBuilder private var rulesView: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("For new titles").font(.tarven(.headline))
          Text(
            "Rules give movies and episodes that arrive from now on their subtitles by themselves."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
        Spacer()
        Button("Add rule…") { addingRule = true }
          .disabled(working || (rules?.rules.count ?? 0) >= 10)
      }
      ForEach(Array((rules?.rules ?? []).enumerated()), id: \.offset) { _, rule in
        HStack {
          Image(systemName: rule.kind == .speech ? "waveform" : "character.book.closed")
            .foregroundStyle(.tarvenTextMuted)
          Text(AITaskText.rule(rule))
          Spacer()
          Button {
            var remaining = rules?.rules ?? []
            if let match = remaining.firstIndex(of: rule) {
              remaining.remove(at: match)
              Task { _ = await save(remaining) }
            }
          } label: {
            Image(systemName: "minus.circle")
          }
          .buttonStyle(.borderless)
          .disabled(working)
          .accessibilityLabel("Remove this rule")
        }
      }
    }
  }

  private func keepLoading() async {
    await load()
    if isOwner { await loadRules() }
    while !Task.isCancelled {
      // Quicker while something is being worked on, so the bar moves.
      let busy = tasks.map { $0.preparing > 0 || $0.items.contains(where: \.isActive) } ?? false
      try? await Task.sleep(for: .seconds(busy ? 2 : 15))
      if Task.isCancelled { return }
      await load()
    }
  }

  private func load() async {
    do {
      tasks = try await client.aiTasks()
      message = nil
    } catch is CancellationError {
    } catch {
      message = error.localizedDescription
    }
  }

  private func setPaused(_ paused: Bool) async {
    guard !working else { return }
    working = true
    defer { working = false }
    do {
      tasks = try await client.setAITasksPaused(paused)
      message = nil
    } catch {
      message = error.localizedDescription
    }
  }

  private func loadRules() async {
    do {
      rules = try await client.aiTaskRules()
    } catch is CancellationError {
    } catch {
      message = error.localizedDescription
    }
  }

  @discardableResult
  private func save(_ list: [AITaskRule]) async -> String? {
    guard !working else { return nil }
    working = true
    defer { working = false }
    do {
      rules = try await client.saveAITaskRules(AITaskRules(rules: list))
      message = nil
      return nil
    } catch {
      message = error.localizedDescription
      return error.localizedDescription
    }
  }

  private func cancel(_ item: AITaskItem) async {
    guard busyTaskKeys.insert(item.id).inserted else { return }
    defer { busyTaskKeys.remove(item.id) }
    do {
      try await client.cancelAITask(mediaId: item.mediaId, kind: item.kind)
      await load()
    } catch {
      message = error.localizedDescription
    }
  }

  private func clearFinished(_ items: [AITaskItem]) async {
    guard !working else { return }
    working = true
    defer { working = false }
    var firstError: String?
    for item in items where !item.isActive {
      do {
        try await client.cancelAITask(mediaId: item.mediaId, kind: item.kind)
      } catch {
        if firstError == nil { firstError = error.localizedDescription }
      }
    }
    await load()
    if let firstError { message = firstError }
  }
}

/// Adds a rule: what to do for new titles, in which language, for movies, episodes or both.
struct AITaskRuleSheet: View {
  @Environment(\.dismiss) private var dismiss
  let onAdd: (AITaskRule) async -> String?
  @State private var kind = AITaskKind.translate
  @State private var language = AITaskText.preferredLanguage
  @State private var source = "en"
  @State private var quality = TranslationQuality.fast
  @State private var movies = true
  @State private var episodes = true
  @State private var saving = false
  @State private var problem: String?

  var body: some View {
    TarvenSheet(
      title: "Add rule",
      subtitle: "Subtitles for movies and episodes that arrive from now on.",
      symbol: "wand.and.stars",
      errorMessage: problem,
      primary: TarvenSheetAction(
        title: "Add rule", busyTitle: "Adding…", isBusy: saving,
        isDisabled: (!movies && !episodes) || (kind == .translate && source == language),
        action: {
          let rule = AITaskRule(
            kind: kind, language: language, sourceLanguage: kind == .translate ? source : nil,
            movies: movies, episodes: episodes, quality: quality)
          saving = true
          problem = nil
          Task {
            defer { saving = false }
            if let error = await onAdd(rule) {
              problem = error
            } else {
              dismiss()
            }
          }
        }),
      onCancel: { dismiss() }
    ) {
      Form {
        Picker("Do", selection: $kind) {
          Text("Translate subtitles").tag(AITaskKind.translate)
          Text("Write subtitles from speech").tag(AITaskKind.speech)
        }
        if kind == .translate {
          AITaskLanguagePicker(title: "From", selection: $source)
          AITaskLanguagePicker(title: "Into", selection: $language)
          AITaskQualityPicker(selection: $quality)
        } else {
          AITaskLanguagePicker(title: "Spoken language", selection: $language)
        }
        Toggle("New movies", isOn: $movies)
        Toggle("New episodes", isOn: $episodes)
        Text("Titles that have subtitles in that language already are left out.")
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      }
      .formStyle(.grouped)
      .onChange(of: kind, initial: true) { _, kind in
        if kind == .translate { language = AITaskText.translationTarget(language, from: source) }
      }
    }
    .tarvenSheetFrame(minWidth: 440, idealWidth: 480, minHeight: 400, idealHeight: 470)
  }
}

struct AITaskQualityPicker: View {
  @Binding var selection: TranslationQuality

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Picker("Quality", selection: $selection) {
        ForEach(TranslationQuality.allCases, id: \.self) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      Text("Accurate keeps names and forms of address the same, at about half the speed.")
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
    }
  }
}

struct AITaskLanguagePicker: View {
  let title: String
  @Binding var selection: String

  var body: some View {
    Picker(title, selection: $selection) {
      ForEach(SubtitleLanguages.choices, id: \.self) { code in
        Text(SubtitleLanguages.name(code)).tag(code)
      }
    }
  }
}

/// Words and symbols of the task list.
enum AITaskText {
  /// The language most people here want: this Mac's, if Tarven offers it, else English.
  static var preferredLanguage: String {
    let code = Locale.current.language.languageCode?.identifier ?? "en"
    return SubtitleLanguages.choices.contains(code) ? code : "en"
  }

  /// A translation's "Into" when this Mac's language is the "From" one (English into English
  /// would refuse to start): the first other language Tarven offers.
  static func translationTarget(_ preferred: String, from source: String) -> String {
    preferred != source ? preferred : SubtitleLanguages.choices.first { $0 != source } ?? preferred
  }

  static func worker(_ value: String) -> String { value == "server" ? "This server" : value }

  static func what(_ item: AITaskItem) -> String {
    let language = SubtitleLanguages.name(item.language)
    return item.kind == .speech ? "Speech → \(language)" : "Translate → \(language)"
  }

  static func state(_ item: AITaskItem) -> String {
    switch item.state {
    case "waiting": item.pausedBecause != nil ? "Paused" : "Waiting"
    case "working":
      item.pausedBecause != nil
        ? "Paused" : "\(Int((min(max(item.progress, 0), 1) * 100).rounded())) %"
    case "saving": "Saving"
    case "done": "Done"
    case "inSync": "Already fits"
    case "failed": "Failed"
    case "cancelled": "Stopped"
    case "skipped": "Left out"
    default: item.state.capitalized
    }
  }

  static func detail(_ item: AITaskItem) -> String? {
    if item.isActive, item.pausedBecause == "owner" { return "Waits until you choose Resume." }
    if item.isActive, item.pausedBecause == "playback" || item.pausedForPlayback {
      return "Waits while someone watches."
    }
    return item.message
  }

  static func symbol(_ item: AITaskItem) -> String {
    switch item.state {
    case "working", "saving": item.kind == .speech ? "waveform" : "character.book.closed"
    case "waiting": "clock"
    case "done", "inSync": "checkmark.circle.fill"
    case "failed": "exclamationmark.triangle.fill"
    case "skipped": "arrow.uturn.right.circle"
    default: "xmark.circle"
    }
  }

  static func isProblem(_ item: AITaskItem) -> Bool { item.state == "failed" }

  static func rule(_ rule: AITaskRule) -> String {
    let titles =
      rule.movies && rule.episodes
      ? "new movies and episodes" : rule.movies ? "new movies" : "new episodes"
    let language = SubtitleLanguages.name(rule.language)
    if rule.kind == .speech {
      return "Write \(language) subtitles from speech for \(titles)"
    }
    let source = rule.sourceLanguage.map(SubtitleLanguages.name) ?? "other"
    let careful = rule.quality == .accurate ? ", accurately" : ""
    return "Translate \(source) subtitles into \(language) for \(titles)\(careful)"
  }
}

/// What Subtitles with AI was chosen for: a movie, an episode, a season or a whole series.
struct AITaskTarget: Identifiable, Equatable, Sendable {
  var id: String { "\(mediaId.uuidString)-\(seasonNumber ?? -1)-\(kind.rawValue)" }
  let mediaId: UUID
  let title: String
  let seasonNumber: Int?
  let isSeries: Bool
  let kind: AITaskKind
}

/// Subtitles with AI › Translate Subtitles… or Write Subtitles from Speech…: the languages, and
/// whether titles that have subtitles in the language already are done again.
struct AITaskStartSheet: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  let target: AITaskTarget
  @State private var language = AITaskText.preferredLanguage
  @State private var source = "en"
  @State private var anySource = false
  @State private var quality = TranslationQuality.fast
  @State private var again = false
  @State private var working = false
  @State private var problem: String?
  @State private var queued: Int?

  var body: some View {
    TarvenSheet(
      title: target.kind == .translate ? "Translate subtitles" : "Subtitles from speech",
      subtitle: target.title,
      symbol: target.kind == .translate ? "character.book.closed" : "waveform",
      errorMessage: problem,
      primary: queued == nil
        ? TarvenSheetAction(
          title: "Start", busyTitle: "Starting…", isBusy: working,
          isDisabled: target.kind == .translate && !anySource && source == language,
          action: { Task { await start() } }) : nil,
      cancelTitle: queued == nil ? "Cancel" : "Done",
      onCancel: { dismiss() }
    ) {
      Form {
        if let queued {
          Label(
            queued == 1
              ? "Queued. Follow it in Settings › AI Subtitles."
              : "\(queued) titles queued. Follow them in Settings › AI Subtitles.",
            systemImage: "checkmark.circle.fill")
          Button("Open AI subtitles") {
            dismiss()
            model.openSettings(.aiSubtitles)
          }
        } else {
          if target.kind == .translate {
            Toggle("Translate from any language", isOn: $anySource)
            if !anySource {
              AITaskLanguagePicker(title: "From", selection: $source)
            }
            AITaskLanguagePicker(title: "Into", selection: $language)
            AITaskQualityPicker(selection: $quality)
            Text(
              "Uses the title's own subtitles in that language, full ones before forced or hearing-impaired ones."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          } else {
            AITaskLanguagePicker(title: "Spoken language", selection: $language)
          }
          Toggle("Also titles that have these subtitles", isOn: $again)
          Text(
            target.isSeries
              ? "Each episode waits its turn. The work pauses while anyone watches."
              : "The work waits its turn and pauses while anyone watches."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
      }
      .formStyle(.grouped)
    }
    .onAppear {
      if target.kind == .translate {
        language = AITaskText.translationTarget(language, from: source)
      }
    }
    .tarvenSheetFrame(minWidth: 460, idealWidth: 500, minHeight: 380, idealHeight: 450)
  }

  private func start() async {
    guard let client = model.profileClient() else { return }
    working = true
    defer { working = false }
    do {
      let answer = try await client.startAITask(
        StartAITaskRequest(
          mediaId: target.mediaId, kind: target.kind, language: language,
          seasonNumber: target.seasonNumber,
          sourceLanguage: target.kind == .translate && !anySource ? source : nil,
          includeTitlesWithSubtitles: again, quality: quality))
      queued = answer.queued
      problem = nil
    } catch {
      problem = error.localizedDescription
    }
  }
}
