import AppKit
import SwiftUI

/// The 13 pages of Settings (owner, 13.12.2026): personal ones for this Mac and the active
/// profile, then the server's for its owner and administrators, starting with Needs attention.
/// Each page has a symbol and one sentence saying what it is for, and nothing hides behind an
/// "Advanced" disclosure (owner, 30.11.2026).
enum SettingsCategory: String, CaseIterable, Identifiable, Sendable {
  case general = "General"
  case homeAndSidebar = "Home & sidebar"
  case playback = "Playback"
  case downloads = "Downloads"
  case profile = "Profile"
  case updatesAndAbout = "Updates & about"
  case needsAttention = "Needs attention"
  case library = "Library"
  case subtitlesAndAI = "Subtitles & AI"
  case peopleAndSecurity = "People & security"
  case server = "Server"
  case networkAndPower = "Network & power"
  case backupsAndMoving = "Backups & moving"

  var id: String { rawValue }

  /// Legacy aliases so menus, deep links and older callers keep landing on the right page.
  static let appearance: SettingsCategory = .general
  static let home: SettingsCategory = .homeAndSidebar
  static let sidebar: SettingsCategory = .homeAndSidebar
  static let activity: SettingsCategory = .profile
  static let subtitles: SettingsCategory = .playback
  static let updates: SettingsCategory = .updatesAndAbout
  static let about: SettingsCategory = .updatesAndAbout
  static let maintenance: SettingsCategory = .library
  static let aiSubtitles: SettingsCategory = .subtitlesAndAI
  static let backups: SettingsCategory = .backupsAndMoving
  static let move: SettingsCategory = .backupsAndMoving
  static let network: SettingsCategory = .networkAndPower
  static let power: SettingsCategory = .networkAndPower
  static let profilesAndDevices: SettingsCategory = .peopleAndSecurity
  static let security: SettingsCategory = .peopleAndSecurity
  static let serverUpdates: SettingsCategory = .server
  static let performance: SettingsCategory = .server
  static let diagnostics: SettingsCategory = .server

  /// Maps any current or previous Settings page title or case name onto its current page.
  static func resolved(from rawOrLegacy: String) -> SettingsCategory? {
    let key = rawOrLegacy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !key.isEmpty else { return nil }
    if let exact = Self.allCases.first(where: { $0.rawValue.lowercased() == key }) {
      return exact
    }
    switch key {
    case "general", "appearance": return .general
    case "home", "sidebar", "homeandsidebar", "home & sidebar": return .homeAndSidebar
    case "playback", "subtitles", "subtitles & intros", "subtitles and intros": return .playback
    case "downloads": return .downloads
    case "profile", "activity": return .profile
    case "updates", "about", "updatesandabout", "updates & about": return .updatesAndAbout
    case "needsattention", "needs attention", "attention": return .needsAttention
    case "library", "storage locations", "storagelocations", "maintenance", "library maintenance":
      return .library
    case "aisubtitles", "ai subtitles", "subtitlesandai", "subtitles & ai": return .subtitlesAndAI
    case "profilesanddevices", "profiles and devices", "profiles & devices", "security",
      "peopleandsecurity", "people & security":
      return .peopleAndSecurity
    case "server", "serverupdates", "server updates", "performance", "diagnostics", "connection":
      return .server
    case "network", "network & remote access", "network and remote access", "power",
      "networkandpower", "network & power":
      return .networkAndPower
    case "backups", "move", "move to a new server", "backupsandmoving", "backups & moving":
      return .backupsAndMoving
    default: return nil
    }
  }

  /// The server's pages follow the personal ones under a heading.
  var isServerPage: Bool {
    switch self {
    case .needsAttention, .library, .subtitlesAndAI, .peopleAndSecurity, .server,
      .networkAndPower, .backupsAndMoving:
      true
    default: false
    }
  }

  var symbol: String {
    switch self {
    case .general: "gearshape"
    case .homeAndSidebar: "house"
    case .playback: "play.rectangle"
    case .downloads: "arrow.down.circle"
    case .profile: "person.crop.circle"
    case .updatesAndAbout: "arrow.triangle.2.circlepath"
    case .needsAttention: "exclamationmark.circle"
    case .library: "externaldrive"
    case .subtitlesAndAI: "captions.bubble"
    case .peopleAndSecurity: "person.2"
    case .server: "server.rack"
    case .networkAndPower: "network"
    case .backupsAndMoving: "clock.arrow.circlepath"
    }
  }

  /// One sentence at the top of the page: what it is for.
  var summary: String {
    switch self {
    case .general: "Appearance, start screen, window behavior and rest rules on this Mac."
    case .homeAndSidebar:
      "Which rows Home shows, which pages appear in the sidebar, and their order."
    case .playback: "How titles start, sound, show subtitles, skip intros and continue on this Mac."
    case .downloads: "Titles downloaded to this Mac to watch without the server."
    case .profile: "Your name, picture, PIN, watch history and statistics."
    case .updatesAndAbout: "Updates for Tarven on this Mac, version info, tour and legal notes."
    case .needsAttention:
      "New titles, files to review, unmatched entries and server problems that need a look."
    case .library:
      "The folders Tarven reads, recent scans, movie info, health checks and drives."
    case .subtitlesAndAI:
      "Subtitle downloads, intro detection, speech recognition and subtitle translation."
    case .peopleAndSecurity: "Who watches, paired devices, sign-in rules and security."
    case .server: "Server status, updates, performance, diagnostics and connection."
    case .networkAndPower: "Home network access, addresses, sleep, waking and power saving."
    case .backupsAndMoving:
      "Automatic backups, encrypted copies, restoring and moving to a new server."
    }
  }

  /// Words a search finds this page by, besides its title and summary (preserving every term from
  /// the earlier 24-page layout so search still finds everything).
  var keywords: String {
    switch self {
    case .general:
      "interface display poster window quit rest energy start screen motion appearance theme dark light auto accent color colour corners round square icon dock wish notifications"
    case .homeAndSidebar:
      "home rows continue watching because genres favorites collections recently added sidebar navigation pages order hide show"
    case .playback:
      "resume next countdown auto night sleep good night rate speed volume controls cinema trailers audio subtitle language size background color edge position intro credits skip offset fade tracks"
    case .downloads: "offline quality remove watched"
    case .profile:
      "pin password account avatar name picture photo switch sign out activity statistics history watch time hours streak"
    case .updatesAndAbout:
      "updates check new version mac app beta release about tour legal license source"
    case .needsAttention:
      "attention review pending new titles unmatched duplicates offline trailers file problems failed scans backup"
    case .library:
      "storage locations folder scan path media manager drive library maintenance tmdb token metadata artwork review matches scrub previews thumbnails file watch jobs schedule duplicates offline excluded drives"
    case .subtitlesAndAI:
      "subtitles opensubtitles download intro credits detection ai speech recognition whisper translation translate llama model helper this computer tasks queue progress rules automatic"
    case .peopleAndSecurity:
      "profiles and devices user accounts create edit delete devices pairing sessions security log blocked devices touch id sign-in limits streams"
    case .server:
      "status uptime health name restart live conversion transcoding server updates version beta performance slow requests queries diagnostics report logs events details reset library connection disconnect"
    case .networkAndPower:
      "network remote access port certificate address tailscale bonjour power sleep shut down turn off wake lan unused idle background login"
    case .backupsAndMoving:
      "backups backup restore encrypted schedule keep move to a new server code moving file new computer"
    }
  }
}

/// Which pages a search finds: every word typed appears in the page's title, sentence or words.
enum SettingsSearch {
  static func matches(_ query: String, in categories: [SettingsCategory]) -> [SettingsCategory] {
    let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    guard !words.isEmpty else { return [] }
    return categories.filter { category in
      let text = "\(category.rawValue) \(category.summary) \(category.keywords)".lowercased()
      return words.allSatisfy { text.contains($0) }
    }
  }
}

enum SettingsCategoryVisibility {
  static func shouldShow(
    _ category: SettingsCategory,
    role: UserRole?,
    canManageStorage: Bool,
    canManageMedia: Bool,
    hasProfile: Bool,
    capabilities: Set<String>
  ) -> Bool {
    let owner = role == .owner
    switch category {
    case .general, .homeAndSidebar, .playback, .downloads, .profile, .updatesAndAbout:
      return true
    case .needsAttention:
      return canManageMedia
    case .library:
      return canManageStorage || canManageMedia
    case .subtitlesAndAI:
      return owner || canManageMedia
    case .peopleAndSecurity:
      if owner { return true }
      return canManageMedia && capabilities.contains("security-v1")
    case .server:
      return hasProfile
    case .networkAndPower, .backupsAndMoving:
      return owner
    }
  }
}

