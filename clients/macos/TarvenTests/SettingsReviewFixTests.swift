import AppKit
import CoreText
import Foundation
import Testing

@testable import Tarven

@MainActor struct SettingsReviewFixTests {
  private func settings(revision: Int64 = 1) -> ServerPolicySettings {
    ServerPolicySettings(
      version: 1, serverName: "Test Server", lanAccessEnabled: false, lanHttpsPort: 43_111,
      revision: revision, pairingEnabled: true, deviceSessionDays: 30, globalStreamLimit: 8,
      userStreamLimit: 3, bonjourEnabled: true, allowedNetworks: nil, monitoringEnabled: true,
      reconciliationMinutes: 360, maintenanceStartHour: 2, maintenanceEndHour: 6,
      jobQueueLimit: 100, automaticBackupsEnabled: true, backupIntervalHours: 24,
      dailyBackupsRetained: 7, weeklyBackupsRetained: 4, eventRetentionDays: 14,
      maximumEvents: 1_000)
  }

  @Test func unchangedDraftFollowsTheServer() {
    var draft = ServerSettingsDraft(settings())
    var latest = settings(revision: 2)
    latest.backupIntervalHours = 12
    draft.follow(latest)
    #expect(draft.value == latest)
    #expect(!draft.isDirty)
  }

  @Test func theBackupHourIsSavedOnlyWhenThisBoxChangedIt() {
    var draft = ServerSettingsDraft(settings())
    draft.value.backupHour = 3
    var latest = settings(revision: 2)
    latest.backupHour = -1
    #expect(draft.merged(onto: latest).backupHour == 3)
    #expect(ServerSettingsDraft(settings()).merged(onto: latest).backupHour == -1)
    #expect(ServerBackupHour.label(3) == "03:00")
    #expect(ServerBackupHour.label(-1) == "Any time")
  }

  @Test func anotherBoxSavingKeepsThisBoxsEdits() {
    var draft = ServerSettingsDraft(settings())
    draft.value.dailyBackupsRetained = 10
    var latest = settings(revision: 2)
    latest.pairingEnabled = false
    draft.follow(latest)
    #expect(draft.isDirty)
    #expect(draft.value.dailyBackupsRetained == 10)
    #expect(draft.value.pairingEnabled == false)
    #expect(draft.value.revision == 2)
  }

  @Test func savingSendsTheLatestSettingsWithOnlyThisBoxsChanges() {
    var draft = ServerSettingsDraft(settings())
    draft.value.eventRetentionDays = 30
    var latest = settings(revision: 3)
    latest.serverName = "Renamed"
    latest.jobQueueLimit = 200
    let sent = draft.merged(onto: latest)
    #expect(sent.eventRetentionDays == 30)
    #expect(sent.serverName == "Renamed")
    #expect(sent.jobQueueLimit == 200)
    #expect(sent.revision == 3)
  }

  @Test func savedChangesLeaveTheDraftClean() {
    var draft = ServerSettingsDraft(settings())
    draft.value.weeklyBackupsRetained = 8
    var saved = settings(revision: 2)
    saved.weeklyBackupsRetained = 8
    draft.follow(saved)
    #expect(!draft.isDirty)
    #expect(draft.value == saved)
  }

