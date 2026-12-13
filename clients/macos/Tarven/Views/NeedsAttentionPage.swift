import SwiftUI

/// Tracks which completed scans' "Newly added" notices the person already dismissed so the Needs
/// attention badge returns to zero once acknowledged.
enum NeedsAttentionDismissal {
  static let key = "settings.needsAttention.dismissedScanIds"
  private static let maximumStored = 100

  static func dismissedIds(defaults: UserDefaults = .standard) -> Set<UUID> {
    let raw = defaults.stringArray(forKey: key) ?? []
    return Set(raw.compactMap(UUID.init(uuidString:)))
  }

  static func dismiss(_ scanIds: [UUID], defaults: UserDefaults = .standard) {
    guard !scanIds.isEmpty else { return }
    var list = (defaults.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:))
    for id in scanIds where !list.contains(id) {
      list.append(id)
    }
    if list.count > maximumStored {
      list = Array(list.suffix(maximumStored))
    }
    defaults.set(list.map(\.uuidString), forKey: key)
  }
}

struct PendingReviewBatch: Identifiable {
  var id: UUID { library.id }
  let library: LibrarySummary
  let summary: ImportPreviewSummary
  let items: [ImportPreviewItem]
}

struct AttentionAddedTitle: Identifiable, Equatable {
  let id: UUID
  let title: String
  let kind: MediaKind
  let scanId: UUID
  let libraryName: String
}

enum NeedsAttentionLoader {
  /// Latest scan per library that failed, was interrupted, or is waiting for storage.
  static func problemScans(
    recentScans: [LibraryScanSummary], activeScans: [LibraryScanSummary]
  ) -> [LibraryScanSummary] {
    let combined = activeScans + recentScans
    var latestByLibrary: [UUID: LibraryScanSummary] = [:]
    for scan in combined {
      if let existing = latestByLibrary[scan.libraryId] {
        if scan.createdAt > existing.createdAt {
          latestByLibrary[scan.libraryId] = scan
        }
      } else {
        latestByLibrary[scan.libraryId] = scan
      }
    }
    return latestByLibrary.values
      .filter { $0.state == .failed || $0.state == .interrupted || $0.state == .waitingForStorage }
      .sorted { $0.createdAt > $1.createdAt }
  }

  /// Newly added titles from recent completed scans that have not been dismissed yet.
  static func unseenAddedTitles(
    recentScans: [LibraryScanSummary],
    libraries: [LibrarySummary],
    dismissed: Set<UUID>
  ) -> [AttentionAddedTitle] {
    let names = Dictionary(uniqueKeysWithValues: libraries.map { ($0.id, $0.name) })
    var seenMedia = Set<UUID>()
    var results: [AttentionAddedTitle] = []
    for scan in recentScans where scan.state == .completed && !dismissed.contains(scan.id) {
      guard let added = scan.addedTitles, !added.isEmpty else { continue }
      let libraryName = names[scan.libraryId] ?? "Library"
      for item in added where seenMedia.insert(item.id).inserted {
        results.append(
          AttentionAddedTitle(
            id: item.id, title: item.title, kind: item.kind, scanId: scan.id,
            libraryName: libraryName))
      }
      if results.count >= 20 { break }
    }
    return results
  }

  /// Pending review count reported per library (falls back to latest completed scan if server is older).
  static func pendingFileCount(
    for library: LibrarySummary, recentScans: [LibraryScanSummary]
  ) -> Int {
    if let reported = library.pendingReviewFiles {
      return reported
    }
    let latestCompleted = recentScans.first {
      $0.libraryId == library.id && $0.state == .completed
    }
    return latestCompleted?.pendingFiles ?? 0
  }

