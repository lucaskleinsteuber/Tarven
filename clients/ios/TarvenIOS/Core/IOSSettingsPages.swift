import Foundation

/// The pages of the Settings tab, with the Mac's names and in the Mac's order (owner, 30.11.2026:
/// the same settings on every app where they make sense). On iPhone each is a row that opens it;
/// on iPad they form the sidebar and the chosen one shows beside it. The iPhone and iPad leave out
/// the Mac's Sidebar and Updates pages: the tab bar has no order to set, and the app is not
/// updated from here. Every page says in one line what it is for.
enum IOSSettingsPage: String, Hashable, Identifiable, CaseIterable, Sendable {
  // Yours
  case general, appearance, home, activity, playback, subtitles, downloads, profile, about
  // Server (owner and administrators)
  case server, storageLocations, maintenance, aiSubtitles, backups, move, network, power,
    profilesAndDevices, security, serverUpdates, performance, diagnostics
  // Connection
  case connection

  var id: String { rawValue }

  enum Group: String, CaseIterable, Sendable {
    case you, server, connection

    var title: String {
      switch self {
      case .you: "You"
      case .server: "Server"
      case .connection: "Connection"
      }
    }
  }

  var group: Group {
    switch self {
    case .general, .appearance, .home, .activity, .playback, .subtitles, .downloads, .profile,
      .about:
      .you
    case .connection: .connection
    default: .server
    }
  }

  var title: String {
    switch self {
    case .general: "General"
    case .appearance: "Appearance"
    case .home: "Home"
    case .activity: "Activity"
    case .playback: "Playback"
    case .subtitles: "Subtitles & intros"
    case .downloads: "Downloads"
    case .profile: "Profile"
    case .about: "About"
    case .server: "Server"
    case .storageLocations: "Storage locations"
    case .maintenance: "Library maintenance"
    case .aiSubtitles: "AI subtitles"
    case .backups: "Backups"
    case .move: "Move to a new server"
    case .network: "Network & remote access"
    case .power: "Power"
    case .profilesAndDevices: "Profiles and devices"
    case .security: "Security"
    case .serverUpdates: "Server updates"
    case .performance: "Performance"
    case .diagnostics: "Diagnostics"
    case .connection: "Connection"
    }
  }

  var systemImage: String {
    switch self {
    case .general: "gearshape"
    case .appearance: "paintpalette"
    case .home: "house"
    case .activity: "chart.bar.xaxis"
    case .playback: "play.rectangle"
    case .subtitles: "captions.bubble"
    case .downloads: "arrow.down.circle"
    case .profile: "person.crop.circle"
    case .about: "info.circle"
    case .server: "server.rack"
    case .storageLocations: "externaldrive"
    case .maintenance: "wrench.and.screwdriver"
    case .aiSubtitles: "text.bubble"
    case .backups: "clock.arrow.circlepath"
    case .move: "shippingbox"
    case .network: "network"
    case .power: "bolt"
    case .profilesAndDevices: "person.2"
    case .security: "lock.shield"
    case .serverUpdates: "arrow.down.circle.dotted"
    case .performance: "speedometer"
    case .diagnostics: "stethoscope"
    case .connection: "link"
    }
  }

  /// One line under the title that says what the page is for, as on the Mac.
  var subtitle: String {
    switch self {
    case .general: "How Tarven starts, alerts and stored artwork"
    case .appearance: "Theme, accent color, corners and app icon"
    case .home: "Which rows Home shows and in which order"
    case .activity: "Your watch history and statistics"
    case .playback: "How titles start, continue, sound and finish"
    case .subtitles: "Subtitle languages and look, skipping intros and credits"
    case .downloads: "Titles stored for watching offline"
    case .profile: "Your name, picture and PIN"
    case .about: "Version, the tour, source code and legal notes"
    case .server: "The server's state, limits and restarting it"
    case .storageLocations: "The folders Tarven reads your movies and shows from"
    case .maintenance: "Scans, movie and TV info, previews and the file watch"
    case .aiSubtitles: "Subtitles from speech and translated, and where that work runs"
    case .backups: "Automatic and encrypted backups, and restoring them"
    case .move: "Takes this server to another computer"
    case .network: "Where the server can be reached at home and from outside"
    case .power: "Sleep, turning off and waking the server"
    case .profilesAndDevices: "Who watches, what they may see, and the devices signed in"
    case .security: "New sign-ins, blocked devices and the security log"
    case .serverUpdates: "Which version the server runs, and updating it"
    case .performance: "How quickly the server answers, and its slowest queries"
    case .diagnostics: "What the server runs on, its events and a report"
    case .connection: "This server, waking it and disconnecting"
    }
  }

  /// What a profile may see. The server's own pages are the owner's, as its requests alone the
  /// server accepts there; administrators manage the library and the profiles, and can open
  /// Security to manage Face ID or Touch ID for their own profile. Power and Server Updates
  /// always show for the owner: when the server can't use them, the page says why.
  struct Visibility: Equatable, Sendable {
    var permissions: IOSAdminPermissions
    var supportsSecurity = false
    var supportsAI = false

    func shows(_ page: IOSSettingsPage) -> Bool {
      switch page {
      case .storageLocations: permissions.storage
      case .maintenance, .profilesAndDevices: permissions.administrator
      case .aiSubtitles: permissions.owner && supportsAI
      case .security: permissions.administrator && supportsSecurity
      case .server, .backups, .move, .network, .power, .serverUpdates, .performance, .diagnostics:
        permissions.owner
      default: true
      }
    }

    func pages(in group: Group) -> [IOSSettingsPage] {
      IOSSettingsPage.allCases.filter { $0.group == group && shows($0) }
    }
  }
}

/// Why a server feature can't be changed from here, in plain words.
enum IOSUnavailableReason {
  static func power(hosting: String?) -> String {
    switch hosting {
    case "macApp":
      "The Mac that hosts this server decides when it runs. Change it in Tarven on that Mac."
    case "linuxApp":
      "The Linux computer that hosts this server decides when it runs. Change it in Tarven there."
    default:
      "This server can’t sleep or turn off by itself. Power settings work when Tarven Server is installed as a Linux package or runs in the Mac or Linux app."
    }
  }

  static let updates =
    "This server is updated together with the app or package it runs in, not from here. On a Linux package use “sudo tarven update”; a server in the Mac or Linux app updates with that app."
}

/// The Server page's health in a few words, above the details.
enum IOSServerHealthText {
  static func isHealthy(_ health: IOSServerHealth, status: IOSServerStatus) -> Bool {
    let ready = (status.readiness?.components ?? []).allSatisfy {
      $0.state == "ready" || $0.state == "ok"
    }
    return ready && health.recentIssues.isEmpty && health.backup?.lastAttemptFailed != true
  }

  /// "Running for 3 days · 1.2 TB free · 2 problems this week".
  static func summary(_ health: IOSServerHealth) -> String {
    var parts = ["Running for \(IOSAdminText.uptime(health.uptimeSeconds))"]
    if let free = health.freeDiskBytes { parts.append("\(IOSAdminText.bytes(free)) free") }
    if !health.recentIssues.isEmpty {
      parts.append(
        "\(health.recentIssues.count) recent \(health.recentIssues.count == 1 ? "problem" : "problems")"
      )
    }
    if health.backup?.lastAttemptFailed == true { parts.append("last backup failed") }
    return parts.joined(separator: ", ")
  }
}
