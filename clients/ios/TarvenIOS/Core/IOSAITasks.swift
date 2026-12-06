import Foundation

// MARK: AI subtitles as tasks ("ai-tasks-v1"), as on the Mac

/// What a task does: subtitles written from speech, or a translation of the title's subtitles.
enum IOSAITaskKind: String, Codable, CaseIterable, Sendable {
  case speech, translate
}

/// A translation's quality: Accurate keeps names and forms of address the same, at about half the speed.
enum IOSAITaskQuality: String, Codable, CaseIterable, Sendable {
  case fast, accurate

  var title: String {
    switch self {
    case .fast: "Fast"
    case .accurate: "Accurate"
    }
  }
}

/// POST /api/v1/server/ai/tasks: a movie, an episode, a season or a whole series.
struct IOSStartAITaskRequest: Codable, Equatable, Sendable {
  let mediaId: UUID
  let kind: IOSAITaskKind
  let language: String
  var seasonNumber: Int?
  var sourceLanguage: String?
  var includeTitlesWithSubtitles: Bool
  var quality: IOSAITaskQuality
}

struct IOSAITaskSkip: Codable, Equatable, Sendable {
  let title: String
  let reason: String
}

struct IOSStartAITaskResponse: Codable, Equatable, Sendable {
  let queued: Int
  var skipped: [IOSAITaskSkip] = []
}

/// One title's AI work, as the task list shows it.
struct IOSAITaskItem: Codable, Identifiable, Equatable, Sendable {
  var id: String { "\(mediaId.uuidString)-\(kind.rawValue)" }
  let mediaId: UUID
  let title: String
  let kind: IOSAITaskKind
  let language: String
  /// waiting, working, saving, done, inSync, failed, cancelled or skipped.
  let state: String
  /// 0 to 1.
  var progress: Double = 0
  var message: String?
  /// "owner" or "playback" while it waits; nil otherwise.
  var pausedBecause: String?
  var pausedForPlayback: Bool = false

  /// Whether it still waits or works (the others only stay in the list until cleared).
  var isActive: Bool { state == "waiting" || state == "working" || state == "saving" }

  private enum CodingKeys: String, CodingKey {
    case mediaId, title, kind, language, state, progress, message, pausedBecause, pausedForPlayback
  }

  init(
    mediaId: UUID, title: String, kind: IOSAITaskKind, language: String, state: String,
    progress: Double = 0, message: String? = nil, pausedBecause: String? = nil,
    pausedForPlayback: Bool = false
  ) {
    self.mediaId = mediaId
    self.title = title
    self.kind = kind
    self.language = language
    self.state = state
    self.progress = progress
    self.message = message
    self.pausedBecause = pausedBecause
    self.pausedForPlayback = pausedForPlayback
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    mediaId = try container.decode(UUID.self, forKey: .mediaId)
    title = try container.decode(String.self, forKey: .title)
    kind = try container.decode(IOSAITaskKind.self, forKey: .kind)
    language = try container.decode(String.self, forKey: .language)
    state = try container.decode(String.self, forKey: .state)
    progress = try container.decodeIfPresent(Double.self, forKey: .progress) ?? 0
    message = try container.decodeIfPresent(String.self, forKey: .message)
    pausedBecause = try container.decodeIfPresent(String.self, forKey: .pausedBecause)
    pausedForPlayback =
      try container.decodeIfPresent(Bool.self, forKey: .pausedForPlayback) ?? false
  }
}

/// GET /api/v1/server/ai/tasks.
struct IOSAITasksResponse: Codable, Equatable, Sendable {
  var paused: Bool
  var preparing: Int = 0
  var speechWorker: String = "server"
  var translationWorker: String = "server"
  var items: [IOSAITaskItem] = []

  private enum CodingKeys: String, CodingKey {
    case paused, preparing, speechWorker, translationWorker, items
  }

  init(
    paused: Bool, preparing: Int = 0, speechWorker: String = "server",
    translationWorker: String = "server", items: [IOSAITaskItem] = []
  ) {
    self.paused = paused
    self.preparing = preparing
    self.speechWorker = speechWorker
    self.translationWorker = translationWorker
    self.items = items
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? false
    preparing = try container.decodeIfPresent(Int.self, forKey: .preparing) ?? 0
    speechWorker = try container.decodeIfPresent(String.self, forKey: .speechWorker) ?? "server"
    translationWorker =
      try container.decodeIfPresent(String.self, forKey: .translationWorker) ?? "server"
    items = try container.decodeIfPresent([IOSAITaskItem].self, forKey: .items) ?? []
  }

  /// While something is worked on the list is read every 2 seconds, so the bar moves; else every 15.
  var refreshSeconds: Int { preparing > 0 || items.contains(where: \.isActive) ? 2 : 15 }
}

/// A rule that gives new titles their subtitles by themselves (the owner's).
struct IOSAITaskRule: Codable, Equatable, Sendable {
  let kind: IOSAITaskKind
  let language: String
  var sourceLanguage: String?
  var movies: Bool
  var episodes: Bool
  var quality: IOSAITaskQuality = .fast
}

struct IOSAITaskRules: Codable, Equatable, Sendable {
  var rules: [IOSAITaskRule]
}