  /// Lightweight count for the Settings sidebar badge without analyzing import trees.
  @MainActor
  static func badgeCount(model: AppModel, defaults: UserDefaults = .standard) async -> Int {
    guard let profile = model.profile, model.canManageMedia else { return 0 }
    let client = APIClient(profile: profile)
    let dismissed = NeedsAttentionDismissal.dismissedIds(defaults: defaults)
    var count = 0

    count += problemScans(recentScans: model.recentScans, activeScans: model.activeScans).count
    count +=
      unseenAddedTitles(
        recentScans: model.recentScans, libraries: model.libraries, dismissed: dismissed
      ).count

    var pendingTotal = 0
    for library in model.libraries {
      pendingTotal += pendingFileCount(for: library, recentScans: model.recentScans)
    }
    count += max(pendingTotal, model.libraryImportReviews.count)

    let supportsFileChecks = model.libraryCapabilities.contains(ServerFeatureNames.fileChecks)
    async let unmatched = try? client.healthUnmatched()
    async let duplicates = try? client.healthDuplicates()
    async let offline = try? client.healthOffline(days: 7)
    async let health = try? client.serverHealth()
    async let fileProblems: [FileProblemSummary]? =
      supportsFileChecks ? (try? client.fileProblems(ignored: false)) : nil

    count += (await unmatched)?.count ?? 0
    count += (await duplicates)?.count ?? 0
    count += (await offline)?.count ?? 0
    if (await health)?.backup?.lastAttemptFailed == true {
      count += 1
    }
    count += (await fileProblems)?.count ?? 0
    return count
  }
}

