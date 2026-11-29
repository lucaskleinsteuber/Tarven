import Foundation

// MARK: What the server runs on ("server-hardware-v1")

/// What the server runs on, shown to the owner beside the AI models.
struct IOSServerHardware: Codable, Equatable, Sendable {
  /// "macApp", "linuxApp", "linuxServer", "docker" or "server".
  let machine: String
  let cores: Int
  let memoryBytes: Int64
  /// "metal" when the models run on an Apple graphics chip, else "cpu".
  let acceleration: String
  /// Such as "Home server · 4 cores · 8 GB · processor only".
  let summary: String
}

/// How well a model suits the server; nil on older servers.
enum IOSModelFit: String, Sendable {
  case recommended, fits, tooBig

  init?(_ text: String?) {
    guard let text, let fit = Self(rawValue: text) else { return nil }
    self = fit
  }
}

extension IOSSpeechModelChoice {
  var modelFit: IOSModelFit? { IOSModelFit(fit) }

  /// "Recommended here · About 10 minutes per episode" under a model's name.
  var fitSummary: String? {
    var parts: [String] = []
    if modelFit == .recommended { parts.append("Recommended here") }
    if modelFit == .tooBig { parts.append("Needs more memory than this server has") }
    if let estimate, !estimate.isEmpty { parts.append(estimate) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// The model the server recommends for its hardware, or nil.
  static func recommended(in models: [Self]) -> Self? {
    models.first { $0.modelFit == .recommended }
  }
}

// MARK: Where AI runs ("ai-helper-v1")

/// Where speech recognition or translation runs. iPhone, iPad and Apple TV never run models
/// themselves; a Mac or Linux PC with Tarven can do it for the server.
enum IOSAIPlace: String, Codable, CaseIterable, Identifiable, Sendable {
  case server, helper

  var id: String { rawValue }

  var label: String {
    switch self {
    case .server: "This Server"
    case .helper: "A Mac or Linux PC"
    }
  }
}

/// Settings › Server › Where AI Runs, for the owner.
struct IOSAIPlaceSettings: Codable, Equatable, Sendable {
  var speechPlace: IOSAIPlace
  var translationPlace: IOSAIPlace
  /// The one computer that does the work; nil lets any helper that is on do it.
  var helperDeviceId: UUID?
  /// If the helper hasn't been there for a day, the server does the work itself.
  var serverFallback: Bool
  var helpers: [IOSAIHelperDevice]

  var update: IOSUpdateAIPlaceRequest {
    IOSUpdateAIPlaceRequest(
      speechPlace: speechPlace, translationPlace: translationPlace,
      helperDeviceId: helperDeviceId, serverFallback: serverFallback)
  }

  /// Which computer and the fallback only matter when something runs on a helper.
  var usesHelper: Bool { speechPlace == .helper || translationPlace == .helper }

  /// The chosen computer when it is not among the helpers the server knows now.
  var missingHelper: UUID? {
    guard let helperDeviceId, !helpers.contains(where: { $0.deviceId == helperDeviceId }) else {
      return nil
    }
    return helperDeviceId
  }

  /// A fresh read from the server with this draft's unsaved choices kept; the helper list (and
  /// their online state) always comes from the server.
  func keepingChoices(over loaded: Self, saved: Self?) -> Self {
    guard let saved, update != saved.update else { return loaded }
    var kept = self
    kept.helpers = loaded.helpers
    return kept
  }
}

struct IOSUpdateAIPlaceRequest: Codable, Equatable, Sendable {
  let speechPlace: IOSAIPlace
  let translationPlace: IOSAIPlace
  let helperDeviceId: UUID?
  let serverFallback: Bool

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(speechPlace, forKey: .speechPlace)
    try container.encode(translationPlace, forKey: .translationPlace)
    // null lets any helper do the work, so it is sent rather than left out.
    try container.encode(helperDeviceId, forKey: .helperDeviceId)
    try container.encode(serverFallback, forKey: .serverFallback)
  }

  private enum CodingKeys: String, CodingKey {
    case speechPlace, translationPlace, helperDeviceId, serverFallback
  }
}

/// A Mac or Linux PC that offered to do AI work, and what it has.
struct IOSAIHelperDevice: Codable, Equatable, Identifiable, Sendable {
  let deviceId: UUID
  let name: String
  let platform: String?
  let lastSeenAt: String
  let online: Bool
  let speechModels: [String]
  let translationModels: [String]
  let acceleration: String?