/// What Subtitles with AI was chosen for: a movie, an episode, a season or a whole series.
struct IOSAITaskTarget: Identifiable, Equatable, Sendable {
  var id: String { "\(mediaId.uuidString)-\(seasonNumber ?? -1)-\(kind.rawValue)" }
  let mediaId: UUID
  /// "Title" or "Title · Season 2".
  let title: String
  let seasonNumber: Int?
  let isSeries: Bool
  let kind: IOSAITaskKind

  /// A series' season gives that season its subtitles; any other title never sends a season.
  init(
    mediaId: UUID, title: String, kind: IOSMediaKind, seasonNumber: Int?, task: IOSAITaskKind
  ) {
    self.mediaId = mediaId
    let season = kind == .series ? seasonNumber : nil
    self.seasonNumber = season
    self.title = season.map { "\(title) · \($0 == 0 ? "Specials" : "Season \($0)")" } ?? title
    isSeries = kind == .series
    self.kind = task
  }

  /// Subtitles with AI is offered for movies, series and episodes.
  static func offers(_ kind: IOSMediaKind) -> Bool {
    kind == .movie || kind == .series || kind == .episode
  }
}

/// Words of the task list and the start sheet, as on the Mac.
enum IOSAITaskText {
  /// The language most people here want: this device's, if Tarven offers it, else English.
  static func preferredLanguage(_ code: String? = Locale.current.language.languageCode?.identifier)
    -> String
  {
    guard let code, IOSSubtitleLanguages.choices.contains(code) else { return "en" }
    return code
  }

  /// English into English would refuse to start: "Into" moves to the first other language.
  static func translationTarget(_ preferred: String, from source: String) -> String {
    preferred != source
      ? preferred : IOSSubtitleLanguages.choices.first { $0 != source } ?? preferred
  }

  static func canStart(
    kind: IOSAITaskKind, anySource: Bool, source: String, language: String
  ) -> Bool {
    kind != .translate || anySource || source != language
  }

  /// What the start sheet sends: a speech task has no source language and is always Fast.
  static func startRequest(
    target: IOSAITaskTarget, language: String, anySource: Bool, source: String, again: Bool,
    quality: IOSAITaskQuality
  ) -> IOSStartAITaskRequest {
    let translate = target.kind == .translate
    return IOSStartAITaskRequest(
      mediaId: target.mediaId, kind: target.kind, language: language,
      seasonNumber: target.seasonNumber, sourceLanguage: translate && !anySource ? source : nil,
      includeTitlesWithSubtitles: again, quality: translate ? quality : .fast)
  }

  /// What the sheet says once the server answered.
  static func queued(_ response: IOSStartAITaskResponse) -> String {
    if response.queued == 1 { return "Queued. Follow it in Settings › AI Subtitles." }
    if response.queued > 1 {
      return "\(response.queued) titles queued. Follow them in Settings › AI Subtitles."
    }
    var reasons: [String] = []
    for skip in response.skipped
    where !skip.reason.trimmingCharacters(in: .whitespaces).isEmpty
      && !reasons.contains(skip.reason)
    {
      reasons.append(skip.reason)
    }
    return reasons.isEmpty
      ? "Nothing was queued." : "Nothing was queued: \(reasons.prefix(2).joined(separator: " "))"
  }

  static func worker(_ value: String) -> String { value == "server" ? "This server" : value }

  /// "Speech → German" or "Translate → German".
  static func what(_ item: IOSAITaskItem) -> String {
    let language = IOSSubtitleLanguages.name(item.language)
    return item.kind == .speech ? "Speech → \(language)" : "Translate → \(language)"
  }

  /// The state word on the right of a task.
  static func state(_ item: IOSAITaskItem) -> String {
    switch item.state {
    case "waiting": item.pausedBecause != nil ? "Paused" : "Waiting"
    case "working":
      item.pausedBecause != nil
        ? "Paused" : "\(Int((min(max(item.progress, 0), 1) * 100).rounded())) %"
    case "saving": "Saving"
    case "done": "Done"
    case "inSync": "Already Fits"
    case "failed": "Failed"
    case "cancelled": "Stopped"
    case "skipped": "Left Out"
    default: item.state.capitalized
    }
  }

  /// The line under a task: why it waits, or what the server said.
  static func detail(_ item: IOSAITaskItem) -> String? {
    if item.isActive, item.pausedBecause == "owner" { return "Waits until you choose Resume." }
    if item.isActive, item.pausedBecause == "playback" || item.pausedForPlayback {
      return "Waits while someone watches."
    }
    return item.message
  }

  static func symbol(_ item: IOSAITaskItem) -> String {
    switch item.state {
    case "working", "saving": item.kind == .speech ? "waveform" : "character.book.closed"
    case "waiting": "clock"
    case "done", "inSync": "checkmark.circle.fill"
    case "failed": "exclamationmark.triangle.fill"
    case "skipped": "arrow.uturn.right.circle"
    default: "xmark.circle"
    }
  }

  /// A rule in words: "Translate English subtitles into German for new movies and episodes".
  static func rule(_ rule: IOSAITaskRule) -> String {
    let titles =
      rule.movies && rule.episodes
      ? "new movies and episodes" : rule.movies ? "new movies" : "new episodes"
    let language = IOSSubtitleLanguages.name(rule.language)
    if rule.kind == .speech {
      return "Write \(language) subtitles from speech for \(titles)"
    }
    let source = rule.sourceLanguage.map(IOSSubtitleLanguages.name) ?? "other"
    let careful = rule.quality == .accurate ? ", accurately" : ""
    return "Translate \(source) subtitles into \(language) for \(titles)\(careful)"
  }
}
