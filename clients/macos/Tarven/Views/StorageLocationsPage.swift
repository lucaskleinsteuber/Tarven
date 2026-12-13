import AppKit
import SwiftUI

/// Settings › Storage Locations, all on one page (owner, 30.11.2026): the folders Tarven reads,
/// each with Scan and a menu, Add Folder…, what a scan is doing right now, and only when there is
/// something to decide, the files that need a look. It used to be split between this page and a
/// separate Manage Media window with its own list, which was confusing.
struct StorageLocationsPage: View {
  @EnvironmentObject private var model: AppModel
  @State private var drafts: [StorageLocationDraft] = []
  @State private var choosesServerFolder = false

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      locations
      scanActivity
      needsALook
      filesAndRules
    }
    .sheet(isPresented: $choosesServerFolder) {
      ServerFolderPicker { path in
        if !drafts.contains(where: { $0.path == path }) {
          drafts.append(StorageLocationDraft(path: path))
        }
      }
      .environmentObject(model)
    }
    .sheet(item: $model.importPreviewLibrary) { library in
      ImportPreviewView(library: library).environmentObject(model)
    }
  }

  private var locations: some View {
    TarvenSettingsSection(
      "Storage locations",
      symbol: "externaldrive.fill",
      description:
        "The folders Tarven reads your movies and shows from. Tarven only reads them: removing one never deletes or changes a file."
    ) {
      VStack(alignment: .leading, spacing: 0) {
        if model.libraries.isEmpty && drafts.isEmpty {
          Text("No folders yet. Add the folder with your movies or shows.")
            .foregroundStyle(.tarvenTextMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
        ForEach(model.libraries) { library in
          LibraryLocationRow(library: library, canEdit: model.canManageStorage)
          if library.id != model.libraries.last?.id || !drafts.isEmpty { Divider() }
        }
        ForEach($drafts) { $draft in
          draftRow($draft)
          if draft.id != drafts.last?.id { Divider() }
        }
        if model.canManageStorage {
          HStack {
            Button("Add folder…", systemImage: "plus") {
              if model.isLocalHost {
                chooseStorageLocations(into: &drafts)
              } else {
                choosesServerFolder = true
              }
            }
            .disabled(model.isWorking)
            .accessibilityIdentifier("media-manager-choose-locations")
            Spacer()
            if !drafts.isEmpty {
              Button("Cancel") { drafts = [] }
                .disabled(model.isWorking)
              Button(drafts.count == 1 ? "Add and scan" : "Add \(drafts.count) and scan") {
                let selected = drafts
                Task {
                  if await model.addStorageLocations(selected) { drafts = [] }
                }
              }
              .buttonStyle(TarvenPrimaryActionButtonStyle())
              .disabled(model.isWorking)
              .accessibilityIdentifier("media-manager-add-and-scan")
            }
          }
          .padding(.top, 12)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// A folder chosen but not added yet: its name and what it holds.
  private func draftRow(_ draft: Binding<StorageLocationDraft>) -> some View {
    HStack(spacing: 10) {
      TarvenIcon("folder.badge.plus").foregroundStyle(.tarvenTextMuted)
      VStack(alignment: .leading, spacing: 6) {
        Text(draft.wrappedValue.path).font(.tarven(.callout)).lineLimit(1).truncationMode(.middle)
        HStack {
          TextField(
            "Name (\(draft.wrappedValue.suggestedName))", text: draft.libraryName
          )
          .textFieldStyle(.roundedBorder)
          Picker("Holds", selection: draft.kind) {
            ForEach(LibraryKind.allCases, id: \.self) { kind in
              Text(kind.title).tag(kind)
            }
          }
          .frame(width: 200)
        }
      }
      Button {
        drafts.removeAll { $0.id == draft.wrappedValue.id }
      } label: {
        TarvenIcon("minus.circle.fill")
      }
      .buttonStyle(TarvenPressableButtonStyle())
      .accessibilityLabel("Don't Add \(draft.wrappedValue.suggestedName)")
    }
    .padding(.vertical, 10)
  }

  @ViewBuilder
  private var scanActivity: some View {
    let scans = model.activeScans + model.recentScans
    if !scans.isEmpty {
      TarvenSettingsSection(
        "Recent scans",
        symbol: "arrow.triangle.2.circlepath",
        description: "What Tarven found during its latest checks of your storage locations."
      ) {
        VStack(spacing: 0) {
          ForEach(scans.prefix(10)) { scan in
            ScanStatusRow(scan: scan, library: model.libraries.first { $0.id == scan.libraryId })
            if scan.id != scans.prefix(10).last?.id { Divider() }
          }
        }
      }
    }
  }

  /// Trailers Tarven couldn't match safely; only shown when there are some.
  @ViewBuilder
  private var needsALook: some View {
    if model.canManageMedia && !model.libraryImportReviews.isEmpty {
      TarvenSettingsSection(
        "Needs a look",
        symbol: "film.stack",
        description: "Trailers Tarven couldn't match to a movie safely. Assign or ignore them."
      ) {
        VStack(spacing: 10) {
          ForEach(model.libraryImportReviews) { review in
            TrailerImportReviewRow(review: review)
          }
        }
      }
    }
  }

  /// Extras, trailers and saved rules of one folder, in its import review.
  @ViewBuilder
  private var filesAndRules: some View {
    if model.canManageMedia && !model.libraries.isEmpty {
      TarvenSettingsSection(
        "Extras, trailers and rules",
        symbol: "rectangle.3.group.bubble",
        description:
          "See what Tarven found in a folder, mark extras or trailers of a title or season, and change rules you saved."
      ) {
        HStack {
          Spacer()
          if model.libraries.count == 1, let library = model.libraries.first {
            Button("Review files…") { model.importPreviewLibrary = library }
              .accessibilityIdentifier("review-import-\(library.id.uuidString.lowercased())")
          } else {
            Menu("Review files…") {
              ForEach(model.libraries) { library in
                Button(library.name) { model.importPreviewLibrary = library }
                  .accessibilityIdentifier(
                    "review-import-\(library.id.uuidString.lowercased())")
              }
            }
            .fixedSize()
          }
        }
      }
    }
  }
}

struct TrailerImportReviewRow: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @Environment(\.tarvenContrast) private var contrast
  let review: LibraryImportReviewSummary

  @State private var query: String
  @State private var candidates: [CatalogItemSummary] = []
  @State private var errorMessage: String?
  @State private var isSearching = false

  init(review: LibraryImportReviewSummary) {
    self.review = review
    _query = State(initialValue: review.detectedTitle)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(review.detectedTitle).font(.tarven(.headline))
          Text(review.relativePath)
            .font(TarvenType.mono)
            .foregroundStyle(.tarvenTextMuted)
            .lineLimit(1)
            .truncationMode(.middle)
          Text(review.reason).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        }
        Spacer()
        Button("Ignore", role: .destructive) {
          Task { await model.resolveImportReview(review, action: .ignore) }
        }
        .disabled(model.isWorking)
      }

      HStack {
        TextField("Search movies in this location", text: $query)
          .textFieldStyle(.roundedBorder)
        Button("Search movies") { Task { await searchMovies() } }
          .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
      }

      if isSearching { TarvenDelayedProgress(controlSize: .small) }
      ForEach(candidates) { movie in
        HStack {
          Text(movie.year.map { "\(movie.title) (\($0))" } ?? movie.title)
            .lineLimit(1)
          Spacer()
          Button("Assign to movie") {
            Task {
              await model.resolveImportReview(
                review,
                action: .assignToMovie,
                movieId: movie.id)
            }
          }
          .disabled(model.isWorking)
        }
        .padding(.leading, 10)
      }
      if let errorMessage {
        ErrorBanner(message: errorMessage, inline: true)
      }
    }
    .padding(12)
    .background(
      TarvenDesign.raisedSurface,
      in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: corners.control, style: .continuous)
        .stroke(
          TarvenDesign.cardStroke(for: contrast),
          lineWidth: TarvenDesign.strokeWidth(for: contrast))
    }
    .accessibilityIdentifier("trailer-import-review-\(review.id.uuidString.lowercased())")
  }

  private func searchMovies() async {
    isSearching = true
    errorMessage = nil
    defer { isSearching = false }
    do {
      candidates = try await model.searchMoviesForImportReview(
        query,
        libraryId: review.libraryId)
      if candidates.isEmpty {
        errorMessage = "No movies matched that search in this location."
      }
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

/// One storage location: its name, what it holds, its folder and state, Scan, and a menu with
/// the rest (watch for changes, Files Moved…, Remove…).
struct LibraryLocationRow: View {
  @EnvironmentObject private var model: AppModel
  let library: LibrarySummary
  let canEdit: Bool
  @State private var confirmingRemoval = false
  @State private var relocating = false

  var body: some View {
    HStack(alignment: .center, spacing: 10) {
      TarvenIcon(availabilitySymbol)
        .foregroundStyle(library.availability == .available ? Color.secondary : Color.orange)
        .frame(width: 22)
      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(library.name).font(.tarven(.headline)).lineLimit(1)
          Text(library.kind.title).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .fixedSize()
        }
        Text(library.path)
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
          .lineLimit(1)
          .truncationMode(.middle)
          .textSelection(.enabled)
        if let error = library.lastError, !error.isEmpty {
          Text(error).font(.tarven(.caption)).foregroundStyle(.orange).lineLimit(2)
        }
      }
      .layoutPriority(1)
      Spacer(minLength: 8)
      if canEdit, let pending = library.pendingReviewFiles, pending > 0,
        library.importPreviewRequired != true
      {
        Button(pending == 1 ? "1 needs review" : "\(pending) need review") {
          model.importPreviewLibrary = library
        }
        .buttonStyle(.borderless)
        .font(.tarven(.caption, emphasized: true))
        .foregroundStyle(.orange)
        .fixedSize()
        .accessibilityIdentifier("library-pending-review-\(library.id.uuidString.lowercased())")
      }
      Text(ReadableState.text(library.availability.rawValue))
        .font(.tarven(.caption))
        .foregroundStyle(library.availability == .available ? Color.secondary : Color.orange)
        .fixedSize()
      if canEdit {
        if library.importPreviewRequired == true {
          Button("Review…") { model.importPreviewLibrary = library }
            .disabled(model.isWorking)
            .fixedSize()
        } else {
          Button("Scan") { Task { await model.scanLibrary(id: library.id) } }
            .disabled(model.isWorking)
            .fixedSize()
        }
        Menu {
          if model.isLocalHost {
            Button("Show in Finder") {
              NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: library.path)
            }
            Divider()
          }
          if library.monitoringEnabled != nil {
            Toggle(
              "Watch for changes",
              isOn: Binding(
                get: { library.isMonitoringEnabled },
                set: { enabled in
                  Task { await model.setMonitoring(libraryID: library.id, enabled: enabled) }
                })
            )
            .disabled(library.importPreviewRequired == true || model.isWorking)
            Divider()
          }
          if model.profile?.user?.role == .owner {
            Button("Files moved…") { relocating = true }
              .disabled(model.isWorking)
              .accessibilityLabel("Storage location moved for \(library.name)")
            Divider()
          }
          Button("Remove…", role: .destructive) { confirmingRemoval = true }
            .disabled(model.isWorking)
            .accessibilityLabel("Remove \(library.name)")
        } label: {
          TarvenIcon("ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More for \(library.name)")
        .accessibilityIdentifier("library-menu-\(library.id.uuidString.lowercased())")
      }
    }
    .padding(.vertical, 10)
    .sheet(isPresented: $relocating) { StorageLocationMovedSheet(library: library) }
    .confirmationDialog(
      "Remove \(library.name)?", isPresented: $confirmingRemoval, titleVisibility: .visible
    ) {
      Button("Remove from Tarven", role: .destructive) {
        Task { await model.removeLibrary(id: library.id) }
      }
    } message: {
      Text(
        "Its titles leave the library, with their favorites, progress and history for every profile. Your media files are never deleted or changed."
      )
    }
  }

  private var availabilitySymbol: String {
    library.availability == .available
      ? "externaldrive.fill" : "externaldrive.badge.exclamationmark"
  }
}

/// Turns raw scan counters into plain, beginner-friendly English.
enum ScanSummaryText {
  static func summary(for scan: LibraryScanSummary) -> String {
    switch scan.state {
    case .queued:
      return "Waiting to start…"
    case .running:
      if scan.filesDiscovered > 0 {
        return
          "Checking \(scan.filesProcessed) of \(TarvenCountText.format(scan.filesDiscovered, singular: "file"))…"
      }
      return "Looking for new or changed files…"
    case .waitingForStorage:
      return "Waiting for the storage drive to come back online."
    case .failed:
      return "Scan failed."
    case .interrupted:
      return "Scan stopped before finishing."
    case .cancelled:
      return "Scan cancelled."
    case .completed:
      return completedSummary(for: scan)
    }
  }

  private static func completedSummary(for scan: LibraryScanSummary) -> String {
    var parts: [String] = []
    let addedTitles = scan.addedTitles ?? []
    if !addedTitles.isEmpty {
      let count = addedTitles.count
      let shown = addedTitles.prefix(3).map(\.title).joined(separator: ", ")
      if count == 1 {
        parts.append("1 new title: \(shown)")
      } else if count <= 3 {
        parts.append("\(count) new titles: \(shown)")
      } else if count >= 20 && scan.addedFiles > count {
        parts.append("20+ new titles: \(shown) and more")
      } else {
        parts.append("\(count) new titles: \(shown) and \(count - 3) more")
      }
    } else if scan.addedFiles > 0 {
      parts.append(scan.addedFiles == 1 ? "1 new file" : "\(scan.addedFiles) new files")
    }
    if scan.updatedFiles > 0 {
      parts.append(scan.updatedFiles == 1 ? "1 updated" : "\(scan.updatedFiles) updated")
    }
    if scan.missingFiles > 0 {
      parts.append(scan.missingFiles == 1 ? "1 missing" : "\(scan.missingFiles) missing")
    }
    if let pending = scan.pendingFiles, pending > 0 {
      parts.append(pending == 1 ? "1 needs review" : "\(pending) need review")
    }
    if let failed = scan.failedFiles, failed > 0 {
      parts.append(failed == 1 ? "1 couldn't be read" : "\(failed) couldn't be read")
    }
    if parts.isEmpty {
      return "Nothing new"
    }
    return parts.joined(separator: " · ")
  }
}

private struct ScanStatusRow: View {
  @EnvironmentObject private var model: AppModel
  let scan: LibraryScanSummary
  let library: LibrarySummary?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        TarvenIcon(symbol)
          .foregroundStyle(color)
        Text(library?.name ?? "Storage location").font(.tarven(.headline))
        Spacer()
        if let trigger = scan.trigger {
          Text(trigger.title)
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
        }
        if let attempt = scan.attempt, attempt > 1 {
          Text("Attempt \(attempt)")
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
        }
        Text(
          ServerDateText.display(scan.completedAt ?? scan.startedAt ?? scan.createdAt)
        )
        .font(.tarven(.caption))
        .foregroundStyle(.tarvenTextMuted)
        if scan.state == .queued || scan.state == .running || scan.state == .waitingForStorage {
          Button("Cancel") { Task { await model.cancelScan(id: scan.id) } }
            .disabled(model.isWorking)
            .controlSize(.small)
        }
      }
      if model.scanStatusUnavailable.contains(scan.id) {
        Text("Keeping the last known progress. Status will update when the server is reachable.")
          .font(.tarven(.caption))
          .foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      }
      if scan.state == .queued || scan.state == .running {
        ProgressView(
          value: Double(scan.filesProcessed), total: Double(max(scan.filesDiscovered, 1)))
      }
      Text(ScanSummaryText.summary(for: scan))
        .font(.tarven(.caption))
        .foregroundStyle(scan.state == .waitingForStorage ? Color.orange : Color.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if let error = scan.error, !error.isEmpty {
        Text(error)
          .font(.tarven(.caption))
          .foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      }
      ForEach(Array(scan.issues.prefix(3).enumerated()), id: \.offset) { _, issue in
        Text(issue.message)
          .font(.tarven(.caption))
          .foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.vertical, 10)
  }

  private var symbol: String {
    switch scan.state {
    case .queued, .running: "arrow.triangle.2.circlepath"
    case .waitingForStorage: "externaldrive.badge.exclamationmark"
    case .completed: "checkmark.circle.fill"
    case .failed, .interrupted: "exclamationmark.triangle.fill"
    case .cancelled: "xmark.circle.fill"
    }
  }

  private var color: Color {
    switch scan.state {
    case .queued, .running: .accentColor
    case .waitingForStorage: .orange
    case .completed: .green
    case .failed, .interrupted: .orange
    case .cancelled: .secondary
    }
  }
}

extension LibraryScanTrigger {
  fileprivate var title: String {
    switch self {
    case .manual: "Manual"
    case .fileChange: "Automatic change"
    case .startup: "Startup check"
    case .scheduled: "Scheduled check"
    case .storageReconnected: "Storage reconnected"
    case .classificationChanged: "Classification changed"
    }
  }
}
