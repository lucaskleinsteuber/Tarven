import Combine
import Foundation

@MainActor final class MetadataSearchController: ObservableObject {
  @Published private(set) var candidates: [MetadataCandidateSummary] = []
  @Published private(set) var isSearching = false
  @Published private(set) var errorMessage: String?
  private var generation = UUID()

  func invalidate() {
    generation = UUID()
    candidates = []
    errorMessage = nil
    isSearching = false
  }

  func search(
    query: String,
    debounce: Duration = .milliseconds(350),
    operation: (String) async throws -> [MetadataCandidateSummary]
  ) async {
    invalidate()
    let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty else { return }
    let request = generation
    isSearching = true
    defer { if generation == request { isSearching = false } }
    do {
      try await Task.sleep(for: debounce)
      try Task.checkCancellation()
      let result = try await operation(normalized)
      try Task.checkCancellation()
      guard generation == request else { return }
      candidates = result
    } catch {
      guard generation == request, !Task.isCancelled else { return }
      if error is CancellationError { return }
      errorMessage = error.localizedDescription
    }
  }
}

struct HomeGenreRow: Identifiable, Equatable, Sendable {
  let title: String
  let items: [CatalogItemSummary]

  var id: String { title }
}

enum HomePresentationLogic {
  static func genreRows(
    from items: [CatalogItemSummary],
    limit: Int = 3
  ) -> [HomeGenreRow] {
    guard limit > 0 else { return [] }
    var grouped: [String: [CatalogItemSummary]] = [:]
    for item in items {
      for genre in Set(item.genres.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
      where !genre.isEmpty {
        grouped[genre, default: []].append(item)
      }
    }
    return grouped.keys
      .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
      .prefix(limit)
      .map { HomeGenreRow(title: $0, items: grouped[$0] ?? []) }
  }
}

enum CatalogPlaybackLogic {
  static func presentation(
    for item: CatalogItemSummary, intent: PlaybackStartIntent = .play
  ) -> PlaybackPresentation? {
    guard item.isPlayable else { return nil }
    return PlaybackPresentation(
      mediaId: item.id, title: item.title, subtitle: subtitle(for: item), startIntent: intent,
      trackScope: item.kind == .episode ? item.parentId : nil,
      artwork: artwork(for: item))
  }

  static func previousEpisodes(in detail: CatalogDetailPresentation, before mediaID: UUID)
    -> [PlaybackQueueItem]
  {
    let episodes = detail.seasons.filter { $0.number > 0 }.sorted { $0.number < $1.number }
      .flatMap { $0.episodes.sorted { $0.episodeNumber < $1.episodeNumber } }.map(\.item)
    guard let index = episodes.firstIndex(where: { $0.id == mediaID }) else { return [] }
    return episodes.prefix(index).filter(\.isPlayable).map {
      PlaybackQueueItem(
        mediaId: $0.id, title: $0.title, subtitle: subtitle(for: $0), artwork: artwork(for: $0))
    }
  }

  /// The series response is already access-filtered; never invent previous items outside it.
  static func previousEpisodes(in series: SeriesDetailResponse, before mediaID: UUID)
    -> [PlaybackQueueItem]
  {
    let episodes = series.seasons.filter { $0.number > 0 }.sorted { $0.number < $1.number }
      .flatMap { $0.episodes.sorted { $0.episodeNumber < $1.episodeNumber } }
    guard let index = episodes.firstIndex(where: { $0.id == mediaID }) else { return [] }
    return episodes.prefix(index).filter { $0.availability == .available }.map {
      PlaybackQueueItem(
        mediaId: $0.id, title: $0.title,
        subtitle: "\(series.title) · Season \($0.seasonNumber) · Episode \($0.episodeNumber)")
    }
  }

  static func artwork(for item: CatalogItemSummary) -> ArtworkSummary? {
    item.poster ?? item.backdrop
  }

