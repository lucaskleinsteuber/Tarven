import SwiftUI

/// Server settings: the file watch, whether it runs, how thoroughly and how far it is.
struct ServerFileWatchEditor: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var stored: FileCheckSettings?
  @State private var working = false
  @State private var refreshRound = 0
  @State private var message: String?
  @State private var loadError: String?

  private static let description =
    "The server reads every file in the background, only while nobody watches, and alerts you in Needs attention and Library when a file is damaged, unreadable or changed on its own. Files are only read, never modified."

  var body: some View {
    Group {
      if let stored {
        TarvenSettingsSection(
          "File watch", symbol: "checkmark.shield", description: Self.description
        ) {
          VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
              Toggle(
                "Watch files",
                isOn: Binding(get: { stored.enabled }, set: { save(.init(enabled: $0)) })
              )
              .accessibilityIdentifier("server-file-watch-enabled")
              Text("Off until you turn it on. The first round reads the whole library once.")
                .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
              Picker(
                "How thoroughly",
                selection: Binding(
                  get: { FileCheckDepth(rawValue: stored.depth) ?? .container },
                  set: { save(.init(enabled: stored.enabled, depth: $0.rawValue)) })
              ) {
                ForEach(FileCheckDepth.allCases) { depth in
                  Text(depth.title).tag(depth)
                    .selectionDisabled(!stored.canInspect && depth != .read)
                }
              }
              .pickerStyle(.menu)
              .fixedSize()
              .accessibilityIdentifier("server-file-watch-depth")
              Text(
                (FileCheckDepth(rawValue: stored.depth)?.detail ?? "")
                  + (stored.canInspect
                    ? "" : " This server has no FFmpeg, so it can only read every byte.")
              )
              .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 2) {
              Picker(
                "Read again",
                selection: Binding(
                  get: { stored.recheckDays },
                  set: { save(.init(enabled: stored.enabled, recheckDays: $0)) })
              ) {
                ForEach(FileWatchText.recheckChoices, id: \.days) { choice in
                  Text(choice.title).tag(choice.days)
                }
              }
              .pickerStyle(.menu)
              .fixedSize()
              .accessibilityIdentifier("server-file-watch-recheck")
              Text(
                "Reads every file again in this rhythm and compares it with the first time, to find bit rot."
              )
              .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            }
            VStack(alignment: .leading, spacing: 6) {
              if stored.enabled && stored.totalCount > 0 {
                ProgressView(value: stored.progress)
                  .accessibilityIdentifier("server-file-watch-progress")
              }
              Text(FileWatchText.status(stored))
                .font(.tarven(.caption).monospacedDigit()).foregroundStyle(.tarvenTextMuted)
                .accessibilityIdentifier("server-file-watch-status")
              if let current = FileWatchText.current(stored) {
                Label(current, tarvenIcon: "doc.text.magnifyingglass")
                  .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              }
            }
            if working { ProgressView().controlSize(.small) }
            if let message = message ?? loadError { ErrorBanner(message: message, inline: true) }
          }
          .frame(maxWidth: .infinity, alignment: .leading).disabled(working)
        }
        .accessibilityIdentifier("server-file-watch")
      } else if let loadError {
        TarvenSettingsSection("File watch", symbol: "checkmark.shield") {
          ErrorBanner(
            message: loadError, retry: { refreshRound += 1 }, retryDisabled: working, inline: true)
        }
      }
    }
    .task(id: "\(model.administrationGeneration)-\(refreshRound)") { await refreshWhileWorking() }
  }

  /// Loads now, then follows the progress every few seconds while files are still waiting.
  private func refreshWhileWorking() async {
    await load()
    while !Task.isCancelled, let current = stored, current.enabled,
      current.pendingCount > 0 || current.running
    {
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled else { return }
      await load()
    }
  }

  private func load() async {
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    do {
      stored = try await model.currentAdministration {
        try await scope.request { try await client.serverFileChecks() }
      }
      loadError = nil
    } catch let failure as APIClientError where failure.httpStatus == 404 {
      // A server before 2.19.0 has no file watch.
      stored = nil
      loadError = nil
    } catch {
      loadError = scope.message(for: error)
    }
  }

  private func save(_ request: UpdateFileCheckSettingsRequest) {
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    working = true
    message = nil
    Task {
      defer { working = false }
      do {
        stored = try await model.currentAdministration {
          try await scope.request { try await client.saveServerFileChecks(request) }
        }
        refreshRound += 1
      } catch {
        message = scope.message(for: error)
      }
    }
  }
}

