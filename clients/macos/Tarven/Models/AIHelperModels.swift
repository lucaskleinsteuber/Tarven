import Foundation

// MARK: What the server runs on ("server-hardware-v1")

/// What the server runs on, shown to the owner beside the AI models.
struct ServerHardwareInfo: Codable, Equatable, Sendable {
  /// "macApp", "linuxApp", "linuxServer", "docker" or "server".
  let machine: String
  let cores: Int
  let memoryBytes: Int64
  /// "metal" when the models run on an Apple graphics chip, else "cpu".
  let acceleration: String
  /// Such as "Home server · 4 cores · 8 GB · processor only".
  let summary: String
}

/// How well a model suits the server ("recommended", "fits", "tooBig"); nil on older servers.
enum ModelFit: String, Sendable {
  case recommended, fits, tooBig

  init?(_ text: String?) {
    guard let text, let fit = ModelFit(rawValue: text) else { return nil }
    self = fit
  }
}

extension SpeechModelChoice {
  var modelFit: ModelFit? { ModelFit(fit) }

  /// "Large Turbo · Recommended here · About 10 minutes per episode" for the model lists.
  var fitSummary: String? {
    var parts: [String] = []
    if modelFit == .recommended { parts.append("Recommended here") }
    if modelFit == .tooBig { parts.append("Needs more memory than this server has") }
    if let estimate, !estimate.isEmpty { parts.append(estimate) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// The model the server recommends for its hardware, or nil.
  static func recommended(in models: [SpeechModelChoice]) -> SpeechModelChoice? {
    models.first { $0.modelFit == .recommended }
  }
}

// MARK: Where AI runs ("ai-helper-v1")

enum AIPlace: String, Codable, Sendable, CaseIterable {
  case server, helper

  var label: String {
    switch self {
    case .server: "This Server"
    case .helper: "A Mac or Linux PC"
    }
  }
}

/// Settings › AI Subtitles › Where AI Runs, for the owner.
struct AIPlaceSettings: Codable, Equatable, Sendable {
  var speechPlace: AIPlace
  var translationPlace: AIPlace
  /// The one computer that does the work; nil lets any helper that is on do it.
  var helperDeviceId: UUID?
  /// If the helper hasn't been there for a day, the server does the work itself.
  var serverFallback: Bool
  var helpers: [AIHelperDevice]

  var update: UpdateAIPlaceRequest {
    UpdateAIPlaceRequest(
      speechPlace: speechPlace, translationPlace: translationPlace,
      helperDeviceId: helperDeviceId, serverFallback: serverFallback)
  }
}

struct UpdateAIPlaceRequest: Codable, Equatable, Sendable {
  let speechPlace: AIPlace
  let translationPlace: AIPlace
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
struct AIHelperDevice: Codable, Equatable, Sendable, Identifiable {
  let deviceId: UUID
  let name: String
  let platform: String?
  let lastSeenAt: String
  let online: Bool
  let speechModels: [String]
  let translationModels: [String]
  let acceleration: String?

  var id: UUID { deviceId }

  /// "Online · Large Turbo, Qwen 3.5 Large · graphics chip" for the helper list.
  func summary(labels: [String: String]) -> String {
    let models = (speechModels + translationModels).map { labels[$0] ?? $0 }
    var parts = [online ? "Online" : "Away"]
    parts.append(models.isEmpty ? "No models yet" : models.joined(separator: ", "))
    if acceleration == "metal" { parts.append("graphics chip") }
    return parts.joined(separator: " · ")
  }
}

/// What this Mac tells the server while the AI Helper is on.
struct AIHelperHeartbeat: Codable, Equatable, Sendable {
  let speechModels: [String]
  let translationModels: [String]
  let accepting: Bool
  let acceleration: String
}

/// A model the helper may download: the same pinned file the server would use.
struct AIHelperModel: Codable, Equatable, Sendable, Identifiable {
  enum Kind: String, Codable, Sendable { case speech, translation }

  let kind: Kind
  let name: String
  let label: String
  let source: URL
  let bytes: Int64
  let sha256: String
  let description: String

  var id: String { "\(kind.rawValue)/\(name)" }

  /// Rejects path traversal or unexpected characters in server-supplied model names.
  static func isSafeName(_ value: String) -> Bool {
    guard !value.isEmpty, value.count <= 80, !value.hasPrefix("."), !value.contains("..") else {
      return false
    }
    return value.unicodeScalars.allSatisfy {
      ($0 >= "a" && $0 <= "z") || ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9")
        || $0 == "-" || $0 == "_" || $0 == "."
    }
  }

  var hasSafeName: Bool { Self.isSafeName(name) }

  /// The file name on this Mac, the same as the server uses.
  var fileName: String { kind == .speech ? "ggml-\(name).bin" : "\(name).gguf" }
}

/// The server's answer to a heartbeat.
struct AIHelperStatus: Codable, Equatable, Sendable {
  let chosen: Bool
  /// "speech" and/or "translation": what the owner's settings send to a helper.
  let wanted: [String]
  let catalog: [AIHelperModel]
}

/// One piece of work: "chat" (translate) or "speech" (hear the words in a stretch of sound).
struct AIHelperWork: Codable, Equatable, Sendable {
  let id: UUID
  let kind: String
  let system: String?
  let user: String?
  let language: String?
  let samples: Int?
}

struct AIHelperWord: Codable, Equatable, Sendable {
  let text: String
  let start: Double
  let end: Double
}

/// The answer to a piece of work: the reply text, the heard words, or why it failed.
struct AIHelperResult: Codable, Equatable, Sendable {
  var content: String? = nil
  var words: [AIHelperWord]? = nil
  var error: String? = nil
}

// MARK: The household's languages ("household-languages-v1")

/// The audio and subtitles a new app starts with before it has a choice of its own.
struct HouseholdLanguages: Codable, Equatable, Sendable {
  /// Two letters such as "de"; nil keeps each title's original sound.
  let audio: String?
  /// Two letters, "off", or nil for automatic.
  let subtitles: String?

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(audio, forKey: .audio)
    try container.encode(subtitles, forKey: .subtitles)
  }

  private enum CodingKeys: String, CodingKey { case audio, subtitles }

  /// Settings › Playback's defaults from the household's languages: the Mac has no
  /// "automatic" subtitles, so anything but a known language is "off", and a language it
  /// doesn't offer keeps the original sound (as the browser app does).
  var playbackDefaults: (audio: String, subtitles: String) {
    let audio = audio.map { $0.lowercased() }.flatMap {
      PlaybackLanguage.choices.contains($0) ? $0 : nil
    }
    let subtitles = subtitles.map { $0.lowercased() }.flatMap {
      PlaybackLanguage.choices.contains($0) ? $0 : nil
    }
    return (audio ?? "original", subtitles ?? "off")
  }

  /// A Mac still on the plain defaults (original sound, no subtitles) that never took the
  /// household's languages takes them; any choice of its own stays.
  static func shouldAdopt(audio: String, subtitles: String, alreadyAdopted: Bool) -> Bool {
    !alreadyAdopted && audio == "original" && subtitles == "off"
  }

  /// The household's languages from this Mac's choices: "original" is none, "off" stays "off".
  static func from(audio: String, subtitles: String) -> HouseholdLanguages {
    HouseholdLanguages(
      audio: PlaybackLanguage.choices.contains(audio) ? audio : nil,
      subtitles: subtitles == "off" || PlaybackLanguage.choices.contains(subtitles)
        ? subtitles : nil)
  }
}