  /// "Show · S4 · E3" above an episode's title on a card; nil for anything else.
  static func episodeEyebrow(for item: CatalogItemSummary) -> String? {
    guard item.kind == .episode else { return nil }
    let parts = [
      item.parentTitle,
      item.seasonNumber.map { $0 == 0 ? "Special" : "S\($0)" },
      item.episodeNumber.map { "E\($0)" },
    ].compactMap { $0 }.filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  static func subtitle(for item: CatalogItemSummary) -> String? {
    guard item.kind == .episode else { return nil }
    let parts = [
      item.parentTitle,
      item.seasonNumber.map { "Season \($0)" },
      item.episodeNumber.map { "Episode \($0)" },
    ].compactMap { $0 }.filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}

enum HomeRefreshPolicy {
  static func delay(
    until recommendationChangesAt: String,
    now: Date = Date()
  ) -> TimeInterval? {
    guard let date = ISO8601DateFormatter.flexibleDate(recommendationChangesAt) else { return nil }
    return max(date.timeIntervalSince(now), 0.25)
  }
}

/// "Ends at 21:43": when the title finishes if it plays on from `position` at `rate`.
enum PlaybackEndTime {
  static func text(
    position: Int64, duration: Int64, rate: Double, now: Date, locale: Locale = .current,
    timeZone: TimeZone = .current
  ) -> String? {
    guard duration > 0, rate > 0 else { return nil }
    let remaining = Double(max(0, duration - position)) / 1_000 / rate
    var style = Date.FormatStyle(date: .omitted, time: .shortened)
    style.locale = locale
    style.timeZone = timeZone
    return "Ends at \(now.addingTimeInterval(remaining).formatted(style))"
  }
}

/// The time right of the timeline: the title's length, or "−12:34" left (Settings › Playback).
enum PlaybackEndLabel {
  static func text(position: Int64, duration: Int64, remaining: Bool) -> String {
    guard duration > 0 else { return "0:00" }
    let milliseconds = remaining ? max(0, duration - position) : duration
    let seconds = Int(milliseconds / 1_000)
    let clock =
      seconds >= 3_600
      ? String(format: "%d:%02d:%02d", seconds / 3_600, (seconds % 3_600) / 60, seconds % 60)
      : String(format: "%d:%02d", seconds / 60, seconds % 60)
    return remaining ? "−\(clock)" : clock
  }
}

/// Night Sound at Set Hours (Settings › Playback): a title that starts in the night hours plays
/// with Sleep leveling, while the saved Volume Leveling stays as it is. A choice in the player wins.
enum NightSound {
  /// Whether `hour` lies from `from` until `until`, across midnight too; equal hours mean never.
  static func within(hour: Int, from: Int, until: Int) -> Bool {
    guard from != until else { return false }
    return from < until ? hour >= from && hour < until : hour >= from || hour < until
  }

  static func leveling(
    for preferences: PlaybackPreferences, chosenInPlayer: VolumeLeveling? = nil,
    now: Date = Date(), calendar: Calendar = .current
  ) -> VolumeLeveling {
    if let chosenInPlayer { return chosenInPlayer }
    guard preferences.nightSoundAtHours,
      within(
        hour: calendar.component(.hour, from: now), from: preferences.nightSoundFrom,
        until: preferences.nightSoundUntil)
    else { return preferences.volumeLeveling }
    return .sleep
  }

  static func isActive(
    for preferences: PlaybackPreferences, chosenInPlayer: VolumeLeveling? = nil,
    now: Date = Date(), calendar: Calendar = .current
  ) -> Bool {
    guard chosenInPlayer == nil, preferences.nightSoundAtHours else { return false }
    return within(
      hour: calendar.component(.hour, from: now), from: preferences.nightSoundFrom,
      until: preferences.nightSoundUntil)
  }
}

/// "Skip Intro" is offered while the intro plays. Times come from the server; without them
/// nothing is offered.
enum SkipIntroPolicy {
  /// The button appears a second before the intro and leaves two seconds before its end.
  static func showsButton(position: Int64, introStart: Int64, introEnd: Int64) -> Bool {
    guard introEnd > introStart else { return false }
    return position >= introStart - 1_000 && position < introEnd - 2_000
  }

  /// With "Skip intros automatically" the intro is skipped once per episode, and never after the
  /// person moved into it on their own (they want to see it). With a delay it waits that long
  /// into the intro first.
  static func skipsAutomatically(
    enabled: Bool, alreadySkipped: Bool, movedIntoIntro: Bool, buttonShown: Bool,
    position: Int64 = .max, introStart: Int64 = 0, delaySeconds: Int = 0
  ) -> Bool {
    enabled && buttonShown && !alreadySkipped && !movedIntoIntro
      && (delaySeconds <= 0 || position >= introStart + Int64(delaySeconds) * 1_000)
  }

  /// Where a skip lands: a little before the intro ends (never before it starts), so the episode
  /// doesn't begin on its very first frame.
  static func landing(introStart: Int64, introEnd: Int64, leadSeconds: Double) -> Int64 {
    let lead = Int64((max(leadSeconds, 0) * 1_000).rounded())
    return max(introStart, introEnd - lead)
  }

  /// After a skip the button stays away, also in the seconds before the intro's end it landed in.
  static func showsButtonAfterSkip(position: Int64, landing: Int64, skipped: Bool) -> Bool {
    !(skipped && position >= landing - 500)
  }
}

/// Recent searches: a profile's last five on this Mac, each once whatever its case, at least two
/// characters long. They are shown while the search field is empty and focused.
enum RecentSearches {
  static let limit = 5

  static func remembering(_ query: String, in searches: [String]) -> [String] {
    let text = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(256))
    guard text.count >= 2 else { return Array(searches.prefix(limit)) }
    let others = searches.filter { $0.compare(text, options: .caseInsensitive) != .orderedSame }
    return Array(([text] + others).prefix(limit))
  }

  static func key(userID: UUID?) -> String {
    "TarvenRecentSearches.\(userID?.uuidString ?? "profile")"
  }

  static func stored(userID: UUID?, _ defaults: UserDefaults = .standard) -> [String] {
    defaults.stringArray(forKey: key(userID: userID)) ?? []
  }

  static func remember(_ query: String, userID: UUID?, _ defaults: UserDefaults = .standard) {
    defaults.set(
      remembering(query, in: stored(userID: userID, defaults)), forKey: key(userID: userID))
  }

  static func clear(userID: UUID?, _ defaults: UserDefaults = .standard) {
    defaults.removeObject(forKey: key(userID: userID))
  }
}

/// Subtitles › Earlier or Later: half a second per step, at most 30 seconds either way, kept on
/// this Mac for each title (the newest 200).
enum SubtitleTimingNudge {
  static let step = 0.5
  static let limit = 30.0
  static let storageKey = "TarvenSubtitleTimings"

