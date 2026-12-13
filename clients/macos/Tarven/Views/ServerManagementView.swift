import SwiftUI

struct ServerManagementView: View {
  /// Each settings page about the server shows one part; all share this view's loading,
  /// approval and deletion handling. Nothing hides behind an "Advanced" disclosure any more
  /// (owner, 30.11.2026): network, limits, backups and diagnostics have their own pages.
  enum Part {
    case server, people, power, maintenance, subtitles, aiSubtitles, backups, move, network
    case security
    case performance, diagnostics
  }

  @EnvironmentObject private var model: AppModel
  private let part: Part
  @State private var configuration: ServerConfigurationResponse?
  @State private var status: ServerStatusSummary?
  @State private var health: ServerHealthResponse?
  @State private var users: [UserAccessSummary] = []
  @State private var editingUser: UserAccessSummary?
  @State private var creatingUser = false
  @State private var error: String?
  @State private var loading = false
  @State private var capabilities: ServerCapabilities?
  @State private var profileToDelete: UserAccessSummary?
  @State private var deletingProfile: UUID?
  @State private var deletionTask: Task<Void, Never>?
  @State private var deletionRun = UUID()
  init(_ part: Part = .server) {
    self.part = part
  }

  private var client: APIClient? { model.profile.map(APIClient.init(profile:)) }
  private var isOwner: Bool { model.profile?.user?.role == .owner }
  private var hosting: ServerHostingKind {
    ServerHostingKind(capabilities: capabilities, isLocalHost: model.isLocalHost)
  }

  private var needsConfiguration: Bool {
    switch part {
    case .maintenance, .backups, .network, .diagnostics:
      return isOwner
    case .security:
      return isOwner
    case .server, .people, .power, .subtitles, .aiSubtitles, .move, .performance:
      return false
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      if let error,
        SettingsErrorBannerPolicy.shouldShowSectionError(
          error,
          pageAdministrationError: model.administrationErrorMessage,
          pageModelError: model.errorMessage)
      {
        ErrorBanner(
          message: error, retry: { Task { await reload() } }, retryDisabled: loading, inline: true)
      }
      switch part {
      case .people:
        profiles
        ServerDevicesSection()
      case .power: powerParts
      case .server: serverParts
      default: configurationParts
      }
    }
    .task(id: model.administrationGeneration) {
      await reload()
    }
    .onChange(of: model.administrationGeneration) { _, _ in
      cancelDeletion()
      error = nil
    }
    .onChange(of: model.profile?.sessionId) { _, _ in
      configuration = nil
      status = nil
      health = nil
      users = []
      capabilities = nil
      editingUser = nil
      creatingUser = false
      cancelDeletion()
      error = nil
    }
    .onDisappear { cancelDeletion() }
    .alert(
      "Delete \(profileToDelete?.user.shownName ?? "Profile")?",
      isPresented: Binding(
        get: { profileToDelete != nil },
        set: { if !$0 { profileToDelete = nil } }),
      presenting: profileToDelete
    ) { access in
      Button("Cancel", role: .cancel) {}
      Button("Delete profile", role: .destructive) { delete(access) }
    } message: { access in
      Text(
        "Favorites, playback progress and scene notes for \(access.user.shownName) will be permanently removed. Active sessions will end. Your media and shared library will stay unchanged."
      )
    }
    .sheet(item: $editingUser) { access in
      if let client {
        ServerProfileEditor(existing: access, client: client) {
          Task { await reload() }
        }
      }
    }
    .sheet(isPresented: $creatingUser) {
      if let client { ServerProfileEditor(client: client) { Task { await reload() } } }
    }
  }

  /// Settings › Power: when the server runs on a Mac, and what it does when nobody uses it. A
  /// Linux server can sleep or turn off its computer; one the Tarven app hosts only stops.
  @ViewBuilder private var powerParts: some View {
    if capabilities == nil && !model.isLocalHost && error == nil {
      TarvenDelayedProgress().frame(maxWidth: .infinity)
        .accessibilityLabel("Loading power settings")
    }
    if let client, capabilities != nil || model.isLocalHost {
      if hosting.hostsOnMac {
        ServerHostingEditor(
          client: client, available: capabilities?.nativeHostOperations == true)
      }
      ServerPowerEditor(client: client)
    }
  }

  @ViewBuilder private var serverParts: some View {
    if loading && status == nil {
      TarvenDelayedProgress().frame(maxWidth: .infinity)
        .accessibilityLabel("Loading server settings")
    }
    if let status {
      ServerSummaryCard(
        status: status, configuration: configuration, client: client,
        nativeHostAvailable: capabilities?.nativeHostOperations == true,
        hosting: hosting,
        refreshing: loading || deletingProfile != nil
      ) { Task { await reload() } }
    }
    if let health {
      ServerHealthCard(health: health)
    }
    if let configuration, let client {
      // The boxes keep their unsaved edits when another box saves, so they are not keyed on
      // the settings' revision.
      ServerEssentialsEditor(configuration: configuration, client: client) {
        self.configuration = $0
      }
      ServerVideoConversionCard(client: client)
    }
  }

