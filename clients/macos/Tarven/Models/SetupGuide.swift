import Combine
import Foundation

/// Who will watch, answered in the setup assistant.
enum SetupAudience: String, Sendable {
  case justMe
  case severalPeople
}

/// Which other devices will watch, answered in the setup assistant. The last page explains how to
/// connect each one.
struct SetupDevices: OptionSet, Sendable, Hashable {
  let rawValue: Int
  static let appleTV = SetupDevices(rawValue: 1)
  static let phoneOrTablet = SetupDevices(rawValue: 2)
  static let computer = SetupDevices(rawValue: 4)
  static let webBrowser = SetupDevices(rawValue: 8)

  static let ordered: [(device: SetupDevices, label: String)] = [
    (.appleTV, "Apple TV"),
    (.phoneOrTablet, "iPhone or iPad"),
    (.computer, "Another Computer"),
    (.webBrowser, "Web Browser"),
  ]
}

/// A step of the guided setup, shown in the step bar above each setup screen.
enum SetupStep: String, Sendable, CaseIterable {
  case choose, secure, pin, media, power, languages, ai, people, connect, profile, done

  var title: String {
    switch self {
    case .choose: "Choose"
    case .secure: "Secure"
    case .pin: "Your PIN"
    case .media: "Your Media"
    case .power: "Power"
    case .languages: "Languages"
    case .ai: "AI Subtitles"
    case .people: "People"
    case .connect: "Connect"
    case .profile: "Profile"
    case .done: "Done"
    }
  }
}

/// The setup assistant's state: whether the introduction was seen, whether the guided setup is
/// running, the answers to its questions, and whether the library tour is still to come. Kept in
/// the app's preferences so a restart continues where it stopped. A Mac that was already set up
/// never sees the assistant.
@MainActor
final class SetupGuide: ObservableObject {
  static let introSeenKey = "TarvenSetupGuide.introSeen"
  static let guidingKey = "TarvenSetupGuide.guiding"
  static let audienceKey = "TarvenSetupGuide.audience"
  static let devicesKey = "TarvenSetupGuide.devices"
  static let tourPendingKey = "TarvenSetupGuide.tourPending"
  static let hostExtrasDoneKey = "TarvenSetupGuide.hostExtrasDone"

  private let defaults: UserDefaults

  @Published private(set) var introSeen: Bool
  @Published private(set) var isGuiding: Bool
  @Published private(set) var tourPending: Bool
  /// Power, Languages and AI Subtitles were answered or skipped while this Mac's server was set up.
  @Published private(set) var hostExtrasDone: Bool
  @Published var audience: SetupAudience {
    didSet { defaults.set(audience.rawValue, forKey: Self.audienceKey) }
  }
  @Published var devices: SetupDevices {
    didSet { defaults.set(devices.rawValue, forKey: Self.devicesKey) }
  }

  init(defaults: UserDefaults = .standard, alreadySetUp: Bool) {
    self.defaults = defaults
    if alreadySetUp, defaults.object(forKey: Self.introSeenKey) == nil {
      defaults.set(true, forKey: Self.introSeenKey)
    }
    introSeen = defaults.bool(forKey: Self.introSeenKey)
    isGuiding = defaults.bool(forKey: Self.guidingKey)
    tourPending = defaults.bool(forKey: Self.tourPendingKey)
    hostExtrasDone = defaults.bool(forKey: Self.hostExtrasDoneKey)
    audience =
      defaults.string(forKey: Self.audienceKey).flatMap(SetupAudience.init(rawValue:)) ?? .justMe
    devices = SetupDevices(rawValue: defaults.integer(forKey: Self.devicesKey))
  }

  /// "I Know Tarven": the plain welcome choice follows, without guidance or tour.
  func skipIntroduction() {
    markIntroSeen()
  }

  /// The introduction's answers are in; the real setup screens follow under the step bar.
  func start() {
    markIntroSeen()
    isGuiding = true
    defaults.set(true, forKey: Self.guidingKey)
  }

  /// "Skip Assistant": the setup screens stay, the guidance and the tour go.
  func skip() {
    markIntroSeen()
    isGuiding = false
    defaults.set(false, forKey: Self.guidingKey)
  }

  /// The short steps after Your Media on a Mac that hosts the server are done or skipped.
  func finishHostExtras() {
    hostExtrasDone = true
    defaults.set(true, forKey: Self.hostExtrasDoneKey)
  }

  /// Whether the Power, Languages and AI Subtitles steps show now: while guiding the setup of
  /// this Mac's own server, for its owner, once its media step is behind.
  func showsHostExtras(hosting: Bool, isOwner: Bool) -> Bool {
    isGuiding && hosting && isOwner && !hostExtrasDone
  }

  /// "Start Watching" on the last page: the guidance ends and the library tour follows.
  func finish() {
    isGuiding = false
    defaults.set(false, forKey: Self.guidingKey)
    requestTour()
  }

  /// Settings › About › Show Tour.
  func requestTour() {
    tourPending = true
    defaults.set(true, forKey: Self.tourPendingKey)
  }

  func tourShown() {
    tourPending = false
    defaults.set(false, forKey: Self.tourPendingKey)
  }

  /// The guided steps for where the server runs: this Mac hosts it, or it connects to another.
  func steps(hosting: Bool) -> [SetupStep] {
    if hosting {
      return audience == .severalPeople
        ? [.choose, .secure, .pin, .media, .power, .languages, .ai, .people, .done]
        : [.choose, .secure, .pin, .media, .power, .languages, .ai, .done]
    }
    return [.choose, .connect, .profile, .done]
  }

  /// The UI fixture of the assistant always starts at its first page.
  func resetForFixture() {
    introSeen = false
    isGuiding = false
    tourPending = false
    hostExtrasDone = false
    for key in [Self.introSeenKey, Self.guidingKey, Self.tourPendingKey, Self.hostExtrasDoneKey] {
      defaults.removeObject(forKey: key)
    }
  }

  private func markIntroSeen() {
    introSeen = true
    defaults.set(true, forKey: Self.introSeenKey)
  }
}

/// The first page's state while Tarven looks for servers in the network: still looking, found
/// one or more, or none yet (the search keeps running and a found server still appears).
enum SetupWelcomeState: Equatable, Sendable {
  case searching
  case found([DiscoveredServer])
  case none

  /// How long the first page says it is looking before it offers both choices plainly.
  static let searchSeconds: TimeInterval = 4

  static func resolve(servers: [DiscoveredServer], searchedFor seconds: TimeInterval)
    -> SetupWelcomeState
  {
    if !servers.isEmpty { return .found(servers) }
    return seconds < searchSeconds ? .searching : .none
  }

  /// "Tarven found Living Room in your network", or how many it found.
  var headline: String {
    switch self {
    case .found(let servers) where servers.count == 1:
      "Tarven found \(servers[0].name) in your network"
    case .found(let servers):
      "Tarven found \(servers.count) servers in your network"
    case .searching, .none:
      "Welcome to Tarven"
    }
  }

  var detail: String {
    switch self {
    case .found(let servers) where servers.count == 1:
      "Connect this Mac to it to watch your movies and shows here."
    case .found:
      "Choose the one with your movies and shows."
    case .searching:
      "Looking for a Tarven server in your network…"
    case .none:
      "Connect to the server you already have, or make this Mac your server."
    }
  }
}