  static func moved(_ current: Double, by step: Double) -> Double {
    let value = ((current + step) * 10).rounded() / 10
    return min(limit, max(-limit, value))
  }

  /// "Subtitles 1.5 s later", "Subtitles 0.5 s earlier" or "Subtitles on time".
  static func label(_ seconds: Double) -> String {
    guard seconds != 0 else { return "Subtitles on time" }
    let amount = String(format: "%.1f", abs(seconds))
    return "Subtitles \(amount) s \(seconds > 0 ? "later" : "earlier")"
  }

  static func stored(for mediaID: UUID, _ defaults: UserDefaults = .standard) -> Double {
    (defaults.dictionary(forKey: storageKey)?[mediaID.uuidString] as? Double) ?? 0
  }

  static func store(_ seconds: Double, for mediaID: UUID, _ defaults: UserDefaults = .standard) {
    var entries = (defaults.array(forKey: storageKey + ".order") as? [String]) ?? []
    var values = (defaults.dictionary(forKey: storageKey) as? [String: Double]) ?? [:]
    entries.removeAll { $0 == mediaID.uuidString }
    values[mediaID.uuidString] = nil
    if seconds != 0 {
      entries.append(mediaID.uuidString)
      values[mediaID.uuidString] = seconds
    }
    while entries.count > 200 { values[entries.removeFirst()] = nil }
    defaults.set(entries, forKey: storageKey + ".order")
    defaults.set(values, forKey: storageKey)
  }
}

/// "Still watching?": after this many titles that started by themselves while nobody touched the
/// player, the next one waits for an answer, as in every Tarven app. A viewer who fell asleep keeps
/// their place, and the server can rest.
enum StillWatchingPolicy {
  static let after = 2
  static func due(unattendedTitles: Int) -> Bool { unattendedTitles >= after }
}

/// "Up Next" appears when the credits begin, or without a credits time in the last seconds of an
/// episode-length title, when the next episode will start on its own.
enum UpNextPolicy {
  static let lead: Int64 = 20_000

  /// A credits time is only trusted in the second half of the title and before its end.
  static func credits(_ creditsStart: Int64?, duration: Int64) -> Int64? {
    guard let creditsStart, duration > 0, creditsStart >= duration / 2,
      creditsStart < duration - 1_000
    else { return nil }
    return creditsStart
  }

  static func shows(
    position: Int64, duration: Int64, hasNext: Bool, autoplay: Bool, stopsAtEnd: Bool,
    dismissed: Bool, lead: Int64 = lead, creditsStart: Int64? = nil
  ) -> Bool {
    guard hasNext, autoplay, !stopsAtEnd, !dismissed, duration >= 300_000, position > 0 else {
      return false
    }
    if let credits = credits(creditsStart, duration: duration), position >= credits { return true }
    return duration - position <= lead
  }

  /// Whether the card shows because the credits began (rather than in the last seconds).
  static func showsForCredits(position: Int64, duration: Int64, creditsStart: Int64?) -> Bool {
    guard let credits = credits(creditsStart, duration: duration) else { return false }
    return position >= credits
  }

  /// Next Episode in the credits counts the episode as watched: while the Up Next card shows, from
  /// the credits on, or in its last tenth. Earlier, skipping on keeps the position, so the
  /// episode can be resumed.
  static func nextFinishesCurrent(
    position: Int64, duration: Int64, upNextShown: Bool, creditsStart: Int64? = nil
  ) -> Bool {
    guard duration > 0, position >= 0 else { return false }
    if let credits = credits(creditsStart, duration: duration), position >= credits { return true }
    return upNextShown || position >= duration - duration / 10
  }