/// Settings › Needs attention: shows only what currently needs a decision or fix, with each action
/// right on the row so nothing requires digging through large lists or separate sheets.
struct NeedsAttentionPage: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.tarvenCorners) private var corners
  let onCountChange: (Int) -> Void
  let onOpenBackups: () -> Void

  @State private var isLoading = false
  @State private var hasLoaded = false
  @State private var loadError: String?
  @State private var actionError: String?
  @State private var working = false

  @State private var backupFailed = false
  @State private var backupErrorDetail: String?
  @State private var pendingBatches: [PendingReviewBatch] = []
  @State private var pendingNotice: String?
  @State private var unmatchedTitles: [UnmatchedTitleSummary] = []
  @State private var duplicateGroups: [DuplicateGroup] = []
  @State private var offlineTitles: [OfflineTitleSummary] = []
  @State private var fileProblems: [FileProblemSummary] = []
  @State private var dismissedScanIds: Set<UUID> = NeedsAttentionDismissal.dismissedIds()

  // Inline modal / confirmation states
  @State private var assigningTarget: (batch: PendingReviewBatch, item: ImportPreviewItem)?
  @State private var matchingTarget: (id: UUID, title: String)?
  @State private var mergeSource: DuplicateItemSummary?
  @State private var mergeTarget: DuplicateItemSummary?
  @State private var showingMergeConfirmation = false
  @State private var offlineRemoval: OfflineTitleSummary?

  private var problemScans: [LibraryScanSummary] {
    NeedsAttentionLoader.problemScans(
      recentScans: model.recentScans, activeScans: model.activeScans)
  }

  private var addedTitles: [AttentionAddedTitle] {
    NeedsAttentionLoader.unseenAddedTitles(
      recentScans: model.recentScans, libraries: model.libraries, dismissed: dismissedScanIds)
  }

  private var pendingPaths: Set<String> {
    Set(
      pendingBatches.flatMap { batch in
        batch.items.map { "\(batch.library.id.uuidString):\($0.relativePath.lowercased())" }
      })
  }

  private var uniqueTrailerReviews: [LibraryImportReviewSummary] {
    model.libraryImportReviews.filter { review in
      !pendingPaths.contains("\(review.libraryId.uuidString):\(review.relativePath.lowercased())")
    }
  }

  private var totalCount: Int {
    problemScans.count
      + (backupFailed ? 1 : 0)
      + pendingBatches.reduce(0) { $0 + $1.items.count }
      + uniqueTrailerReviews.count
      + addedTitles.count
      + unmatchedTitles.count
      + duplicateGroups.count
      + offlineTitles.count
      + fileProblems.count
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      if let loadError {
        ErrorBanner(
          message: loadError, retry: { Task { await reload() } }, retryDisabled: isLoading,
          inline: true)
      }
      if let actionError {
        ErrorBanner(message: actionError, inline: true)
      }

      if isLoading && !hasLoaded {
        TarvenDelayedProgress()
          .frame(maxWidth: .infinity, minHeight: 160)
          .accessibilityLabel("Checking what needs attention")
      } else if totalCount == 0 && loadError == nil {
        emptyState
      } else {
        if !problemScans.isEmpty || backupFailed {
          serverIssuesSection
        }
        if !pendingBatches.isEmpty {
          pendingFilesSection
        }
        if !uniqueTrailerReviews.isEmpty {
          trailerReviewsSection
        }
        if !addedTitles.isEmpty {
          addedTitlesSection
        }
        if !unmatchedTitles.isEmpty {
          unmatchedSection
        }
        if !duplicateGroups.isEmpty {
          duplicatesSection
        }
        if !offlineTitles.isEmpty {
          offlineSection
        }
        if !fileProblems.isEmpty {
          fileProblemsSection
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityIdentifier("settings-needs-attention-page")
    .task(id: "\(model.administrationGeneration)-\(model.recentScans.first?.id.uuidString ?? "")") {
      await reload()
    }
    .onChange(of: totalCount) { _, next in
      onCountChange(next)
    }
    .sheet(
      isPresented: Binding(
        get: { assigningTarget != nil }, set: { if !$0 { assigningTarget = nil } })
    ) {
      if let target = assigningTarget {
        ImportAssignmentEditor(items: [target.item], targets: target.batch.summary.targets) {
          changes in
          try await applyPendingAssignment(batch: target.batch, changes: changes)
        }
      }
    }
    .sheet(
      isPresented: Binding(
        get: { matchingTarget != nil }, set: { if !$0 { matchingTarget = nil } })
    ) {
      if let target = matchingTarget {
        MetadataMatchSheet(mediaId: target.id, title: target.title) {
          await reload()
        }
        .environmentObject(model)
      }
    }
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
        "Favorites, progress, viewing history and collection memberships move to “\(mergeTarget?.fileName ?? "the available copy")”. The missing copy is then removed from the library. Files on disk are never touched."
      )
    }
    .confirmationDialog(
      "Remove “\(offlineRemoval?.title ?? "")” from the library?",
      isPresented: Binding(
        get: { offlineRemoval != nil }, set: { if !$0 { offlineRemoval = nil } }),
      titleVisibility: .visible
    ) {
      Button("Remove from library", role: .destructive) {
        if let title = offlineRemoval { Task { await removeOffline(title) } }
      }
    } message: {
      Text(
        "Its details, favorites, progress and history are removed for every profile. Your file on disk is never touched."
      )
    }
  }

  // MARK: - Empty State

  private var emptyState: some View {
    VStack(spacing: 10) {
      TarvenIcon("checkmark.circle", size: 28)
        .foregroundStyle(.tarvenAccentText)
      Text("Everything looks good")
        .font(TarvenType.section)
        .foregroundStyle(.tarvenText)
      Text("No files waiting for review, no unmatched titles, and no failed scans or backups.")
        .font(TarvenType.body)
        .foregroundStyle(.tarvenTextMuted)
        .multilineTextAlignment(.center)
        .tarvenSettingsDescriptionWidth()
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 48)
    .accessibilityIdentifier("needs-attention-all-clear")
  }

  // MARK: - 1. Failed Scans & Backups

  private var serverIssuesSection: some View {
    TarvenSettingsSection(
      "Failed scans & backups",
      symbol: "exclamationmark.triangle",
      description: "Scans or backups that could not finish and can be retried now."
    ) {
      VStack(alignment: .leading, spacing: 10) {
        if backupFailed {
          HStack(spacing: 12) {
            TarvenIcon("exclamationmark.triangle")
              .foregroundStyle(.tarvenWarningText)
              .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              Text("The last automatic backup failed")
                .font(TarvenType.bodyEmphasis)
              if let backupErrorDetail, !backupErrorDetail.isEmpty {
                Text(backupErrorDetail)
                  .font(TarvenType.caption)
                  .foregroundStyle(.tarvenTextMuted)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            Spacer(minLength: 8)
            Button("Back up now") { Task { await runBackupNow() } }
              .disabled(working)
            Button("Open backups") { onOpenBackups() }
              .buttonStyle(.bordered)
          }
          .padding(.vertical, 6)
        }

        ForEach(problemScans) { scan in
          let libraryName =
            model.libraries.first { $0.id == scan.libraryId }?.name ?? "Storage location"
          HStack(spacing: 12) {
            TarvenIcon("exclamationmark.triangle")
              .foregroundStyle(.tarvenWarningText)
              .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              Text(libraryName)
                .font(TarvenType.bodyEmphasis)
              Text(ScanSummaryText.summary(for: scan))
                .font(TarvenType.caption)
                .foregroundStyle(.tarvenTextMuted)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Scan again") {
              Task {
                await model.scanLibrary(id: scan.libraryId)
                await reload()
              }
            }
            .disabled(model.isWorking || working)
          }
          .padding(.vertical, 6)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 2. Pending Files to Review

  private var pendingFilesSection: some View {
    TarvenSettingsSection(
      "Files needing review",
      symbol: "folder.badge.questionmark",
      description:
        "Files Tarven could not place automatically. Assign each one to a movie or show, or ignore it."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        if let pendingNotice {
          Text(pendingNotice)
            .font(TarvenType.caption)
            .foregroundStyle(.tarvenTextMuted)
        }
        ForEach(pendingBatches) { batch in
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text(batch.library.name)
                .font(TarvenType.captionEmphasis)
                .foregroundStyle(.tarvenTextMuted)
              Spacer()
              Button("Open import preview…") {
                model.importPreviewLibrary = batch.library
              }
              .buttonStyle(.link)
              .font(TarvenType.caption)
            }
            ForEach(batch.items) { item in
              HStack(spacing: 12) {
                TarvenIcon("questionmark.document")
                  .foregroundStyle(.tarvenWarningText)
                  .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                  Text(item.title)
                    .font(TarvenType.bodyEmphasis)
                    .lineLimit(1)
                  if let subtitle = ImportPreviewDisplay.subtitle(for: item) {
                    Text(subtitle)
                      .font(TarvenType.mono)
                      .foregroundStyle(.tarvenTextMuted)
                      .lineLimit(1)
                      .truncationMode(.middle)
                  }
                  if !item.reason.isEmpty {
                    Text(item.reason)
                      .font(TarvenType.caption)
                      .foregroundStyle(.tarvenTextMuted)
                      .fixedSize(horizontal: false, vertical: true)
                  }
                }
                Spacer(minLength: 8)
                Button("Assign…") {
                  assigningTarget = (batch, item)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(working)
                Button("Ignore") {
                  Task { await ignorePending(batch: batch, item: item) }
                }
                .controlSize(.small)
                .disabled(working)
              }
              .padding(.vertical, 6)
              if item.id != batch.items.last?.id { Divider() }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 3. Unmatched Trailers

  private var trailerReviewsSection: some View {
    TarvenSettingsSection(
      "Trailers without a movie",
      symbol: "film.stack",
      description: "Trailers Tarven couldn't link to a movie automatically. Assign or ignore them."
    ) {
      VStack(spacing: 10) {
        ForEach(uniqueTrailerReviews) { review in
          TrailerImportReviewRow(review: review)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 4. Newly Found Titles

  private var addedTitlesSection: some View {
    TarvenSettingsSection(
      "Newly found titles",
      symbol: "sparkles",
      description: "Titles added by recent scans."
    ) {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(addedTitles) { item in
          HStack(spacing: 12) {
            TarvenIcon(item.kind == .series ? "tv" : "film")
              .foregroundStyle(.tarvenTextMuted)
              .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              Text(item.title)
                .font(TarvenType.bodyEmphasis)
                .lineLimit(1)
              Text("\(item.kind.displayName), \(item.libraryName)")
                .font(TarvenType.caption)
                .foregroundStyle(.tarvenTextMuted)
            }
            Spacer(minLength: 8)
            Button("Open") {
              model.requestedMediaDetail = item.id
              model.isSettingsPresented = false
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            if item.kind == .movie || item.kind == .series {
              Button("Match…") {
                matchingTarget = (item.id, item.title)
              }
              .controlSize(.small)
            }
          }
          .padding(.vertical, 4)
          if item.id != addedTitles.last?.id { Divider() }
        }
        HStack {
          Spacer()
          Button("Dismiss list") {
            let ids = Array(Set(addedTitles.map(\.scanId)))
            NeedsAttentionDismissal.dismiss(ids)
            dismissedScanIds = NeedsAttentionDismissal.dismissedIds()
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
        }
        .padding(.top, 4)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 5. Unmatched Metadata

  private var unmatchedSection: some View {
    TarvenSettingsSection(
      "Unmatched titles",
      symbol: "questionmark.folder",
      description: "Movies and shows that have not been matched to TMDB yet."
    ) {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(unmatchedTitles) { title in
          HStack(spacing: 12) {
            TarvenIcon("questionmark.folder")
              .foregroundStyle(.tarvenTextMuted)
              .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              Text(title.title)
                .font(TarvenType.bodyEmphasis)
                .lineLimit(1)
              Text(title.fileName)
                .font(TarvenType.caption)
                .foregroundStyle(.tarvenTextMuted)
                .lineLimit(1)
                .truncationMode(.middle)
              if !title.issueReason.isEmpty {
                Text(title.issueReason)
                  .font(TarvenType.caption)
                  .foregroundStyle(.tarvenTextMuted)
              }
            }
            Spacer(minLength: 8)
            Button("Match…") {
              matchingTarget = (title.id, title.title)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          }
          .padding(.vertical, 4)
          if title.id != unmatchedTitles.last?.id { Divider() }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 6. Duplicates

  private var duplicatesSection: some View {
    TarvenSettingsSection(
      "Duplicate titles",
      symbol: "square.stack",
      description:
        "Titles that appear as several files. Move watch data from a missing copy to the available one, or remove the extra file yourself."
    ) {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(duplicateGroups) { group in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(group.year.map { "\(group.title) (\($0))" } ?? group.title)
                .font(TarvenType.bodyEmphasis)
              Spacer()
              Text("\(group.items.count) versions")
                .font(TarvenType.caption)
                .foregroundStyle(.tarvenTextMuted)
            }
            ForEach(group.items) { item in
              HStack(spacing: 10) {
                TarvenIcon(item.isAvailable ? "film" : "exclamationmark.triangle")
                  .foregroundStyle(
                    item.isAvailable
                      ? AnyShapeStyle(.tarvenTextMuted) : AnyShapeStyle(.tarvenWarningText)
                  )
                  .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                  Text(item.fileName).font(TarvenType.body).lineLimit(1).truncationMode(.middle)
                  Text(
                    [
                      item.fileSize.map {
                        ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)
                      },
                      item.isAvailable ? "Available" : "File missing",
                    ].compactMap { $0 }.joined(separator: ", ")
                  )
                  .font(TarvenType.caption)
                  .foregroundStyle(
                    item.isAvailable
                      ? AnyShapeStyle(.tarvenTextMuted) : AnyShapeStyle(.tarvenWarningText))
                }
                Spacer(minLength: 8)
                if !item.isAvailable, let available = group.items.first(where: \.isAvailable) {
                  Button("Move watch data…") {
                    mergeSource = item
                    mergeTarget = available
                    showingMergeConfirmation = true
                  }
                  .buttonStyle(.bordered)
                  .controlSize(.small)
                  .disabled(working)
                }
              }
            }
          }
          .padding(.vertical, 6)
          if group.id != duplicateGroups.last?.id { Divider() }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 7. Offline Titles

  private var offlineSection: some View {
    TarvenSettingsSection(
      "Missing & offline titles",
      symbol: "externaldrive.badge.exclamationmark",
      description:
        "Titles whose file has been missing for at least 7 days. Your media files are never touched."
    ) {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(offlineTitles) { title in
          HStack(spacing: 12) {
            TarvenIcon("exclamationmark.triangle")
              .foregroundStyle(.tarvenWarningText)
              .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              Text(title.title).font(TarvenType.bodyEmphasis).lineLimit(1)
              Text("\(title.libraryName), offline for \(title.daysOffline) days")
                .font(TarvenType.caption)
                .foregroundStyle(.tarvenTextMuted)
            }
            Spacer(minLength: 8)
            Button("Remove…", role: .destructive) {
              offlineRemoval = title
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(working)
          }
          .padding(.vertical, 4)
          if title.id != offlineTitles.last?.id { Divider() }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 8. File Problems

  private var fileProblemsSection: some View {
    TarvenSettingsSection(
      "File problems",
      symbol: "exclamationmark.shield",
      description: "Files where the background file watch found an error or unexpected change."
    ) {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(fileProblems) { problem in
          HStack(alignment: .top, spacing: 12) {
            TarvenIcon(FileWatchText.problemSymbol(problem.state))
              .foregroundStyle(.tarvenWarningText)
              .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              Text("\(problem.title), \(FileWatchText.problemTitle(problem.state))")
                .font(TarvenType.bodyEmphasis)
              Text(problem.fileName)
                .font(TarvenType.caption)
                .foregroundStyle(.tarvenTextMuted)
                .lineLimit(1)
                .truncationMode(.middle)
              if let detail = problem.detail {
                Text(detail)
                  .font(TarvenType.caption)
                  .foregroundStyle(.tarvenTextMuted)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
              Button("Examine again") {
                Task { await recheckFile(problem) }
              }
              .buttonStyle(.bordered)
              .controlSize(.small)
              .disabled(working)
              Button("Set aside") {
                Task { await ignoreFileProblem(problem) }
              }
              .controlSize(.small)
              .disabled(working)
            }
          }
          .padding(.vertical, 4)
          if problem.id != fileProblems.last?.id { Divider() }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - Loading & Actions

  private func reload() async {
    guard let profile = model.profile else { return }
    let client = APIClient(profile: profile)
    let supportsFileChecks = model.libraryCapabilities.contains(ServerFeatureNames.fileChecks)
    isLoading = true
    defer {
      isLoading = false
      hasLoaded = true
    }

    dismissedScanIds = NeedsAttentionDismissal.dismissedIds()
    var firstError: String?

    async let unmatchedTask: Result<[UnmatchedTitleSummary], Error> = {
      do { return .success(try await client.healthUnmatched()) } catch { return .failure(error) }
    }()
    async let duplicatesTask: Result<[DuplicateGroup], Error> = {
      do { return .success(try await client.healthDuplicates()) } catch { return .failure(error) }
    }()
    async let offlineTask: Result<[OfflineTitleSummary], Error> = {
      do { return .success(try await client.healthOffline(days: 7)) } catch {
        return .failure(error)
      }
    }()
    async let healthTask: ServerHealthResponse? = try? client.serverHealth()
    async let fileProblemsTask: [FileProblemSummary] =
      supportsFileChecks ? ((try? client.fileProblems(ignored: false)) ?? []) : []

    switch await unmatchedTask {
    case .success(let items): unmatchedTitles = items
    case .failure(let error): firstError = firstError ?? error.localizedDescription
    }
    switch await duplicatesTask {
    case .success(let items): duplicateGroups = items
    case .failure(let error): firstError = firstError ?? error.localizedDescription
    }
    switch await offlineTask {
    case .success(let items): offlineTitles = items
    case .failure(let error): firstError = firstError ?? error.localizedDescription
    }
    let health = await healthTask
    backupFailed = health?.backup?.lastAttemptFailed == true
    backupErrorDetail = health?.backup?.lastError
    fileProblems = await fileProblemsTask

    // Fetch ONLY pending files for storage locations that actually report pending files.
    var loadedBatches: [PendingReviewBatch] = []
    for library in model.libraries {
      let pendingCount = NeedsAttentionLoader.pendingFileCount(
        for: library, recentScans: model.recentScans)
      guard pendingCount > 0 || library.importPreviewRequired == true else { continue }
      do {
        let preview = try await client.analyzeImport(libraryId: library.id)
        if preview.counts.pending > 0 {
          let page = try await client.importPreviewItems(
            libraryId: library.id, previewId: preview.previewId, offset: 0, limit: 100,
            filter: "pending")
          if !page.items.isEmpty {
            loadedBatches.append(
              PendingReviewBatch(library: library, summary: preview, items: page.items))
          }
        }
      } catch {
        // A running scan or unreachable drive shouldn't break the rest of Needs attention.
        if pendingNotice == nil {
          pendingNotice =
            "Some folders are currently scanning; pending files will appear once done."
        }
      }
    }
    pendingBatches = loadedBatches
    loadError = firstError
    onCountChange(totalCount)
  }

  private func applyPendingAssignment(
    batch: PendingReviewBatch, changes: [ImportAssignmentUpdate]
  ) async throws {
    guard let profile = model.profile else { return }
    let client = APIClient(profile: profile)
    let updated = try await client.updateImportPreview(
      libraryId: batch.library.id, previewId: batch.summary.previewId,
      revision: batch.summary.revision, assignments: changes)
    let scan = try await client.confirmImportPreview(
      libraryId: batch.library.id, previewId: updated.previewId, revision: updated.revision)
    await model.didConfirmImport(scan: scan)
    await reload()
  }

  private func ignorePending(batch: PendingReviewBatch, item: ImportPreviewItem) async {
    guard !working else { return }
    working = true
    actionError = nil
    defer { working = false }
    do {
      let change = ImportAssignmentUpdate(
        relativePath: item.relativePath, isDirectory: item.isDirectory, kind: nil)
      try await applyPendingAssignment(batch: batch, changes: [change])
    } catch {
      actionError = error.localizedDescription
    }
  }

  private func runBackupNow() async {
    guard !working, let profile = model.profile else { return }
    working = true
    actionError = nil
    defer { working = false }
    do {
      try await APIClient(profile: profile).createDatabaseBackup()
      backupFailed = false
      backupErrorDetail = nil
      await reload()
    } catch {
      actionError = error.localizedDescription
    }
  }

  private func executeMerge(source: DuplicateItemSummary, target: DuplicateItemSummary) async {
    guard !working, let profile = model.profile else { return }
    working = true
    actionError = nil
    defer { working = false }
    do {
      try await APIClient(profile: profile).healthMerge(sourceId: source.id, targetId: target.id)
      await reload()
    } catch {
      actionError = error.localizedDescription
    }
  }

  private func removeOffline(_ title: OfflineTitleSummary) async {
    guard !working, let profile = model.profile else { return }
    working = true
    actionError = nil
    defer { working = false }
    do {
      try await APIClient(profile: profile).healthRemoveEntry(mediaId: title.id)
      await reload()
    } catch {
      actionError = error.localizedDescription
    }
  }

  private func recheckFile(_ problem: FileProblemSummary) async {
    guard !working, let profile = model.profile else { return }
    working = true
    actionError = nil
    defer { working = false }
    do {
      try await APIClient(profile: profile).recheckFile(mediaId: problem.mediaId)
      await reload()
    } catch {
      actionError = error.localizedDescription
    }
  }

  private func ignoreFileProblem(_ problem: FileProblemSummary) async {
    guard !working, let profile = model.profile else { return }
    working = true
    actionError = nil
    defer { working = false }
    do {
      try await APIClient(profile: profile).setFileProblemIgnored(
        mediaId: problem.mediaId, ignored: true)
      await reload()
    } catch {
      actionError = error.localizedDescription
    }
  }
}