  /// The pages that edit one part of the server's settings.
  @ViewBuilder private var configurationParts: some View {
    if needsConfiguration && configuration == nil && error == nil {
      TarvenDelayedProgress().frame(maxWidth: .infinity)
        .accessibilityLabel("Loading server settings")
    }
    if let client {
      switch part {
      case .maintenance:
        if isOwner, let configuration {
          ServerLibraryJobsEditor(configuration: configuration, client: client) {
            self.configuration = $0
          }
          ServerScrubPreviewsEditor(client: client)
          if model.libraryCapabilities.contains(ServerFeatureNames.fileChecks) {
            ServerFileWatchEditor(client: client)
          }
        }
      case .subtitles:
        if isOwner {
          ServerMediaSegmentsEditor(client: client)
        }
      case .aiSubtitles:
        // Settings › AI Subtitles (owner, 30.11.2026): the work first, then where it runs and
        // the models.
        let hasTasks = model.libraryCapabilities.contains(ServerFeatureNames.aiTasks)
        let hasPlace = isOwner && model.libraryCapabilities.contains(ServerFeatureNames.aiHelper)
        let hasSpeech =
          isOwner && model.libraryCapabilities.contains(ServerFeatureNames.serverSpeech)
        let hasTranslation =
          isOwner && model.libraryCapabilities.contains(ServerFeatureNames.subtitleTranslation)
        if hasTasks {
          AITasksSection(client: client)
        }
        if hasPlace {
          ServerAIPlaceEditor(client: client)
        }
        if hasSpeech {
          ServerSpeechEditor(client: client)
        }
        if hasTranslation {
          ServerTranslationEditor(client: client)
        }
        if !hasTasks && !hasPlace && !hasSpeech && !hasTranslation
          && !model.libraryCapabilities.contains(ServerFeatureNames.aiHelper)
        {
          TarvenSettingsSection(
            "AI subtitles",
            symbol: "waveform.badge.mic",
            description: "This server doesn't support AI subtitle tasks yet."
          ) {
            Text("Update the server to turn on speech recognition and subtitle translation.")
              .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
          }
        }
      case .backups:
        if isOwner, let configuration {
          ServerBackupsEditor(
            configuration: configuration, client: client,
            canRestartHost: capabilities?.nativeHostOperations == true
              || capabilities?.linuxPackage == true
          ) { self.configuration = $0 }
        }
      case .move:
        if isOwner {
          ServerMoveSection(client: client)
        }
      case .network:
        if isOwner, let configuration {
          if hosting == .linuxPackage,
            model.libraryCapabilities.contains(ServerFeatureNames.linuxNetwork)
          {
            // A Linux server tries changes like a Mac host does (owner, 30.11.2026: "at least the port").
            ServerAddressesBox(client: client)
            ServerNetworkEditor(
              configuration: configuration, client: client, nativeHostAvailable: true
            ) { Task { await reload() } }
          } else if hosting == .linuxPackage {
            ServerLinuxNetworkBox(configuration: configuration)
          } else {
            ServerNetworkEditor(
              configuration: configuration, client: client,
              nativeHostAvailable: capabilities?.nativeHostOperations == true
            ) { Task { await reload() } }
          }
        }
      case .security:
        if isOwner, let configuration {
          ServerSecurityEditor(configuration: configuration, client: client) { configuration in
            self.configuration = configuration
          }
        }
        ServerSecuritySection()
      case .performance:
        if isOwner {
          ServerPerformanceCard(client: client)
        }
      case .diagnostics:
        if isOwner {
          if let status { ServerDetailsBox(status: status) }
          if let configuration {
            ServerDiagnosticsEditor(configuration: configuration, client: client) {
              self.configuration = $0
            }
          }
        }
      default:
        EmptyView()
      }
    }
  }

