import AppKit
import SwiftUI

/// The pages of Settings: personal ones for every profile, then the server's for its owner and
/// administrators. Each has a symbol and one sentence saying what it is for, and nothing hides
/// behind an "Advanced" disclosure (owner, 30.11.2026).
enum SettingsCategory: String, CaseIterable, Identifiable, Sendable {
  case general = "General"
  case appearance = "Appearance"
  case home = "Home"
  case sidebar = "Sidebar"
  case activity = "Activity"
  case playback = "Playback"
  case subtitles = "Subtitles & Intros"
  case downloads = "Downloads"
  case profile = "Profile"
  case updates = "Updates"
  case about = "About"
  case server = "Server"
  case library = "Storage Locations"
  case maintenance = "Library Maintenance"
  case aiSubtitles = "AI Subtitles"
  case backups = "Backups"
  case move = "Move to a New Server"
  case network = "Network & Remote Access"
  case power = "Power"
  case profilesAndDevices = "Profiles and Devices"
  case security = "Security"
  case serverUpdates = "Server Updates"
  case performance = "Performance"
  case diagnostics = "Diagnostics"

  var id: String { rawValue }

  /// The server's pages follow the personal ones under a heading.
  var isServerPage: Bool {
    switch self {
    case .server, .library, .maintenance, .aiSubtitles, .backups, .move, .network, .power,
      .profilesAndDevices, .security, .serverUpdates, .performance, .diagnostics:
      true
    default: false
    }
  }

  var symbol: String {
    switch self {
    case .general: "gearshape.fill"
    case .appearance: "paintpalette"
    case .home: "house.fill"
    case .sidebar: "sidebar.left"
    case .activity: "chart.bar.xaxis"
    case .playback: "play.rectangle.fill"
    case .subtitles: "captions.bubble.fill"
    case .downloads: "arrow.down.circle.fill"
    case .profile: "person.crop.circle.fill"
    case .updates: "arrow.triangle.2.circlepath"
    case .about: "info.circle.fill"
    case .server: "server.rack"
    case .library: "externaldrive.fill"
    case .maintenance: "wrench.and.screwdriver.fill"
    case .aiSubtitles: "text.bubble.fill"
    case .backups: "clock.arrow.circlepath"
    case .move: "shippingbox.fill"
    case .network: "network"
    case .power: "bolt.fill"
    case .profilesAndDevices: "person.2.fill"
    case .security: "lock.shield.fill"
    case .serverUpdates: "arrow.down.circle"
    case .performance: "speedometer"
    case .diagnostics: "stethoscope"
    }
  }

  /// One sentence at the top of the page: what it is for.
  var summary: String {
    switch self {
    case .general: "How Tarven starts and behaves on this Mac."
    case .appearance: "Theme, accent colour, corners and app icon on this Mac."
    case .home: "Which rows Home shows and in which order."
    case .sidebar: "Which places the sidebar shows and in which order."
    case .activity: "Your watch history and statistics."
    case .playback: "How titles start, continue, sound and finish on this Mac."
    case .subtitles:
      "Subtitle languages and look, skipping intros and credits, and how the server finds them."
    case .downloads: "Titles downloaded to this Mac to watch without the server."
    case .profile: "Your name, picture and PIN, and switching profiles."
    case .updates: "Updates of Tarven for Mac."
    case .about: "Version, the tour, source code and legal notes."
    case .server: "The server's status, health, live conversion, and connection."
    case .library: "The folders Tarven reads your movies and shows from."
    case .maintenance: "Scans, movie and TV info, matches, previews and the file watch."
    case .aiSubtitles:
      "Subtitles written from speech and translated, for one title, a season or a whole series, and where that work runs."
    case .backups: "Automatic and encrypted backups of the server's data, and restoring them."
    case .move: "Takes this server with everything in it to another computer."
    case .network: "Where the server can be reached at home and from outside."
    case .power: "Sleep, turning off and waking the server."
    case .profilesAndDevices: "Who watches, what they may see, and the devices signed in."
    case .security: "Sign-in rules, new devices, blocked devices and the security log."
    case .serverUpdates: "Which version the server runs, and updating it."
    case .performance: "How quickly the server answers, and its slowest requests and queries."
    case .diagnostics: "What the server runs on, its event log, and a report for troubleshooting."
    }
  }

