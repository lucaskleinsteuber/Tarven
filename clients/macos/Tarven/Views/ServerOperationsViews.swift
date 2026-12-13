import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor struct ServerAdministrationScope {
  let model: AppModel
  let generation: UUID

  func check() throws {
    guard model.isCurrentAdministration(generation) else { throw CancellationError() }
  }

  func request<Value: Sendable>(_ work: @MainActor () async throws -> Value) async throws -> Value {
    try check()
    let result = try await work()
    try check()
    return result
  }

  func message(for error: Error) -> String? {
    guard !(error is CancellationError), model.isCurrentAdministration(generation) else {
      return nil
    }
    if let failure = error as? APIClientError,
      failure.isManagementLocked || failure == .serverIdentityMismatch
    {
      model.handleAdministrationFailure(error, generation: generation)
      return nil
    }
    return error.localizedDescription
  }
}

/// The unsaved edits of one settings box. Every box edits a few fields of the same server
/// settings, so saving one box must neither discard another box's edits nor send stale values.
struct ServerSettingsDraft: Equatable {
  /// The server's settings the edits are based on.
  private(set) var base: ServerPolicySettings
  var value: ServerPolicySettings

  init(_ stored: ServerPolicySettings) {
    base = stored
    value = stored
  }

  var isDirty: Bool { value != base }

  /// The latest server settings with only the fields this box changed.
  func merged(onto latest: ServerPolicySettings) -> ServerPolicySettings {
    var result = latest
    func take<Value: Equatable>(_ path: WritableKeyPath<ServerPolicySettings, Value>) {
      if value[keyPath: path] != base[keyPath: path] {
        result[keyPath: path] = value[keyPath: path]
      }
    }
    take(\.serverName)
    take(\.lanAccessEnabled)
    take(\.lanHttpsPort)
    take(\.pairingEnabled)
    take(\.deviceSessionDays)
    take(\.globalStreamLimit)
    take(\.userStreamLimit)
    take(\.bonjourEnabled)
    take(\.allowedNetworks)
    take(\.monitoringEnabled)
    take(\.reconciliationMinutes)
    take(\.maintenanceStartHour)
    take(\.maintenanceEndHour)
    take(\.jobQueueLimit)
    take(\.automaticBackupsEnabled)
    take(\.backupHour)
    take(\.backupIntervalHours)
    take(\.dailyBackupsRetained)
    take(\.weeklyBackupsRetained)
    take(\.eventRetentionDays)
    take(\.maximumEvents)
    return result
  }

  /// Takes a newer server state as the base and keeps the fields this box changed; an unchanged
  /// box simply shows the server's values.
  mutating func follow(_ latest: ServerPolicySettings) {
    value = merged(onto: latest)
    base = latest
  }
}

struct ServerNetworkEditor: View {
  @EnvironmentObject private var model: AppModel
  let configuration: ServerConfigurationResponse
  let client: APIClient
  let nativeHostAvailable: Bool
  let reload: () -> Void
  @State private var draft: ServerSettingsDraft
  @State private var networks: String
  @State private var confirmedDisconnect = false
  @State private var operation: HostOperationStatus?
  @State private var trialProfile: StoredServerProfile?
  @State private var working = false
  @State private var actionTask: Task<Void, Never>?
  @State private var message: String?

  init(
    configuration: ServerConfigurationResponse, client: APIClient, nativeHostAvailable: Bool,
    reload: @escaping () -> Void
  ) {
    self.configuration = configuration
    self.client = client
    self.nativeHostAvailable = nativeHostAvailable
    self.reload = reload
    _draft = State(initialValue: ServerSettingsDraft(configuration.stored))
    _networks = State(initialValue: Self.networkLines(configuration.stored))
  }

  private static func networkLines(_ settings: ServerPolicySettings) -> String {
    (settings.allowedNetworks ?? []).joined(separator: "\n")
  }

