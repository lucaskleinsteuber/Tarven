import SwiftUI

enum LibraryHealthSectionsVisibility {
  /// File problems and drives need the file watch capability (server 2.19.0+).
  static func showsFileWatch(capabilities: Set<String>) -> Bool {
    capabilities.contains(ServerFeatureNames.fileChecks)
  }
}

/// Inline health sections on Settings › Library (owner, 13.12.2026): replaces the old 6-tab
/// Library Health sheet whose segmented control clipped Drives and Excluded Items.
struct LibraryHealthSections: View {
  @EnvironmentObject private var model: AppModel
  @Binding var hideOfflineTitles: Bool

  var body: some View {
    LibraryDuplicatesSection()
    LibraryOfflineSection(hideOfflineTitles: $hideOfflineTitles)
    LibraryExclusionsSection()
    if LibraryHealthSectionsVisibility.showsFileWatch(capabilities: model.libraryCapabilities) {
      FileProblemsSection()
      DrivesSection()
    }
  }
}

private struct LibraryDuplicatesSection: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @State private var duplicateGroups: [DuplicateGroup] = []
  @State private var isLoading = false
  @State private var loaded = false
  @State private var error: String?
  @State private var mergeSource: DuplicateItemSummary?
  @State private var mergeTarget: DuplicateItemSummary?
  @State private var showingMergeConfirmation = false
  @State private var isMutating = false

  var body: some View {
    TarvenSettingsSection(
      "Duplicates",
      symbol: "doc.on.doc",
      description:
        "Movies and episodes that exist as more than one file. Tarven never deletes files: remove an unwanted copy yourself, or move watch history from a missing copy to the one you still have."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        if let error {
          ErrorBanner(
            message: error, retry: { Task { await load() } },
            retryDisabled: isLoading, inline: true)
        }
        if duplicateGroups.isEmpty && error != nil {
          EmptyView()
        } else if (isLoading || !loaded) && duplicateGroups.isEmpty {
          TarvenDelayedProgress(controlSize: .small)
            .accessibilityLabel("Checking duplicates")
        } else if duplicateGroups.isEmpty {
          Text("No duplicate titles.")
            .font(.tarven(.callout))
            .foregroundStyle(.tarvenTextMuted)
        } else {
          ForEach(duplicateGroups) { group in
            VStack(alignment: .leading, spacing: 8) {
              HStack {
                Text(group.title)
                  .font(.tarven(.body, emphasized: true))
                  .fixedSize(horizontal: false, vertical: true)
                if let year = group.year {
                  Text("(\(String(year)))")
                    .font(.tarven(.caption))
                    .foregroundStyle(.tarvenTextMuted)
                }
                Spacer()
                Text("\(group.items.count) versions")
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
              }
              VStack(spacing: 6) {
                ForEach(group.items) { item in
                  HStack(alignment: .top, spacing: 10) {
                    TarvenIcon(item.isAvailable ? "film" : "exclamationmark.triangle")
                      .foregroundStyle(item.isAvailable ? Color.secondary : Color.orange)
                      .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                      Text(item.fileName)
                        .font(.tarven(.callout))
                        .fixedSize(horizontal: false, vertical: true)
                      HStack(spacing: 10) {
                        if let size = item.fileSize {
                          Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                        }
                        Text(item.isAvailable ? "Available" : "File missing")
                      }
                      .font(.tarven(.caption))
                      .foregroundStyle(item.isAvailable ? Color.secondary : Color.orange)
                    }
                    Spacer(minLength: 8)
                    if !item.isAvailable, let available = group.items.first(where: \.isAvailable) {
                      Button("Move watch data…") {
                        mergeSource = item
                        mergeTarget = available
                        showingMergeConfirmation = true
                      }
                      .controlSize(.small)
                      .disabled(isMutating)
                    }
                  }
                  .padding(10)
                  .background(
                    TarvenDesign.surface,
                    in: RoundedRectangle(cornerRadius: corners.control))
                }
              }
            }
            if group.id != duplicateGroups.last?.id { Divider() }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: model.administrationGeneration) { await load() }
    .confirmationDialog(
      "Move watch data to the available copy?",
      isPresented: $showingMergeConfirmation,
      titleVisibility: .visible
    ) {
      Button("Move and remove missing copy", role: .destructive) {
        if let source = mergeSource, let target = mergeTarget {
          Task { await executeMerge(source: source, target: target) }
        }
      }
    } message: {
      Text(
        "Favorites, progress, viewing history and collection memberships of every profile move to “\(mergeTarget?.fileName ?? "the available copy")”. The missing copy is then removed from the library. Files on disk are never touched."
      )
    }
    .accessibilityIdentifier("library-health-duplicates")
  }

  private func load() async {
    guard let profile = model.profile else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      duplicateGroups = try await APIClient(profile: profile).healthDuplicates()
      error = nil
      loaded = true
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func executeMerge(source: DuplicateItemSummary, target: DuplicateItemSummary) async {
    guard !isMutating, let profile = model.profile else { return }
    isMutating = true
    defer { isMutating = false }
    do {
      try await APIClient(profile: profile).healthMerge(sourceId: source.id, targetId: target.id)
      await load()
    } catch {
      self.error = error.localizedDescription
    }
  }
}

private struct LibraryOfflineSection: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @Binding var hideOfflineTitles: Bool
  @State private var offlineTitles: [OfflineTitleSummary] = []
  @State private var offlineDays = 30
  @State private var isLoading = false
  @State private var loaded = false
  @State private var error: String?
  @State private var offlineRemoval: OfflineTitleSummary?
  @State private var isMutating = false

  var body: some View {
    TarvenSettingsSection(
      "Missing & offline titles",
      symbol: "externaldrive.badge.questionmark",
      description:
        "Titles whose file hasn't been found for a while. Removing one deletes its progress, favorites and history for every profile; the file on disk is never touched."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        Toggle("Hide offline titles on this Mac", isOn: $hideOfflineTitles)
        Divider()
        HStack {
          Text("Show titles missing for")
            .font(.tarven(.callout))
          Spacer()
          Picker("Offline for", selection: $offlineDays) {
            Text("7+ days").tag(7)
            Text("30+ days").tag(30)
            Text("90+ days").tag(90)
          }
          .labelsHidden()
          .fixedSize()
        }
        if let error {
          ErrorBanner(
            message: error, retry: { Task { await load() } },
            retryDisabled: isLoading, inline: true)
        }
        if offlineTitles.isEmpty && error != nil {
          EmptyView()
        } else if (isLoading || !loaded) && offlineTitles.isEmpty {
          TarvenDelayedProgress(controlSize: .small)
            .accessibilityLabel("Checking offline titles")
        } else if offlineTitles.isEmpty {
          Text("All titles in your library are reachable.")
            .font(.tarven(.callout))
            .foregroundStyle(.tarvenTextMuted)
        } else {
          ForEach(offlineTitles) { title in
            HStack(alignment: .top, spacing: 10) {
              TarvenIcon("exclamationmark.triangle")
                .foregroundStyle(.orange)
                .frame(width: 18)
              VStack(alignment: .leading, spacing: 3) {
                Text(title.title)
                  .font(.tarven(.body, emphasized: true))
                  .fixedSize(horizontal: false, vertical: true)
                Text(title.fileName)
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
                  .fixedSize(horizontal: false, vertical: true)
                Text("\(title.libraryName) · Offline for \(title.daysOffline) days")
                  .font(.tarven(.caption))
                  .foregroundStyle(.orange)
                  .fixedSize(horizontal: false, vertical: true)
              }
              Spacer(minLength: 8)
              Button("Remove…", role: .destructive) {
                offlineRemoval = title
              }
              .controlSize(.small)
              .disabled(isMutating)
            }
            .padding(10)
            .background(
              TarvenDesign.surface,
              in: RoundedRectangle(cornerRadius: corners.control))
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: "\(model.administrationGeneration)-\(offlineDays)") { await load() }
    .confirmationDialog(
      "Remove “\(offlineRemoval?.title ?? "")” from the library?",
      isPresented: Binding(
        get: { offlineRemoval != nil }, set: { if !$0 { offlineRemoval = nil } }),
      titleVisibility: .visible
    ) {
      Button("Remove from library", role: .destructive) {
        if let title = offlineRemoval { Task { await removeOfflineEntry(title) } }
      }
    } message: {
      Text(
        "Its details, favorites, progress, history and collection memberships are deleted for every profile. If the file comes back, it stays excluded until you bring it back under Excluded items."
      )
    }
    .accessibilityIdentifier("library-health-offline")
  }

  private func load() async {
    guard let profile = model.profile else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      offlineTitles = try await APIClient(profile: profile).healthOffline(days: offlineDays)
      error = nil
      loaded = true
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func removeOfflineEntry(_ title: OfflineTitleSummary) async {
    guard !isMutating, let profile = model.profile else { return }
    isMutating = true
    defer { isMutating = false }
    do {
      try await APIClient(profile: profile).healthRemoveEntry(mediaId: title.id)
      await load()
    } catch {
      self.error = error.localizedDescription
    }
  }
}

private struct LibraryExclusionsSection: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @State private var library: UUID?
  @State private var exclusions: [ExcludedMediaSummary] = []
  @State private var selectedExclusion: ExcludedMediaSummary?
  @State private var isLoading = false
  @State private var loaded = false
  @State private var error: String?
  @State private var isMutating = false
  @State private var reimportTask: Task<Void, Never>?

  var body: some View {
    TarvenSettingsSection(
      "Excluded items",
      symbol: "eye.slash",
      description:
        "Removed folders and files stay out of future scans until you bring them back here."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        if model.libraries.isEmpty {
          Text("Add a storage location above to manage excluded items.")
            .font(.tarven(.callout))
            .foregroundStyle(.tarvenTextMuted)
        } else {
          Picker("Storage location", selection: $library) {
            ForEach(model.libraries) { Text($0.name).tag(Optional($0.id)) }
          }
          .fixedSize()
          if let error {
            ErrorBanner(
              message: error, retry: { Task { await load() } },
              retryDisabled: isLoading, inline: true)
          }
          if exclusions.isEmpty && error != nil {
            EmptyView()
          } else if (isLoading || !loaded) && exclusions.isEmpty {
            TarvenDelayedProgress(controlSize: .small)
              .accessibilityLabel("Loading excluded items")
          } else if exclusions.isEmpty {
            Text("No excluded items in this location.")
              .font(.tarven(.callout))
              .foregroundStyle(.tarvenTextMuted)
          } else {
            ForEach(exclusions) { excluded in
              HStack(alignment: .top, spacing: 10) {
                TarvenIcon(excluded.isDirectory ? "folder" : "film")
                  .foregroundStyle(.tarvenTextMuted)
                  .frame(width: 18)
                Text(excluded.relativePath)
                  .font(.tarven(.callout))
                  .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Reimport…") { selectedExclusion = excluded }
                  .controlSize(.small)
                  .disabled(isMutating)
              }
              .padding(10)
              .background(
                TarvenDesign.surface,
                in: RoundedRectangle(cornerRadius: corners.control))
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(
      id:
        "\(model.administrationGeneration)-\(model.libraries.map(\.id))-\(library?.uuidString ?? "none")"
    ) {
      syncSelectedLibrary()
      await load()
    }
    .onDisappear {
      reimportTask?.cancel()
      reimportTask = nil
    }
    .confirmationDialog(
      "Reimport this item?",
      isPresented: Binding(
        get: { selectedExclusion != nil }, set: { if !$0 { selectedExclusion = nil } }),
      titleVisibility: .visible
    ) {
      Button("Reimport and scan") {
        guard !isMutating, let excluded = selectedExclusion, let profile = model.profile else {
          return
        }
        let generation = model.administrationGeneration
        isMutating = true
        reimportTask = Task {
          defer {
            isMutating = false
            reimportTask = nil
          }
          do {
            try await model.currentAdministration {
              try await APIClient(profile: profile).reinclude(
                library: excluded.libraryId, excluded: excluded.id)
            }
            guard model.isCurrentAdministration(generation) else { return }
            await load()
            await model.reloadAdministration()
          } catch is CancellationError {
          } catch {
            guard model.isCurrentAdministration(generation) else { return }
            model.handleAdministrationFailure(error, generation: generation)
            self.error = error.localizedDescription
          }
        }
      }
    } message: {
      Text(
        "This removes the exclusion and starts a scan. Previously deleted personal progress and history aren't restored."
      )
    }
    .accessibilityIdentifier("library-health-exclusions")
  }

  private func syncSelectedLibrary() {
    if let current = library, model.libraries.contains(where: { $0.id == current }) {
      return
    }
    library = model.libraries.first?.id
  }

  private func load() async {
    exclusions = []
    guard let library, let profile = model.profile else {
      loaded = true
      return
    }
    let generation = model.administrationGeneration
    isLoading = true
    defer { isLoading = false }
    do {
      let loadedItems = try await model.currentAdministration {
        try await APIClient(profile: profile).excludedItems(library: library)
      }
      guard model.isCurrentAdministration(generation), self.library == library else { return }
      exclusions = loadedItems
      error = nil
      loaded = true
    } catch is CancellationError {
    } catch {
      guard model.isCurrentAdministration(generation), self.library == library else { return }
      model.handleAdministrationFailure(error, generation: generation)
      self.error = error.localizedDescription
    }
  }
}

struct LibraryResetSheet: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var selected: Set<UUID> = []
  @State private var preview: ResetLibraryPreview?
  @State private var confirmation = false
  @State private var working = false
  @State private var result: LibraryMutationResult?
  @State private var error: String?
  @State private var operationTask: Task<Void, Never>?
  var body: some View {
    VStack(spacing: 0) {
      TarvenSheetHeader(
        title: "Reset library",
        subtitle: "Remove storage locations and everything Tarven knows about their titles.",
        symbol: "exclamationmark.triangle")
      Divider()
      resetContent
      Divider()
      footer
    }
    .tarvenSheetFrame(minWidth: 580, idealWidth: 650, minHeight: 480, idealHeight: 580)
    .background(TarvenBackdrop())
    .interactiveDismissDisabled(working)
    .onDisappear { operationTask?.cancel() }
    .onChange(of: model.profile?.sessionId) { _, _ in
      operationTask?.cancel()
      dismiss()
    }
    .confirmationDialog(
      "Permanently reset the selected libraries?", isPresented: $confirmation,
      titleVisibility: .visible
    ) {
      Button("Reset selected libraries", role: .destructive) {
        operationTask = Task { await reset() }
      }
    } message: {
      Text(
        "The selected libraries will be removed using your current management unlock. Your video files will not be changed. This cannot be undone without restoring a backup."
      )
    }
  }

  private var resetContent: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(
        "Choose the storage locations to remove. This deletes catalog entries, metadata, images, favorites and playback history for all users. Storage locations must be explicitly added again afterward."
      )
      List(model.libraries) { library in
        Toggle(
          library.name,
          isOn: Binding(
            get: { selected.contains(library.id) },
            set: {
              if $0 { selected.insert(library.id) } else { selected.remove(library.id) }
              preview = nil
            }))
      }.frame(minHeight: 150)
        .scrollContentBackground(.hidden)
      Text(
        "Videos, accounts, device sessions, server settings and TLS identity are never deleted. Existing backups are retained and may contain earlier library data."
      )
      .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
      if let preview {
        Text(
          "\(preview.titles) catalog entries, \(preview.artwork) artwork assets, \(preview.storageLocations) storage locations"
        ).font(.tarven(.headline))
      }
      if let result {
        Text(
          result.state == "completed"
            ? "Reset complete. Your video files were not changed."
            : working
              ? "Catalog removed. Waiting for the server to clean up its artwork…"
              : "Catalog removed. The server finishes cleaning up its artwork later; your video files were not changed."
        ).foregroundStyle(.tarvenTextMuted)
        if let serverError = result.error { ErrorBanner(message: serverError, inline: true) }
      }
      if let error { ErrorBanner(message: error, inline: true) }
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var footer: some View {
    HStack {
      if working { ProgressView().controlSize(.small) }
      Spacer()
      if result == nil {
        Button("Cancel") { dismiss() }
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .keyboardShortcut(.cancelAction)
          .disabled(working)
        Button(
          preview == nil ? "Review reset" : "Reset selected libraries…",
          role: preview == nil ? nil : .destructive
        ) {
          if preview != nil {
            confirmation = true
          } else {
            operationTask = Task { await review() }
          }
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .keyboardShortcut(.defaultAction)
        .disabled(selected.isEmpty || working || !model.canManageStorage)
      } else {
        TarvenSheetDoneButton { dismiss() }
          .disabled(working)
      }
    }
    .padding(16)
  }
  private func review() async {
    guard let profile = model.profile, model.canManageStorage else { return }
    let generation = model.administrationGeneration
    let libraries = selected.sorted { $0.uuidString < $1.uuidString }
    working = true
    defer { working = false }
    do {
      let loaded = try await model.currentAdministration {
        try await APIClient(profile: profile).previewReset(libraries: libraries)
      }
      guard model.isCurrentAdministration(generation) else { return }
      preview = loaded
      error = nil
    } catch is CancellationError {
    } catch {
      guard model.isCurrentAdministration(generation) else { return }
      model.handleAdministrationFailure(error, generation: generation)
      self.error = error.localizedDescription
    }
  }
  private func reset() async {
    guard let profile = model.profile, let preview, model.canManageStorage else { return }
    let generation = model.administrationGeneration
    working = true
    defer { working = false }
    do {
      let client = APIClient(profile: profile)
      let accepted: LibraryMutationResult
      do {
        accepted = try await model.currentAdministration {
          try await client.resetLibrary(preview: preview)
        }
      } catch let failure as APIClientError where failure.isManagementLocked {
        guard await model.unlockManagementInteractively() else { return }
        accepted = try await model.currentAdministration {
          try await client.resetLibrary(preview: preview)
        }
      }
      guard model.isCurrentAdministration(generation) else { return }
      result = accepted
      // The catalog is gone once the reset is accepted; artwork cleanup can take a while or stop
      // with a server error. Wait up to two minutes and never longer than the server is working.
      var checks = 0
      while let current = result, current.state != "completed", current.error == nil, checks < 24 {
        checks += 1
        try await Task.sleep(for: .seconds(5))
        guard model.isCurrentAdministration(generation) else { return }
        let updated = try await model.currentAdministration {
          try await client.libraryMutation(id: current.id)
        }
        guard model.isCurrentAdministration(generation) else { return }
        result = updated
      }
      guard model.isCurrentAdministration(generation) else { return }
      try await model.refresh()
      guard model.isCurrentAdministration(generation) else { return }
      await model.reloadAdministration()
      guard model.isCurrentAdministration(generation) else { return }
      error = nil
    } catch is CancellationError {} catch {
      guard model.isCurrentAdministration(generation) else { return }
      model.handleAdministrationFailure(error, generation: generation)
      self.error = error.localizedDescription
      self.preview = nil
    }
  }
}