/// Settings › Library › File problems: the files the file watch found a problem in.
struct FileProblemsSection: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @State private var showsSetAside = false
  @State private var problems: [FileProblemSummary] = []
  @State private var loaded = false
  @State private var loading = false
  @State private var error: String?
  @State private var notice: String?

  var body: some View {
    TarvenSettingsSection(
      "File problems",
      symbol: "checkmark.shield",
      description:
        "Files the file watch found a problem in. Play a title to check it, replace a damaged file from a backup or new copy, then choose Examine again. Tarven never changes files."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        Picker("Show", selection: $showsSetAside) {
          Text("Open problems").tag(false)
          Text("Set aside").tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .labelsHidden()
        if let error {
          ErrorBanner(
            message: error, retry: { Task { await load() } }, retryDisabled: loading, inline: true)
        }
        if let notice {
          Text(notice)
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        if problems.isEmpty && error != nil {
          EmptyView()
        } else if (loading || !loaded) && problems.isEmpty {
          TarvenDelayedProgress(controlSize: .small)
            .accessibilityLabel("Loading file problems")
        } else if problems.isEmpty {
          Text(
            showsSetAside
              ? "Nothing set aside."
              : "No examined file has a problem. Turn on File watch above to examine your files."
          )
          .font(.tarven(.callout))
          .foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
        } else {
          ForEach(problems) { problem in row(problem) }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: "\(model.administrationGeneration)-\(showsSetAside)") { await load() }
    .accessibilityIdentifier("library-health-file-problems")
  }

  private func row(_ problem: FileProblemSummary) -> some View {
    HStack(alignment: .top, spacing: 12) {
      TarvenIcon(FileWatchText.problemSymbol(problem.state))
        .foregroundStyle(problem.state == "notice" ? Color.secondary : Color.orange)
        .frame(width: 22)
      VStack(alignment: .leading, spacing: 3) {
        Text("\(problem.title), \(FileWatchText.problemTitle(problem.state))")
          .font(.tarven(.body, emphasized: true))
          .fixedSize(horizontal: false, vertical: true)
        Text(problem.fileName)
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
        if let detail = problem.detail {
          Text(detail)
            .font(.tarven(.caption))
            .fixedSize(horizontal: false, vertical: true)
        }
        let facts = FileWatchText.facts(problem)
        if !facts.isEmpty {
          Text(facts)
            .font(.tarven(.caption).monospacedDigit())
            .foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 6) {
        Button("Examine again") {
          act(done: "The file is examined again in the background.") {
            try await $0.recheckFile(mediaId: problem.mediaId)
          }
        }
        .help("Reads the file again from the start and keeps it as the new reference")
        Button(showsSetAside ? "Bring back" : "Set aside") {
          let ignored = !showsSetAside
          act(done: nil) {
            try await $0.setFileProblemIgnored(mediaId: problem.mediaId, ignored: ignored)
          }
        }
        .help(
          showsSetAside
            ? "Shows the problem with the open ones again"
            : "Keeps the problem out of the count, for a file you know about")
      }
      .controlSize(.small)
      .disabled(loading)
    }
    .padding(12)
    .background(
      TarvenDesign.surface,
      in: RoundedRectangle(cornerRadius: corners.control, style: .continuous))
  }

  private func load() async {
    guard let profile = model.profile else { return }
    loading = true
    defer { loading = false }
    do {
      problems = try await APIClient(profile: profile).fileProblems(ignored: showsSetAside)
      error = nil
      loaded = true
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func act(done: String?, _ work: @escaping @Sendable (APIClient) async throws -> Void) {
    guard let profile = model.profile, !loading else { return }
    loading = true
    Task {
      defer { loading = false }
      do {
        try await work(APIClient(profile: profile))
        notice = done
        await load()
      } catch {
        self.error = error.localizedDescription
      }
    }
  }
}

/// Settings › Library › Drives: what the drives holding storage locations report about themselves.
struct DrivesSection: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @State private var answer: DriveHealthResponse?
  @State private var loading = false
  @State private var error: String?

  var body: some View {
    TarvenSettingsSection(
      "Drives",
      symbol: "externaldrive",
      description:
        "How the drives holding your storage locations are doing, as they report it themselves (SMART). Many USB enclosures and network shares don't report this."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        if let error {
          ErrorBanner(
            message: error, retry: { Task { await load(refresh: false) } }, retryDisabled: loading,
            inline: true)
        }
        if let answer {
          if answer.drives.isEmpty {
            Text("Add a storage location above to see its drive here.")
              .font(.tarven(.callout))
              .foregroundStyle(.tarvenTextMuted)
          }
          ForEach(answer.drives) { drive in row(drive) }
          HStack {
            if let at = answer.checkedAt.flatMap(ServerDate.parse) {
              Text("Checked \(at.formatted(date: .abbreviated, time: .shortened))")
                .font(.tarven(.caption))
                .foregroundStyle(.tarvenTextMuted)
            }
            Spacer()
            Button("Check again") { Task { await load(refresh: true) } }.disabled(loading)
          }
        } else if error == nil {
          TarvenDelayedProgress(controlSize: .small)
            .accessibilityLabel("Checking drives")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: model.administrationGeneration) { await load(refresh: false) }
    .accessibilityIdentifier("library-health-drives")
  }

  private func row(_ drive: DriveHealthSummary) -> some View {
    HStack(alignment: .top, spacing: 12) {
      TarvenIcon(
        drive.state == "failing" || drive.state == "warning"
          ? "externaldrive.badge.exclamationmark" : "externaldrive"
      )
      .foregroundStyle(
        drive.state == "failing"
          ? Color.red : drive.state == "warning" ? Color.orange : Color.secondary
      )
      .frame(width: 22)
      VStack(alignment: .leading, spacing: 3) {
        Text("\(drive.name), \(FileWatchText.driveTitle(drive.state))")
          .font(.tarven(.body, emphasized: true))
          .fixedSize(horizontal: false, vertical: true)
        if !drive.libraries.isEmpty {
          Text(drive.libraries.joined(separator: ", "))
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let detail = drive.detail {
          Text(detail)
            .font(.tarven(.caption))
            .foregroundStyle(drive.state == "failing" ? Color.red : Color.primary)
            .fixedSize(horizontal: false, vertical: true)
        }
        let facts = FileWatchText.driveFacts(drive)
        if !facts.isEmpty {
          Text(facts)
            .font(.tarven(.caption).monospacedDigit())
            .foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(12)
    .background(
      TarvenDesign.surface,
      in: RoundedRectangle(cornerRadius: corners.control, style: .continuous))
  }

  private func load(refresh: Bool) async {
    guard let profile = model.profile else { return }
    loading = true
    defer { loading = false }
    do {
      answer = try await APIClient(profile: profile).drives(refresh: refresh)
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
  }
}