  @Test func settingsErrorBannerDeduplicatesPageAndSectionErrors() {
    #expect(
      SettingsErrorBannerPolicy.topError(
        category: .server, administrationError: "The server could not be reached.",
        modelError: "Fallback error") == "The server could not be reached.")
    #expect(
      SettingsErrorBannerPolicy.topError(
        category: .updatesAndAbout, administrationError: "The server could not be reached.",
        modelError: "Model error") == nil)
    #expect(
      SettingsErrorBannerPolicy.topError(
        category: .general, administrationError: "   ", modelError: "Offline") == "Offline")

    #expect(
      !SettingsErrorBannerPolicy.shouldShowSectionError(
        "The server could not be reached.",
        pageAdministrationError: "The server could not be reached.",
        pageModelError: nil))
    #expect(
      SettingsErrorBannerPolicy.shouldShowSectionError(
        "Backup directory is read-only.",
        pageAdministrationError: "The server could not be reached.",
        pageModelError: nil))
    #expect(
      !SettingsErrorBannerPolicy.shouldShowSectionError(
        nil, pageAdministrationError: nil, pageModelError: nil))
  }

  @Test func playbackPickerNormalizationSnapsLegacyValuesToMenuChoices() {
    #expect(SettingsChoiceNormalization.autoHideDelay(3.0) == 3.0)
    #expect(SettingsChoiceNormalization.autoHideDelay(4.2) == 5.0)
    #expect(SettingsChoiceNormalization.autoHideDelay(0.5) == 2.0)
    #expect(SettingsChoiceNormalization.autoHideDelay(20.0) == 8.0)

    #expect(SettingsChoiceNormalization.seekInterval(15) == 15)
    #expect(SettingsChoiceNormalization.seekInterval(12) == 10)
    #expect(SettingsChoiceNormalization.seekInterval(18) == 20)
    #expect(SettingsChoiceNormalization.seekInterval(90) == 60)
  }

  @Test func subtitleLanguageSelectionEnforcesOneToFiveBounds() {
    #expect(!SubtitleLanguageSelection.canToggle(code: "en", in: ["en"]))
    #expect(SubtitleLanguageSelection.toggled(code: "en", in: ["en"]) == nil)

    let five = ["en", "de", "fr", "es", "it"]
    #expect(!SubtitleLanguageSelection.canToggle(code: "ja", in: five))
    #expect(SubtitleLanguageSelection.toggled(code: "ja", in: five) == nil)
    #expect(SubtitleLanguageSelection.canToggle(code: "fr", in: five))
    #expect(SubtitleLanguageSelection.toggled(code: "fr", in: five) == ["en", "de", "es", "it"])
    #expect(SubtitleLanguageSelection.toggled(code: "de", in: ["en"]) == ["en", "de"])
  }

  @Test func stateLabelsAvoidCamelCaseCapitalizedArtifacts() {
    #expect(TarvenStateLabels.hostState(.setupRequired) == "Setup required")
    #expect(TarvenStateLabels.hostState(.running) == "Running")
    #expect(TarvenStateLabels.libraryAvailability(.error) == "Access error")
    #expect(TarvenStateLabels.libraryAvailability(.available) == "Available")
    #expect(TarvenStateLabels.userRole(.admin) == "Administrator")
    #expect(TarvenStateLabels.userRole(.owner) == "Owner")
  }

  @Test func scanSummaryTextUsesPlainLanguageInsteadOfRawCounters() {
    let libraryId = UUID()
    func scan(
      state: LibraryScanState = .completed,
      discovered: Int = 873,
      processed: Int = 873,
      added: Int = 0,
      updated: Int = 0,
      missing: Int = 0,
      pending: Int? = 0,
      failed: Int? = 0,
      addedTitles: [ScanAddedTitle]? = nil
    ) -> LibraryScanSummary {
      LibraryScanSummary(
        id: UUID(), libraryId: libraryId, state: state,
        createdAt: "2026-12-13T10:00:00Z", startedAt: "2026-12-13T10:00:01Z",
        completedAt: "2026-12-13T10:00:05Z", filesDiscovered: discovered,
        filesProcessed: processed, addedFiles: added, updatedFiles: updated,
        missingFiles: missing, skippedFiles: 873, error: nil, issues: [],
        pendingFiles: pending, failedFiles: failed, addedTitles: addedTitles)
    }

    #expect(ScanSummaryText.summary(for: scan()) == "Nothing new")
    let twoAdded = scan(
      added: 2,
      addedTitles: [
        ScanAddedTitle(id: UUID(), title: "Arrival", kind: .movie),
        ScanAddedTitle(id: UUID(), title: "Blade Runner", kind: .movie),
      ])
    #expect(ScanSummaryText.summary(for: twoAdded) == "2 new titles: Arrival, Blade Runner")

    let fourAdded = scan(
      added: 4,
      pending: 2,
      addedTitles: [
        ScanAddedTitle(id: UUID(), title: "One", kind: .movie),
        ScanAddedTitle(id: UUID(), title: "Two", kind: .movie),
        ScanAddedTitle(id: UUID(), title: "Three", kind: .movie),
        ScanAddedTitle(id: UUID(), title: "Four", kind: .movie),
      ])
    #expect(
      ScanSummaryText.summary(for: fourAdded)
        == "4 new titles: One, Two, Three and 1 more · 2 need review")

    let running = scan(state: .running, discovered: 100, processed: 42)
    #expect(ScanSummaryText.summary(for: running) == "Checking 42 of 100 files…")
    #expect(ScanSummaryText.summary(for: scan(state: .failed)) == "Scan failed.")
  }

  @Test func backupStatusTextFormatsKindRelativeDatesAndOverviewSummary() throws {
    #expect(BackupStatusText.kindLabel("daily") == "Daily")
    #expect(BackupStatusText.kindLabel("preUpdate") == "Before update")
    #expect(BackupStatusText.kindLabel("preRestore") == "Before restore")

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let now = try #require(ServerDate.parse("2026-12-13T12:00:00Z"))

    let todayText = BackupStatusText.relativeDateTime(
      "2026-12-13T03:00:00Z", now: now, calendar: calendar)
    let tomorrowText = BackupStatusText.relativeDateTime(
      "2026-12-14T03:00:00Z", now: now, calendar: calendar)
    #expect(todayText.hasPrefix("today at "))
    #expect(tomorrowText.hasPrefix("tomorrow at "))

    let overview = ServerBackupsOverview(
      backups: [
        ServerBackupSummary(
          name: "tarven-database-daily-20261213T030000000Z.db",
          kind: "daily", createdAt: "2026-12-13T03:00:00Z", bytes: 4_500_000)
      ],
      automaticEnabled: true,
      lastAttemptFailed: false,
      lastSucceededAt: "2026-12-13T03:00:00Z",
      lastFailedAt: nil,
      lastError: nil,
      nextScheduledAt: "2026-12-14T03:00:00Z",
      folder: "/var/lib/tarven/Backups",
      totalBytes: 4_500_000,
      canRestoreLocally: true)
    let summary = BackupStatusText.summaryLine(overview: overview, now: now, calendar: calendar)
    #expect(summary.contains("Last backup today at "))
    #expect(summary.contains("Next tomorrow at "))
    #expect(summary.contains("1 backup"))

    let failed = ServerBackupsOverview(
      backups: [], automaticEnabled: false, lastAttemptFailed: true,
      lastSucceededAt: nil, lastFailedAt: "2026-12-13T03:00:00Z",
      lastError: "Disk full", nextScheduledAt: nil, folder: nil, totalBytes: 0,
      canRestoreLocally: false)
    let failedSummary = BackupStatusText.summaryLine(overview: failed, now: now, calendar: calendar)
    #expect(failedSummary == "Last backup failed · Automatic backups off")
  }

  @Test func importPreviewDisplayOpensOnNeedsReviewAndDeduplicatesMatchingSubtitle() {
    let pendingCounts = ImportPreviewCounts(
      files: 875, movies: 800, series: 20, episodes: 53, extras: 0, trailers: 0,
      pending: 2, ignored: 0, errors: 0)
    let cleanCounts = ImportPreviewCounts(
      files: 875, movies: 800, series: 20, episodes: 55, extras: 0, trailers: 0,
      pending: 0, ignored: 0, errors: 0)
    #expect(ImportPreviewDisplay.initialFilter(for: pendingCounts) == .pending)
    #expect(ImportPreviewDisplay.initialFilter(for: cleanCounts) == .all)

    let samePath = ImportPreviewItem(
      relativePath: "Home Alone (1990)", title: "Home Alone (1990)", kind: .movie,
      parentRelativePath: nil, seasonNumber: nil, episodeNumber: nil, category: nil,
      status: .recognized, reason: "Movie", isDirectory: true)
    let nestedFile = ImportPreviewItem(
      relativePath: "Home Alone (1990)/Home Alone.mkv", title: "Home Alone", kind: .movie,
      parentRelativePath: nil, seasonNumber: nil, episodeNumber: nil, category: nil,
      status: .recognized, reason: "Movie", isDirectory: false)
    let rootItem = ImportPreviewItem(
      relativePath: "", title: "Movies", kind: nil,
      parentRelativePath: nil, seasonNumber: nil, episodeNumber: nil, category: nil,
      status: .pending, reason: "Root", isDirectory: true)
    #expect(ImportPreviewDisplay.subtitle(for: samePath) == nil)
    #expect(ImportPreviewDisplay.subtitle(for: nestedFile) == "Home Alone (1990)/Home Alone.mkv")
    #expect(ImportPreviewDisplay.subtitle(for: rootItem) == "Storage root")
  }

  @Test func needsAttentionLoaderTracksLatestFailuresAndDismissedAddedTitles() throws {
    let defaults = try #require(
      UserDefaults(suiteName: "NeedsAttentionTests-\(UUID().uuidString)"))
    let libraryId = UUID()
    let library = LibrarySummary(
      id: libraryId, name: "Movies", path: "/media/Movies", kind: .movies,
      availability: .available, createdAt: "2026-12-01T00:00:00Z",
      lastScanStartedAt: nil, lastScanCompletedAt: nil, lastError: nil,
      pendingReviewFiles: 2)
    let failedOld = LibraryScanSummary(
      id: UUID(), libraryId: libraryId, state: .failed,
      createdAt: "2026-12-12T10:00:00Z", startedAt: nil, completedAt: nil,
      filesDiscovered: 10, filesProcessed: 0, addedFiles: 0, updatedFiles: 0,
      missingFiles: 0, skippedFiles: 0, error: "Disk busy", issues: [])
    let titleId = UUID()
    let succeededNew = LibraryScanSummary(
      id: UUID(), libraryId: libraryId, state: .completed,
      createdAt: "2026-12-13T10:00:00Z", startedAt: nil, completedAt: "2026-12-13T10:01:00Z",
      filesDiscovered: 10, filesProcessed: 10, addedFiles: 1, updatedFiles: 0,
      missingFiles: 0, skippedFiles: 9, error: nil, issues: [],
      addedTitles: [ScanAddedTitle(id: titleId, title: "New Film", kind: .movie)])

    // Because a newer scan succeeded for the same library, the old failed scan is ignored.
    #expect(
      NeedsAttentionLoader.problemScans(recentScans: [succeededNew, failedOld], activeScans: [])
        .isEmpty)
    #expect(
      NeedsAttentionLoader.problemScans(recentScans: [failedOld], activeScans: []).map(\.id)
        == [failedOld.id])
    #expect(
      NeedsAttentionLoader.pendingFileCount(for: library, recentScans: [succeededNew]) == 2)

    let unseen = NeedsAttentionLoader.unseenAddedTitles(
      recentScans: [succeededNew], libraries: [library],
      dismissed: NeedsAttentionDismissal.dismissedIds(defaults: defaults))
    #expect(unseen.map(\.title) == ["New Film"])

    NeedsAttentionDismissal.dismiss([succeededNew.id], defaults: defaults)
    let afterDismiss = NeedsAttentionLoader.unseenAddedTitles(
      recentScans: [succeededNew], libraries: [library],
      dismissed: NeedsAttentionDismissal.dismissedIds(defaults: defaults))
    #expect(afterDismiss.isEmpty)
  }

  @Test func customFontCascadeListResolvesFullwidthAndUnicodePunctuationWithoutNotdef() {
    let sample = "Leon Machère Payback ｜ MiiMii — Mr Robot⧸：／"
    let font = TarvenFonts.nsFont(family: TarvenFonts.family, size: 15, weight: .regular)
    let attributed = NSAttributedString(string: sample, attributes: [.font: font])
    let line = CTLineCreateWithAttributedString(attributed)
    let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
    #expect(!runs.isEmpty)
    for run in runs {
      let count = CTRunGetGlyphCount(run)
      var glyphs = [CGGlyph](repeating: 0, count: count)
      CTRunGetGlyphs(run, CFRangeMake(0, count), &glyphs)
      #expect(glyphs.allSatisfy { $0 != 0 }, "Found .notdef glyph in run for \(sample)")
    }
  }
}