  private var profiles: some View {
    TarvenSettingsSection(
      "Profiles",
      symbol: "person.2.fill",
      description:
        "Everyone who watches gets a profile. Choose what each profile can see; owners always see everything."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(users) { access in
          HStack(spacing: 12) {
            TarvenProfileAvatar(user: access.user, size: 36)
            VStack(alignment: .leading, spacing: 4) {
              Text(access.user.shownName).font(.tarven(.headline))
              Text(
                "\(TarvenStateLabels.userRole(access.user.role)), \(access.isEnabled ? "Enabled" : "Disabled")"
              )
              .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              HStack(spacing: 10) {
                Label(
                  pinStatus(access.user),
                  tarvenIcon: access.user.pinProtectionEnabled
                    ? "lock" : "person.crop.circle")
                Text(contentStatus(access.user))
              }.font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            }
            Spacer()
            Button("Edit profile…") { editingUser = access }
              .disabled(deletingProfile != nil)
              .accessibilityIdentifier("edit-profile-\(access.id.uuidString)")
            if canDelete(access) {
              Button("Delete profile…", role: .destructive) { profileToDelete = access }
                .disabled(deletingProfile != nil)
                .accessibilityIdentifier("delete-profile-\(access.id.uuidString)")
            }
            if deletingProfile == access.id { ProgressView().controlSize(.small) }
          }.padding(.vertical, 5)
          Divider()
        }
        Button("Create profile…") { creatingUser = true }
          .disabled(deletingProfile != nil)
          .accessibilityIdentifier("create-profile")
        Text("New profiles start without access to any titles until you choose them.")
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func pinStatus(_ user: UserSummary) -> String {
    if user.needsPinSetup { return "PIN setup required" }
    return user.pinProtectionEnabled ? "PIN protected" : "No PIN"
  }

  private func contentStatus(_ user: UserSummary) -> String {
    if let child = ProfileAgeSteps.summary(for: user.ageLimit) { return child }
    if user.role == .owner || user.accessMode == .entireLibrary { return "Entire library" }
    return user.accessMode == .selectedTitles ? "Selected titles" : "Existing storage grants"
  }

  private func canDelete(_ access: UserAccessSummary) -> Bool {
    guard model.profile?.user?.role == .owner,
      access.id != model.profile?.user?.id
    else { return false }
    return access.user.role != .owner || !access.isEnabled
      || users.filter { $0.user.role == .owner && $0.isEnabled }.count > 1
  }

  private func cancelDeletion() {
    deletionRun = UUID()
    deletionTask?.cancel()
    deletionTask = nil
    deletingProfile = nil
    profileToDelete = nil
  }

  private func delete(_ access: UserAccessSummary, allowUnlockRetry: Bool = true) {
    guard deletingProfile == nil, canDelete(access), let client else { return }
    let generation = model.administrationGeneration
    let run = UUID()
    deletionRun = run
    deletingProfile = access.id
    error = nil
    deletionTask = Task { @MainActor in
      defer {
        if deletionRun == run {
          deletingProfile = nil
          deletionTask = nil
        }
      }
      do {
        try await model.currentAdministration { try await client.deleteProfile(id: access.id) }
        guard deletionRun == run, model.isCurrentAdministration(generation), !Task.isCancelled
        else { return }
        model.didDeleteWatchingProfile(id: access.id)
        await reload()
      } catch is CancellationError {
      } catch {
        guard deletionRun == run, model.isCurrentAdministration(generation), !Task.isCancelled
        else { return }
        if allowUnlockRetry, let failure = error as? APIClientError, failure.isManagementLocked {
          guard await model.unlockManagementInteractively() else { return }
          guard deletionRun == run, model.isCurrentAdministration(generation), !Task.isCancelled
          else { return }
          deletingProfile = nil
          deletionTask = nil
          delete(access, allowUnlockRetry: false)
          return
        }
        if let failure = error as? APIClientError, failure == .serverIdentityMismatch {
          model.handleAdministrationFailure(error, generation: generation)
        } else {
          self.error = error.localizedDescription
        }
      }
    }
  }

  @MainActor private func reload() async {
    guard let client else { return }
    let generation = model.administrationGeneration
    loading = true
    defer { loading = false }
    do {
      switch part {
      case .people:
        guard isOwner else { return }
        let accounts = try await model.currentAdministration { try await client.serverUsers() }
        guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
        users = accounts
        error = nil
      case .power:
        guard isOwner else { return }
        let abilities = try await model.currentAdministration {
          try await client.serverCapabilities()
        }
        guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
        capabilities = abilities
        error = nil
      case .subtitles, .aiSubtitles, .move, .performance:
        // Each card on these pages loads its own endpoint with its own role checks.
        error = nil
      case .security:
        // Non-owner administrators manage only their own Touch ID passkey in ServerSecuritySection.
        guard isOwner else {
          error = nil
          return
        }
        let config = try await model.currentAdministration { try await client.serverSettings() }
        guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
        configuration = config
        error = nil
      case .maintenance:
        guard isOwner else { return }
        let config = try await model.currentAdministration { try await client.serverSettings() }
        guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
        configuration = config
        error = nil
      case .backups, .network:
        guard isOwner else { return }
        let loaded = try await model.currentAdministration {
          guard model.isCurrentAdministration(generation) else { throw CancellationError() }
          async let config = client.serverSettings()
          async let abilities = client.serverCapabilities()
          return try await (config, abilities)
        }
        guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
        (configuration, capabilities) = loaded
        error = nil
      case .diagnostics:
        guard isOwner else { return }
        let loaded = try await model.currentAdministration {
          guard model.isCurrentAdministration(generation) else { throw CancellationError() }
          async let config = client.serverSettings()
          async let overview = client.serverStatus()
          return try await (config, overview)
        }
        guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
        (configuration, status) = loaded
        error = nil
      case .server:
        guard isOwner else { return }
        let loaded = try await model.currentAdministration {
          guard model.isCurrentAdministration(generation) else { throw CancellationError() }
          async let config = client.serverSettings()
          async let overview = client.serverStatus()
          async let abilities = client.serverCapabilities()
          async let healthOverview = client.serverHealth()
          return try await (config, overview, abilities, healthOverview)
        }
        guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
        (configuration, status, capabilities, health) = loaded
        error = nil
      }
    } catch is CancellationError {
      // Without a newer load on its way, Power says so instead of waiting forever.
      if part == .power, !Task.isCancelled, capabilities == nil, !model.isLocalHost {
        error = "The power settings couldn't be loaded."
      }
    } catch {
      guard model.isCurrentAdministration(generation), !Task.isCancelled else { return }
      if let failure = error as? APIClientError,
        failure.isManagementLocked || failure == .serverIdentityMismatch
      {
        model.handleAdministrationFailure(error, generation: generation)
        return
      }
      self.error = error.localizedDescription
    }
  }
}

private struct ServerSecurityEditor: View {
  @EnvironmentObject private var model: AppModel
  let configuration: ServerConfigurationResponse
  let client: APIClient
  let saved: (ServerConfigurationResponse) -> Void
  @State private var draft: ServerSettingsDraft
  @State private var saving = false
  @State private var saveTask: Task<Void, Never>?
  @State private var error: String?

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
      "Sign-In & streaming limits", symbol: "gauge.with.dots.needle.50percent",
      description:
        "How many attempts and streams the server allows, so one device can't slow it down for everyone."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        Stepper(
          "Keep new devices signed in for \(draft.value.deviceSessionDays) days",
          value: $draft.value.deviceSessionDays, in: 1...365)
        Stepper(
          "Streams at the same time: \(draft.value.globalStreamLimit) in total",
          value: $draft.value.globalStreamLimit, in: draft.value.userStreamLimit...128)
        Stepper(
          "Streams at the same time: \(draft.value.userStreamLimit) per profile",
          value: $draft.value.userStreamLimit, in: 1...min(16, draft.value.globalStreamLimit))
        Text(
          "Existing sessions keep their current expiry. New pairing codes expire after five minutes. Device revocation stops affected streams immediately."
        )
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        if let error { ErrorBanner(message: error, inline: true) }
        Button(saving ? "Saving…" : "Save limits") {
          let generation = model.administrationGeneration
          let settings = draft.merged(onto: configuration.stored)
          saving = true
          saveTask = Task {
            defer {
              saving = false
              saveTask = nil
            }
            do {
              let updated = try await model.currentAdministration {
                guard model.isCurrentAdministration(generation) else { throw CancellationError() }
                return try await client.saveServerSettings(settings)
              }
              saved(updated)
              error = nil
            } catch is CancellationError {
            } catch {
              guard model.isCurrentAdministration(generation) else { return }
              if let failure = error as? APIClientError,
                failure.isManagementLocked || failure == .serverIdentityMismatch
              {
                model.handleAdministrationFailure(error, generation: generation)
                return
              }
              self.error = error.localizedDescription
            }
          }
        }.disabled(saving || !draft.isDirty)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
    .onChange(of: configuration.stored) { _, latest in draft.follow(latest) }
    .onDisappear { saveTask?.cancel() }
  }
}

/// Network access of a Linux server is set up there over SSH (`sudo tarven setup`), not from a Mac.
private struct ServerLinuxNetworkBox: View {
  let configuration: ServerConfigurationResponse

  var body: some View {
    TarvenSettingsSection(
      "Network", symbol: "network",
      description: "Which networks may reach the server and how it shows up in your home network."
    ) {
      VStack(alignment: .leading, spacing: 10) {
        LabeledContent(
          "Home network access", value: configuration.active.lanAccessEnabled ? "On" : "Off")
        LabeledContent("Port", value: String(configuration.active.lanHttpsPort))
        Text(
          "A Linux server's network access is set up on the server itself with `sudo tarven setup`."
        )
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