  var id: UUID { deviceId }

  /// The models' names as the server lists them.
  static let modelLabels: [String: String] = [
    "base": "Base", "small": "Small", "medium": "Medium", "large-v3-turbo-q5_0": "Large Turbo",
    "qwen3.5-0.8b": "Qwen 3.5 Small", "qwen3.5-2b": "Qwen 3.5 Standard",
    "qwen3.5-4b": "Qwen 3.5 Large",
  ]

  /// "Online · Large Turbo, Qwen 3.5 Large · graphics chip" for the helper list.
  var summary: String {
    let models = (speechModels + translationModels).map { Self.modelLabels[$0] ?? $0 }
    var parts = [online ? "Online" : "Away"]
    parts.append(models.isEmpty ? "No models yet" : models.joined(separator: ", "))
    if acceleration == "metal" { parts.append("graphics chip") }
    return parts.joined(separator: " · ")
  }
}

// MARK: The household's languages ("household-languages-v1")

/// The audio and subtitles a new app starts with before it has a choice of its own.
struct IOSHouseholdLanguages: Codable, Equatable, Sendable {
  /// Two letters such as "de"; nil keeps each title's original sound.
  let audio: String?
  /// Two letters, "off", or nil for automatic.
  let subtitles: String?

  /// Settings › Playback's defaults: this app has no "automatic" subtitles, so anything but a
  /// language it offers is "off", and a language it doesn't offer keeps the original sound.
  var playbackDefaults: (audio: String, subtitles: String) {
    let audio = audio.map { $0.lowercased() }.flatMap {
      IOSPlaybackLanguage.choices.contains($0) ? $0 : nil
    }
    let subtitles = subtitles.map { $0.lowercased() }.flatMap {
      IOSPlaybackLanguage.choices.contains($0) ? $0 : nil
    }
    return (audio ?? IOSPlaybackLanguage.original, subtitles ?? IOSPlaybackLanguage.off)
  }

  /// A profile on this device that never chose languages or tracks, and never took the
  /// household's languages, takes them; any choice of its own stays.
  static func shouldAdopt(_ preferences: IOSPlaybackPreferences, alreadyAdopted: Bool) -> Bool {
    !alreadyAdopted && preferences.defaultAudioLanguage == IOSPlaybackLanguage.original
      && preferences.defaultSubtitleLanguage == IOSPlaybackLanguage.off
      && preferences.preferredAudioTrack == nil && preferences.preferredSubtitleTrack == nil
      && !preferences.subtitleTrackChosen
  }
}

extension IOSPlaybackPreferencesStore {
  /// Whether this profile on this device still starts with the household's languages.
  func takesHouseholdLanguages(serverID: UUID, profileID: UUID) -> Bool {
    IOSHouseholdLanguages.shouldAdopt(
      preferences(serverID: serverID, profileID: profileID),
      alreadyAdopted: householdLanguagesAdopted(serverID: serverID, profileID: profileID))
  }

  /// The household's languages as this profile's defaults, once; false when it keeps its own.
  @discardableResult
  func adoptHouseholdLanguages(
    _ languages: IOSHouseholdLanguages, serverID: UUID, profileID: UUID
  ) -> Bool {
    guard takesHouseholdLanguages(serverID: serverID, profileID: profileID) else { return false }
    var value = preferences(serverID: serverID, profileID: profileID)
    let chosen = languages.playbackDefaults
    value.defaultAudioLanguage = chosen.audio
    value.defaultSubtitleLanguage = chosen.subtitles
    guard save(value, serverID: serverID, profileID: profileID) else { return false }
    markHouseholdLanguagesAdopted(serverID: serverID, profileID: profileID)
    return true
  }
}