  /// Words a search finds this page by, besides its title and summary.
  var keywords: String {
    switch self {
    case .general: "interface display poster window quit rest energy start screen motion offline"
    case .appearance: "theme dark light auto accent color colour corners round square icon dock"
    case .home: "rows continue watching because genres favorites collections recently added"
    case .sidebar: "navigation pages order hide show"
    case .activity: "statistics history watch time hours streak"
    case .playback:
      "resume next countdown auto night sleep good night rate speed volume controls cinema trailers"
    case .subtitles:
      "audio subtitle language size background color edge intro credits skip offset fade"
    case .downloads: "offline quality remove watched"
    case .profile: "pin password account avatar name picture photo switch sign out"
    case .updates: "check new version mac app beta release"
    case .about: "version tour legal license source"
    case .server: "status uptime health name restart limits streams conversion"
    case .library: "storage locations folder scan path media manager drive"
    case .maintenance:
      "tmdb token metadata artwork review matches scrub previews thumbnails file watch jobs schedule"
    case .aiSubtitles:
      "ai speech recognition whisper translation translate llama model helper this computer tasks queue progress rules automatic"
    case .backups: "backup restore encrypted schedule keep"
    case .move: "move code moving file new computer"
    case .network: "network port certificate address remote tailscale access"
    case .power: "power sleep shut down turn off wake lan unused idle"
    case .profilesAndDevices: "user accounts profiles create edit delete devices pairing sessions"
    case .security: "security log blocked devices touch id sign-in"
    case .serverUpdates: "server update version beta"
    case .performance: "performance slow requests queries"
    case .diagnostics: "diagnostics report logs events details reset library"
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
    case .general, .appearance, .home, .sidebar, .activity, .playback, .subtitles, .downloads,
      .profile,
      .updates, .about:
      return true
    case .server:
      return hasProfile
    case .library:
      return canManageStorage
    case .maintenance:
      return canManageMedia
    case .aiSubtitles:
      if owner {
        return capabilities.contains(ServerFeatureNames.aiTasks)
          || capabilities.contains(ServerFeatureNames.serverSpeech)
          || capabilities.contains(ServerFeatureNames.subtitleTranslation)
          || capabilities.contains(ServerFeatureNames.aiHelper)
      }
      return canManageMedia
        && (capabilities.contains(ServerFeatureNames.aiTasks)
          || capabilities.contains(ServerFeatureNames.aiHelper))
    case .security:
      if owner { return true }
      return canManageMedia && capabilities.contains("security-v1")
    case .profilesAndDevices, .backups, .move, .network, .power, .serverUpdates, .performance,
      .diagnostics:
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
  @State private var showingLibraryHealth = false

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
      Button("Focus Settings Search") { searchFocused = true }
        .keyboardShortcut("f", modifiers: .command)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      Button("Clear Search or Close Settings") {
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
      Button("Stop Server and Switch", role: .destructive) {
        Task { await model.switchToClientMode() }
      }
    } message: {
      Text("Server data and media files remain untouched.")
    }
    .confirmationDialog(
      "Disconnect This Mac?",
      isPresented: $showingDisconnectConfirmation,
      titleVisibility: .visible
    ) {
      Button("Disconnect This Mac", role: .destructive) {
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
    .sheet(isPresented: $showingLibraryHealth) {
      LibraryHealthView().environmentObject(model)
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
              if category == firstServerPage {
                Text("Server")
                  .font(TarvenType.body).foregroundStyle(.tarvenTextMuted)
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
        Image(systemName: category.symbol)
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
    return activeCategories.contains {
      $0.isServerPage || ($0 == .subtitles && isOwner)
    }
  }

  private var showsDevicesList: Bool {
    isOwner && activeCategories.contains(.profilesAndDevices)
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
              retryLabel: model.canRestoreLocalHosting ? "Start Local Server" : "Try Again",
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
      windowSystemSection
    case .appearance:
      AppearanceSettingsSections()
    case .home:
      HomeRowsCustomizerSection()
    case .sidebar:
      sidebarSections
    case .activity:
      activitySections
    case .playback:
      playbackSections
    case .subtitles:
      audioSubtitlesSection
      introsSection
      if isOwner {
        ServerManagementView(.subtitles)
      }
    case .aiSubtitles:
      ServerManagementView(.aiSubtitles)
      if model.libraryCapabilities.contains(ServerFeatureNames.aiHelper) {
        AIHelperSettingsSections(helper: model.aiHelper)
      }
    case .downloads:
      downloadsSection
    case .profile:
      currentProfileSection
      if model.profile?.isViewingSession == true {
        ChangeProfilePINView()
      }
    case .updates:
      updatesSections
    case .about:
      AboutTarvenSections()
    case .server:
      if isOwner {
        ServerManagementView()
      }
      serverConnectionSection
    case .library:
      librarySections
    case .maintenance:
      libraryHealthSection
      metadataSections
      if isOwner {
        ServerManagementView(.maintenance)
      }
    case .backups:
      ServerManagementView(.backups)
    case .move:
      ServerManagementView(.move)
    case .network:
      ServerManagementView(.network)
    case .power:
      ServerManagementView(.power)
      ServerPowerNowSection()
    case .profilesAndDevices:
      userAccountsSection
    case .security:
      ServerManagementView(.security)
    case .serverUpdates:
      serverUpdatesSection
    case .performance:
      ServerManagementView(.performance)
    case .diagnostics:
      ServerManagementView(.diagnostics)
      if isOwner { dangerZoneSection }
    }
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
      "Interface & Display",
      symbol: "display",
      description: "Choose your preferred initial section, poster display, and animations."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent("Default Start Screen") {
          TarvenSettingPicker("Default Start Screen", selection: $defaultStartScreen) {
            ForEach(StartScreenPreference.allCases) { screen in
              Text(screen.label).tag(screen.rawValue)
            }
          }
          .accessibilityIdentifier("interface-start-screen")
        }

        LabeledContent("Poster Size") {
          TarvenSettingPicker("Poster Size", selection: $posterSize) {
            ForEach(PosterSizePreference.allCases) { size in
              Text(size.label).tag(size.rawValue)
            }
          }
          .accessibilityIdentifier("interface-poster-size")
        }

        Divider()

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Show Watched Titles in Rows", isOn: $showWatchedInRows)
            .accessibilityIdentifier("interface-show-watched")
          Text("Keeps finished titles in Favorites, genre rows and Recently Added on Home.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Reduce Motion", isOn: $reduceHeroMotion)
            .accessibilityIdentifier("interface-hero-motion")
          Text("Turns off sliding and zooming animations in Tarven, as the system setting does.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
        }

        if model.supportsWishes {
          Divider()
          VStack(alignment: .leading, spacing: 2) {
            Toggle("Family Wish Notifications", isOn: $wishNotificationsEnabled)
              .accessibilityIdentifier("interface-wish-notifications")
            Text(
              "Shows a macOS notification when someone adds a family wish or when your wish enters the library while Tarven is open."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var sidebarNavigationSection: some View {
    TarvenSettingsSection(
      "Sidebar Navigation",
      symbol: "sidebar.left",
      description: "Choose which pages the sidebar shows and in which order."
    ) {
      HStack {
        Spacer()
        Button("Customize Sidebar…") {
          selectedCategory = .sidebar
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("interface-configure-sidebar-button")
      }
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
      "Window & System",
      symbol: "macwindow",
      description: "Window behavior and energy-saving rest rules for Tarven."
    ) {
      VStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Toggle("Quit When the Window Closes", isOn: $quitsWhenWindowCloses)
            .accessibilityIdentifier("interface-quit-on-close")
          Text(
            model.isLocalHost
              ? "Ends the connection to the server. A local server running only while Tarven is open stops too."
              : "Ends the connection to the server, allowing remote servers in sleep mode to rest."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
        }

        Divider()

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Let the Server Rest When Unused", isOn: $restsWhenUnused)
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
          .font(.caption)
          .foregroundStyle(.secondary)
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
    HStack {
      Spacer()
      Button("Restore Playback Defaults") {
        playbackPreferences.restoreDefaults()
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("playback-restore-defaults")
    }
  }

  private var cinemaModeSection: some View {
    TarvenSettingsSection(
      "Cinema Mode",
      symbol: "popcorn.fill",
      description: "A pre-show before a film, as at the cinema."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          Toggle("Cinema Mode", isOn: $playbackPreferences.preferences.cinemaMode)
            .accessibilityIdentifier("playback-cinema-mode")
          Text(
            "When a film starts from the beginning, an ad and trailers of films in your library you haven't watched yet come first. Return starts the film at any time."
          )
          .font(.caption).foregroundStyle(.secondary)
          .tarvenSettingsDescriptionWidth()
        }

        Group {
          VStack(alignment: .leading, spacing: 2) {
            Toggle("Cinema Bumper", isOn: $playbackPreferences.preferences.cinemaAds)
              .accessibilityIdentifier("playback-cinema-ads")
            Text("Plays a short built-in Tarven cinema opener before the trailers.")
              .font(.caption).foregroundStyle(.secondary)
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
            .font(.caption).foregroundStyle(.secondary)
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
            LabeledContent("Download Quality") {
              TarvenSettingPicker("Download Quality", selection: $downloadQuality) {
                ForEach(DownloadQualityPreference.choices, id: \.id) { choice in
                  Text(choice.title).tag(choice.id)
                }
              }
              .accessibilityIdentifier("playback-download-quality")
            }
            Text(
              "Original keeps the file itself. A smaller quality has the server convert a copy while it downloads, which saves space on this Mac; a title that is already small keeps its original."
            )
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
          }
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle("Remove Watched Downloads", isOn: $removeWatchedDownloads)
            .accessibilityIdentifier("playback-remove-watched-downloads")
          Text(
            "A download you watched to the end leaves this Mac when the player closes. What you watched reaches the server first, so nothing is lost."
          )
          .font(.caption).foregroundStyle(.secondary)
          .tarvenSettingsDescriptionWidth()
        }

      }
    }
  }

  /// Skipping intros and the next episode at the credits, in Subtitles & Intros.
  @ViewBuilder private var introsSection: some View {
    if model.supportsMediaSegments {
      TarvenSettingsSection(
        "Skipping Intros & Credits",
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
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
          }
          if playbackPreferences.preferences.introSkipping != .off {
            VStack(alignment: .leading, spacing: 2) {
              LabeledContent("Land Before the Intro Ends") {
                TarvenSettingPicker(
                  "Land Before the Intro Ends",
                  selection: $playbackPreferences.preferences.introLandingLead
                ) {
                  Text("Right at the End").tag(0.0)
                  Text("½ Second Before").tag(0.5)
                  Text("1 Second Before").tag(1.0)
                  Text("2 Seconds Before").tag(2.0)
                  Text("3 Seconds Before").tag(3.0)
                }
                .accessibilityIdentifier("playback-intro-landing")
              }
              Text(
                "Skipping lands a moment before the episode begins, so its first second isn't cut off."
              )
              .font(.caption).foregroundStyle(.secondary)
              .tarvenSettingsDescriptionWidth()
            }
            if playbackPreferences.preferences.introSkipping == .automatic {
              LabeledContent("Skip Automatically After") {
                TarvenSettingPicker(
                  "Skip Automatically After",
                  selection: $playbackPreferences.preferences.introSkipDelay
                ) {
                  Text("The Intro Begins").tag(0)
                  Text("1 Second of It").tag(1)
                  Text("2 Seconds of It").tag(2)
                  Text("3 Seconds of It").tag(3)
                  Text("5 Seconds of It").tag(5)
                }
                .accessibilityIdentifier("playback-intro-delay")
              }
            }
            VStack(alignment: .leading, spacing: 2) {
              Toggle("Soft Skip", isOn: $playbackPreferences.preferences.softIntroSkip)
                .accessibilityIdentifier("playback-soft-skip")
              Text("The sound fades out and back in around the jump instead of cutting off.")
                .font(.caption).foregroundStyle(.secondary)
                .tarvenSettingsDescriptionWidth()
            }
          }
          VStack(alignment: .leading, spacing: 2) {
            Toggle(
              "Offer Next Episode When Credits Begin",
              isOn: $playbackPreferences.preferences.upNextAtCredits
            )
            .disabled(!playbackPreferences.preferences.automaticallyPlayNextEpisode)
            .accessibilityIdentifier("playback-up-next-credits")
            Text(
              "Up Next appears when the credits begin, with the countdown from Settings › Playback and Watch Credits. Turned off, or for episodes without known credits, it appears in the last seconds."
            )
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
          }
        }
      }
    }
  }

  private var playbackBehaviorSection: some View {
    TarvenSettingsSection(
      "Playback Behavior",
      symbol: "play.circle.fill",
      description: "Starting position, auto-play, and audio comfort for media playback on this Mac."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          Toggle("Automatic Resume", isOn: $playbackPreferences.preferences.automaticResume)
            .accessibilityIdentifier("playback-automatic-resume")
          Text("Play continues where you stopped instead of asking whether to start over.")
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
        }

        if model.supportsAdaptiveStreaming {
          VStack(alignment: .leading, spacing: 2) {
            LabeledContent("Streaming Quality") {
              TarvenSettingPicker(
                "Streaming Quality", selection: $playbackPreferences.preferences.streamingQuality
              ) {
                ForEach(StreamingQuality.allCases) { quality in Text(quality.title).tag(quality) }
              }
              .accessibilityIdentifier("playback-streaming-quality")
            }
            Text(
              "Original plays the file itself. The other choices let the server convert the title while it plays, in the quality your connection carries, which helps away from home."
            )
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
          }
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Automatically Play Next Episode",
            isOn: $playbackPreferences.preferences.automaticallyPlayNextEpisode
          )
          .accessibilityIdentifier("playback-auto-next")
          Text("When an episode ends, the next one starts after the countdown below.")
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
        }

        LabeledContent("Up Next Countdown Duration") {
          TarvenSettingPicker(
            "Up Next Countdown",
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
              "Play Suggestions Automatically",
              isOn: $playbackPreferences.preferences.playSuggestionsAutomatically
            )
            .accessibilityIdentifier("playback-play-suggestions")
            Text(
              "When a movie or a series' last episode reaches its credits, your server suggests what to watch next, with Watch Now, Watch Credits and Done. Turned on, the suggestion starts by itself when the title ends; otherwise an end screen shows it with two more."
            )
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
          }
        }

        VStack(alignment: .leading, spacing: 2) {
          LabeledContent("Start Over If Barely Started") {
            TarvenSettingPicker(
              "Start Over Threshold",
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
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
        }

        Divider()

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Prevent Sleep During Playback",
            isOn: $playbackPreferences.preferences.preventSleepDuringPlayback
          )
          .accessibilityIdentifier("playback-prevent-sleep")
          Text("Keeps this Mac and its display awake while a title plays.")
            .font(.caption).foregroundStyle(.secondary)
            .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Show Good Night When the Sleep Timer Ends",
            isOn: $playbackPreferences.preferences.showGoodNightOnSleepTimer
          )
          .accessibilityIdentifier("playback-sleep-good-night")
          Text(
            "Shows a quiet Good-Night screen for 5 minutes when the sleep timer finishes instead of closing right away."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 2) {
          Toggle(
            "Fill the Screen, Without Black Bars",
            isOn: $playbackPreferences.preferences.fillsScreen
          )
          .accessibilityIdentifier("playback-fill-screen")
          Text(
            "Cuts off the edges of pictures that are wider or narrower than the window. Z switches it in the player."
          )
          .font(.caption).foregroundStyle(.secondary)
          .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 8) {
          LabeledContent("Dialogue Boost") {
            TarvenSettingPicker(
              "Dialogue Boost", selection: $playbackPreferences.preferences.dialogueBoost
            ) {
              ForEach(DialogueBoost.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("playback-dialogue-boost")
          }
          LabeledContent("Volume Leveling") {
            TarvenSettingPicker(
              "Volume Leveling", selection: $playbackPreferences.preferences.volumeLeveling
            ) {
              ForEach(VolumeLeveling.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("playback-volume-leveling")
          }
          Text(
            "Dialogue Boost makes speech clearer; Volume Leveling evens out quiet and loud passages, and Sleep evens them out more for late nights."
          )
          .font(.caption).foregroundStyle(.secondary)
          .tarvenSettingsDescriptionWidth()
        }

        VStack(alignment: .leading, spacing: 8) {
          Toggle(
            "Night Sound at Set Hours", isOn: $playbackPreferences.preferences.nightSoundAtHours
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
          .font(.caption).foregroundStyle(.secondary)
          .tarvenSettingsDescriptionWidth()
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var playerControlsSection: some View {
    TarvenSettingsSection(
      "Player Controls",
      symbol: "slider.horizontal.below.rectangle",
      description: "Default playback speed, volume, skip steps, the time shown and full screen."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent("Default Playback Rate") {
          TarvenSettingPicker(
            "Default Playback Rate",
            selection: $playbackPreferences.preferences.defaultPlaybackRate
          ) {
            ForEach(PlaybackPreferences.supportedRates, id: \.self) { rate in
              Text(playbackRateLabel(rate)).tag(rate)
            }
          }
          .accessibilityIdentifier("playback-default-rate")
        }

        LabeledContent("Default Volume") {
          HStack(spacing: 10) {
            Slider(value: $playbackPreferences.preferences.defaultVolume, in: 0...1)
              .frame(width: 180)
              .accessibilityLabel("Default Volume")
              .accessibilityIdentifier("playback-default-volume")
            Text("\(Int(playbackPreferences.preferences.defaultVolume * 100))%")
              .monospacedDigit()
              .frame(width: 42, alignment: .trailing)
          }
        }

        LabeledContent("Controls Auto-Hide Delay") {
          TarvenSettingPicker(
            "Controls Auto-Hide Delay",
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

        LabeledContent("Skip Back") {
          TarvenSettingPicker(
            "Skip Back",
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

        LabeledContent("Skip Forward") {
          TarvenSettingPicker(
            "Skip Forward",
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
          Toggle("Show Time Left", isOn: $playbackPreferences.preferences.showRemainingTime)
            .accessibilityIdentifier("playback-show-remaining-time")
          Text(
            "The time right of the timeline shows what is left instead of the length. Clicking it in the player switches too."
          )
          .font(.caption).foregroundStyle(.secondary)
          .tarvenSettingsDescriptionWidth()
        }

        Toggle("Open Player in Full Screen", isOn: $playbackPreferences.preferences.opensFullScreen)
          .accessibilityIdentifier("playback-open-full-screen")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var audioSubtitlesSection: some View {
    TarvenSettingsSection(
      "Audio & Subtitles",
      symbol: "captions.bubble.fill",
      description:
        "Default languages until you choose tracks for a series, and the remembered choices."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent("Default Audio Language") {
          TarvenSettingPicker(
            "Default Audio Language",
            selection: $playbackPreferences.preferences.defaultAudioLanguage
          ) {
            Text("Original").tag("original")
            ForEach(PlaybackLanguage.choices, id: \.self) {
              Text(PlaybackLanguage.title($0)).tag($0)
            }
          }
          .accessibilityIdentifier("playback-audio-lang")
        }

        LabeledContent("Default Subtitle Language") {
          TarvenSettingPicker(
            "Default Subtitle Language",
            selection: $playbackPreferences.preferences.defaultSubtitleLanguage
          ) {
            Text("File Default").tag("off")
            ForEach(PlaybackLanguage.choices, id: \.self) {
              Text(PlaybackLanguage.title($0)).tag($0)
            }
          }
          .accessibilityIdentifier("playback-sub-lang")
        }

        LabeledContent("Subtitle Size") {
          TarvenSettingPicker(
            "Subtitle Size", selection: $playbackPreferences.preferences.subtitleSize
          ) {
            ForEach(SubtitleSize.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-size")
        }

        LabeledContent("Subtitle Background") {
          TarvenSettingPicker(
            "Subtitle Background", selection: $playbackPreferences.preferences.subtitleBackground
          ) {
            ForEach(SubtitleBackground.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-background")
        }

        LabeledContent("Subtitle Color") {
          TarvenSettingPicker(
            "Subtitle Color", selection: $playbackPreferences.preferences.subtitleColor
          ) {
            ForEach(SubtitleColor.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-color")
        }

        LabeledContent("Subtitle Edge") {
          TarvenSettingPicker(
            "Subtitle Edge", selection: $playbackPreferences.preferences.subtitleEdge
          ) {
            ForEach(SubtitleEdge.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-edge")
        }

        LabeledContent("Subtitle Position") {
          TarvenSettingPicker(
            "Subtitle Position", selection: $playbackPreferences.preferences.subtitlePosition
          ) {
            ForEach(SubtitlePosition.allCases) { Text($0.title).tag($0) }
          }
          .accessibilityIdentifier("playback-subtitle-position")
        }
        Text(
          "The subtitle look applies from the next title you open. Raised keeps subtitles clear of text that is part of the picture."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .tarvenSettingsDescriptionWidth()

        Divider()

        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("Remembered Track Choices")
            Text("Tarven remembers the tracks you choose, separately for each series.")
              .font(.caption)
              .foregroundStyle(.secondary)
              .tarvenSettingsDescriptionWidth()
          }
          Spacer()
          Button("Forget Track Choices") {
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
    catalogVisibilitySection
  }

  private var libraryHealthSection: some View {
    TarvenSettingsSection(
      "Library Health & Maintenance",
      symbol: "stethoscope",
      description:
        "Inspect duplicate titles, manage missing or offline files, and resolve unmatched metadata."
    ) {
      HStack {
        Spacer()
        Button("Open Library Health…") {
          showingLibraryHealth = true
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("open-library-health")
      }
    }
  }

  private var catalogVisibilitySection: some View {
    TarvenSettingsSection(
      "Offline Titles",
      symbol: "eye.slash",
      description:
        "Titles whose folder or drive can't be reached right now keep their details, favorites and progress."
    ) {
      Toggle("Hide Them on This Mac", isOn: $hideOfflineTitles)
        .accessibilityIdentifier("library-hide-offline")
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - 4. Metadata

  @ViewBuilder
  private var metadataSections: some View {
    TarvenSettingsSection(
      "Movie & TV Information",
      symbol: "sparkles.rectangle.stack",
      description:
        "Use your own TMDB API Read Access Token to download metadata and artwork. File paths are never sent."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if model.profile?.user?.role != .owner {
          Text("An owner manages the metadata provider and its credentials.")
            .font(.caption).foregroundStyle(.secondary)
          Button(metadataJobRunning ? "Enriching…" : "Enrich Shared Libraries") {
            Task { await model.enrichLibrary() }
          }
          .disabled(model.libraries.isEmpty || metadataJobRunning)
          Button("Review Queue") { showingReviewQueue = true }
        } else if model.metadataProvider?.hasToken == true {
          LabeledContent(
            "TMDB", value: model.metadataProvider?.enabled == true ? "Enabled" : "Disabled")
          if let status = model.metadataProvider {
            LabeledContent(
              "Artwork",
              value: ByteCountFormatter.string(
                fromByteCount: status.artworkBytes, countStyle: .file))
            Text(status.attribution).font(.caption2).foregroundStyle(.secondary)
          }
          HStack {
            Button(metadataJobRunning ? "Enriching…" : "Enrich Library") {
              Task { await model.enrichLibrary() }
            }
            .disabled(metadataJobRunning)
            .accessibilityIdentifier("metadata-enrich")
            Button("Review Queue") { showingReviewQueue = true }
            Button("Remove Unused Artwork") { Task { await model.pruneArtwork() } }
            Button("Remove TMDB Token…", role: .destructive) {
              guard
                TarvenConfirm.ask(
                  "Remove the TMDB Token?",
                  "New titles get no posters or descriptions until you add a token again. What's already there stays.",
                  action: "Remove Token")
              else { return }
              Task { await model.disableMetadata() }
            }
            .accessibilityIdentifier("metadata-remove-token")
          }
          if let job = model.metadataJob, let summary = job.finishedSummary {
            // A finished job says so plainly instead of leaving a full progress bar behind.
            Label(
              summary,
              systemImage: job.state == .completed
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
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("metadata-wait-status")
            }
            if let skipped = job.itemsSkipped, skipped > 0 {
              Text("\(skipped) skipped").font(.caption).foregroundStyle(.secondary)
            }
          }
        } else {
          SecureField("TMDB API Read Access Token", text: $tmdbToken)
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
    if model.canManageMedia {
      SubtitleDownloadSettingsSection()
    }
  }

  // MARK: - 5. Profiles and Devices

  private var currentProfileSection: some View {
    TarvenSettingsSection(
      "Current Profile",
      symbol: "person.crop.circle",
      description: "Change your name, picture and PIN."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        if let user = model.profile?.user {
          HStack(spacing: 14) {
            TarvenProfileAvatar(user: user, size: 44)
            VStack(alignment: .leading, spacing: 2) {
              Text(user.shownName).font(.headline)
              Text("Role: \(TarvenStateLabels.userRole(user.role))").font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if model.profile?.isViewingSession == true {
              Button("Switch Profile") { Task { await model.switchWatchingProfile() } }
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
      "Mac App Updates",
      symbol: "macwindow.badge.plus",
      description:
        "App updates come directly from GitHub. No server connection or profile PIN is needed. Your library, settings, and sign-ins remain safe."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        LabeledContent(
          "Installed Version", value: "\(updater.currentVersion) (\(updater.currentBuild))")
        LabeledContent("Status", value: updateStatusText)

        if let locationIssue = updater.installLocationIssue {
          Text(locationIssue.message)
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } else if updater.state == .downloading || updater.state == .installing {
          AppUpdateProgressBar(updater: updater)
          if updater.state == .downloading {
            Button("Cancel Download") { updater.cancelInstall() }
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
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          }
        }

        Toggle("Check for Updates Automatically", isOn: $automaticUpdateChecks)
          .accessibilityIdentifier("updates-automatic")

        Toggle("Beta Updates", isOn: $betaUpdates)
          .accessibilityIdentifier("updates-beta")
        Text(AppUpdateBetaText.explanation)
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)

        Button("Check for Updates…") {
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
    if model.canManageMedia, !model.requiresProfileSelection, let profile = model.profile {
      ServerUpdatesEditor(client: APIClient(profile: profile))
        .id(profile.sessionId)
    } else {
      TarvenSettingsSection("Server Updates", symbol: "arrow.down.circle") {
        Text("Connect to your server and unlock an administrator profile to manage its updates.")
          .foregroundStyle(.secondary)
      }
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
        "Server Connection",
        symbol: "link",
        description: "The connection endpoint this Mac uses to access Tarven."
      ) {
        VStack(alignment: .leading, spacing: 12) {
          LabeledContent("Server", value: profile.name)
          LabeledContent("Address", value: profile.baseURL.absoluteString)
          LabeledContent(
            "Fingerprint", value: FingerprintFormatter.display(profile.publicKeyFingerprint))
          if let user = profile.user {
            LabeledContent(
              model.requiresProfileSelection ? "Paired Device" : "Signed In",
              value: "\(user.username) · \(TarvenStateLabels.userRole(user.role))")
          }
          Divider()
          if model.operatingMode == .host {
            if profile.user?.role != .owner {
              LabeledContent(
                "Status", value: TarvenStateLabels.hostState(model.hostSnapshot.state))
              Button("Restart Server") { Task { await model.restartNativeHost() } }
            }
            Button("Switch to Another Server…", role: .destructive) {
              showingSwitchConfirmation = true
            }
          } else {
            if model.canRestoreLocalHosting {
              VStack(alignment: .leading, spacing: 8) {
                Text(
                  "This connection points to this Mac. Start its local server without signing out or resetting your library."
                )
                .font(.caption).foregroundStyle(.secondary)
                Button(
                  model.isRecoveringLocalHost ? "Starting Local Server…" : "Start Local Server"
                ) {
                  Task { await model.restoreLocalHosting() }
                }
                .disabled(model.isRecoveringLocalHost)
                .accessibilityIdentifier("restore-local-host")
              }
            }
            Button("Disconnect This Mac…", role: .destructive) {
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
      "Danger Zone",
      description:
        "These administrative operations are destructive and cannot be undone. They require the Server Password."
    ) {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("Reset Media Library").font(.headline)
            Text(
              "Removes all indexed titles, scan history, progress and metadata from Tarven. Media files on disk are never touched."
            )
            .font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          Button("Reset Library…", role: .destructive) {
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
    guard category != .updates else { return nil }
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
    case .setupRequired: "Setup Required"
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
    case .error: "Access Error"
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
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @AppStorage(HomeRowPreferences.orderKey) private var order = ""
  @AppStorage(HomeRowPreferences.hiddenKey) private var hidden = ""
  @AppStorage(HomeRowPreferences.continueWatchingMonthsKey) private var months = 0
  /// The rows as they are while one is dragged; saved when it is dropped.
  @State private var rows: [HomeRow] = HomeRow.allCases
  @State private var dragged: HomeRow?

  var body: some View {
    TarvenSettingsSection(
      "Customize Home",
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
              .font(.system(size: 13, weight: .medium))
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
          .clipShape(RoundedRectangle(cornerRadius: TarvenDesign.smallRadius, style: .continuous))
          .opacity(dragged == row ? 0.55 : 1)
          .onDrop(
            of: [.text],
            delegate: ReorderDropDelegate(
              target: row, items: $rows, dragged: $dragged, reduceMotion: reduceMotion,
              commit: { order = HomeRowPreferences.format(rows) })
          )
          // Keyboard and VoiceOver users move rows without dragging.
          .accessibilityElement(children: .contain)
          .accessibilityAction(named: "Move Up") {
            order = HomeRowPreferences.moving(row, by: -1, in: order)
          }
          .accessibilityAction(named: "Move Down") {
            order = HomeRowPreferences.moving(row, by: 1, in: order)
          }
        }

        Divider().padding(.vertical, 6)

        LabeledContent("Remove from Continue Watching After") {
          TarvenSettingPicker("Remove from Continue Watching After", selection: $months) {
            ForEach(HomeRowPreferences.continueWatchingMonthChoices, id: \.self) { value in
              Text(value == 0 ? "Never" : value == 1 ? "1 Month" : "\(value) Months").tag(value)
            }
          }
          .accessibilityIdentifier("home-continue-watching-months")
        }
        Text(
          "A title nobody played for this long leaves the row. Its progress stays, and it comes back when you play it."
        )
        .font(.caption).foregroundStyle(.secondary)
        .tarvenSettingsDescriptionWidth()

        HStack {
          Spacer()
          Button("Reset Home to Defaults") {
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
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @AppStorage(GeneralPreferenceKeys.sidebarVisibilityRevision) private var visibilityRevision = 0
  @State private var items: [LibraryDestination] = SidebarPreferences.loadOrder()
  @State private var dragged: LibraryDestination?

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      // The start screen is chosen once, in General › Interface & Display.
      TarvenSettingsSection(
        "Sidebar Items",
        symbol: "sidebar.left",
        description:
          "Choose which pages appear in the sidebar and in which order. Drag an item by its handle to move it, or switch it off to hide it."
      ) {
        VStack(spacing: 8) {
          ForEach(Array(items.enumerated()), id: \.element) { index, item in
            HStack(spacing: 12) {
              TarvenReorderHandle(payload: item.rawValue) { dragged = item }
                .accessibilityIdentifier("sidebar-drag-\(item.rawValue)")

              Image(systemName: item.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 24)
                .foregroundStyle(isItemVisible(item) ? Color.accentColor : Color.secondary)

              Text(item.title)
                .font(.system(size: 13, weight: .medium))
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
              RoundedRectangle(cornerRadius: TarvenDesign.smallRadius, style: .continuous)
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
            .accessibilityAction(named: "Move Up") { moveItem(from: index, to: index - 1) }
            .accessibilityAction(named: "Move Down") { moveItem(from: index, to: index + 1) }
          }

          HStack {
            Spacer()
            Button("Reset Sidebar to Defaults") {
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
    Image(systemName: "equal")
      .font(.system(size: 14, weight: .semibold))
      .foregroundStyle(.secondary)
      .frame(width: 22, height: 24)
      .contentShape(Rectangle())
      .help("Drag to Move")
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
