import Foundation
import Testing

@testable import Tarven

struct MacAuditRegressionTests {
  // MARK: - Roles & Settings Visibility (MAC-01 / UI-01)

  @Test func nonOwnerAdminHidesOwnerOnlySettingsAndKeepsPeopleSecurityLibraryAndAITasks() {
    let caps: Set<String> = [
      "security-v1", ServerFeatureNames.aiTasks, ServerFeatureNames.serverSpeech,
      ServerFeatureNames.subtitleTranslation, ServerFeatureNames.aiHelper,
    ]
    // Non-owner admin must NOT see Owner-only server pages
    #expect(
      !SettingsCategoryVisibility.shouldShow(
        .networkAndPower, role: .admin, canManageStorage: true, canManageMedia: true,
        hasProfile: true, capabilities: caps))
    #expect(
      !SettingsCategoryVisibility.shouldShow(
        .backupsAndMoving, role: .admin, canManageStorage: true, canManageMedia: true,
        hasProfile: true, capabilities: caps))
    // Non-owner admin MUST see Needs attention, Library, People & security (Touch ID),
    // Subtitles & AI (when aiTasks is present), and Server (for connection only; owner sections gated inside)
    #expect(
      SettingsCategoryVisibility.shouldShow(
        .needsAttention, role: .admin, canManageStorage: true, canManageMedia: true,
        hasProfile: true, capabilities: caps))
    #expect(
      SettingsCategoryVisibility.shouldShow(
        .library, role: .admin, canManageStorage: true, canManageMedia: true,
        hasProfile: true, capabilities: caps))
    #expect(
      SettingsCategoryVisibility.shouldShow(
        .peopleAndSecurity, role: .admin, canManageStorage: true, canManageMedia: true,
        hasProfile: true, capabilities: caps))
    #expect(
      SettingsCategoryVisibility.shouldShow(
        .subtitlesAndAI, role: .admin, canManageStorage: true, canManageMedia: true,
        hasProfile: true, capabilities: [ServerFeatureNames.aiTasks]))
    #expect(
      SettingsCategoryVisibility.shouldShow(
        .server, role: .admin, canManageStorage: true, canManageMedia: true,
        hasProfile: true, capabilities: caps))
    // Standard user must NOT see admin/owner server pages (only Server for connection when signed in)
    for serverCategory in SettingsCategory.allCases
    where serverCategory.isServerPage && serverCategory != .server {
      #expect(
        !SettingsCategoryVisibility.shouldShow(
          serverCategory, role: .user, canManageStorage: false, canManageMedia: false,
          hasProfile: true, capabilities: caps))
    }
    #expect(
      SettingsCategoryVisibility.shouldShow(
        .server, role: .user, canManageStorage: false, canManageMedia: false,
        hasProfile: true, capabilities: caps))
    #expect(
      !SettingsCategoryVisibility.shouldShow(
        .server, role: nil, canManageStorage: false, canManageMedia: false,
        hasProfile: false, capabilities: caps))
    // Owner sees all server administration categories
    for serverCategory in SettingsCategory.allCases where serverCategory.isServerPage {
      #expect(
        SettingsCategoryVisibility.shouldShow(
          serverCategory, role: .owner, canManageStorage: true, canManageMedia: true,
          hasProfile: true, capabilities: caps))
    }
  }

  // MARK: - Wrapped & Menu Command Policy (MAC-24 / UI-03 / STATE-05)

  @MainActor
  @Test func openWrappedDismissesSettingsSoStoryIsNotHiddenBehindSettings() {
    let model = AppModel(store: InMemoryServerProfileStore(), profileSelectionEnabled: false)
    model.isSettingsPresented = true
    let launch = WrappedLaunch(year: 2025)
    model.openWrapped(launch)
    #expect(model.isSettingsPresented == false)
    #expect(model.wrappedLaunch == launch)
  }

  @Test func menuCommandPolicyBlocksAddMediaDuringProfileSelectionAndRest() {
    #expect(
      !AppMenuCommandPolicy.canAddMedia(
        hasProfile: true, canManageMedia: true, isPlaying: false, isInWrapped: false,
        isOfflineMode: false, requiresProfileSelection: true, isResting: false))
    #expect(
      !AppMenuCommandPolicy.canAddMedia(
        hasProfile: true, canManageMedia: false, isPlaying: false, isInWrapped: false,
        isOfflineMode: false, requiresProfileSelection: false, isResting: false))
    #expect(
      !AppMenuCommandPolicy.canAddMedia(
        hasProfile: true, canManageMedia: true, isPlaying: false, isInWrapped: false,
        isOfflineMode: false, requiresProfileSelection: false, isResting: true))
    #expect(
      AppMenuCommandPolicy.canAddMedia(
        hasProfile: true, canManageMedia: true, isPlaying: false, isInWrapped: false,
        isOfflineMode: false, requiresProfileSelection: false, isResting: false))
  }

  // MARK: - Networking & Scan Polling (NET-02 / STATE-06)

  @Test func browserAddressResolvesBracketedIPv6Hosts() {
    let ipv6 = URL(string: "https://[2001:db8::1]:43111")!
    let resolved = BrowserAddress.resolve(
      serverURL: ipv6, lanAccessEnabled: true, lanPort: 43_111)
    #expect(resolved?.url.absoluteString == "https://[2001:db8::1]:43111")
    #expect(resolved?.thisMacOnly == false)
  }

  @Test func scanPollingBatchDrops404AndStopsOnManagementLocked() async throws {
    let missingScan = LibraryScanSummary(
      id: UUID(), libraryId: UUID(), state: .running, createdAt: "2026-12-01T00:00:00Z",
      startedAt: "2026-12-01T00:00:01Z", completedAt: nil, filesDiscovered: 1, filesProcessed: 0,
      addedFiles: 0, updatedFiles: 0, missingFiles: 0, skippedFiles: 0, error: nil, issues: [])
    let lockedScan = LibraryScanSummary(
      id: UUID(), libraryId: UUID(), state: .running, createdAt: "2026-12-01T00:00:00Z",
      startedAt: "2026-12-01T00:00:01Z", completedAt: nil, filesDiscovered: 1, filesProcessed: 0,
      addedFiles: 0, updatedFiles: 0, missingFiles: 0, skippedFiles: 0, error: nil, issues: [])

    let missingBatch = try await ScanPollingBatch.load(scans: [missingScan]) { _ in
      throw APIClientError.httpFailure(
        status: 404, retryAfter: nil, code: "not_found", message: "Not found")
    }
    #expect(missingBatch.active.isEmpty)
    #expect(missingBatch.unavailable.isEmpty)
    #expect(missingBatch.definitiveFailure == nil)

    let lockedBatch = try await ScanPollingBatch.load(scans: [lockedScan]) { _ in
      throw APIClientError.httpFailure(
        status: 403, retryAfter: nil, code: "management_locked", message: "Unlock management")
    }
    #expect(lockedBatch.definitiveFailure?.isManagementLocked == true)
  }

  // MARK: - Playback Languages, Night Sound & Shortcuts (PLAY-04 / QoL #3, #7)

  @Test func playbackLanguageMatchesFullVLCTrackNames() {
    #expect(PlaybackLanguage.matches("English", "en"))
    #expect(PlaybackLanguage.matches("German", "de"))
    #expect(PlaybackLanguage.matches("Deutsch", "de"))
    #expect(PlaybackLanguage.matches("Japanese", "ja"))
    #expect(PlaybackLanguage.matches("Français", "fr"))
    #expect(PlaybackLanguage.sameLanguage("English", "eng"))
    #expect(PlaybackLanguage.sameLanguage("German", "deu"))
    #expect(!PlaybackLanguage.sameLanguage("English", "German"))
  }

  @Test func nightSoundIsActiveReflectsHoursAndPlayerOverride() {
    var prefs = PlaybackPreferences.defaultValue
    prefs.nightSoundAtHours = true
    prefs.nightSoundFrom = 22
    prefs.nightSoundUntil = 6
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let lateNight = calendar.date(
      from: DateComponents(year: 2026, month: 12, day: 7, hour: 23, minute: 30))!
    let afternoon = calendar.date(
      from: DateComponents(year: 2026, month: 12, day: 7, hour: 14, minute: 0))!

    #expect(
      NightSound.isActive(for: prefs, chosenInPlayer: nil, now: lateNight, calendar: calendar))
    #expect(
      !NightSound.isActive(
        for: prefs, chosenInPlayer: .standard, now: lateNight, calendar: calendar)
    )
    #expect(
      !NightSound.isActive(for: prefs, chosenInPlayer: nil, now: afternoon, calendar: calendar))
  }

  @Test func playerKeyboardShortcutPolicyMapsSubtitleTimingKeys() {
    #expect(
      PlayerKeyboardShortcutPolicy.action(
        keyCode: 33, characters: "[", isRepeat: false, showsSkipIntro: false) == .subtitleEarlier)
    #expect(
      PlayerKeyboardShortcutPolicy.action(
        keyCode: 30, characters: "]", isRepeat: false, showsSkipIntro: false) == .subtitleLater)
    #expect(
      PlayerKeyboardShortcutPolicy.action(
        keyCode: 42, characters: "\\", isRepeat: false, showsSkipIntro: false) == .subtitleReset)
    #expect(
      PlayerKeyboardShortcutPolicy.action(
        keyCode: 42, characters: "\\", isRepeat: true, showsSkipIntro: false) == .consume)
  }

  // MARK: - AI Helper Safety & Release Notes Filtering (AI-02 / VIS-05)

  @Test func aiHelperModelRejectsPathTraversalNames() {
    #expect(AIHelperModel.isSafeName("qwen3.5-4b-q4_k_m"))
    #expect(AIHelperModel.isSafeName("large-v3-turbo"))
    #expect(!AIHelperModel.isSafeName("../escape"))
    #expect(!AIHelperModel.isSafeName("sub/dir"))
    #expect(!AIHelperModel.isSafeName(".hidden"))
    #expect(!AIHelperModel.isSafeName("bad\\name"))
    #expect(!AIHelperModel.isSafeName(""))
  }

  @Test func releaseNotesFilterCombinedBulletsToMacProduct() {
    #expect(ReleaseNotes.appliesToProduct("Mac: Faster timeline scrubbing.", product: "Mac"))
    #expect(
      ReleaseNotes.appliesToProduct("Mac and Linux: Unified Settings search.", product: "Mac"))
    #expect(ReleaseNotes.appliesToProduct("All apps: Smaller downloads.", product: "Mac"))
    #expect(ReleaseNotes.appliesToProduct("General fix without scope prefix.", product: "Mac"))
    #expect(
      !ReleaseNotes.appliesToProduct(
        "Linux app: Flatpak desktop portal fix.", product: "Mac"))
    #expect(
      !ReleaseNotes.appliesToProduct(
        "Apple TV: Improved remote focus handling.", product: "Mac"))
    #expect(
      !ReleaseNotes.appliesToProduct(
        "Browser app: Cookie refresh fix.", product: "Mac"))
  }

  // MARK: - Updater Dead Symlink Cleanup (UPD-01)

  @Test func macUpdateInstallRequestReplacesDanglingPendingSymlink() throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("TarvenAuditUpdateTest-\(UUID().uuidString)", isDirectory: true)
    let dir = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let dmg = dir.appendingPathComponent("Tarven-3.5.1-198-macOS-arm64.dmg")
    try Data("fake-dmg".utf8).write(to: dmg)

    let pendingURL = root.appendingPathComponent(MacUpdateInstallRequest.pendingName)
    try FileManager.default.createSymbolicLink(
      atPath: pendingURL.path, withDestinationPath: "/nonexistent/target/file")

    let request = try MacUpdateInstallRequest.prepare(
      image: dmg, build: 198, appPID: getpid(), root: root)
    try request.save(in: root)
    let readBack = try JSONDecoder().decode(
      MacUpdateInstallRequest.self, from: Data(contentsOf: pendingURL))
    #expect(readBack.id == request.id)
    #expect(readBack.build == 198)
  }

  // MARK: - Offline Download Extension Support (QoL #14)

  @MainActor
  @Test func offlineDownloadFileExtensionRecognizesTransportStreams() {
    #expect(OfflineDownloads.fileExtension("video/mp2t") == "ts")
  }
}
