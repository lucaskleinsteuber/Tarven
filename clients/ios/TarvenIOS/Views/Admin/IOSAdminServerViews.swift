import SwiftUI
import UniformTypeIdentifiers

/// The server's own pages, with the Mac's names and order: Server, Library Maintenance, AI
/// Subtitles, Backups, Network & Remote Access, Performance and Diagnostics. They share one read
/// of the server's state and settings.
struct IOSAdminServerView: View {
  let page: IOSSettingsPage

  struct Overview: Sendable {
    let status: IOSServerStatus
    let health: IOSServerHealth
    let capabilities: IOSServerCapabilities?
    let configuration: IOSServerConfiguration?
  }

  var body: some View {
    if page == .maintenance {
      IOSAdminMaintenanceView()
    } else {
      IOSAdminLoader { client in
        async let status = client.serverStatus()
        async let health = client.serverHealth()
        async let capabilities = client.serverCapabilities()
        async let configuration = client.serverSettings()
        return Overview(
          status: try await status, health: try await health,
          capabilities: try await capabilities, configuration: try await configuration)
      } content: { overview, reload in
        switch page {
        case .backups:
          IOSAdminBackupsView(
            configuration: overview.configuration,
            canRestore: overview.capabilities?.nativeHostOperations == true
              || overview.capabilities?.linuxPackage == true,
            encrypted: overview.capabilities?.encryptedBackups != false)
        case .network:
          IOSAdminDetailsView(status: overview.status, configuration: overview.configuration)
        case .performance:
          IOSAdminPerformanceView()
        case .diagnostics:
          IOSAdminDiagnosticsView(configuration: overview.configuration)
        default:
          IOSAdminServerContent(page: page, overview: overview, reload: reload)
        }
      }
      .navigationTitle(page.title)
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

/// Settings › Library Maintenance: movie and TV info for every administrator; background jobs,
/// scrub previews and file watch for the owner. Does not load owner-only server status endpoints
/// so non-owner administrators can open Movie & TV Info without a 403 error.
private struct IOSAdminMaintenanceView: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @EnvironmentObject private var model: IOSAppModel

  var body: some View {
    Form {
      IOSAdminPageHeader(
        page: .maintenance,
        text:
          "What the server does by itself to keep the library tidy. It runs in the background and pauses while someone watches."
      )
      Section {
        NavigationLink {
          IOSAdminMetadataView()
        } label: {
          IOSAdminToggleLabel(
            "Movie & TV info", "Titles, artwork, matches to review and subtitle downloads.")
        }
        .accessibilityIdentifier("admin-metadata")
        if admin.permissions.owner {
          NavigationLink {
            IOSAdminJobsView()
          } label: {
            IOSAdminToggleLabel(
              "Background jobs", "Running and recent scans and information lookups.")
          }
          NavigationLink {
            IOSAdminScrubPreviewsView()
          } label: {
            IOSAdminToggleLabel("Scrub previews", "Small pictures while you scrub through a video.")
          }
          if model.supportsFileChecks {
            NavigationLink {
              IOSAdminFileWatchView()
            } label: {
              IOSAdminToggleLabel("File watch", "Reads every file and finds damaged ones.")
            }
          }
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle(IOSSettingsPage.maintenance.title)
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminServerContent: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @EnvironmentObject private var model: IOSAppModel
  let page: IOSSettingsPage
  let overview: IOSAdminServerView.Overview
  let reload: @MainActor @Sendable () async -> Void
  @State private var confirmation: IOSAdminConfirmation?

  private var canRestart: Bool {
    overview.capabilities?.nativeHostOperations == true
      || overview.capabilities?.linuxPackage == true
  }

  var body: some View {
    Form {
      switch page {
      case .aiSubtitles: aiSubtitles
      default: server
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
    .adminConfirmation($confirmation)
  }

  /// Settings › Server: how the server is doing, restarting it, and its limits.
  @ViewBuilder private var server: some View {
    let status = overview.status
    IOSAdminPageHeader(
      page: .server,
      text: "How your server is doing, what it converts live, and its limits."
    )
    Section {
      let healthy = IOSServerHealthText.isHealthy(overview.health, status: status)
      LabeledContent("Status") {
        HStack(spacing: 6) {
          TarvenIcon(
            healthy ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", size: 16)
          Text(status.readiness?.state.capitalized ?? status.state.capitalized)
        }
        .foregroundStyle(
          healthy ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenWarningText))
      }
      LabeledContent("Version", value: status.version)
      if let location = overview.capabilities?.location {
        LabeledContent("Runs on", value: location)
      }
      LabeledContent("Playing now", value: "\(status.activeStreams)")
      if canRestart {
        Button {
          confirmation = IOSAdminConfirmation(
            title: "Restart the server?",
            message: "Everything playing stops for a moment. Devices reconnect by themselves.",
            action: "Restart"
          ) {
            Task {
              await admin.perform("Restarting the server…") { _ = try await $0.restartServer() }
            }
          }
        } label: {
          Label("Restart server…", tarvenIcon: "arrow.clockwise.circle")
        }
        .accessibilityIdentifier("admin-restart")
      }
    } header: {
      Text("Your server")
    } footer: {
      if canRestart {
        Text("A restart applies saved network settings and can clear a stuck job.")
      }
    }
    if let components = status.readiness?.components.filter({
      $0.state != "ready" && $0.state != "ok"
    }),
      !components.isEmpty
    {
      Section {
        ForEach(components) { component in
          VStack(alignment: .leading, spacing: 2) {
            Label(component.title, tarvenIcon: "exclamationmark.triangle")
              .foregroundStyle(.tarvenWarningText)
            Text(component.detail).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          }
        }
      } header: {
        Text("Needs attention")
      }
    }
    IOSServerHealthSection(health: overview.health)
    Section {
      NavigationLink {
        IOSAdminTranscodingView()
      } label: {
        IOSAdminToggleLabel(
          "Video conversion", "Converts video live for devices that can’t play the original.")
      }
      if let configuration = overview.configuration {
        NavigationLink {
          IOSAdminPolicyView(
            title: "Limits", groups: [.limits], configuration: configuration,
            explanation:
              "How long devices and profiles stay signed in, how many wrong tries are allowed, and how many videos can play at once."
          )
        } label: {
          IOSAdminToggleLabel(
            "Sign-in and streaming limits",
            "How long sign-ins last and how many streams run at once.")
        }
      }
    } header: {
      Text("Conversion and limits")
    } footer: {
      Text("Change the limits only if you know you need to; the defaults suit most homes.")
    }
  }

  /// Settings › AI Subtitles: where the work runs, and the speech and translation models.
  @ViewBuilder private var aiSubtitles: some View {
    IOSAdminPageHeader(
      page: .aiSubtitles,
      text:
        "Subtitles written from speech and translated, and where that work runs. Sound and text stay in memory."
    )
    if model.capabilities?.supportsAITasks == true {
      IOSAITasksSection()
    }
    Section {
      if model.capabilities?.supportsAIHelper == true {
        NavigationLink {
          IOSAdminAIPlaceView()
        } label: {
          IOSAdminToggleLabel(
            "Where AI runs", "Speech recognition and translation here or on a Mac or Linux PC.")
        }
        .accessibilityIdentifier("admin-ai-place")
      }
      NavigationLink {
        IOSAdminSpeechView(platform: overview.capabilities?.platform)
      } label: {
        IOSAdminToggleLabel("Speech recognition", "Writes and syncs subtitles from speech.")
      }
      if model.capabilities?.supportsTranslation == true {
        NavigationLink {
          IOSAdminTranslationView()
        } label: {
          IOSAdminToggleLabel("Translation", "Translates subtitles into another language.")
        }
      }
    }
  }
}

/// One switch of the owner's server policy, saved on change.
struct IOSPolicyToggle: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  let configuration: IOSServerConfiguration
  let key: String
  let label: String
  var detail: String?
  @State private var value: Bool?

  var body: some View {
    Toggle(
      isOn: Binding(
        get: { value ?? configuration.stored[key]?.bool ?? false },
        set: { newValue in
          value = newValue
          let draft = IOSServerPolicy.draft(stored: configuration.stored, switches: [key: newValue])
          Task {
            let saved = await admin.perform {
              _ = try await $0.saveServerSettings(draft.draft)
            }
            if !saved { value = nil }
          }
        })
    ) {
      if let detail { IOSAdminToggleLabel(label, detail) } else { Text(label) }
    }
  }
}

/// The health card: uptime, space, what runs and the last problems.
struct IOSServerHealthSection: View {
  let health: IOSServerHealth

  // Every number shows at once; nothing folds away (owner, 30.11.2026).
  var body: some View {
    Section {
      Text(IOSServerHealthText.summary(health)).font(IOSType.caption)
      details
    } header: {
      Text("Server health")
    } footer: {
      Text("Space, database size, what runs and recent problems.")
    }
  }

  @ViewBuilder private var details: some View {
    Group {
      LabeledContent("Running for", value: IOSAdminText.uptime(health.uptimeSeconds))
      LabeledContent("Free space", value: IOSAdminText.bytes(health.freeDiskBytes))
      LabeledContent("Database", value: IOSAdminText.bytes(health.databaseBytes))
      LabeledContent("Streams", value: "\(health.activeStreams)")
      LabeledContent("Live conversions", value: "\(health.activeLiveConversions)")
      LabeledContent("Offline titles", value: "\(health.offlineMediaCount)")
      LabeledContent(
        "Scrub previews",
        value:
          "\(health.scrubPreviewTitleCount) titles, \(IOSAdminText.bytes(health.scrubPreviewBytes))"
      )
      if let scan = health.lastScan {
        LabeledContent(
          "Last scan",
          value:
            "\(IOSAdminText.jobState(scan.state)), \(IOSAdminFormat.relative(scan.completedAt ?? scan.startedAt))"
        )
      }
      let jobs = health.backgroundJobs
      LabeledContent(
        "Background jobs",
        value: "\(jobs.activeScans + jobs.activeMetadataJobs + jobs.activeScrubPreviewJobs)")
      if let backup = health.backup {
        LabeledContent("Backups", value: Self.backupSummary(backup))
      }
      if health.recentIssues.isEmpty {
        Label("No recent problems", tarvenIcon: "checkmark.circle")
          .foregroundStyle(.tarvenTextMuted)
      } else {
        Text("Recent problems (\(health.recentIssues.count))").font(IOSType.captionEmphasis)
        ForEach(health.recentIssues.prefix(20)) { issue in
          VStack(alignment: .leading, spacing: 2) {
            Text(IOSAdminText.event(issue.code))
            Text(IOSAdminFormat.date(issue.at)).font(IOSType.caption)
              .foregroundStyle(.tarvenTextMuted)
          }
        }
      }
    }
  }

  static func backupSummary(_ backup: IOSServerHealthBackup) -> String {
    if backup.lastAttemptFailed { return "Last failed" }
    if backup.totalBackups == 0 { return backup.enabled ? "Scheduled" : "Off" }
    return "\(backup.totalBackups), \(IOSAdminText.bytes(backup.totalBackupBytes))"
  }
}

/// Server details and its network, which is changed on the computer the server runs on.
private struct IOSAdminDetailsView: View {
  let status: IOSServerStatus
  let configuration: IOSServerConfiguration?

  var body: some View {
    IOSAdminForm(title: IOSSettingsPage.network.title) {
      IOSAdminPageHeader(
        page: .network,
        text: "Where the server can be reached on your home network and its certificate.")
      Section("Server") {
        LabeledContent("Version", value: status.version)
        LabeledContent("Database", value: IOSAdminText.bytes(status.databaseBytes))
        LabeledContent(
          "Certificate valid until", value: IOSAdminFormat.date(status.certificateExpiresAt))
      }
      Section {
        if let active = configuration?.active {
          LabeledContent("Name", value: active.serverName)
          LabeledContent("Home network access", value: active.lanAccessEnabled ? "On" : "Off")
          LabeledContent("HTTPS port", value: "\(active.lanHttpsPort)")
        }
        if let bonjour = configuration?.stored["bonjourEnabled"]?.bool {
          LabeledContent("Found automatically (Bonjour)", value: bonjour ? "On" : "Off")
        }
        ForEach(status.networkAddresses, id: \.self) { address in
          Text(address)
            .font(IOSType.monoCompact)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        }
        if configuration?.restartRequired == true {
          Label("A restart applies the saved network settings.", tarvenIcon: "arrow.clockwise")
            .foregroundStyle(.tarvenWarningText)
        }
      } header: {
        Text("Network")
      } footer: {
        Text(
          "Change the network in Tarven on the Mac or Linux computer the server runs on: a change can cut this \(IOSDesign.deviceName) off, and there it is undone by itself after 60 seconds if no device reconnects."
        )
      }
    }
  }
}

/// Whole-number settings of one or more policy groups, saved together.
struct IOSAdminPolicyView: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @Environment(\.dismiss) private var dismiss
  let title: String
  let groups: [IOSPolicyField.Group]
  let configuration: IOSServerConfiguration
  var toggles: [String] = []
  var explanation: String?
  @State private var numbers: [String: Int] = [:]
  @State private var switches: [String: Bool] = [:]

  private var draft: (draft: [String: IOSJSONValue], problem: String?) {
    IOSServerPolicy.draft(stored: configuration.stored, numbers: numbers, switches: switches)
  }

  var body: some View {
    IOSAdminForm(title: title) {
      if let explanation {
        Section { Text(explanation).font(IOSType.caption).foregroundStyle(.tarvenTextMuted) }
      }
      if !toggles.isEmpty {
        Section {
          ForEach(toggles, id: \.self) { key in
            Toggle(
              IOSServerPolicy.toggles.first { $0.key == key }?.label ?? key,
              isOn: Binding(
                get: { switches[key] ?? configuration.stored[key]?.bool ?? false },
                set: { switches[key] = $0 }))
          }
        }
      }
      ForEach(groups, id: \.self) { group in
        Section {
          ForEach(IOSServerPolicy.fields.filter { $0.group == group }) { field in
            if let stored = IOSServerPolicy.value(configuration.stored, field.key) {
              let value = numbers[field.key] ?? stored
              Stepper(
                value: Binding(get: { value }, set: { numbers[field.key] = $0 }),
                in: field.range, step: field.step
              ) {
                VStack(alignment: .leading, spacing: 2) {
                  Text(field.label)
                  Text(IOSServerPolicy.valueText(field, value))
                    .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).monospacedDigit()
                }
              }
            }
          }
        } header: {
          Text(Self.groupTitle(group))
        }
      }
      if let problem = draft.problem {
        Section { Text(problem).foregroundStyle(.tarvenWarningText) }
      }
    }
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") {
          let value = draft.draft
          Task {
            if await admin.perform("Saving…", { _ = try await $0.saveServerSettings(value) }) {
              dismiss()
            }
          }
        }
        .disabled(draft.problem != nil || (numbers.isEmpty && switches.isEmpty))
      }
    }
  }

  static func groupTitle(_ group: IOSPolicyField.Group) -> String {
    switch group {
    case .limits: "Sign-in and streaming"
    case .maintenance: "Maintenance"
    case .backups: "Automatic backups"
    case .events: "Events"
    }
  }
}

/// Scrub previews: small still pictures for scrubbing, optional and with a size cap.
private struct IOSAdminScrubPreviewsView: View {
  var body: some View {
    IOSAdminLoader {
      try await $0.serverScrubPreviews()
    } content: { settings, reload in
      IOSAdminScrubPreviewsForm(settings: settings, reload: reload)
    }
    .navigationTitle("Scrub previews")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminScrubPreviewsForm: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  let settings: IOSScrubPreviewSettings
  let reload: @MainActor @Sendable () async -> Void
  @State private var draft: IOSUpdateScrubPreviews?
  @State private var confirmation: IOSAdminConfirmation?

  private var current: IOSUpdateScrubPreviews {
    draft
      ?? .init(
        mode: settings.mode, intervalSeconds: settings.intervalSeconds,
        storageCapMegabytes: settings.storageCapMegabytes)
  }

  var body: some View {
    Form {
      if !settings.available {
        Section {
          Text("This server can’t make scrub previews.").foregroundStyle(.tarvenTextMuted)
        }
      } else {
        Section {
          Picker("Make previews", selection: binding(\.mode)) {
            Text("Off").tag("off")
            Text("While playing").tag("onDemand")
            Text("Ahead of time").tag("background")
            if !["off", "onDemand", "background"].contains(current.mode) {
              Text(current.mode.capitalized).tag(current.mode)
            }
          }
          Picker("One picture every", selection: binding(\.intervalSeconds)) {
            ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
            if ![5, 10, 15, 30].contains(current.intervalSeconds) {
              Text("\(current.intervalSeconds) seconds").tag(current.intervalSeconds)
            }
          }
          Stepper(value: binding(\.storageCapMegabytes), in: 100...100_000, step: 100) {
            VStack(alignment: .leading, spacing: 2) {
              Text("Space at most")
              Text("\(current.storageCapMegabytes) MB")
                .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).monospacedDigit()
            }
          }
        } footer: {
          Text(
            "Small still pictures show where you are when scrubbing. They are kept in the server’s data folder and never larger than the space set here. Video is never stored."
          )
        }
        Section("Stored") {
          LabeledContent("Titles", value: "\(settings.storedTitleCount)")
          LabeledContent("Space", value: IOSAdminText.bytes(settings.storedBytes))
          LabeledContent(
            "Progress",
            value:
              "\(settings.completedCount) of \(settings.totalScheduledCount), \(settings.pendingCount) waiting"
          )
          if settings.pausedForPlayback {
            Label("Paused while someone watches", tarvenIcon: "pause.circle")
              .foregroundStyle(.tarvenTextMuted)
          }
          Button("Remove all previews…", role: .destructive) {
            confirmation = IOSAdminConfirmation(
              title: "Remove all scrub previews?",
              message: "They are made again if previews stay on.", action: "Remove"
            ) {
              Task {
                await admin.perform("Removing previews…") {
                  _ = try await $0.deleteServerScrubPreviews()
                }
              }
            }
          }
          .disabled(settings.storedTitleCount == 0)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
    .adminConfirmation($confirmation)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") {
          let value = current
          Task {
            if await admin.perform("Saving…", { _ = try await $0.saveServerScrubPreviews(value) }) {
              draft = nil
            }
          }
        }
        .disabled(draft == nil)
      }
    }
  }

  private func binding<Value>(_ path: WritableKeyPath<IOSUpdateScrubPreviews, Value>) -> Binding<
    Value
  > {
    Binding(
      get: { current[keyPath: path] },
      set: { value in
        var next = current
        next[keyPath: path] = value
        draft = next
      })
  }
}

/// Intros and credits: the server finds them by comparing episodes; only times are stored.
struct IOSAdminSegmentsView: View {
  struct Overview: Sendable {
    let settings: IOSSegmentSettings
    let series: [IOSSegmentSeries]
  }

  var body: some View {
    IOSAdminLoader { client in
      async let settings = client.serverSegments()
      async let series = client.segmentSeries()
      return Overview(settings: try await settings, series: try await series)
    } content: { overview, reload in
      IOSAdminSegmentsForm(overview: overview, reload: reload)
    }
    .navigationTitle("Intros and credits")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminSegmentsForm: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let overview: IOSAdminSegmentsView.Overview
  let reload: @MainActor @Sendable () async -> Void

  var body: some View {
    let settings = overview.settings
    Form {
      if !settings.available {
        Section {
          Text("This server can’t examine intros and credits.").foregroundStyle(.tarvenTextMuted)
        }
      } else {
        Section {
          Toggle(
            "Find intros and credits",
            isOn: Binding(
              get: { settings.enabled },
              set: { enabled in
                Task {
                  await admin.perform {
                    _ = try await $0.saveServerSegments(
                      enabled: enabled, usePictures: settings.usePictures)
                  }
                }
              }))
          if let pictures = settings.usePictures {
            Toggle(
              "Also compare pictures for credits",
              isOn: Binding(
                get: { pictures },
                set: { value in
                  Task {
                    await admin.perform {
                      _ = try await $0.saveServerSegments(
                        enabled: settings.enabled, usePictures: value)
                    }
                  }
                }))
          }
        } footer: {
          Text(
            "The server compares the sound of a season’s episodes, and small gray pictures of the last minutes for credits, in the background while nobody watches. Only the times are stored."
          )
        }
        Section("Progress") {
          ProgressView(value: settings.progress)
          LabeledContent(
            "Episodes examined", value: "\(settings.analyzedCount + settings.noResultCount)")
          LabeledContent("Waiting", value: "\(settings.pendingCount)")
          if let movies = settings.movieCount {
            LabeledContent(
              "Movies with credits", value: "\(settings.moviesWithCredits ?? 0) of \(movies)")
          }
          if let title = settings.currentTitle {
            LabeledContent(
              "Now",
              value: [title, settings.currentStep].compactMap { $0 }.joined(separator: ", "))
          }
          if settings.pausedForPlayback {
            Label("Paused while someone watches", tarvenIcon: "pause.circle")
              .foregroundStyle(.tarvenTextMuted)
          }
          Button("Examine everything again") {
            Task { await admin.perform("Starting…") { _ = try await $0.reanalyzeSegments() } }
          }
          if settings.movieCount != nil {
            Button("Examine all movies again") {
              Task {
                await admin.perform("Starting…") {
                  _ = try await $0.reanalyzeSegments(movies: true)
                }
              }
            }
          }
        }
        if !overview.series.isEmpty {
          Section("Series") {
            ForEach(overview.series) { series in
              let info = VStack(alignment: .leading, spacing: 2) {
                Text(series.title)
                Text(
                  "\(IOSLayoutMetrics.countPhrase(series.withIntro, singular: "intro", plural: "intros")), \(series.withCredits) credits of \(series.episodeCount)\(series.pendingCount > 0 ? ", \(series.pendingCount) waiting" : "")"
                )
                .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
              }
              let againButton = Button("Again") {
                let id = series.seriesId
                Task {
                  await admin.perform("Starting…") {
                    _ = try await $0.reanalyzeSegments(seriesId: id)
                  }
                }
              }
              .buttonStyle(.borderless)
              .frame(minHeight: 44)
              .accessibilityLabel("Examine \(series.title) again")
              if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                  info
                  againButton
                }
              } else {
                HStack {
                  info
                  Spacer()
                  againButton
                }
              }
            }
          }
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
  }
}

/// Speech recognition: the model the server uses to write and sync subtitles.
struct IOSAdminSpeechView: View {
  let platform: String?

  var body: some View {
    IOSAdminLoader {
      try await $0.serverSpeech()
    } content: { speech, reload in
      IOSAdminSpeechForm(speech: speech, platform: platform, reload: reload)
    }
    .navigationTitle("Speech recognition")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminSpeechForm: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  let speech: IOSServerSpeech
  let platform: String?
  let reload: @MainActor @Sendable () async -> Void
  @State private var confirmation: IOSAdminConfirmation?

  var body: some View {
    Form {
      IOSAdminHardwareSection(hardware: speech.hardware, advice: speech.advice)
      if speech.service?.usesService == true {
        Section {
          Text(
            "Using your own speech service at \(speech.service?.address ?? "")\(speech.service?.model.map { ", \($0)" } ?? "")."
          )
        }
      } else if !speech.available {
        Section {
          Text(
            "Speech recognition isn’t beside this server yet. Servers from now on bring their own; until then you can use your own speech service below."
          )
          .foregroundStyle(.tarvenTextMuted)
        }
      } else {
        Section {
          if let model = speech.model {
            LabeledContent(
              "Model",
              value:
                "\(model == "own" ? "Your own model file" : speech.models.first { $0.name == model }?.label ?? model), \(IOSAdminText.bytes(speech.modelBytes))"
            )
            Button("Remove model…", role: .destructive) {
              confirmation = IOSAdminConfirmation(
                title: "Remove the speech model?",
                message:
                  "Subtitles already written stay. Download a model again to write new ones.",
                action: "Remove"
              ) {
                Task { await admin.perform("Removing…") { _ = try await $0.removeSpeechModel() } }
              }
            }
          } else if let download = speech.downloading {
            ProgressView(
              value: Double(download.receivedBytes), total: Double(max(download.totalBytes, 1))
            ) {
              Text("Downloading \(download.name)…")
            }
          } else {
            ForEach(speech.models) { choice in
              Button {
                let name = choice.name
                Task {
                  await admin.perform("Starting the download…") {
                    _ = try await $0.downloadSpeechModel(name)
                  }
                }
              } label: {
                IOSAdminModelChoiceLabel(choice: choice)
              }
            }
          }
          if let error = speech.downloadError { Text(error).foregroundStyle(.tarvenWarningText) }
        } footer: {
          Text(
            "The server writes subtitles from speech and syncs subtitles to speech with this model, pausing while anyone watches. Sound and words stay in memory; only finished subtitles are stored."
          )
        }
        if speech.service != nil, speech.downloading == nil {
          IOSAdminOwnModelSection(
            hint:
              "The address of a whisper.cpp model file (ggml-….bin), such as one from Hugging Face."
          ) { address in
            Task {
              await admin.perform("Starting the download…") {
                _ = try await $0.downloadOwnSpeechModel(address: address)
              }
            }
          }
        }
        if !speech.jobs.isEmpty {
          Section("Now") {
            ForEach(speech.jobs, id: \.mediaId) { job in
              VStack(alignment: .leading, spacing: 4) {
                Text(job.title)
                ProgressView(value: job.progress)
                Text(job.pausedForPlayback ? "Paused while someone watches" : job.state.capitalized)
                  .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
              }
            }
          }
        }
      }
      IOSAdminAIPlaceLink()
      if let service = speech.service {
        IOSAdminServiceSection(
          service: service,
          hint:
            "An OpenAI-compatible speech service such as faster-whisper-server or a whisper.cpp server. It gets the sound in memory, never the file.",
          modelPlaceholder: "whisper-1"
        ) { request in
          Task { await admin.perform("Saving…") { _ = try await $0.saveSpeechService(request) } }
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
    .adminConfirmation($confirmation)
    .adminPolling(
      every: 2,
      while: speech.downloading != nil
        || speech.jobs.contains { IOSAdminPollingRules.speechJobIsActive($0.state) },
      reload: reload)
  }
}

/// Video conversion: the encoder and what converts now.
private struct IOSAdminTranscodingView: View {
  var body: some View {
    IOSAdminLoader {
      try await $0.serverTranscoding()
    } content: { status, reload in
      Form {
        Section {
          LabeledContent("Encoder", value: status.encoderSummary)
          LabeledContent(
            "Converting now", value: "\(status.runningConversions) of \(status.videoLimit)")
          if let hint = status.hint { Text(hint).foregroundStyle(.tarvenWarningText) }
        } footer: {
          Text("Converted video stays in memory while it plays and is never stored.")
        }
        if !status.sessions.isEmpty {
          Section("Playing") {
            ForEach(Array(status.sessions.enumerated()), id: \.offset) { _, session in
              VStack(alignment: .leading, spacing: 2) {
                Text(session.title)
                Text(
                  "\(session.quality), \(session.converting ? session.speed.map { String(format: "%.1f× real time", $0) } ?? "starting" : "ready")"
                )
                .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
              }
            }
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(IOSDesign.canvas.ignoresSafeArea())
      .refreshable { await reload() }
    }
    .navigationTitle("Video conversion")
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// Recent scans and metadata jobs, with Retry for a failed one.
private struct IOSAdminJobsView: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    IOSAdminLoader {
      try await $0.serverJobs()
    } content: { jobs, reload in
      Form {
        Section("Scans") {
          if jobs.scans.isEmpty { Text("No scans yet").foregroundStyle(.tarvenTextMuted) }
          ForEach(jobs.scans) { scan in
            VStack(alignment: .leading, spacing: 2) {
              Text(
                "\(scan.stateTitle), \(IOSAdminFormat.relative(scan.completedAt ?? scan.startedAt ?? scan.createdAt))"
              )
              Text(
                "\(scan.addedFiles) added, \(scan.updatedFiles) updated, \(scan.missingFiles) missing"
              )
              .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
            }
          }
        }
        Section("Movie and TV information") {
          if jobs.metadata.isEmpty { Text("No jobs yet").foregroundStyle(.tarvenTextMuted) }
          ForEach(jobs.metadata) { job in
            let info = VStack(alignment: .leading, spacing: 2) {
              Text(job.summary)
              Text(IOSAdminFormat.relative(job.completedAt ?? job.createdAt)).font(IOSType.caption)
                .foregroundStyle(.tarvenTextMuted)
            }
            let canRetry = job.state == "failed" || job.state == "interrupted"
            let retryButton = Button("Retry") {
              let id = job.id
              Task { await admin.perform { try await $0.retryMetadataJob(id: id) } }
            }
            .buttonStyle(.borderless)
            .frame(minHeight: 44)
            if dynamicTypeSize.isAccessibilitySize {
              VStack(alignment: .leading, spacing: 6) {
                info
                if canRetry { retryButton }
              }
            } else {
              HStack {
                info
                Spacer()
                if canRetry { retryButton }
              }
            }
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(IOSDesign.canvas.ignoresSafeArea())
      .refreshable { await reload() }
    }
    .navigationTitle("Background jobs")
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// Backups: the list, checking one, the schedule, and an encrypted backup to save or restore.
private struct IOSAdminBackupsView: View {
  let configuration: IOSServerConfiguration?
  let canRestore: Bool
  let encrypted: Bool

  var body: some View {
    IOSAdminLoader { client in
      (try await client.serverBackups(), (try? await client.serverHealth())?.backup?.folder)
    } content: { loaded, reload in
      IOSAdminBackupsForm(
        backups: loaded.0, folder: loaded.1, configuration: configuration, canRestore: canRestore,
        encrypted: encrypted, reload: reload)
    }
    .navigationTitle("Backups")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminBackupsForm: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let backups: [IOSServerBackup]
  let folder: String?
  let configuration: IOSServerConfiguration?
  let canRestore: Bool
  let encrypted: Bool
  let reload: @MainActor @Sendable () async -> Void
  @State private var passphrase = ""
  @State private var repeated = ""
  @State private var exported: URL?
  @State private var choosingRestore = false
  @State private var restoreConfirmed = false
  @State private var acceptOtherServer = false
  @State private var prepared: IOSPreparedRestore?
  @State private var message: String?
  @State private var confirmation: IOSAdminConfirmation?

  var body: some View {
    Form {
      IOSAdminPageHeader(
        page: .backups,
        text: "Automatic database backups on the server, and encrypted backups to save or restore.")
      Section("On the server") {
        if backups.isEmpty { Text("No backups yet").foregroundStyle(.tarvenTextMuted) }
        ForEach(backups) { backup in
          let info = VStack(alignment: .leading, spacing: 2) {
            Text(backup.kind.capitalized)
            Text("\(IOSAdminFormat.date(backup.createdAt)), \(IOSAdminText.bytes(backup.bytes))")
              .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          }
          let checkButton = Button("Check") {
            let name = backup.name
            Task {
              if let valid = await admin.value(
                "Checking the backup…", { try await $0.verifyBackup(name: name) })
              {
                message =
                  valid ? "The backup is complete and readable." : "The backup is damaged."
              }
            }
          }
          .buttonStyle(.borderless)
          .frame(minHeight: 44)
          if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
              info
              checkButton
            }
          } else {
            HStack {
              info
              Spacer()
              checkButton
            }
          }
        }
        Button("Back up now") {
          Task { await admin.perform("Backing up the database…") { try await $0.createBackup() } }
        }
        if let folder {
          LabeledContent("Stored in") { Text(folder).textSelection(.enabled) }
        }
      }
      if let configuration {
        Section {
          NavigationLink("Schedule and keeping") {
            IOSAdminPolicyView(
              title: "Automatic backups", groups: [.backups], configuration: configuration,
              toggles: ["automaticBackupsEnabled"])
          }
        }
      }
      if encrypted {
        Section {
          SecureField("Passphrase (at least 12 characters)", text: $passphrase)
            .textContentType(.newPassword)
          SecureField("Repeat passphrase", text: $repeated).textContentType(.newPassword)
          Button("Save encrypted backup") {
            let phrase = passphrase
            let destination = FileManager.default.temporaryDirectory
              .appendingPathComponent("Tarven-Server.tarvenbackup")
            Task {
              if await admin.perform(
                "Encrypting the backup…",
                {
                  try await $0.exportEncryptedBackup(passphrase: phrase, to: destination)
                })
              {
                exported = destination
                passphrase = ""
                repeated = ""
              }
            }
          }
          .disabled(passphrase.count < 12 || passphrase != repeated)
          if let exported {
            ShareLink(item: exported) {
              Label("Save or share the backup…", systemImage: "square.and.arrow.up")
            }
          }
        } header: {
          Text("Encrypted full backup")
        } footer: {
          Text(
            "Includes the database, configuration, server identity and your imported pictures. Videos are never included. Keep the passphrase safe; it can’t be recovered."
          )
        }
        if canRestore {
          Section {
            Toggle("Restoring signs out every device", isOn: $restoreConfirmed)
            Toggle("Allow a backup from another server", isOn: $acceptOtherServer)
            Button("Choose backup and check…") { choosingRestore = true }
              .disabled(passphrase.count < 12 || !restoreConfirmed)
            if let prepared {
              Button("Restore and restart…", role: .destructive) {
                confirmation = IOSAdminConfirmation(
                  title: "Restore this backup?",
                  message:
                    "The server replaces its data with the backup and restarts. Every device signs in again.",
                  action: "Restore"
                ) {
                  let id = prepared.id
                  Task {
                    if await admin.perform("Restoring…", { try await $0.applyRestore(id: id) }) {
                      self.prepared = nil
                      message = "Restore requested. Sign in again after the server restarts."
                    }
                  }
                }
              }
            }
          } header: {
            Text("Restore")
          } footer: {
            Text(
              "Enter the backup’s passphrase above. The backup is checked first; nothing changes until you restore."
            )
          }
        }
      }
      if let message { Section { Text(message) } }
    }
    .scrollDismissesKeyboard(.interactively)
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
    .adminConfirmation($confirmation)
    .fileImporter(isPresented: $choosingRestore, allowedContentTypes: [.data]) { result in
      guard case .success(let file) = result else { return }
      let phrase = passphrase
      let other = acceptOtherServer
      Task {
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        if let result = await admin.value(
          "Sending and checking the backup…",
          {
            try await $0.prepareRestore(
              from: file, passphrase: phrase, acceptDifferentIdentity: other)
          })
        {
          prepared = result
          passphrase = ""
          repeated = ""
          message = "The backup was checked. Nothing has changed yet."
        }
      }
    }
    .onDisappear {
      passphrase = ""
      repeated = ""
      if let exported { try? FileManager.default.removeItem(at: exported) }
    }
  }
}

/// Diagnostics: recent events and a cleaned report to share.
private struct IOSAdminDiagnosticsView: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  let configuration: IOSServerConfiguration?
  @State private var report: URL?

  var body: some View {
    IOSAdminLoader {
      try await $0.serverDiagnostics()
    } content: { events, reload in
      Form {
        IOSAdminPageHeader(
          page: .diagnostics,
          text: "Recent server events and a cleaned diagnostics report without personal data.")
        Section {
          Button("Prepare diagnostics report") {
            let destination = FileManager.default.temporaryDirectory
              .appendingPathComponent("Tarven-Diagnostics.json")
            Task {
              if let data = await admin.value(
                "Preparing the report…", { try await $0.serverDiagnosticsReport() })
              {
                do {
                  try data.write(to: destination, options: .atomic)
                  report = destination
                } catch {
                  admin.alert = IOSAdministrationModel.message(error)
                }
              }
            }
          }
          if let report {
            ShareLink(item: report) { Label("Share report…", systemImage: "square.and.arrow.up") }
          }
        } footer: {
          Text(
            "The report holds event codes, versions and counts: no passwords, tokens, file paths or titles."
          )
        }
        if let configuration {
          Section {
            NavigationLink("Keeping events") {
              IOSAdminPolicyView(title: "Events", groups: [.events], configuration: configuration)
            }
          }
        }
        Section("Recent events") {
          if events.isEmpty { Text("No events").foregroundStyle(.tarvenTextMuted) }
          ForEach(events.prefix(200)) { event in
            VStack(alignment: .leading, spacing: 2) {
              Text(IOSAdminText.event(event.code))
              Text("\(IOSAdminFormat.date(event.at)), \(event.severity.capitalized)")
                .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
            }
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(IOSDesign.canvas.ignoresSafeArea())
      .refreshable { await reload() }
    }
    .navigationTitle("Diagnostics")
    .navigationBarTitleDisplayMode(.inline)
    .onDisappear { if let report { try? FileManager.default.removeItem(at: report) } }
  }
}

/// Performance: response times per endpoint and slow database queries, measured by the server.
private struct IOSAdminPerformanceView: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var confirmation: IOSAdminConfirmation?

  var body: some View {
    IOSAdminLoader {
      try await $0.serverPerformance()
    } content: { performance, reload in
      Form {
        IOSAdminPageHeader(
          page: .performance,
          text: "How quickly the server answers requests, and any slow database queries.")
        Section {
          LabeledContent("Requests", value: performance.requests.formatted())
          LabeledContent(
            "95% answered within", value: IOSPerformanceText.duration(performance.p95Milliseconds))
          LabeledContent(
            "Slow queries", value: "\(performance.slowQueries.filter { !$0.warmUp }.count)")
        } footer: {
          Text(
            "Measured by the server since \(IOSAdminFormat.date(performance.since)). Streams and waiting requests are left out."
          )
        }
        Section("Slowest endpoints") {
          if performance.endpoints.isEmpty {
            Text("Nothing measured yet").foregroundStyle(.tarvenTextMuted)
          }
          ForEach(performance.endpoints.prefix(15)) { endpoint in
            VStack(alignment: .leading, spacing: 3) {
              Text("\(endpoint.method) \(IOSPerformanceText.route(endpoint.route))")
                .font(IOSType.monoCompact)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
              Text(
                "median \(IOSPerformanceText.duration(endpoint.medianMilliseconds)), 95% \(IOSPerformanceText.duration(endpoint.p95Milliseconds)), \(IOSLayoutMetrics.countPhrase(Int(endpoint.count), singular: "request", plural: "requests")), \(String(format: "%.1f", endpoint.queriesPerRequest)) queries"
              )
              .font(IOSType.caption)
              .foregroundStyle(
                endpoint.p95Milliseconds >= Double(performance.slowRequestMilliseconds)
                  ? AnyShapeStyle(.tarvenWarningText) : AnyShapeStyle(.tarvenTextMuted))
            }
          }
        }
        if !performance.slowQueries.isEmpty {
          Section("Slow database queries (over \(performance.slowQueryMilliseconds) ms)") {
            ForEach(performance.slowQueries.prefix(50)) { query in
              VStack(alignment: .leading, spacing: 3) {
                Text(
                  "\(IOSPerformanceText.duration(query.milliseconds)), \(query.kind)\(query.warmUp ? ", while starting" : "")"
                )
                .font(IOSType.captionEmphasis)
                Text(
                  "\(query.endpoint ?? "Background work"), \(IOSAdminFormat.relative(query.at))"
                )
                .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
                Text(query.statement).font(IOSType.monoCompact).textSelection(.enabled)
                  .lineLimit(6)
              }
            }
          }
        }
        if admin.permissions.owner {
          Section {
            Button("Reset measurements", role: .destructive) {
              confirmation = IOSAdminConfirmation(
                title: "Reset all measurements?",
                message: "The server starts measuring again from now.", action: "Reset"
              ) {
                Task { await admin.perform { try await $0.resetServerPerformance() } }
              }
            }
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(IOSDesign.canvas.ignoresSafeArea())
      .refreshable { await reload() }
    }
    .navigationTitle("Performance")
    .navigationBarTitleDisplayMode(.inline)
    .adminConfirmation($confirmation)
  }
}

/// The file watch: the server reads every file in the background and finds damaged ones.
struct IOSAdminFileWatchView: View {
  var body: some View {
    IOSAdminLoader {
      try await $0.serverFileChecks()
    } content: { settings, reload in
      IOSAdminFileWatchForm(settings: settings, reload: reload)
    }
    .navigationTitle("File watch")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct IOSAdminFileWatchForm: View {
  @EnvironmentObject private var admin: IOSAdministrationModel
  let settings: IOSFileCheckSettings
  let reload: @MainActor @Sendable () async -> Void

  var body: some View {
    Form {
      Section {
        Toggle(
          "Watch files",
          isOn: Binding(
            get: { settings.enabled }, set: { enabled in save(.init(enabled: enabled)) }))
      } footer: {
        Text(
          "The server reads every file in the background, only while nobody watches, and tells you in Library health when one is damaged, can’t be read or changed by itself. Files are only read, never changed. The first round reads the whole library once."
        )
      }
      Section {
        Picker(
          "How thoroughly",
          selection: Binding(
            get: { IOSFileCheckDepth(rawValue: settings.depth) ?? .container },
            set: { depth in save(.init(enabled: settings.enabled, depth: depth.rawValue)) })
        ) {
          ForEach(IOSFileCheckDepth.allCases.filter { settings.canInspect || $0 == .read }) {
            depth in
            Text(depth.title).tag(depth)
          }
        }
        Picker(
          "Read again",
          selection: Binding(
            get: { settings.recheckDays },
            set: { days in save(.init(enabled: settings.enabled, recheckDays: days)) })
        ) {
          ForEach(IOSFileWatchText.recheckChoices, id: \.days) { choice in
            Text(choice.title).tag(choice.days)
          }
        }
      } footer: {
        Text(
          (IOSFileCheckDepth(rawValue: settings.depth)?.detail ?? "")
            + (settings.canInspect
              ? "" : " This server has no FFmpeg, so it can only read every byte.")
            + " Read again compares every file with the first time, to find bit rot.")
      }
      Section("Progress") {
        if settings.enabled && settings.totalCount > 0 { ProgressView(value: settings.progress) }
        Text(IOSFileWatchText.status(settings)).foregroundStyle(.tarvenTextMuted)
        if let current = IOSFileWatchText.current(settings) {
          Text(current).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .refreshable { await reload() }
    .adminPolling(
      every: 5, while: settings.enabled && (settings.pendingCount > 0 || settings.running),
      reload: reload)
  }

  private func save(_ request: IOSUpdateFileCheckSettings) {
    Task {
      if await admin.perform(nil, { _ = try await $0.saveServerFileChecks(request) }) {
        await reload()
      }
    }
  }
}