  var body: some View {
    TarvenSettingsSection(
      "Network", symbol: "network",
      description: "Which networks may reach the server and how it shows up in your home network."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        LabeledContent("Active name", value: configuration.active.serverName)
        LabeledContent("Connected address", value: model.profile?.baseURL.absoluteString ?? "—")
        LabeledContent("Server name") {
          TextField("Server name", text: $draft.value.serverName)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 320)
        }
        Toggle("Allow devices on your network or VPN", isOn: $draft.value.lanAccessEnabled)
          .disabled(!model.isLocalHost && configuration.active.lanAccessEnabled)
        caption(
          "Other devices at home, or connected through your own private VPN, reach the server "
            + "over an encrypted HTTPS connection. When this is off, only the server computer "
            + "itself can connect.")
        Stepper(
          "HTTPS port: \(String(draft.value.lanHttpsPort))", value: $draft.value.lanHttpsPort,
          in: 1024...65535
        )
        .fixedSize()
        Toggle("Show the server on your network (Bonjour)", isOn: $draft.value.bonjourEnabled)
        caption(
          "Devices on the same network find the server by themselves, without typing its address. "
            + "A Linux server is then also reached as tarven.local in a browser.")
        Text("Allowed networks (optional)").font(.tarven(.caption, emphasized: true))
        TextEditor(text: $networks).font(.system(.caption, design: .monospaced)).frame(height: 64)
        caption(
          "Only devices in these networks may connect. Write one network per line in CIDR form, "
            + "for example 192.168.1.0/24 for the addresses 192.168.1.0 to 192.168.1.255. "
            + "Leave it empty to allow every private network.")
        caption(
          "The server computer itself can always connect. Addresses from the public Internet are "
            + "always blocked, and there is no unencrypted way around that.")
        if let profile = model.profile {
          Text("Server fingerprint (pinned TLS public key): \(profile.publicKeyFingerprint)")
            .font(.tarven(.caption))
            .textSelection(.enabled)
          caption(
            "Tarven remembers this fingerprint and refuses to connect when a different server "
              + "answers at this address.")
        }
        if !draft.value.lanAccessEnabled && configuration.active.lanAccessEnabled {
          Toggle("I understand that remote devices will lose access", isOn: $confirmedDisconnect)
        }
        if let operation, let trialProfile {
          Text(
            "Trial started. Reconnect and confirm before \(operation.confirmBefore.map(ServerDateText.display) ?? "the deadline"). Otherwise the previous network settings return automatically."
          )
          .font(.tarven(.caption)).foregroundStyle(.orange)
          Text(
            "The trial restarts the server and ends its in-memory sessions. Confirm your Profile PIN and Server Password on the new connection to establish a new management window."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          Button("Verify new connection & keep settings") {
            perform { scope in
              var abandonedProfile: APIClient?
              var adopted = false
              defer {
                if !adopted, let abandonedProfile {
                  Task { try? await abandonedProfile.endProfileSession() }
                }
              }
              let trial = APIClient(profile: trialProfile)
              let info = try await scope.request { try await trial.serverInfo() }
              guard info.serverId == trialProfile.serverId else {
                throw APIClientError.serverIdentityMismatch
              }
              guard let originalDevice = model.deviceConnection, let user = model.profile?.user
              else { throw APIClientError.invalidResponse }
              let paired = originalDevice.changingAddress(
                trialProfile.baseURL, name: trialProfile.name)
              try scope.check()
              let pin = try AdministrationPasswordPrompt.viewingPIN(name: user.username)
              let authentication = try await scope.request {
                try await APIClient(profile: paired).unlockProfile(id: user.id, pin: pin)
              }
              guard authentication.user.id == user.id else { throw APIClientError.invalidResponse }
              let fresh = StoredServerProfile(
                serverId: paired.serverId, name: paired.name, baseURL: paired.baseURL,
                publicKeyFingerprint: paired.publicKeyFingerprint, token: authentication.token,
                sessionId: authentication.sessionId, expiresAt: authentication.expiresAt,
                user: authentication.user,
                locallyManaged: paired.locallyManaged, viewingSession: true)
              abandonedProfile = APIClient(profile: fresh)
              try scope.check()
              let password = try AdministrationPasswordPrompt.confirm(serverName: paired.name)
              let expiry = try await scope.request {
                try await APIClient(profile: fresh).unlockManagement(password: password)
              }
              try await scope.request {
                try await APIClient(profile: fresh).confirmNetwork(id: operation.id)
              }
              try scope.check()
              // Adopting the newly confirmed session intentionally retires the old scope.
              try model.acceptConfirmedNetwork(
                profile: fresh, device: paired, managementExpiry: expiry)
              adopted = true
              self.operation = nil
              self.trialProfile = nil
              message = "Network settings confirmed."
              reload()
            }
          }.disabled(working)
        } else {
          caption(
            "Network changes are tried first: the server restarts with the new settings, and you "
              + "confirm them on the new connection with your Profile PIN and Server Password. "
              + "Without that confirmation the previous settings return by themselves.")
          Button("Try network settings") {
            perform { scope in
              guard let profile = model.profile,
                var parts = URLComponents(url: profile.baseURL, resolvingAgainstBaseURL: false)
              else { throw APIClientError.invalidResponse }
              draft.value.allowedNetworks = networks.split(whereSeparator: \.isNewline).map {
                $0.trimmingCharacters(in: .whitespaces)
              }.filter { !$0.isEmpty }
              let trial = draft.merged(onto: configuration.stored)
              let pending = try await scope.request {
                try await client.trialNetwork(trial, confirmDisconnect: confirmedDisconnect)
              }
              parts.scheme = trial.lanAccessEnabled ? "https" : "http"
              parts.port = trial.lanHttpsPort
              if !trial.lanAccessEnabled {
                parts.host = "127.0.0.1"
                parts.port = AppEdition.localPort
              }
              guard let address = parts.url else { throw APIClientError.invalidResponse }
              trialProfile = StoredServerProfile(
                serverId: profile.serverId, name: trial.serverName, baseURL: address,
                publicKeyFingerprint: profile.publicKeyFingerprint, token: profile.token,
                sessionId: profile.sessionId, expiresAt: profile.expiresAt, user: profile.user,
                locallyManaged: profile.locallyManaged, viewingSession: profile.viewingSession)
              operation = pending
              model.beginNetworkConfirmation(until: pending.confirmBefore)
              message = nil
            }
          }.disabled(
            working || !nativeHostAvailable
              || (!draft.value.lanAccessEnabled && configuration.active.lanAccessEnabled
                && !confirmedDisconnect)
          )
        }
        if !nativeHostAvailable {
          Text(
            "This server has no native Mac host control channel. Network changes are unavailable here."
          ).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
        if let message { Text(message).font(.tarven(.caption)).textSelection(.enabled) }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
    .onChange(of: configuration.stored) { _, latest in
      let networksUnchanged = networks == Self.networkLines(draft.base)
      draft.follow(latest)
      if networksUnchanged { networks = Self.networkLines(latest) }
    }
    .onDisappear { actionTask?.cancel() }
  }
  private func caption(_ text: String) -> some View {
    Text(text).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      .fixedSize(horizontal: false, vertical: true)
  }
  private func perform(
    _ action: @escaping @MainActor (ServerAdministrationScope) async throws -> Void
  ) {
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    working = true
    actionTask = Task {
      defer {
        working = false
        actionTask = nil
      }
      do {
        try await model.currentAdministration {
          try scope.check()
          try await action(scope)
        }
      } catch { if let failure = scope.message(for: error) { message = failure } }
    }
  }
}

struct ServerHostingEditor: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  let available: Bool
  @State private var settings = HostServiceSettings()
  @State private var permission = ""
  @State private var pending: HostServiceRequest?
  @State private var activeHosting: ServerHostingStatus?
  @State private var working = false
  @State private var actionTask: Task<Void, Never>?
  @State private var message: String?
  var body: some View {
    TarvenSettingsSection(
      "When the server runs",
      symbol: "power",
      description: "The server can't be reached while this Mac is asleep or turned off."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        Picker("Run the server", selection: $settings.backgroundEnabled) {
          Text("Only while the Tarven app is open").tag(false)
          Text("Also when the Tarven app is closed").tag(true)
        }
        .pickerStyle(.radioGroup)
        .accessibilityIdentifier("server-hosting-mode")
        Divider()
        ServerSwitchRow(
          "Start automatically when you log in",
          detail:
            "Starts the background server automatically when you sign in to this Mac so other devices can connect without opening Tarven.",
          isOn: $settings.startAtLogin
        )
        .disabled(!settings.backgroundEnabled)
        ServerSwitchRow(
          "Keep this Mac awake while the server runs",
          detail:
            "Prevents automatic Mac sleep while the server is running so remote devices stay connected. On battery power this uses more energy.",
          isOn: $settings.preventIdleSleep)
        if let activeHosting, activeHosting.state == "awaitingPermission" {
          Text("Waiting for permission on the server Mac.").foregroundStyle(.orange)
        }
        if model.isLocalHost {
          if settings.backgroundEnabled, !BackgroundHostingController.permitted {
            HStack {
              Label(
                "macOS must allow Tarven to run in the background (\(permission)).",
                tarvenIcon: "exclamationmark.triangle"
              )
              .font(.tarven(.caption)).foregroundStyle(.orange)
              Spacer()
              Button("Open login items settings") { BackgroundHostingController.openPermissions() }
            }
          }
          if let pending {
            Label(
              "A trusted owner requested a hosting change.", tarvenIcon: "exclamationmark.triangle"
            )
            Button("Review requested mode") { settings = pending.settings }
          }
        } else {
          Text(
            "Changes made from another device are sent as a request. Open Tarven on the server Mac to approve it."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
        HStack {
          if let activeHosting {
            Text(
              activeHosting.backgroundEnabled
                ? "Currently runs in the background." : "Currently runs while the app is open."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          }
          Spacer()
          Button(model.isLocalHost ? "Apply" : "Request change") {
            run { scope in
              if !settings.backgroundEnabled { settings.startAtLogin = false }
              if model.isLocalHost {
                try await scope.request { try await model.saveHostingSettings(settings) }
                permission = BackgroundHostingController.permissionState
                pending = try HostServiceRequest.load()
                message =
                  settings.backgroundEnabled && !BackgroundHostingController.permitted
                  ? "Waiting for macOS permission. Until then the server runs while the app is open."
                  : "Saved."
              } else {
                _ = try await scope.request { try await client.authorizeHostingChange(settings) }
                message =
                  "Request sent. Approve it in Tarven on the server Mac; nothing has changed yet."
              }
              activeHosting = try await scope.request { try await client.serverHosting() }
            }
          }
          .accessibilityIdentifier("server-hosting-apply")
        }.disabled(working || !available)
        if !available {
          Text(
            "This server doesn't offer changing how it runs from here. Change it in Tarven on the server Mac."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
        }
        if let message { Text(message).font(.tarven(.caption)).textSelection(.enabled) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }.task(id: model.administrationGeneration) {
      let scope = ServerAdministrationScope(
        model: model, generation: model.administrationGeneration)
      if available {
        do {
          let active = try await model.currentAdministration {
            try await scope.request { try await client.serverHosting() }
          }
          activeHosting = active
          settings.backgroundEnabled = active.backgroundRequested
          settings.startAtLogin = active.startAtLogin
          settings.preventIdleSleep = active.preventIdleSleep
        } catch { if let failure = scope.message(for: error) { message = failure } }
      }
      guard model.isCurrentAdministration(scope.generation) else { return }
      if model.isLocalHost {
        settings = (try? HostServiceSettings.load()) ?? HostServiceSettings()
        pending = try? HostServiceRequest.load()
        permission = BackgroundHostingController.permissionState
      }
    }.onDisappear { actionTask?.cancel() }
  }
  private func run(_ action: @escaping @MainActor (ServerAdministrationScope) async throws -> Void)
  {
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    working = true
    actionTask = Task {
      defer {
        working = false
        actionTask = nil
      }
      do {
        try await model.currentAdministration {
          try scope.check()
          try await action(scope)
        }
      } catch { if let failure = scope.message(for: error) { message = failure } }
    }
  }
}

struct ServerLibraryJobsEditor: View {
  @EnvironmentObject private var model: AppModel
  let configuration: ServerConfigurationResponse
  let client: APIClient
  let saved: (ServerConfigurationResponse) -> Void
  @State private var draft: ServerSettingsDraft
  @State private var jobs: ServerJobHistory?
  @State private var working = false
  @State private var actionTask: Task<Void, Never>?
  @State private var message: String?
  init(
    configuration: ServerConfigurationResponse, client: APIClient,
    saved: @escaping (ServerConfigurationResponse) -> Void
  ) {
    self.configuration = configuration
    self.client = client
    self.saved = saved
    _draft = State(initialValue: ServerSettingsDraft(configuration.stored))
  }
  var body: some View {
    TarvenSettingsSection(
      "Automatic checks & maintenance", symbol: "wrench.and.screwdriver",
      description:
        "When the server checks your folders on its own and how many background tasks may wait in line."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        Toggle(
          "Notice new and removed files automatically", isOn: $draft.value.monitoringEnabled)
        Stepper(
          "Full check every \(Self.interval(draft.value.reconciliationMinutes))",
          value: $draft.value.reconciliationMinutes, in: 15...10080, step: 15)
        caption(
          "A full check walks through every storage location to catch changes that were missed, "
            + "for example on a drive that was disconnected.")
        HStack(spacing: 16) {
          Stepper(
            "Maintenance from \(String(draft.value.maintenanceStartHour)):00",
            value: $draft.value.maintenanceStartHour, in: 0...23
          )
          .fixedSize()
          Stepper(
            "to \(String(draft.value.maintenanceEndHour)):00",
            value: $draft.value.maintenanceEndHour,
            in: 1...24
          )
          .fixedSize()
          Spacer(minLength: 0)
        }
        caption(
          "Automatic full checks run only in these hours, in the server computer's local time. "
            + "Scans you start yourself run at any time.")
        Stepper(
          "Maximum waiting tasks: \(draft.value.jobQueueLimit)",
          value: $draft.value.jobQueueLimit, in: 10...10000, step: 10)
        caption(
          "How many scans and information lookups may wait in line. When the line is full, new "
            + "ones wait until it shrinks.")
        caption("Media is read directly; Tarven never copies or changes videos.")
        Button("Save maintenance settings") {
          let settings = draft.merged(onto: configuration.stored)
          run { scope in
            saved(try await scope.request { try await client.saveServerSettings(settings) })
          }
        }
        .disabled(working || !draft.isDirty)
        if let jobs, !jobs.metadata.isEmpty {
          Divider()
          Text("Recent movie & TV info lookups")
            .font(.tarven(.caption, emphasized: true))
            .foregroundStyle(.tarvenTextMuted)
          ForEach(jobs.metadata.prefix(12)) { job in
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(
                  "Metadata, \(ReadableState.text(job.state.rawValue)), \(job.itemsProcessed)/\(job.itemsTotal)"
                )
                .font(.tarven(.caption))
                if let status = job.waitingStatus() {
                  Text(status).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
                    .accessibilityIdentifier("metadata-wait-status")
                }
                if let skipped = job.itemsSkipped, skipped > 0 {
                  Text("\(skipped) skipped").font(.tarven(.caption)).foregroundStyle(
                    .tarvenTextMuted)
                }
              }
              Spacer()
              if [.queued, .running].contains(job.state) {
                Button("Cancel") {
                  run { scope in
                    try await scope.request { try await client.cancelMetadataJob(id: job.id) }
                    try await refresh(scope)
                  }
                }
              } else if [.failed, .interrupted, .cancelled].contains(job.state) {
                Button("Retry") {
                  run { scope in
                    try await scope.request { try await client.retryMetadataJob(id: job.id) }
                    try await refresh(scope)
                  }
                }
              }
            }
          }
        }
        if let message { Text(message).font(.tarven(.caption)).textSelection(.enabled) }
      }.frame(maxWidth: .infinity, alignment: .leading).disabled(working)
    }
    .onChange(of: configuration.stored) { _, latest in draft.follow(latest) }
    .task(id: model.administrationGeneration) {
      let scope = ServerAdministrationScope(
        model: model, generation: model.administrationGeneration)
      do { try await model.currentAdministration { try await refresh(scope) } } catch {
        if let failure = scope.message(for: error) { message = failure }
      }
    }.onDisappear { actionTask?.cancel() }
  }
  private func caption(_ text: String) -> some View {
    Text(text).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      .fixedSize(horizontal: false, vertical: true)
  }
  static func interval(_ minutes: Int) -> String {
    guard minutes >= 60, minutes % 60 == 0 else { return "\(minutes) minutes" }
    let hours = minutes / 60
    return hours == 1 ? "hour" : "\(hours) hours"
  }

  private func refresh(_ scope: ServerAdministrationScope) async throws {
    try scope.check()
    let history = try await client.serverJobs()
    try scope.check()
    jobs = history
  }
  private func run(_ action: @escaping @MainActor (ServerAdministrationScope) async throws -> Void)
  {
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    working = true
    actionTask = Task {
      defer {
        working = false
        actionTask = nil
      }
      do {
        try await model.currentAdministration {
          try scope.check()
          try await action(scope)
        }
        message = nil
      } catch { if let failure = scope.message(for: error) { message = failure } }
    }
  }
}

/// Plain-language copy for Settings › Backups & moving.
enum BackupStatusText {
  static func kindLabel(_ kind: String) -> String {
    switch kind.lowercased() {
    case "daily": "Daily"
    case "weekly": "Weekly"
    case "manual": "Manual"
    case "preupdate", "pre-update", "pre_update": "Before update"
    case "prerestore", "pre-restore", "pre_restore": "Before restore"
    default: kind.capitalized
    }
  }

  static func relativeDateTime(
    _ iso: String,
    now: Date = Date(),
    calendar: Calendar = .current
  ) -> String {
    guard let date = ServerDate.parse(iso) else { return ServerDateText.display(iso) }
    let time = date.formatted(date: .omitted, time: .shortened)
    if calendar.isDate(date, inSameDayAs: now) {
      return "today at \(time)"
    }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
      calendar.isDate(date, inSameDayAs: tomorrow)
    {
      return "tomorrow at \(time)"
    }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
      calendar.isDate(date, inSameDayAs: yesterday)
    {
      return "yesterday at \(time)"
    }
    return date.formatted(date: .abbreviated, time: .shortened)
  }

  static func summaryLine(
    overview: ServerBackupsOverview,
    now: Date = Date(),
    calendar: Calendar = .current
  ) -> String {
    var parts: [String] = []
    if overview.lastAttemptFailed {
      if let lastSucceeded = overview.lastSucceededAt {
        parts.append(
          "Last backup failed (last good backup \(relativeDateTime(lastSucceeded, now: now, calendar: calendar)))"
        )
      } else {
        parts.append("Last backup failed")
      }
    } else if let lastSucceeded = overview.lastSucceededAt ?? overview.backups.first?.createdAt {
      parts.append("Last backup \(relativeDateTime(lastSucceeded, now: now, calendar: calendar))")
    } else {
      parts.append("No backup yet")
    }

    if overview.automaticEnabled {
      if let next = overview.nextScheduledAt {
        parts.append("Next \(relativeDateTime(next, now: now, calendar: calendar))")
      }
    } else {
      parts.append("Automatic backups off")
    }

    if !overview.backups.isEmpty {
      let size = ByteCountFormatter.string(fromByteCount: overview.totalBytes, countStyle: .file)
      parts.append("\(TarvenCountText.format(overview.backups.count, singular: "backup")), \(size)")
    }
    return parts.joined(separator: " · ")
  }
}

struct ServerBackupsEditor: View {
  @EnvironmentObject private var model: AppModel
  let configuration: ServerConfigurationResponse
  let client: APIClient
  let canRestartHost: Bool
  let saved: (ServerConfigurationResponse) -> Void

  @State private var settings: ServerPolicySettings
  @State private var overview: ServerBackupsOverview?
  @State private var loadingOverview = false
  @State private var passphrase = ""
  @State private var confirmation = ""
  @State private var restorePassphrase = ""
  @State private var prepared: PreparedServerRestore?
  @State private var restoreConfirmed = false
  @State private var acceptDifferentIdentity = false
  @State private var backupToRestore: ServerBackupSummary?
  @State private var working = false
  @State private var savingSettings = false
  @State private var actionTask: Task<Void, Never>?
  @State private var saveTask: Task<Void, Never>?
  @State private var message: String?
  @State private var errorMessage: String?

  init(
    configuration: ServerConfigurationResponse, client: APIClient, canRestartHost: Bool,
    saved: @escaping (ServerConfigurationResponse) -> Void
  ) {
    self.configuration = configuration
    self.client = client
    self.canRestartHost = canRestartHost
    self.saved = saved
    _settings = State(initialValue: configuration.stored)
  }

  private var canRestoreLocalBackup: Bool {
    model.libraryCapabilities.contains(ServerFeatureNames.localBackupRestore)
      && (overview?.canRestoreLocally ?? canRestartHost)
  }

  private var isDailySchedule: Bool {
    (settings.backupHour ?? -1) >= 0
  }

  private var automaticBackupsBinding: Binding<Bool> {
    Binding(
      get: { settings.automaticBackupsEnabled },
      set: { newValue in
        settings.automaticBackupsEnabled = newValue
        scheduleSave(delay: .zero)
      })
  }

  private var scheduleModeBinding: Binding<Bool> {
    Binding(
      get: { isDailySchedule },
      set: { daily in
        settings.backupHour = daily ? max(settings.backupHour ?? 3, 0) : -1
        scheduleSave(delay: .zero)
      })
  }

  private var dailyHourBinding: Binding<Int> {
    Binding(
      get: { max(settings.backupHour ?? 3, 0) },
      set: { hour in
        settings.backupHour = hour
        scheduleSave(delay: .zero)
      })
  }

  private var intervalHoursBinding: Binding<Int> {
    Binding(
      get: { settings.backupIntervalHours },
      set: { hours in
        settings.backupIntervalHours = hours
        scheduleSave(delay: .milliseconds(250))
      })
  }

  private var dailyRetainedBinding: Binding<Int> {
    Binding(
      get: { settings.dailyBackupsRetained },
      set: { count in
        settings.dailyBackupsRetained = count
        scheduleSave(delay: .milliseconds(250))
      })
  }

  private var weeklyRetainedBinding: Binding<Int> {
    Binding(
      get: { settings.weeklyBackupsRetained },
      set: { count in
        settings.weeklyBackupsRetained = count
        scheduleSave(delay: .milliseconds(250))
      })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      statusAndScheduleSection
      whatIsBackedUpSection
      savedBackupsSection
      exportEncryptedSection
      restoreEncryptedSection
    }
    .onChange(of: configuration.stored) { _, latest in
      if saveTask == nil {
        settings = latest
      }
    }
    .task(id: model.administrationGeneration) {
      await loadOverview()
    }
    .onChange(of: model.administrationGeneration) { _, _ in clearSecrets() }
    .onDisappear {
      actionTask?.cancel()
      saveTask?.cancel()
      clearSecrets()
    }
    .confirmationDialog(
      "Restore this backup?",
      isPresented: Binding(
        get: { backupToRestore != nil },
        set: { if !$0 { backupToRestore = nil } }),
      titleVisibility: .visible,
      presenting: backupToRestore
    ) { backup in
      Button("Restore and restart server", role: .destructive) {
        restoreLocal(backup)
      }
    } message: { backup in
      Text(
        "Tarven saves a safety copy of the current database first, restores the \(BackupStatusText.kindLabel(backup.kind).lowercased()) backup from \(BackupStatusText.relativeDateTime(backup.createdAt)), and restarts the server. Every device will need to sign in again. Your video files are never changed."
      )
    }
  }

  private var statusAndScheduleSection: some View {
    TarvenSettingsSection(
      "Automatic backups",
      symbol: "externaldrive.badge.checkmark",
      description: "Regular safety copies of your library database, checked automatically."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            if let overview {
              Text(BackupStatusText.summaryLine(overview: overview))
                .font(.tarven(.body, emphasized: true))
                .foregroundStyle(overview.lastAttemptFailed ? Color.orange : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("backups-status-summary")
              if overview.lastAttemptFailed, let lastError = overview.lastError, !lastError.isEmpty
              {
                Text(lastError)
                  .font(.tarven(.caption))
                  .foregroundStyle(.orange)
                  .fixedSize(horizontal: false, vertical: true)
              }
              if let folder = overview.folder, !folder.isEmpty {
                Text("Stored in \(folder)")
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
                  .fixedSize(horizontal: false, vertical: true)
                  .textSelection(.enabled)
              }
            } else if loadingOverview {
              HStack(spacing: 8) {
                TarvenDelayedProgress(controlSize: .small)
                Text("Checking backups…")
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
              }
            } else {
              Text("Backup status unavailable.")
                .font(.tarven(.callout))
                .foregroundStyle(.tarvenTextMuted)
            }
          }
          Spacer(minLength: 8)
          Button("Back up now") {
            run { scope in
              try await scope.request { try await client.createDatabaseBackup() }
              try await reloadOverview(scope)
              message = "Backup created and verified."
            }
          }
          .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
          .disabled(working)
          .accessibilityIdentifier("server-backup-now")
        }

        Divider()

        ServerSwitchRow(
          "Back up automatically",
          detail:
            "Runs in the server's local time and waits if someone is watching. Changes save automatically.",
          isOn: automaticBackupsBinding,
          identifier: "backups-automatic-toggle"
        )
        .disabled(working)

        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 8) {
            if configuration.stored.backupHour != nil {
              Picker("Schedule", selection: scheduleModeBinding) {
                Text("Every day at").tag(true)
                Text("Every").tag(false)
              }
              .labelsHidden()
              .pickerStyle(.menu)
              .fixedSize()
              .accessibilityIdentifier("backups-schedule-mode")

              if isDailySchedule {
                Picker("Time", selection: dailyHourBinding) {
                  ForEach(0..<24, id: \.self) { hour in
                    Text(ServerBackupHour.label(hour)).tag(hour)
                  }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityIdentifier("backups-schedule-hour")
              } else {
                Stepper(
                  "\(settings.backupIntervalHours) \(settings.backupIntervalHours == 1 ? "hour" : "hours")",
                  value: intervalHoursBinding,
                  in: 1...168
                )
                .fixedSize()
                .accessibilityIdentifier("backups-schedule-interval")
              }
            } else {
              Stepper(
                "Every \(settings.backupIntervalHours) \(settings.backupIntervalHours == 1 ? "hour" : "hours")",
                value: intervalHoursBinding,
                in: 1...168
              )
              .fixedSize()
            }
            Spacer(minLength: 0)
          }

          HStack(spacing: 8) {
            Text("Keep")
              .font(.tarven(.callout))
            Stepper(
              "\(settings.dailyBackupsRetained) daily", value: dailyRetainedBinding, in: 1...30
            )
            .fixedSize()
            .accessibilityIdentifier("backups-keep-daily")
            Text("and")
              .font(.tarven(.callout))
            Stepper(
              "\(settings.weeklyBackupsRetained) weekly", value: weeklyRetainedBinding, in: 1...12
            )
            .fixedSize()
            .accessibilityIdentifier("backups-keep-weekly")
            Text("backups")
              .font(.tarven(.callout))
            Spacer(minLength: 0)
          }
        }
        .opacity(settings.automaticBackupsEnabled ? 1 : 0.6)
        .disabled(working || !settings.automaticBackupsEnabled)

        if savingSettings || working {
          HStack(spacing: 8) {
            TarvenDelayedProgress(controlSize: .small)
            Text(savingSettings ? "Saving schedule…" : "Working on the server…")
              .font(.tarven(.caption))
              .foregroundStyle(.tarvenTextMuted)
          }
        }
        if let errorMessage {
          ErrorBanner(message: errorMessage, inline: true)
        }
        if let message {
          Text(message)
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityIdentifier("backups-status-section")
  }

  private var whatIsBackedUpSection: some View {
    TarvenSettingsSection(
      "What is backed up",
      symbol: "checklist",
      description: "What a backup includes and what stays untouched."
    ) {
      VStack(alignment: .leading, spacing: 8) {
        backupScopeRow(
          included: true,
          text:
            "Library database — titles, watch progress, favorites, collections, profiles, paired devices and server settings"
        )
        backupScopeRow(
          included: false,
          text: "Video files — stay untouched in your storage folders"
        )
        backupScopeRow(
          included: false,
          text: "Downloaded posters and artwork — fetched again automatically when needed"
        )
        Text(
          "Encrypted backups below also include your server certificate, keys and your own imported artwork."
        )
        .font(.tarven(.caption))
        .foregroundStyle(.tarvenTextMuted)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 4)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityIdentifier("backups-scope-section")
  }

  private func backupScopeRow(included: Bool, text: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
      TarvenIcon(included ? "checkmark.circle.fill" : "xmark.circle")
        .foregroundStyle(included ? Color.green : Color.secondary)
        .frame(width: 18)
      Text(text)
        .font(.tarven(.callout))
        .foregroundStyle(included ? Color.primary : Color.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var savedBackupsSection: some View {
    TarvenSettingsSection(
      "Saved backups",
      symbol: "clock.arrow.circlepath",
      description: "Automatic and manual copies kept on the server."
    ) {
      VStack(alignment: .leading, spacing: 0) {
        let items = overview?.backups ?? []
        if items.isEmpty {
          Text(
            loadingOverview
              ? "Loading saved backups…"
              : "No saved backups yet. Choose Back up now above to create the first one."
          )
          .font(.tarven(.callout))
          .foregroundStyle(.tarvenTextMuted)
        } else {
          ForEach(items) { backup in
            HStack(alignment: .center, spacing: 10) {
              VStack(alignment: .leading, spacing: 2) {
                Text(BackupStatusText.kindLabel(backup.kind))
                  .font(.tarven(.body, emphasized: true))
                Text(
                  "\(BackupStatusText.relativeDateTime(backup.createdAt)) · \(ByteCountFormatter.string(fromByteCount: backup.bytes, countStyle: .file))"
                )
                .font(.tarven(.caption))
                .foregroundStyle(.tarvenTextMuted)
              }
              Spacer(minLength: 8)
              Button("Verify") {
                run { scope in
                  try await scope.request {
                    try await client.verifyDatabaseBackup(name: backup.name)
                  }
                  message =
                    "\(BackupStatusText.kindLabel(backup.kind)) backup from \(BackupStatusText.relativeDateTime(backup.createdAt)) verified."
                }
              }
              .controlSize(.small)
              .disabled(working)
              Button("Restore…", role: .destructive) {
                backupToRestore = backup
              }
              .controlSize(.small)
              .disabled(working || !canRestoreLocalBackup)
              .accessibilityIdentifier("backup-restore-\(backup.name)")
            }
            .padding(.vertical, 8)
            if backup.id != items.last?.id { Divider() }
          }
          if !canRestoreLocalBackup {
            Text(
              "Restoring directly from a saved backup requires a server that can restart itself."
            )
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityIdentifier("backups-list-section")
  }

  private var exportEncryptedSection: some View {
    TarvenSettingsSection(
      "1. Back up to another drive",
      symbol: "lock.doc",
      description:
        "Save a single encrypted file with your database, server certificate, keys and custom artwork. Keep it on another drive or in cloud storage in case this computer fails."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        SecureField("New backup passphrase (at least 12 characters)", text: $passphrase)
          .textFieldStyle(.roundedBorder)
        SecureField("Repeat the new backup passphrase", text: $confirmation)
          .textFieldStyle(.roundedBorder)
        if !confirmation.isEmpty, passphrase != confirmation {
          Text("The passphrases don't match.")
            .font(.tarven(.caption))
            .foregroundStyle(.orange)
        }
        HStack {
          Button("Save encrypted backup…") {
            run { scope in
              let panel = NSSavePanel()
              panel.nameFieldStringValue = "Tarven-Server.tarvenbackup"
              panel.canCreateDirectories = true
              guard panel.runModal() == .OK, let file = panel.url else { return }
              try await scope.request {
                try await client.exportEncryptedServerBackup(passphrase: passphrase, to: file)
              }
              passphrase = ""
              confirmation = ""
              message = "Encrypted backup saved. No video files were copied."
            }
          }
          .disabled(working || passphrase.count < 12 || passphrase != confirmation)
          .accessibilityIdentifier("backups-export-encrypted")
          Spacer()
        }
        Text(
          "Keep this passphrase somewhere safe — it can't be recovered. Video files are not included."
        )
        .font(.tarven(.caption))
        .foregroundStyle(.tarvenTextMuted)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityIdentifier("backups-export-section")
  }

  private var restoreEncryptedSection: some View {
    TarvenSettingsSection(
      "2. Restore from a file",
      symbol: "arrow.counterclockwise.circle",
      description:
        "Restore this server from an encrypted backup file saved earlier. Your current database is backed up first."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        SecureField("Passphrase of the backup file", text: $restorePassphrase)
          .textFieldStyle(.roundedBorder)
        Toggle(
          "I understand every device will be signed out and must sign in again",
          isOn: $restoreConfirmed)
        Toggle(
          "Allow a backup from another server (changes server identity and trust)",
          isOn: $acceptDifferentIdentity)
        HStack(spacing: 10) {
          Button("Choose backup file & verify…") {
            run { scope in
              let panel = NSOpenPanel()
              panel.canChooseDirectories = false
              panel.allowsMultipleSelection = false
              guard panel.runModal() == .OK, let file = panel.url else { return }
              prepared = try await scope.request {
                try await client.prepareServerRestore(
                  from: file, passphrase: restorePassphrase,
                  acceptDifferentIdentity: acceptDifferentIdentity)
              }
              restorePassphrase = ""
              message = "Backup file verified. Your active library hasn't changed yet."
            }
          }
          .disabled(working || restorePassphrase.count < 12 || !restoreConfirmed || !canRestartHost)
          .accessibilityIdentifier("backups-restore-choose-file")

          if let prepared {
            Button("Restore verified backup & restart", role: .destructive) {
              run { scope in
                try await scope.request { try await client.applyServerRestore(id: prepared.id) }
                self.prepared = nil
                message = "Restore started. Reconnect and sign in again after the server restarts."
              }
            }
            .disabled(working || !restoreConfirmed)
          }
        }
        if !canRestartHost {
          Text(
            "This server can't restart itself from here, so restoring from a file is unavailable."
          )
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityIdentifier("backups-restore-file-section")
  }

  private func scheduleSave(delay: Duration) {
    saveTask?.cancel()
    let desired = settings
    let generation = model.administrationGeneration
    saveTask = Task {
      if delay > .zero {
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
      }
      savingSettings = true
      errorMessage = nil
      defer {
        savingSettings = false
        saveTask = nil
      }
      let scope = ServerAdministrationScope(model: model, generation: generation)
      var merged = configuration.stored
      merged.automaticBackupsEnabled = desired.automaticBackupsEnabled
      merged.backupHour = desired.backupHour
      merged.backupIntervalHours = desired.backupIntervalHours
      merged.dailyBackupsRetained = desired.dailyBackupsRetained
      merged.weeklyBackupsRetained = desired.weeklyBackupsRetained
      guard merged != configuration.stored else { return }
      do {
        let updated = try await model.currentAdministration {
          try await scope.request { try await client.saveServerSettings(merged) }
        }
        saved(updated)
        settings = updated.stored
        try? await reloadOverview(scope)
      } catch {
        settings = configuration.stored
        if let failure = scope.message(for: error) { errorMessage = failure }
      }
    }
  }

  private func restoreLocal(_ backup: ServerBackupSummary) {
    run { scope in
      do {
        _ = try await scope.request { try await client.restoreDatabaseBackup(name: backup.name) }
      } catch let failure as APIClientError where failure.isManagementLocked {
        guard await model.unlockManagementInteractively() else { return }
        _ = try await scope.request { try await client.restoreDatabaseBackup(name: backup.name) }
      }
      message = "Restore started. Wait a few seconds for the server to restart, then sign in again."
    }
  }

  private func loadOverview() async {
    let scope = ServerAdministrationScope(
      model: model, generation: model.administrationGeneration)
    loadingOverview = true
    defer { loadingOverview = false }
    do {
      try await model.currentAdministration {
        try await reloadOverview(scope)
      }
    } catch {
      if let failure = scope.message(for: error) { errorMessage = failure }
    }
  }

  private func reloadOverview(_ scope: ServerAdministrationScope) async throws {
    let loaded = try await scope.request { try await client.serverBackupsOverview() }
    overview = loaded
  }

  private func run(_ action: @escaping @MainActor (ServerAdministrationScope) async throws -> Void)
  {
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    working = true
    errorMessage = nil
    actionTask = Task {
      defer {
        working = false
        actionTask = nil
      }
      do {
        try await model.currentAdministration {
          try scope.check()
          try await action(scope)
        }
      } catch { if let failure = scope.message(for: error) { errorMessage = failure } }
    }
  }

  private func clearSecrets() {
    passphrase = ""
    confirmation = ""
    restorePassphrase = ""
    prepared = nil
    restoreConfirmed = false
    acceptDifferentIdentity = false
  }
}

struct ServerDiagnosticsEditor: View {
  @EnvironmentObject private var model: AppModel
  let configuration: ServerConfigurationResponse
  let client: APIClient
  let saved: (ServerConfigurationResponse) -> Void
  @State private var draft: ServerSettingsDraft
  @State private var events: [ServerDiagnosticEvent] = []
  @State private var working = false
  @State private var actionTask: Task<Void, Never>?
  @State private var message: String?
  init(
    configuration: ServerConfigurationResponse, client: APIClient,
    saved: @escaping (ServerConfigurationResponse) -> Void
  ) {
    self.configuration = configuration
    self.client = client
    self.saved = saved
    _draft = State(initialValue: ServerSettingsDraft(configuration.stored))
  }
  var body: some View {
    TarvenSettingsSection(
      "Diagnostics", symbol: "stethoscope",
      description: "A report of the server's state, for when something goes wrong."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        Stepper(
          "Retain events for \(draft.value.eventRetentionDays) days",
          value: $draft.value.eventRetentionDays, in: 1...90)
        Stepper(
          "Maximum events: \(draft.value.maximumEvents)", value: $draft.value.maximumEvents,
          in: 100...10000, step: 100)
        Button("Save diagnostic settings") {
          let settings = draft.merged(onto: configuration.stored)
          run { scope in
            saved(try await scope.request { try await client.saveServerSettings(settings) })
          }
        }.disabled(!draft.isDirty)
        HStack {
          Button("Refresh events") {
            run { scope in events = try await scope.request { try await client.serverDiagnostics() }
            }
          }
          Button("Export sanitized diagnostics…") {
            run { scope in
              let data = try await scope.request { try await client.serverDiagnosticsExport() }
              let panel = NSSavePanel()
              panel.nameFieldStringValue = "Tarven-Diagnostics.json"
              guard panel.runModal() == .OK, let file = panel.url else { return }
              try scope.check()
              let access = file.startAccessingSecurityScopedResource()
              defer { if access { file.stopAccessingSecurityScopedResource() } }
              try data.write(to: file, options: .atomic)
              message = "Sanitized diagnostics saved."
            }
          }
        }
        Text(
          "The export contains bounded event codes and non-secret limits, not passwords, tokens, private keys, media paths or request bodies."
        )
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        ForEach(Array(events.prefix(20).enumerated()), id: \.offset) { _, event in
          Text(
            "\(ServerDateText.display(event.at)), \(ReadableState.text(event.severity)), "
              + ServerIssueText.title(for: event.code)
          )
          .font(.tarven(.caption)).textSelection(.enabled)
          .help(event.code)
        }
        if let message { Text(message).font(.tarven(.caption)).textSelection(.enabled) }
      }.frame(maxWidth: .infinity, alignment: .leading).disabled(working)
    }
    .onChange(of: configuration.stored) { _, latest in draft.follow(latest) }
    .task(id: model.administrationGeneration) {
      let scope = ServerAdministrationScope(
        model: model, generation: model.administrationGeneration)
      do {
        events = try await model.currentAdministration {
          try await scope.request { try await client.serverDiagnostics() }
        }
      } catch { if let failure = scope.message(for: error) { message = failure } }
    }.onDisappear { actionTask?.cancel() }
  }
  private func run(_ action: @escaping @MainActor (ServerAdministrationScope) async throws -> Void)
  {
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    working = true
    actionTask = Task {
      defer {
        working = false
        actionTask = nil
      }
      do {
        try await model.currentAdministration {
          try scope.check()
          try await action(scope)
        }
      } catch { if let failure = scope.message(for: error) { message = failure } }
    }
  }
}

/// The backup hour as Settings shows it: "Any time" for -1, otherwise "03:00" (server time).
enum ServerBackupHour {
  static func label(_ hour: Int) -> String {
    (0...23).contains(hour) ? String(format: "%02d:00", hour) : "Any time"
  }
}

/// Copy button with a brief "Copied" checkmark confirmation so users know the pasteboard updated.
struct TarvenCopyButton: View {
  let value: String
  var label: String = "Copy"
  var iconOnly = false
  var accessibilityLabelText: String?
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @State private var copied = false
  @State private var resetTask: Task<Void, Never>?

  var body: some View {
    Button {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(value, forType: .string)
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
        copied = true
      }
      resetTask?.cancel()
      resetTask = Task {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
          copied = false
        }
      }
    } label: {
      if iconOnly {
        if copied {
          Label("Copied", tarvenIcon: "checkmark")
            .font(.tarven(.caption, emphasized: true))
            .foregroundStyle(.green)
        } else {
          TarvenIcon("doc.on.doc")
        }
      } else {
        Label(
          copied ? "Copied" : label,
          tarvenIcon: copied ? "checkmark" : "doc.on.doc"
        )
      }
    }
    .help(copied ? "Copied" : label)
    .accessibilityLabel(copied ? "Copied" : (accessibilityLabelText ?? label))
    .onDisappear { resetTask?.cancel() }
  }
}

/// Settings › Network on a Linux server: every address devices reach it at, to copy.
struct ServerAddressesBox: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var addresses: [String]?
  @State private var loadError: String?

  var body: some View {
    TarvenSettingsSection(
      "Addresses", symbol: "link",
      description: "Where devices at home, over Tailscale or by name reach the server."
    ) {
      VStack(alignment: .leading, spacing: 8) {
        if let loadError {
          ErrorBanner(message: loadError, retry: { Task { await load() } }, inline: true)
        } else if let addresses {
          if addresses.isEmpty {
            Text("Home network access is off, so only the server computer itself can connect.")
              .foregroundStyle(.tarvenTextMuted)
          }
          ForEach(addresses, id: \.self) { address in
            HStack {
              Text(ServerAddressText.label(address)).foregroundStyle(.tarvenTextMuted)
                .frame(width: 110, alignment: .leading)
              Text(address).textSelection(.enabled).font(TarvenType.mono)
              Spacer()
              TarvenCopyButton(
                value: address, iconOnly: true, accessibilityLabelText: "Copy \(address)"
              )
              .buttonStyle(.borderless)
            }
          }
        } else {
          TarvenDelayedProgress(controlSize: .small)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: model.administrationGeneration) {
      await load()
    }
  }

  private func load() async {
    loadError = nil
    do {
      addresses = try await client.serverAddresses()
    } catch {
      if Task.isCancelled { return }
      addresses = nil
      loadError = error.localizedDescription
    }
  }
}

enum ServerAddressText {
  static func label(_ address: String) -> String {
    guard let host = URL(string: address)?.host() else { return "Address" }
    if host.hasSuffix(".local") { return "By name" }
    let parts = host.split(separator: ".").compactMap { Int($0) }
    // Tailscale hands out 100.64.0.0/10.
    if parts.count == 4, parts[0] == 100, (64...127).contains(parts[1]) { return "Tailscale" }
    return "Home network"
  }
}