  /// Seconds until the next episode starts: to the end of the title, or, when the card appeared
  /// with the credits at `creditsAnchor`, the countdown from there.
  static func seconds(
    position: Int64, duration: Int64, creditsAnchor: Int64? = nil, lead: Int64 = lead
  ) -> Int {
    let deadline = creditsAnchor.map { min(duration, $0 + lead) } ?? duration
    return Int((max(0, deadline - position) + 999) / 1_000)
  }
}

/// After a movie or a series' last episode the server suggests what to watch next: a card from
/// the credits on (or the last seconds without known credits), without a countdown, and an end
/// screen when the file ends.
enum SuggestionPolicy {
  /// Shorter titles (a short film, an extra) get no suggestions.
  static let minimumDuration: Int64 = 600_000

  /// Suggestions are asked for once the title has no next episode and is half watched.
  static func wantsSuggestions(position: Int64, duration: Int64, hasNext: Bool) -> Bool {
    !hasNext && duration >= minimumDuration && position >= duration / 2
  }

  static func showsCard(
    position: Int64, duration: Int64, hasNext: Bool, hasSuggestion: Bool, dismissed: Bool,
    creditsStart: Int64?, lead: Int64 = UpNextPolicy.lead
  ) -> Bool {
    guard !hasNext, hasSuggestion, !dismissed, duration >= minimumDuration, position > 0 else {
      return false
    }
    if let credits = UpNextPolicy.credits(creditsStart, duration: duration) {
      return position >= credits
    }
    return duration - position <= lead
  }

  /// "Next in the Toy Story Collection · 2010"
  static func caption(_ suggestion: MediaSuggestion) -> String {
    [suggestion.reason, suggestion.item.year.map(String.init)].compactMap { $0 }
      .filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

struct PlaybackUpNext: Equatable {
  let title: String
  let subtitle: String?
  let seconds: Int
  /// The card appeared with the credits: its second button keeps watching them.
  var duringCredits = false
}

/// Server warnings in plain words instead of the server's codes (Settings › Server).
enum ServerIssueText {
  static func title(for code: String) -> String {
    switch code {
    case "authentication_rejected": "A device's sign-in was refused (expired or signed out)"
    case "access_rejected": "A profile tried something it isn't allowed to"
    case "network_access_rejected": "A device outside the allowed networks was turned away"
    case "request_rate_limited", "rate_limited":
      "A device sent too many requests and was slowed down"
    case "device_pairing_rate_limited": "Too many wrong device codes; pairing was slowed down"
    case "request_rejected", "request_body_rejected":
      "The server refused a request it couldn't read"
    case "request_too_large": "A request was too large and was refused"
    case "request_failed": "A request failed on the server"
    case "playback_failing":
      "Playback kept failing on a device; the server log names the device and why"
    case "host_rejected", "host_operation_rejected":
      "The server refused an address it doesn't answer to"
    case "backup_attempt_failed": "An automatic backup failed"
    case "conversion_failed": "Converting a title while it played failed"
    case "subtitle_conversion_failed": "A subtitle couldn't be converted"
    case "media_probe_failed": "A media file couldn't be read"
    case "metadata_authentication_failed": "TMDB refused the token"
    case "metadata_job_failed", "metadata_provider_failed":
      "Looking up movie and show information failed"
    case "subtitle_account_rejected": "OpenSubtitles refused the account"
    case "passkey_failed": "A Face ID or Touch ID approval failed"
    case "server_storage_operation_failed": "Changing a storage location failed"
    case "invalid_server_data": "The server found data it couldn't read"
    case "diagnostics_history_unavailable", "session_activity_storage_unavailable":
      "The server couldn't save part of its own records"
    default:
      code.replacingOccurrences(of: "_", with: " ").prefix(1).uppercased()
        + code.replacingOccurrences(of: "_", with: " ").dropFirst()
    }
  }
}

/// A server state such as "waitingForStorage" as words: "Waiting for storage".
enum ReadableState {
  static func text(_ raw: String) -> String {
    var words: [String] = []
    var current = ""
    for character in raw.replacingOccurrences(of: "_", with: " ") {
      if character.isUppercase, !current.isEmpty {
        words.append(current)
        current = String(character).lowercased()
      } else if character == " " {
        if !current.isEmpty { words.append(current) }
        current = ""
      } else {
        current.append(character)
      }
    }
    if !current.isEmpty { words.append(current) }
    let sentence = words.joined(separator: " ").lowercased()
    return sentence.prefix(1).uppercased() + sentence.dropFirst()
  }
}