struct AppSettingsView: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.tarvenReduceTransparency) private var reduceTransparency
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners
  @ObservedObject private var playbackPreferences = PlaybackPreferencesStore.shared
  @ObservedObject private var updater = AppUpdater.shared

  // General & Interface preferences
  @AppStorage(GeneralPreferenceKeys.defaultStartScreen) private var defaultStartScreen =
    StartScreenPreference.lastScreen.rawValue
  @AppStorage(GeneralPreferenceKeys.posterSize) private var posterSize = "standard"
  @AppStorage(GeneralPreferenceKeys.showWatchedInRows) private var showWatchedInRows = true
  @AppStorage(GeneralPreferenceKeys.reduceHeroMotion) private var reduceHeroMotion = false
  @AppStorage(GeneralPreferenceKeys.hideOfflineTitles) private var hideOfflineTitles = false
  @AppStorage(GeneralPreferenceKeys.wishNotificationsEnabled) private var wishNotificationsEnabled =
    true

  // Window & System
  @AppStorage(WindowClosePreference.quitsKey) private var quitsWhenWindowCloses = true
  @AppStorage(TarvenRest.enabledKey) private var restsWhenUnused = true
  @AppStorage(TarvenRest.minutesKey) private var restMinutes = TarvenRest.defaultMinutes
  @AppStorage(AppUpdatePreferences.automaticChecksKey) private var automaticUpdateChecks = true
  @AppStorage(AppUpdatePreferences.betaUpdatesKey) private var betaUpdates = false
  @AppStorage(RemoveWatchedDownloadsPreference.key) private var removeWatchedDownloads = false
  @AppStorage(DownloadQualityPreference.key) private var downloadQuality = DownloadQualityPreference
    .ask

  // Navigation & Search State
  @State private var selectedCategory: SettingsCategory
  @State private var searchText = ""
  @State private var hasSettled = false
  @FocusState private var searchFocused: Bool

  // Dialog & Sheet States
  @State private var showingSwitchConfirmation = false
  @State private var showingDisconnectConfirmation = false
  @State private var isLoadingAdministration = false
  @State private var tmdbToken = ""
  @State private var showingReviewQueue = false
  @State private var showingResetSheet = false
  @State private var attentionCount = 0

  /// The category asked for (such as Updates from the menu) is shown from the first frame, so the
  /// page does not switch while it fades in.
  init(initialCategory: SettingsCategory? = nil) {
    _selectedCategory = State(initialValue: initialCategory ?? .general)
  }

  @State private var savingToken = false

  /// A metadata job already queued or running: Enrich would only start another.
  private var metadataJobRunning: Bool {
    model.metadataJob?.state == .queued || model.metadataJob?.state == .running
  }

  var body: some View {
    HStack(spacing: 0) {
      // Wide enough for "Network & Remote Access" on one line.
      sidebar
        .frame(width: 240)
        .background(reduceTransparency ? TarvenDesign.canvas : TarvenDesign.canvas.opacity(0.85))

      Divider()

      detailArea
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TarvenDesign.canvas)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(TarvenBackdrop())
    .background {
      Button("Focus settings search") { searchFocused = true }
        .keyboardShortcut("f", modifiers: .command)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      Button("Clear search or close settings") {
        if !searchText.isEmpty {
          searchText = ""
          searchFocused = false
        } else {
          model.isSettingsPresented = false
        }
      }
      .keyboardShortcut(.cancelAction)
      .opacity(0)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
    .overlay(alignment: .topLeading) {
      // Settings cover the library inside the window; Done or Esc returns to it.
      Button("Done") { model.isSettingsPresented = false }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .help("Back to the library (Esc)")
        .accessibilityIdentifier("settings-done")
        .padding(.top, 12)
        .padding(.leading, 240 - 76)
    }
    .onAppear {
      takeRequestedCategory()
      if !shouldShowCategory(selectedCategory) { selectedCategory = .general }
    }
    .onChange(of: model.requestedSettingsCategory) { _, _ in takeRequestedCategory() }
    .onChange(of: model.profile?.user?.role) { _, _ in
      if !shouldShowCategory(selectedCategory) { selectedCategory = .general }
    }
    .task(id: administrationLoadKey) {
      guard needsServerAdministration, !model.requiresProfileSelection, !model.isStarting else {
        isLoadingAdministration = false
        return
      }
      // Loading changes the whole model; waiting until Settings has faded in keeps that smooth.
      if !hasSettled {
        try? await Task.sleep(for: .milliseconds(240))
        hasSettled = true
        if Task.isCancelled { return }
      }
      isLoadingAdministration = true
      await model.reloadAdministration()
      isLoadingAdministration = false
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(5)) } catch { break }
        if scenePhase == .active, showsDevicesList { await model.reloadDevices() }
      }
    }
    .onChange(of: scenePhase) {
      if scenePhase == .active, showsDevicesList, !model.requiresProfileSelection,
        !model.isStarting
      {
        Task { await model.reloadDevices() }
      }
    }
    .confirmationDialog(
      "Stop hosting on this Mac?",
      isPresented: $showingSwitchConfirmation,
      titleVisibility: .visible
    ) {
      Button("Stop server and switch", role: .destructive) {
        Task { await model.switchToClientMode() }
      }
    } message: {
      Text("Server data and media files remain untouched.")
    }
    .confirmationDialog(
      "Disconnect this Mac?",
      isPresented: $showingDisconnectConfirmation,
      titleVisibility: .visible
    ) {
      Button("Disconnect this Mac", role: .destructive) {
        Task { await model.disconnect() }
      }
    } message: {
      Text(
        "To connect to this server again, you will need a new pairing code. Offline downloads stored on this Mac can no longer be opened without the server."
      )
    }
    .sheet(isPresented: $showingReviewQueue) {
      MetadataReviewQueueSheet().environmentObject(model)
    }
    .sheet(isPresented: $showingResetSheet) {
      LibraryResetSheet().environmentObject(model)
    }
    .task(id: "\(model.administrationGeneration)-\(model.recentScans.first?.id.uuidString ?? "")") {
      guard shouldShowCategory(.needsAttention), !model.requiresProfileSelection, !model.isStarting
      else {
        attentionCount = 0
        return
      }
      attentionCount = await NeedsAttentionLoader.badgeCount(model: model)
    }
  }

  private func takeRequestedCategory() {
    guard let requested = model.requestedSettingsCategory else { return }
    selectedCategory = shouldShowCategory(requested) ? requested : .general
    searchText = ""
    model.requestedSettingsCategory = nil
  }

  // MARK: - Sidebar

  private var sidebar: some View {
    VStack(spacing: 12) {
      TarvenSearchField(
        prompt: "Search settings…", text: $searchText, focus: $searchFocused,
        identifier: "settings-search-field", compact: true
      )
      .padding(.horizontal, 12)
      // Below the window buttons and Done.
      .padding(.top, 52)

      ScrollView {
        VStack(spacing: 2) {
          ForEach(SettingsCategory.allCases) { category in
            if shouldShowCategory(category) {
              if category == firstPersonalPage {
                Text("This Mac & me")
                  .font(TarvenType.caption).foregroundStyle(.tarvenTextMuted)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 4)
                  .accessibilityAddTraits(.isHeader)
              }
              if category == firstServerPage {
                Text("Server")
                  .font(TarvenType.caption).foregroundStyle(.tarvenTextMuted)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.horizontal, 14).padding(.top, 20).padding(.bottom, 4)
                  .accessibilityAddTraits(.isHeader)
              }
              settingsSidebarButton(category)
            }
          }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
      }
      .scrollContentBackground(.hidden)
    }
  }

  private func settingsSidebarButton(_ category: SettingsCategory) -> some View {
    let isSelected = selectedCategory == category && searchText.isEmpty
    return Button {
      selectedCategory = category
      searchText = ""
    } label: {
      HStack(spacing: 12) {
        TarvenIcon(category.symbol)
          .font(.system(size: 14, weight: .regular))
          .frame(width: 20)
          .foregroundStyle(
            isSelected ? AnyShapeStyle(.tarvenOnAccent) : AnyShapeStyle(.tarvenTextMuted))
        Text(category.rawValue)
          .font(isSelected ? TarvenType.bodyEmphasis : TarvenType.body)
          .lineLimit(1)
          .minimumScaleFactor(0.85)
          .foregroundStyle(isSelected ? AnyShapeStyle(.tarvenOnAccent) : AnyShapeStyle(.tarvenText))
        Spacer()
        if category == .needsAttention, attentionCount > 0 {
          Text("\(attentionCount)")
            .font(TarvenType.captionEmphasis)
            .monospacedDigit()
            .foregroundStyle(
              isSelected ? AnyShapeStyle(.tarvenOnAccent) : AnyShapeStyle(.tarvenText)
            )
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
              Capsule()
                .fill(
                  isSelected
                    ? AnyShapeStyle(.tarvenOnAccent.opacity(0.22)) : AnyShapeStyle(.tarvenField))
            )
            .accessibilityIdentifier("settings-needs-attention-badge")
        }
      }
      .padding(.vertical, 8)
      .padding(.horizontal, 12)
      .background(
        RoundedRectangle(cornerRadius: corners.control, style: .continuous)
          .fill(isSelected ? AnyShapeStyle(.tarvenAccent) : AnyShapeStyle(Color.clear))
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("settings-tab-\(category.id.lowercased())")
  }

  private var firstPersonalPage: SettingsCategory? {
    SettingsCategory.allCases.first { !$0.isServerPage && shouldShowCategory($0) }
  }

  private var firstServerPage: SettingsCategory? {
    SettingsCategory.allCases.first { $0.isServerPage && shouldShowCategory($0) }
  }

  private var isOwner: Bool { model.profile?.user?.role == .owner }

  private func shouldShowCategory(_ category: SettingsCategory) -> Bool {
    SettingsCategoryVisibility.shouldShow(
      category,
      role: model.profile?.user?.role,
      canManageStorage: model.canManageStorage,
      canManageMedia: model.canManageMedia,
      hasProfile: model.profile != nil,
      capabilities: model.libraryCapabilities)
  }

  private var activeCategories: [SettingsCategory] {
    if searchText.isEmpty {
      return [selectedCategory]
    }
    return SettingsSearch.matches(
      searchText, in: SettingsCategory.allCases.filter(shouldShowCategory))
  }

  private var needsServerAdministration: Bool {
    guard model.canManageMedia else { return false }
    return activeCategories.contains { $0.isServerPage }
  }

  private var showsDevicesList: Bool {
    isOwner && activeCategories.contains(.peopleAndSecurity)
  }

  private var administrationLoadKey: String {
    let active = activeCategories.map(\.id).joined(separator: ",")
    return "\(needsServerAdministration):\(showsDevicesList):\(active)"
  }

  // MARK: - Detail Area

  @ViewBuilder
  private var detailArea: some View {
    let topError = SettingsErrorBannerPolicy.topError(
      category: selectedCategory,
      administrationError: model.administrationErrorMessage,
      modelError: model.errorMessage)
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          Color.clear
            .frame(height: 0)
            .id("settings-top")

          if let topError {
            ErrorBanner(
              message: topError,
              retry: {
                Task {
                  if model.canRestoreLocalHosting {
                    await model.restoreLocalHosting()
                  } else if model.serverUnreachable {
                    await model.retryConnection()
                    await model.reloadAdministration()
                  } else {
                    await model.reloadAdministration()
                  }
                }
              },
              retryLabel: model.canRestoreLocalHosting ? "Start local server" : "Try again",
              retryDisabled: model.isRecoveringLocalHost || isLoadingAdministration,
              inline: true)
          }

          if !searchText.isEmpty {
            searchResultsView
          } else {
            categoryView(selectedCategory)
          }
        }
        .padding(26)
        .frame(maxWidth: TarvenDesign.settingsMaxContentWidth, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .top)
        .tarvenSettingRows()
      }
      .id(selectedCategory)
      // Another category shows at once; it no longer springs in (audit M3).
      .transition(.identity)
      .scrollContentBackground(.hidden)
      .tarvenOverlayScrollbars()
      .onChange(of: selectedCategory) {
        proxy.scrollTo("settings-top", anchor: .top)
      }
    }
    .tarvenAnimation(TarvenMotion.standard, value: searchText.isEmpty)
  }

  @ViewBuilder
  private func categoryView(_ category: SettingsCategory) -> some View {
    // The page's name above its sentence, as in the browser: Settings sit inside the app's
    // window, which has no title of its own for the page.
    Text(category.rawValue)
      .font(TarvenType.size(30))
      .foregroundStyle(.tarvenText)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("settings-page-title")
      .padding(.bottom, -14)
    Text(category.summary)
      .font(TarvenType.body).foregroundStyle(.tarvenTextMuted)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("settings-page-summary")
    switch category {
    case .general:
      interfaceDisplaySection
      AppearanceSettingsSections()
      windowSystemSection
    case .homeAndSidebar:
      HomeRowsCustomizerSection()
      sidebarSections
    case .playback:
      playbackSections
    case .downloads:
      downloadsSection
    case .profile:
      currentProfileSection
      if model.profile?.isViewingSession == true {
        ChangeProfilePINView()
      }
      activitySections
    case .updatesAndAbout:
      updatesSections
      AboutTarvenSections()
    case .needsAttention:
      NeedsAttentionPage(
        onCountChange: { attentionCount = $0 },
        onOpenBackups: { selectedCategory = .backupsAndMoving })
    case .library:
      librarySections
    case .subtitlesAndAI:
      if model.canManageMedia {
        SubtitleDownloadSettingsSection()
      }
      if isOwner {
        ServerManagementView(.subtitles)
      }
      if showsAISubtitles {
        ServerManagementView(.aiSubtitles)
      }
      if model.libraryCapabilities.contains(ServerFeatureNames.aiHelper) {
        AIHelperSettingsSections(helper: model.aiHelper)
      }
    case .peopleAndSecurity:
      if isOwner {
        userAccountsSection
      }
      ServerManagementView(.security)
    case .server:
      if isOwner {
        ServerManagementView(.server)
        serverUpdatesSection
        ServerManagementView(.performance)
        ServerManagementView(.diagnostics)
      }
      serverConnectionSection
      if isOwner {
        dangerZoneSection
      }
    case .networkAndPower:
      ServerManagementView(.network)
      ServerManagementView(.power)
      ServerPowerNowSection()
    case .backupsAndMoving:
      ServerManagementView(.backups)
      ServerManagementView(.move)
    }
  }

  private var showsAISubtitles: Bool {
    if isOwner {
      return model.libraryCapabilities.contains(ServerFeatureNames.aiTasks)
        || model.libraryCapabilities.contains(ServerFeatureNames.serverSpeech)
        || model.libraryCapabilities.contains(ServerFeatureNames.subtitleTranslation)
        || model.libraryCapabilities.contains(ServerFeatureNames.aiHelper)
    }
    return model.canManageMedia
      && (model.libraryCapabilities.contains(ServerFeatureNames.aiTasks)
        || model.libraryCapabilities.contains(ServerFeatureNames.aiHelper))
  }

  // MARK: - Search Results

  /// Search looks through every page's title, its sentence and its words, so no page is left
  /// out; each match shows the whole page under its title (owner, 30.11.2026).
  @ViewBuilder
  private var searchResultsView: some View {
    let matches = SettingsSearch.matches(
      searchText, in: SettingsCategory.allCases.filter(shouldShowCategory))
    if matches.isEmpty {
      ContentUnavailableView.search(text: searchText)
    } else {
      ForEach(Array(matches.enumerated()), id: \.element.id) { index, category in
        if index > 0 { Divider().padding(.vertical, 6) }
        categoryView(category)
      }
    }
  }

  // MARK: - 1. General

  private var interfaceDisplaySection: some View {
    TarvenSettingsSection(
      "Start & display",
      symbol: "display",
      description:
        "Where Tarven opens, how large posters are, and how animations behave on this Mac."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent("Default start screen") {
          TarvenSettingPicker("Default start screen", selection: $defaultStartScreen) {
            ForEach(StartScreenPreference.allCases) { screen in
              Text(screen.label).tag(screen.rawValue)
            }
          }
          .accessibilityIdentifier("interface-start-screen")
        }

        LabeledContent("Poster size") {
          TarvenSettingPicker("Poster size", selection: $posterSize) {
            ForEach(PosterSizePreference.allCases) { size in
              Text(size.label).tag(size.rawValue)
            }
          }
          .accessibilityIdentifier("interface-poster-size")
        }

        Divider()

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Show watched titles in rows", isOn: $showWatchedInRows)
            .accessibilityIdentifier("interface-show-watched")
          Text("Keeps finished titles in Favorites, genre rows and Recently Added on Home.")
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Reduce motion", isOn: $reduceHeroMotion)
            .accessibilityIdentifier("interface-hero-motion")
          Text("Turns off sliding and zooming animations in Tarven, as the system setting does.")
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }

        if model.supportsWishes {
          Divider()
          VStack(alignment: .leading, spacing: 2) {
            Toggle("Family wish notifications", isOn: $wishNotificationsEnabled)
              .accessibilityIdentifier("interface-wish-notifications")
            Text(
              "Shows a macOS notification when someone adds a family wish or when your wish enters the library while Tarven is open."
            )
            .font(.tarven(.caption))
            .foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - Sidebar & Activity

  @ViewBuilder
  private var sidebarSections: some View {
    SidebarCustomizerView()
  }

  @ViewBuilder
  private var activitySections: some View {
    SettingsActivityView()
  }

  private var windowSystemSection: some View {
    TarvenSettingsSection(
      "Window & system",
      symbol: "macwindow",
      description: "Window behavior and energy-saving rest rules for Tarven."
    ) {
      VStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Toggle("Quit when the window closes", isOn: $quitsWhenWindowCloses)
            .accessibilityIdentifier("interface-quit-on-close")
          Text(
            model.isLocalHost
              ? "Ends the connection to the server. A local server running only while Tarven is open stops too."
              : "Ends the connection to the server, allowing remote servers in sleep mode to rest."
          )
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
          .frame(maxWidth: .infinity, alignment: .leading)
        }

        Divider()

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Let the server rest when unused", isOn: $restsWhenUnused)
            .accessibilityIdentifier("interface-rest")
          LabeledContent("After") {
            TarvenSettingPicker("After", selection: $restMinutes) {
              ForEach(TarvenRest.minuteChoices, id: \.self) { minutes in
                Text("\(minutes) minutes").tag(minutes)
              }
            }
          }
          .padding(.top, 6)
          .disabled(!restsWhenUnused)
          Text(
            "When Tarven is not used for this long, it disconnects so a server that saves power can sleep. Working in other apps does not count as using Tarven."
          )
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 2. Playback

  @ViewBuilder
  private var playbackSections: some View {
    playbackBehaviorSection
    cinemaModeSection
    playerControlsSection
    audioSubtitlesSection
    introsSection
    HStack {
      Spacer()
      Button("Restore playback defaults") {
        playbackPreferences.restoreDefaults()
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("playback-restore-defaults")
    }
  }

  private var cinemaModeSection: some View {
    TarvenSettingsSection(
      "Cinema mode",
      symbol: "popcorn.fill",
      description: "A pre-show before a film, as at the cinema."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          Toggle("Cinema mode", isOn: $playbackPreferences.preferences.cinemaMode)
            .accessibilityIdentifier("playback-cinema-mode")
          Text(
            "When a film starts from the beginning, an ad and trailers of films in your library you haven't watched yet come first. Return starts the film at any time."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }

        Group {
          VStack(alignment: .leading, spacing: 2) {
            Toggle("Cinema bumper", isOn: $playbackPreferences.preferences.cinemaAds)
              .accessibilityIdentifier("playback-cinema-ads")
            Text("Plays a short built-in Tarven cinema opener before the trailers.")
              .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              .tarvenSettingsDescriptionWidth()
          }

          VStack(alignment: .leading, spacing: 2) {
            LabeledContent("Trailers") {
              TarvenSettingPicker(
                "Trailers", selection: $playbackPreferences.preferences.cinemaTrailers
              ) {
                Text("None").tag(0)
                Text("1").tag(1)
                Text("2").tag(2)
                Text("3").tag(3)
              }
              .accessibilityIdentifier("playback-cinema-trailers")
            }
            Text(
              "How many trailers for unwatched movies in your library play before the feature film."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
          }
        }
        .disabled(!playbackPreferences.preferences.cinemaMode)
        .opacity(playbackPreferences.preferences.cinemaMode ? 1 : 0.45)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// Downloads on this Mac: the quality and what happens after watching (owner, 30.11.2026: its
  /// own page in Settings).
  private var downloadsSection: some View {
    TarvenSettingsSection(
      "Downloads",
      symbol: "arrow.down.circle.fill",
      description: "Titles downloaded to this Mac to watch without the server."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if model.libraryCapabilities.contains(ServerFeatureNames.convertedDownloads) {
          VStack(alignment: .leading, spacing: 2) {
            LabeledContent("Download quality") {
              TarvenSettingPicker("Download quality", selection: $downloadQuality) {
                ForEach(DownloadQualityPreference.choices, id: \.id) { choice in
                  Text(choice.title).tag(choice.id)
                }
              }
              .accessibilityIdentifier("playback-download-quality")
            }
            Text(
              "Original keeps the file itself. A smaller quality has the server convert a copy while it downloads, which saves space on this Mac; a title that is already small keeps its original."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
          }
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Remove watched downloads", isOn: $removeWatchedDownloads)
            .accessibilityIdentifier("playback-remove-watched-downloads")
          Text(
            "A download you watched to the end leaves this Mac when the player closes. What you watched reaches the server first, so nothing is lost."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }

      }
    }
  }

  /// Skipping intros and the next episode at the credits, in Subtitles & Intros.
  @ViewBuilder private var introsSection: some View {
    if model.supportsMediaSegments {
      TarvenSettingsSection(
        "Skipping intros & credits",
        symbol: "forward.end.fill",
        description: "What happens when an episode's intro or credits begin."
      ) {
        VStack(alignment: .leading, spacing: 14) {
          VStack(alignment: .leading, spacing: 2) {
            LabeledContent("Intros") {
              TarvenSettingPicker(
                "Intros", selection: $playbackPreferences.preferences.introSkipping
              ) {
                ForEach(IntroSkipping.allCases) { choice in Text(choice.title).tag(choice) }
              }
              .accessibilityIdentifier("playback-skip-intros")
            }
            Text(
              "Your server finds where an episode's intro is. Show Skip Intro offers a button while it plays (Return or S); Skip Automatically jumps past it once per episode, but never when you go back into it yourself."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
          }
          if playbackPreferences.preferences.introSkipping != .off {
            VStack(alignment: .leading, spacing: 2) {
              LabeledContent("Land before the intro ends") {
                TarvenSettingPicker(
                  "Land before the intro ends",
                  selection: $playbackPreferences.preferences.introLandingLead
                ) {
                  Text("Right at the end").tag(0.0)
                  Text("½ Second before").tag(0.5)
                  Text("1 Second before").tag(1.0)
                  Text("2 Seconds before").tag(2.0)
                  Text("3 Seconds before").tag(3.0)
                }
                .accessibilityIdentifier("playback-intro-landing")
              }
              Text(
                "Skipping lands a moment before the episode begins, so its first second isn't cut off."
              )
              .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              .tarvenSettingsDescriptionWidth()
            }
            if playbackPreferences.preferences.introSkipping == .automatic {
              LabeledContent("Skip automatically after") {
                TarvenSettingPicker(
                  "Skip automatically after",
                  selection: $playbackPreferences.preferences.introSkipDelay
                ) {
                  Text("The intro begins").tag(0)
                  Text("1 Second of it").tag(1)
                  Text("2 Seconds of it").tag(2)
                  Text("3 Seconds of it").tag(3)
                  Text("5 Seconds of it").tag(5)
                }
                .accessibilityIdentifier("playback-intro-delay")
              }
            }
            VStack(alignment: .leading, spacing: 2) {
              Toggle("Soft skip", isOn: $playbackPreferences.preferences.softIntroSkip)
                .accessibilityIdentifier("playback-soft-skip")
              Text("The sound fades out and back in around the jump instead of cutting off.")
                .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
                .tarvenSettingsDescriptionWidth()
            }
          }
          VStack(alignment: .leading, spacing: 2) {
            Toggle(
              "Offer next episode when credits begin",
              isOn: $playbackPreferences.preferences.upNextAtCredits
            )
            .disabled(!playbackPreferences.preferences.automaticallyPlayNextEpisode)
            .accessibilityIdentifier("playback-up-next-credits")
            Text(
              "Up Next appears when the credits begin, with the countdown from Settings › Playback and Watch Credits. Turned off, or for episodes without known credits, it appears in the last seconds."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
          }
        }
      }
    }
  }

  private var playbackBehaviorSection: some View {
    TarvenSettingsSection(
      "Playback behavior",
      symbol: "play.circle.fill",
      description: "Starting position, auto-play, and audio comfort for media playback on this Mac."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          Toggle("Automatic resume", isOn: $playbackPreferences.preferences.automaticResume)
            .accessibilityIdentifier("playback-automatic-resume")
          Text("Play continues where you stopped instead of asking whether to start over.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }

        if model.supportsAdaptiveStreaming {
          VStack(alignment: .leading, spacing: 2) {
            LabeledContent("Streaming quality") {
              TarvenSettingPicker(
                "Streaming quality", selection: $playbackPreferences.preferences.streamingQuality
              ) {
                ForEach(StreamingQuality.allCases) { quality in Text(quality.title).tag(quality) }
              }
              .accessibilityIdentifier("playback-streaming-quality")
            }
            Text(
              "Original plays the file itself. The other choices let the server convert the title while it plays, in the quality your connection carries, which helps away from home."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
          }
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Automatically play next episode",
            isOn: $playbackPreferences.preferences.automaticallyPlayNextEpisode
          )
          .accessibilityIdentifier("playback-auto-next")
          Text("When an episode ends, the next one starts after the countdown below.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }

        LabeledContent("Up next countdown duration") {
          TarvenSettingPicker(
            "Up next countdown",
            selection: $playbackPreferences.preferences.upNextCountdownSeconds
          ) {
            ForEach([5, 10, 15, 20, 30], id: \.self) { sec in
              Text("\(sec) seconds").tag(sec)
            }
          }
          .accessibilityIdentifier("playback-upnext-countdown")
        }
        .disabled(!playbackPreferences.preferences.automaticallyPlayNextEpisode)

        if model.supportsMediaSegments {
          VStack(alignment: .leading, spacing: 2) {
            Toggle(
              "Play suggestions automatically",
              isOn: $playbackPreferences.preferences.playSuggestionsAutomatically
            )
            .accessibilityIdentifier("playback-play-suggestions")
            Text(
              "When a movie or a series' last episode reaches its credits, your server suggests what to watch next, with Watch Now, Watch Credits and Done. Turned on, the suggestion starts by itself when the title ends; otherwise an end screen shows it with two more."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
          }
        }

        VStack(alignment: .leading, spacing: 2) {
          LabeledContent("Start over if barely started") {
            TarvenSettingPicker(
              "Start over threshold",
              selection: $playbackPreferences.preferences.resumeThresholdSeconds
            ) {
              Text("Never").tag(0)
              Text("Under 30 seconds").tag(30)
              Text("Under 1 minute").tag(60)
              Text("Under 2 minutes").tag(120)
            }
            .accessibilityIdentifier("playback-resume-threshold")
          }
          Text("A title stopped within this time starts from the beginning next time.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }

        Divider()

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Prevent sleep during playback",
            isOn: $playbackPreferences.preferences.preventSleepDuringPlayback
          )
          .accessibilityIdentifier("playback-prevent-sleep")
          Text("Keeps this Mac and its display awake while a title plays.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Show good night when the sleep timer ends",
            isOn: $playbackPreferences.preferences.showGoodNightOnSleepTimer
          )
          .accessibilityIdentifier("playback-sleep-good-night")
          Text(
            "Shows a quiet Good-Night screen for 5 minutes when the sleep timer finishes instead of closing right away."
          )
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Fill the screen, without black bars",
            isOn: $playbackPreferences.preferences.fillsScreen
          )
          .accessibilityIdentifier("playback-fill-screen")
          Text(
            "Cuts off the edges of pictures that are wider or narrower than the window. Z switches it in the player."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 8) {
          LabeledContent("Dialogue boost") {
            TarvenSettingPicker(
              "Dialogue boost", selection: $playbackPreferences.preferences.dialogueBoost
            ) {
              ForEach(DialogueBoost.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("playback-dialogue-boost")
          }
          LabeledContent("Volume leveling") {
            TarvenSettingPicker(
              "Volume leveling", selection: $playbackPreferences.preferences.volumeLeveling
            ) {
              ForEach(VolumeLeveling.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("playback-volume-leveling")
          }
          Text(
            "Dialogue boost makes speech clearer; volume leveling evens out quiet and loud passages, and Sleep evens them out more for late nights."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 8) {
          Toggle(
            "Night sound at set hours", isOn: $playbackPreferences.preferences.nightSoundAtHours
          )
          .accessibilityIdentifier("playback-night-sound")
          if playbackPreferences.preferences.nightSoundAtHours {
            LabeledContent("From") {
              TarvenSettingPicker(
                "From", selection: $playbackPreferences.preferences.nightSoundFrom
              ) {
                ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
              }
              .accessibilityIdentifier("playback-night-sound-from")
            }
            LabeledContent("Until") {
              TarvenSettingPicker(
                "Until", selection: $playbackPreferences.preferences.nightSoundUntil
              ) {
                ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
              }
              .accessibilityIdentifier("playback-night-sound-until")
            }
          }
          Text(
            "A title you start in these hours plays with Sleep leveling. Your Volume Leveling setting stays as it is."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var playerControlsSection: some View {
    TarvenSettingsSection(
      "Player controls",
      symbol: "slider.horizontal.below.rectangle",
      description: "Default playback speed, volume, skip steps, the time shown and full screen."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent("Default playback rate") {
          TarvenSettingPicker(
            "Default playback rate",
            selection: $playbackPreferences.preferences.defaultPlaybackRate
          ) {
            ForEach(PlaybackPreferences.supportedRates, id: \.self) { rate in
              Text(playbackRateLabel(rate)).tag(rate)
            }
          }
          .accessibilityIdentifier("playback-default-rate")
        }

        LabeledContent("Default volume") {
          HStack(spacing: 10) {
            Slider(value: $playbackPreferences.preferences.defaultVolume, in: 0...1)
              .frame(width: 180)
              .accessibilityLabel("Default volume")
              .accessibilityIdentifier("playback-default-volume")
            Text("\(Int(playbackPreferences.preferences.defaultVolume * 100))%")
              .monospacedDigit()
              .frame(width: 42, alignment: .trailing)
          }
        }

        LabeledContent("Controls auto-Hide delay") {
          TarvenSettingPicker(
            "Controls auto-Hide delay",
            selection: Binding(
              get: {
                SettingsChoiceNormalization.autoHideDelay(
                  playbackPreferences.preferences.controlsAutoHideDelay)
              },
              set: { playbackPreferences.preferences.controlsAutoHideDelay = $0 }
            )
          ) {
            ForEach(SettingsChoiceNormalization.autoHideDelayChoices, id: \.self) { value in
              Text("\(Int(value)) seconds").tag(value)
            }
          }
          .accessibilityIdentifier("playback-auto-hide-delay")
        }

        LabeledContent("Skip back") {
          TarvenSettingPicker(
            "Skip back",
            selection: Binding(
              get: {
                SettingsChoiceNormalization.seekInterval(
                  playbackPreferences.preferences.seekBackInterval)
              },
              set: { playbackPreferences.preferences.seekBackInterval = $0 }
            )
          ) {
            ForEach(SettingsChoiceNormalization.seekIntervalChoices, id: \.self) { value in
              Text("\(value) seconds").tag(value)
            }
          }
          .accessibilityIdentifier("playback-seek-back-interval")
        }

        LabeledContent("Skip forward") {
          TarvenSettingPicker(
            "Skip forward",
            selection: Binding(
              get: {
                SettingsChoiceNormalization.seekInterval(
                  playbackPreferences.preferences.seekInterval)
              },
              set: { playbackPreferences.preferences.seekInterval = $0 }
            )
          ) {
            ForEach(SettingsChoiceNormalization.seekIntervalChoices, id: \.self) { value in
              Text("\(value) seconds").tag(value)
            }
          }
          .accessibilityIdentifier("playback-seek-interval")
        }

        Divider()

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Show time left", isOn: $playbackPreferences.preferences.showRemainingTime)
            .accessibilityIdentifier("playback-show-remaining-time")
          Text(
            "The time right of the timeline shows what is left instead of the length. Clicking it in the player switches too."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          .tarvenSettingsDescriptionWidth()
        }

        Toggle("Open player in full screen", isOn: $playbackPreferences.preferences.opensFullScreen)
          .accessibilityIdentifier("playback-open-full-screen")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var audioSubtitlesSection: some View {
    TarvenSettingsSection(
      "Audio & subtitles",
      symbol: "captions.bubble.fill",
      description:
        "Default languages until you choose tracks for a series, and the remembered choices."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent("Default audio language") {
          TarvenSettingPicker(
            "Default audio language",
            selection: $playbackPreferences.preferences.defaultAudioLanguage
          ) {
            Text("Original").tag("original")
            ForEach(PlaybackLanguage.choices, id: \.self) {
              Text(PlaybackLanguage.title($0)).tag($0)
            }
          }
          .accessibilityIdentifier("playback-audio-lang")
        }

        LabeledContent("Default subtitle language") {
          TarvenSettingPicker(
            "Default subtitle language",
            selection: $playbackPreferences.preferences.defaultSubtitleLanguage
          ) {
            Text("File default").tag("off")
            ForEach(PlaybackLanguage.choices, id: \.self) {
              Text(PlaybackLanguage.title($0)).tag($0)
            }
          }
          .accessibilityIdentifier("playback-sub-lang")
        }

        LabeledContent("Subtitle size") {
          TarvenSettingPicker(
            "Subtitle size", selection: $playbackPreferences.preferences.subtitleSize
          ) {
            ForEach(SubtitleSize.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-size")
        }

        LabeledContent("Subtitle background") {
          TarvenSettingPicker(
            "Subtitle background", selection: $playbackPreferences.preferences.subtitleBackground
          ) {
            ForEach(SubtitleBackground.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-background")
        }

        LabeledContent("Subtitle color") {
          TarvenSettingPicker(
            "Subtitle color", selection: $playbackPreferences.preferences.subtitleColor
          ) {
            ForEach(SubtitleColor.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-color")
        }

        LabeledContent("Subtitle edge") {
          TarvenSettingPicker(
            "Subtitle edge", selection: $playbackPreferences.preferences.subtitleEdge
          ) {
            ForEach(SubtitleEdge.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-edge")
        }

        LabeledContent("Subtitle position") {
          TarvenSettingPicker(
            "Subtitle position", selection: $playbackPreferences.preferences.subtitlePosition
          ) {
            ForEach(SubtitlePosition.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-position")
        }
        Text(
          "The subtitle look applies from the next title you open. Raised keeps subtitles clear of text that is part of the picture."
        )
        .font(.tarven(.caption))
        .foregroundStyle(.tarvenTextMuted)
        .tarvenSettingsDescriptionWidth()

        Divider()

        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("Remembered track choices")
            Text("Tarven remembers the tracks you choose, separately for each series.")
              .font(.tarven(.caption))
              .foregroundStyle(.tarvenTextMuted)
              .tarvenSettingsDescriptionWidth()
          }
          Spacer()
          Button("Forget track choices") {
            PlaybackTrackPreferenceStore.shared.forgetAll()
          }
          .accessibilityIdentifier("playback-forget-tracks")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func playbackRateLabel(_ rate: Double) -> String {
    rate == rate.rounded()
      ? "\(Int(rate))x"
      : "\(String(format: "%g", locale: Locale(identifier: "en_US_POSIX"), rate))x"
  }

  // MARK: - 3. Library

  @ViewBuilder
  private var librarySections: some View {
    StorageLocationsPage()
    metadataSections
    if isOwner {
      ServerManagementView(.maintenance)
    }
    if model.canManageMedia {
      LibraryHealthSections(hideOfflineTitles: $hideOfflineTitles)
    }
  }

  // MARK: - 4. Metadata

  @ViewBuilder
  private var metadataSections: some View {
    TarvenSettingsSection(
      "Movie & TV information",
      symbol: "sparkles.rectangle.stack",
      description:
        "Use your own TMDB API Read Access Token to download metadata and artwork. File paths are never sent."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if model.profile?.user?.role != .owner {
          Text("An owner manages the metadata provider and its credentials.")
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          Button(metadataJobRunning ? "Enriching…" : "Enrich shared libraries") {
            Task { await model.enrichLibrary() }
          }
          .disabled(model.libraries.isEmpty || metadataJobRunning)
          Button("Review queue") { showingReviewQueue = true }
        } else if model.metadataProvider?.hasToken == true {
          LabeledContent(
            "TMDB", value: model.metadataProvider?.enabled == true ? "Enabled" : "Disabled")
          if let status = model.metadataProvider {
            LabeledContent(
              "Artwork",
              value: ByteCountFormatter.string(
                fromByteCount: status.artworkBytes, countStyle: .file))
            Text(status.attribution).font(.tarven(.caption2)).foregroundStyle(.tarvenTextMuted)
          }
          HStack {
            Button(metadataJobRunning ? "Enriching…" : "Enrich library") {
              Task { await model.enrichLibrary() }
            }
            .disabled(metadataJobRunning)
            .accessibilityIdentifier("metadata-enrich")
            Button("Review queue") { showingReviewQueue = true }
            Button("Remove unused artwork") { Task { await model.pruneArtwork() } }
            Button("Remove TMDB token…", role: .destructive) {
              guard
                TarvenConfirm.ask(
                  "Remove the TMDB token?",
                  "New titles get no posters or descriptions until you add a token again. What's already there stays.",
                  action: "Remove token")
              else { return }
              Task { await model.disableMetadata() }
            }
            .accessibilityIdentifier("metadata-remove-token")
          }
          if let job = model.metadataJob, let summary = job.finishedSummary {
            // A finished job says so plainly instead of leaving a full progress bar behind.
            Label(
              summary,
              tarvenIcon: job.state == .completed
                ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            )
            .foregroundStyle(job.state == .completed ? Color.green : Color.orange)
            .accessibilityIdentifier("metadata-job-finished")
          } else if let job = model.metadataJob {
            ProgressView(value: Double(job.itemsProcessed), total: Double(max(job.itemsTotal, 1))) {
              Text("Finding metadata: \(job.itemsProcessed) of \(job.itemsTotal)")
            }
            if let status = job.waitingStatus() {
              Text(status)
                .font(.tarven(.caption))
                .foregroundStyle(.tarvenTextMuted)
                .accessibilityIdentifier("metadata-wait-status")
            }
            if let skipped = job.itemsSkipped, skipped > 0 {
              Text("\(skipped) skipped").font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
            }
          }
        } else {
          SecureField("TMDB API read access token", text: $tmdbToken)
            .textFieldStyle(.roundedBorder)
            .accessibilityIdentifier("tmdb-token")
          Button(savingToken ? "Enabling…" : "Enable TMDB") {
            // The token stays in the field until the server took it, so a failure needs no retyping.
            let token = tmdbToken
            savingToken = true
            Task {
              await model.configureMetadata(token: token)
              if model.metadataProvider?.hasToken == true { tmdbToken = "" }
              savingToken = false
            }
          }
          .disabled(
            savingToken || tmdbToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 5. Profiles and Devices

  private var currentProfileSection: some View {
    TarvenSettingsSection(
      "Current profile",
      symbol: "person.crop.circle",
      description: "Change your name, picture and PIN."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if let user = model.profile?.user {
          HStack(spacing: 14) {
            TarvenProfileAvatar(user: user, size: 44)
            VStack(alignment: .leading, spacing: 2) {
              Text(user.shownName).font(.tarven(.headline))
              Text("Role: \(TarvenStateLabels.userRole(user.role))").font(.tarven(.caption))
                .foregroundStyle(.tarvenTextMuted)
            }
            Spacer()
            if model.profile?.isViewingSession == true {
              Button("Switch profile") { Task { await model.switchWatchingProfile() } }
            }
          }
          Divider()
          if model.supportsProfilePersonalization, model.profile?.isViewingSession == true {
            OwnProfileEditor(user: user).id(user.id)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// Profiles and paired devices, with the same approval and deletion handling as before.
  private var userAccountsSection: some View {
    ServerManagementView(.people)
  }

  // MARK: - 7. Updates

  @ViewBuilder
  private var updatesSections: some View {
    TarvenSettingsSection(
      "Mac app updates",
      symbol: "macwindow.badge.plus",
      description:
        "App updates come directly from GitHub. No server connection or profile PIN is needed. Your library, settings, and sign-ins remain safe."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent(
          "Installed version", value: "\(updater.currentVersion) (\(updater.currentBuild))")
        LabeledContent("Status", value: updateStatusText)

        if let locationIssue = updater.installLocationIssue {
          Text(locationIssue.message)
            .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
        } else if updater.state == .downloading || updater.state == .installing {
          AppUpdateProgressBar(updater: updater)
          if updater.state == .downloading {
            Button("Cancel download") { updater.cancelInstall() }
              .accessibilityIdentifier("updates-cancel")
          }
        } else if case .available(let release) = updater.state {
          Button("Install \(release.version) and Restart") { updater.startInstall(release) }
            .buttonStyle(TarvenPrimaryActionButtonStyle())
            .accessibilityIdentifier("updates-install")
          if model.isLocalHost {
            Text(
              "Your server on this Mac will stop for about a minute during the update, so anyone watching will be interrupted."
            )
            .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
            .fixedSize(horizontal: false, vertical: true)
          }
        }

        Toggle("Check for updates automatically", isOn: $automaticUpdateChecks)
          .accessibilityIdentifier("updates-automatic")

        Toggle("Beta updates", isOn: $betaUpdates)
          .accessibilityIdentifier("updates-beta")
        Text(AppUpdateBetaText.explanation)
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)

        Button("Check for updates…") {
          Task { await updater.check(userInitiated: true) }
        }
        .disabled(updater.isBusy)
        .accessibilityIdentifier("updates-check")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder
  private var serverUpdatesSection: some View {
    if isOwner, !model.requiresProfileSelection, let profile = model.profile {
      ServerUpdatesEditor(client: APIClient(profile: profile))
        .id(profile.sessionId)
    }
  }

  private var updateStatusText: String {
    switch updater.state {
    case .idle: updater.repository == nil ? "Release builds only" : "Not checked yet"
    case .checking: "Checking for updates…"
    case .upToDate: "Up to date"
    case .available(let release): "\(release.version) (\(release.build)) is available"
    case .downloading:
      "Downloading \(updater.installingRelease.map { "\($0.version) (\($0.build))" } ?? "update")…"
    case .installing: "Installing… Tarven will reopen by itself."
    case .failed(let message): message
    }
  }

  // MARK: - 8. Advanced

  @ViewBuilder
  private var serverConnectionSection: some View {
    if let profile = model.profile {
      TarvenSettingsSection(
        "Server connection",
        symbol: "link",
        description: "The server address and account this Mac is currently connected to."
      ) {
        VStack(alignment: .leading, spacing: 12) {
          LabeledContent("Server", value: profile.name)
          LabeledContent("Address", value: profile.baseURL.absoluteString)
          LabeledContent(
            "Fingerprint", value: FingerprintFormatter.display(profile.publicKeyFingerprint))
          if let user = profile.user {
            LabeledContent(
              model.requiresProfileSelection ? "Paired device" : "Signed in",
              value: "\(user.username), \(TarvenStateLabels.userRole(user.role))")
          }
          Divider()
          if model.operatingMode == .host {
            if profile.user?.role != .owner {
              LabeledContent(
                "Status", value: TarvenStateLabels.hostState(model.hostSnapshot.state))
              Button("Restart server") { Task { await model.restartNativeHost() } }
            }
            Button("Switch to another server…", role: .destructive) {
              showingSwitchConfirmation = true
            }
          } else {
            if model.canRestoreLocalHosting {
              VStack(alignment: .leading, spacing: 8) {
                Text(
                  "This connection points to this Mac. Start its local server without signing out or resetting your library."
                )
                .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
                Button(
                  model.isRecoveringLocalHost ? "Starting local server…" : "Start local server"
                ) {
                  Task { await model.restoreLocalHosting() }
                }
                .disabled(model.isRecoveringLocalHost)
                .accessibilityIdentifier("restore-local-host")
              }
            }
            Button("Disconnect this Mac…", role: .destructive) {
              showingDisconnectConfirmation = true
            }
            .accessibilityIdentifier("disconnect-server")
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    } else {
      ContentUnavailableView(
        "No Server Connected", systemImage: "network.slash",
        description: Text("Connect from the main window."))
    }
  }

  private var dangerZoneSection: some View {
    TarvenDangerZoneSection(
      "Danger zone",
      description:
        "These administrative operations are destructive and cannot be undone. They require the Server Password."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("Reset media library").font(.tarven(.headline))
            Text(
              "Removes all indexed titles, scan history, progress and metadata from Tarven. Media files on disk are never touched."
            )
            .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          }
          Spacer()
          Button("Reset library…", role: .destructive) {
            showingResetSheet = true
          }
          .disabled(model.libraries.isEmpty)
          .accessibilityIdentifier("danger-reset-library")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

// MARK: - Settings Policies & Labels

/// Deduplicates page-level server errors so Settings shows one visible banner at the top.
enum SettingsErrorBannerPolicy {
  static func topError(
    category: SettingsCategory,
    administrationError: String?,
    modelError: String?
  ) -> String? {
    guard category != .updatesAndAbout else { return nil }
    let admin = administrationError?.trimmingCharacters(in: .whitespacesAndNewlines)
    if let admin, !admin.isEmpty { return admin }
    let general = modelError?.trimmingCharacters(in: .whitespacesAndNewlines)
    if let general, !general.isEmpty { return general }
    return nil
  }

  static func shouldShowSectionError(
    _ sectionError: String?,
    pageAdministrationError: String?,
    pageModelError: String?
  ) -> Bool {
    guard let trimmed = sectionError?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty
    else { return false }
    let admin = pageAdministrationError?.trimmingCharacters(in: .whitespacesAndNewlines)
    let general = pageModelError?.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed != admin && trimmed != general
  }
}

/// Maps stored preference values onto the nearest picker option so menus never render blank.
enum SettingsChoiceNormalization {
  static let autoHideDelayChoices: [Double] = [2.0, 3.0, 5.0, 8.0]
  static let seekIntervalChoices: [Int] = [5, 10, 15, 20, 30, 45, 60]

  static func autoHideDelay(_ stored: Double) -> Double {
    autoHideDelayChoices.min { abs($0 - stored) < abs($1 - stored) } ?? 3.0
  }

  static func seekInterval(_ stored: Int) -> Int {
    seekIntervalChoices.min { abs($0 - stored) < abs($1 - stored) } ?? 15
  }
}

/// Human-readable labels for enum states (never raw `camelCase.capitalized` like "Setuprequired").
enum TarvenStateLabels {
  static func hostState(_ state: NativeHostState) -> String {
    switch state {
    case .starting: "Starting"
    case .setupRequired: "Setup required"
    case .running: "Running"
    case .restarting: "Restarting"
    case .stopping: "Stopping"
    case .stopped: "Stopped"
    case .failed: "Failed"
    case .idle: "Idle"
    }
  }

  static func libraryAvailability(_ availability: LibraryAvailability) -> String {
    switch availability {
    case .available: "Available"
    case .unavailable: "Unavailable"
    case .error: "Access error"
    case .unknown: "Unknown"
    }
  }

  static func userRole(_ role: UserRole) -> String {
    switch role {
    case .owner: "Owner"
    case .admin: "Administrator"
    case .user: "User"
    }
  }
}

// MARK: - Home Customizer

/// Settings › General › Customize Home: which rows Home shows, in which order, and how long an
/// untouched title stays in Continue Watching.
struct HomeRowsCustomizerSection: View {
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @AppStorage(HomeRowPreferences.orderKey) private var order = ""
  @AppStorage(HomeRowPreferences.hiddenKey) private var hidden = ""
  @AppStorage(HomeRowPreferences.continueWatchingMonthsKey) private var months = 0
  /// The rows as they are while one is dragged; saved when it is dropped.
  @State private var rows: [HomeRow] = HomeRow.allCases
  @State private var dragged: HomeRow?

  var body: some View {
    TarvenSettingsSection(
      "Customize home",
      symbol: "house",
      description:
        "Choose which rows Home shows and in which order. Drag a row by its handle to move it."
    ) {
      VStack(alignment: .leading, spacing: 8) {
        let hiddenRows = HomeRowPreferences.hidden(hidden)
        ForEach(rows, id: \.self) { row in
          HStack(spacing: 10) {
            TarvenReorderHandle(payload: row.rawValue) { dragged = row }
              .accessibilityIdentifier("home-row-drag-\(row.rawValue)")
            Text(row.title)
              .font(TarvenType.size(13, emphasized: true))
              .foregroundStyle(hiddenRows.contains(row) ? Color.secondary : Color.primary)
            Spacer()
            Toggle(
              "",
              isOn: Binding(
                get: { !hiddenRows.contains(row) },
                set: { shown in
                  var next = hiddenRows
                  if shown { next.remove(row) } else { next.insert(row) }
                  hidden = HomeRowPreferences.format(next)
                })
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .accessibilityLabel("Show \(row.title) on Home")
            .accessibilityIdentifier("home-row-toggle-\(row.rawValue)")
          }
          .padding(.vertical, 4)
          .padding(.horizontal, 10)
          .background(TarvenDesign.raisedSurface.opacity(hiddenRows.contains(row) ? 0.5 : 1))
          .clipShape(RoundedRectangle(cornerRadius: corners.control, style: .continuous))
          .opacity(dragged == row ? 0.55 : 1)
          .onDrop(
            of: [.text],
            delegate: ReorderDropDelegate(
              target: row, items: $rows, dragged: $dragged, reduceMotion: reduceMotion,
              commit: { order = HomeRowPreferences.format(rows) })
          )
          // Keyboard and VoiceOver users move rows without dragging.
          .accessibilityElement(children: .contain)
          .accessibilityAction(named: "Move up") {
            order = HomeRowPreferences.moving(row, by: -1, in: order)
          }
          .accessibilityAction(named: "Move down") {
            order = HomeRowPreferences.moving(row, by: 1, in: order)
          }
        }

        Divider().padding(.vertical, 6)

        LabeledContent("Remove from continue watching after") {
          TarvenSettingPicker("Remove from continue watching after", selection: $months) {
            ForEach(HomeRowPreferences.continueWatchingMonthChoices, id: \.self) { value in
              Text(value == 0 ? "Never" : value == 1 ? "1 Month" : "\(value) Months").tag(value)
            }
          }
          .accessibilityIdentifier("home-continue-watching-months")
        }
        Text(
          "A title nobody played for this long leaves the row. Its progress stays, and it comes back when you play it."
        )
        .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
        .tarvenSettingsDescriptionWidth()

        HStack {
          Spacer()
          Button("Reset home to defaults") {
            order = ""
            hidden = ""
            months = 0
          }
          .buttonStyle(.bordered)
          .accessibilityIdentifier("home-rows-reset")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .onDrop(of: [.text], isTargeted: nil) { _ in
        guard dragged != nil else { return false }
        dragged = nil
        order = HomeRowPreferences.format(rows)
        return true
      }
      .onAppear { rows = HomeRowPreferences.order(order) }
      .onDisappear { dragged = nil }
      .onChange(of: order) { _, saved in rows = HomeRowPreferences.order(saved) }
    }
  }
}

// MARK: - Sidebar Customizer

struct SidebarCustomizerView: View {
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @AppStorage(GeneralPreferenceKeys.sidebarVisibilityRevision) private var visibilityRevision = 0
  @State private var items: [LibraryDestination] = SidebarPreferences.loadOrder()
  @State private var dragged: LibraryDestination?

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      // The start screen is chosen once, in General › Interface & Display.
      TarvenSettingsSection(
        "Sidebar items",
        symbol: "sidebar.left",
        description:
          "Choose which pages appear in the sidebar and in which order. Drag an item by its handle to move it, or switch it off to hide it."
      ) {
        VStack(spacing: 8) {
          ForEach(Array(items.enumerated()), id: \.element) { index, item in
            HStack(spacing: 12) {
              TarvenReorderHandle(payload: item.rawValue) { dragged = item }
                .accessibilityIdentifier("sidebar-drag-\(item.rawValue)")

              TarvenIcon(item.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 24)
                .foregroundStyle(isItemVisible(item) ? Color.accentColor : Color.secondary)

              Text(item.title)
                .font(TarvenType.size(13, emphasized: true))
                .foregroundStyle(isItemVisible(item) ? Color.primary : Color.secondary)

              Spacer()

              Toggle(
                "",
                isOn: Binding(
                  get: { isItemVisible(item) },
                  set: { newValue in
                    toggleItemVisibility(item, isVisible: newValue)
                  }
                )
              )
              .labelsHidden()
              .toggleStyle(.switch)
              .disabled(isItemVisible(item) && visibleCount <= 1)
              .accessibilityLabel("Show \(item.title) in Sidebar")
              .accessibilityIdentifier("sidebar-toggle-\(item.rawValue)")
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(TarvenDesign.raisedSurface.opacity(isItemVisible(item) ? 1.0 : 0.5))
            .clipShape(
              RoundedRectangle(cornerRadius: corners.control, style: .continuous)
            )
            .opacity(dragged == item ? 0.55 : 1)
            .onDrop(
              of: [.text],
              delegate: ReorderDropDelegate(
                target: item, items: $items, dragged: $dragged, reduceMotion: reduceMotion,
                commit: saveOrder)
            )
            // Keyboard and VoiceOver users move items without dragging.
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Move up") { moveItem(from: index, to: index - 1) }
            .accessibilityAction(named: "Move down") { moveItem(from: index, to: index + 1) }
          }

          HStack {
            Spacer()
            Button("Reset sidebar to defaults") {
              SidebarPreferences.resetToDefaults()
              items = SidebarPreferences.loadOrder()
              visibilityRevision += 1
            }
            .buttonStyle(.bordered)
            .padding(.top, 8)
            .accessibilityIdentifier("sidebar-reset-defaults")
          }
        }
        // A row dropped between rows or below the list keeps the order it was moved to.
        .onDrop(of: [.text], isTargeted: nil) { _ in
          guard dragged != nil else { return false }
          dragged = nil
          saveOrder()
          return true
        }
      }
    }
    .onAppear {
      items = SidebarPreferences.loadOrder()
    }
    .onDisappear { dragged = nil }
  }

  private var visibleCount: Int {
    items.filter { SidebarPreferences.isVisible($0) }.count
  }

  private func isItemVisible(_ destination: LibraryDestination) -> Bool {
    SidebarPreferences.isVisible(destination)
  }

  private func toggleItemVisibility(_ destination: LibraryDestination, isVisible: Bool) {
    if !isVisible && visibleCount <= 1 {
      return
    }
    SidebarPreferences.setVisible(destination, isVisible: isVisible)
    visibilityRevision += 1
  }

  private func moveItem(from: Int, to: Int) {
    guard to >= 0 && to < items.count else { return }
    items.swapAt(from, to)
    saveOrder()
  }

  private func saveOrder() {
    SidebarPreferences.saveOrder(items)
    visibilityRevision += 1
  }
}

/// Reorders the sidebar list live while a row is dragged by its handle; the order is saved on drop.
/// The handle a row in a sorted list is dragged by: two lines, as in every Tarven app (owner,
/// 30.11.2026: "these instead of the arrows"). Rows also offer Move Up and Move Down to VoiceOver.
struct TarvenReorderHandle: View {
  let payload: String
  let onStart: () -> Void

  var body: some View {
    TarvenIcon("equal")
      .font(.system(size: 14, weight: .medium))
      .foregroundStyle(.tarvenTextMuted)
      .frame(width: 22, height: 24)
      .contentShape(Rectangle())
      .help("Drag to move")
      .onDrag {
        onStart()
        return NSItemProvider(object: payload as NSString)
      }
      .accessibilityHidden(true)
  }
}

/// Moves the dragged row as the pointer passes the others, and saves once it is dropped.
struct ReorderDropDelegate<Item: Equatable>: DropDelegate {
  let target: Item
  @Binding var items: [Item]
  @Binding var dragged: Item?
  var reduceMotion: Bool = false
  let commit: () -> Void

  func dropEntered(info: DropInfo) {
    guard let dragged, dragged != target, let to = items.firstIndex(of: target) else { return }
    let reordered = SidebarReorder.moving(dragged, to: to, in: items)
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
      items = reordered
    }
    commit()
  }

  func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

  func performDrop(info: DropInfo) -> Bool {
    dragged = nil
    commit()
    return true
  }
}

enum SidebarReorder {
  /// The list with `item` moved to `index`, keeping every other item in order.
  static func moving<Item: Equatable>(_ item: Item, to index: Int, in items: [Item]) -> [Item] {
    guard let from = items.firstIndex(of: item), index >= 0, index < items.count, from != index
    else {
      return items
    }
    var result = items
    result.remove(at: from)
    result.insert(item, at: index)
    return result
  }
}
