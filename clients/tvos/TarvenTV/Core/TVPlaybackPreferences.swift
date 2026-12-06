import Foundation

struct TVPlaybackTrackPreference: Codable, Equatable, Sendable {
  let language: String?
  let title: String

  init(language: String?, title: String) {
    self.language = language.map {
      String($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().prefix(32))
    }.flatMap { $0.isEmpty ? nil : $0 }
    self.title = String(
      title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().prefix(256))
  }
}

struct TVPlaybackTrack: Identifiable, Equatable, Sendable {
  let id: Int32
  let title: String

  var preference: TVPlaybackTrackPreference {
    var language: String?
    if let open = title.lastIndex(of: "["), let close = title[open...].firstIndex(of: "]") {
      language = String(title[title.index(after: open)..<close])
    }
    return TVPlaybackTrackPreference(language: language, title: title)
  }

  static func matching(
    _ preference: TVPlaybackTrackPreference?, in tracks: [Self]
  ) -> Self? {
    guard let preference else { return nil }
    if let exact = tracks.first(where: { $0.preference.title == preference.title }) { return exact }
    guard let language = preference.language else { return nil }
    return tracks.first(where: { $0.preference.language == language })
  }
}

/// What the player does while an episode's intro plays (Mac: IntroSkipping).
enum TVIntroSkipping: String, Codable, CaseIterable, Identifiable, Sendable {
  /// Nothing is offered; the intro plays.
  case off
  /// A Skip Intro button is offered while the intro plays.
  case button
  /// The intro is skipped without asking, once per episode.
  case automatic

  var id: String { rawValue }

  var title: String {
    switch self {
    case .off: "Don't Offer"
    case .button: "Show Skip Intro"
    case .automatic: "Skip Automatically"
    }
  }
}

struct TVPlaybackPreferences: Codable, Equatable, Sendable {
  static let supportedRates: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2]
  static let introLandingChoices: [(seconds: Double, label: String)] = [
    (0, "Right at the End"),
    (0.5, "½ Second Before"),
    (1, "1 Second Before"),
    (2, "2 Seconds Before"),
    (3, "3 Seconds Before"),
  ]
  static let introDelayChoices: [(seconds: Int, label: String)] = [
    (0, "The Intro Begins"),
    (1, "1 Second of It"),
    (2, "2 Seconds of It"),
    (3, "3 Seconds of It"),
    (5, "5 Seconds of It"),
  ]
  static func introLandingLabel(_ seconds: Double) -> String {
    introLandingChoices.first(where: { $0.seconds == seconds })?.label
      ?? "\(seconds.formatted()) Seconds Before"
  }
  static func introDelayLabel(_ seconds: Int) -> String {
    introDelayChoices.first(where: { $0.seconds == seconds })?.label
      ?? "\(seconds) Seconds of It"
  }
  static let defaultValue = Self()

  var automaticResume = true
  var automaticallyPlayNextEpisode = true
  var defaultPlaybackRate: Double = 1
  var controlsDelay: TimeInterval = 4
  var seekInterval = 10
  var preferredAudioTrack: TVPlaybackTrackPreference?
  // nil explicitly means Off, matching the default on the Mac.
  var preferredSubtitleTrack: TVPlaybackTrackPreference?
  /// A subtitle track (or Off) was chosen on this profile; until then the default language counts.
  var subtitleTrackChosen = false
  /// "original" or a language code (`TVPlaybackLanguage.choices`), until a track is chosen.
  var defaultAudioLanguage = TVPlaybackLanguage.original
  /// "off" or a language code, until a subtitle track is chosen.
  var defaultSubtitleLanguage = TVPlaybackLanguage.off
  var subtitleSize: TVSubtitleSize = .medium
  var subtitleBackground: TVSubtitleBackground = .transparent
  var subtitleColor: TVSubtitleColor = .white
  var subtitleEdge: TVSubtitleEdge = .outline
  var subtitlePosition: TVSubtitlePosition = .bottom
  /// Skip Back's own step; `seekInterval` is Skip Forward. Saved settings from before 28.11.2026
  /// start from that one step.
  var seekBackInterval = 10
  /// The time right of the timeline shows what is left instead of the length.
  var showRemainingTime = false
  /// A title that starts in these hours plays with Sleep leveling; the setting itself stays.
  var nightSoundAtHours = false
  var nightSoundFrom = 22
  var nightSoundUntil = 7
  /// Softens loud scenes and lifts quiet dialogue.
  var dialogueBoost: DialogueBoost = .off
  var volumeLeveling: VolumeLeveling = .off
  /// The original file, or the server's live conversion in a quality the connection carries.
  var streamingQuality: TVStreamingQuality = .original
  /// What the player does while an episode's intro plays.
  var introSkipping: TVIntroSkipping = .button
  /// Seconds before the intro's end where Skip Intro lands so the first line is not clipped.
  var introLandingLead: Double = 1
  /// Seconds of the intro that play before Skip Automatically jumps.
  var introSkipDelay = 0
  /// Fades the sound down before jumping past an intro and back up after.
  var softIntroSkip = true
  /// Up Next appears when the credits begin, not only in the last seconds.
  var upNextAtCredits = true
  /// After a movie or a series' last episode, the server's suggestion starts on its own.
  var playSuggestionsAutomatically = false
  /// Before a film that starts from its beginning: a made-up ad, trailers and the curtain.
  var cinemaMode = false
  var cinemaAds = true
  /// How many trailers of films nobody has watched yet, 0 to 3.
  var cinemaTrailers = 2
  /// Shows the good-night screen when the sleep timer ends instead of leaving playback right away.
  var showGoodNightOnSleepTimer = false
  /// Compatibility accessor for older code and the persisted Night Mode key.
  var nightMode: Bool {
    get { volumeLeveling != .off }
    set { volumeLeveling = newValue ? .standard : .off }
  }

  var normalized: Self {
    var value = self
    if !Self.supportedRates.contains(value.defaultPlaybackRate) { value.defaultPlaybackRate = 1 }
    value.cinemaTrailers = min(max(value.cinemaTrailers, 0), 3)
    value.controlsDelay = value.controlsDelay.isFinite ? min(max(value.controlsDelay, 1), 10) : 4
    value.seekInterval = min(max(value.seekInterval, 5), 60)
    value.seekBackInterval = min(max(value.seekBackInterval, 5), 60)
    value.nightSoundFrom = min(max(value.nightSoundFrom, 0), 23)
    value.nightSoundUntil = min(max(value.nightSoundUntil, 0), 23)
    value.introLandingLead =
      value.introLandingLead.isFinite ? min(max(value.introLandingLead, 0), 5) : 1
    value.introSkipDelay = min(max(value.introSkipDelay, 0), 10)
    value.defaultAudioLanguage = TVPlaybackLanguage.normalized(
      value.defaultAudioLanguage, fallback: TVPlaybackLanguage.original)
    value.defaultSubtitleLanguage = TVPlaybackLanguage.normalized(
      value.defaultSubtitleLanguage, fallback: TVPlaybackLanguage.off)
    value.preferredAudioTrack = value.preferredAudioTrack.map {
      TVPlaybackTrackPreference(language: $0.language, title: $0.title)
    }
    value.preferredSubtitleTrack = value.preferredSubtitleTrack.map {
      TVPlaybackTrackPreference(language: $0.language, title: $0.title)
    }
    return value
  }

  init() {}

  private enum CodingKeys: String, CodingKey {
    case automaticResume, automaticallyPlayNextEpisode, defaultPlaybackRate, controlsDelay
    case seekInterval, preferredAudioTrack, preferredSubtitleTrack, nightMode, dialogueBoost,
      volumeLeveling, streamingQuality, introSkipping, upNextAtCredits, cinemaMode, cinemaAds,
      cinemaTrailers, playSuggestionsAutomatically, showGoodNightOnSleepTimer
    case subtitleTrackChosen, defaultAudioLanguage, defaultSubtitleLanguage, subtitleSize,
      subtitleBackground
    case subtitleColor, subtitleEdge, subtitlePosition, seekBackInterval, showRemainingTime,
      nightSoundAtHours, nightSoundFrom, nightSoundUntil, introLandingLead, introSkipDelay,
      softIntroSkip
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    automaticResume = try values.decodeIfPresent(Bool.self, forKey: .automaticResume) ?? true
    automaticallyPlayNextEpisode =
      try values.decodeIfPresent(Bool.self, forKey: .automaticallyPlayNextEpisode) ?? true
    defaultPlaybackRate = try values.decodeIfPresent(Double.self, forKey: .defaultPlaybackRate) ?? 1
    controlsDelay = try values.decodeIfPresent(Double.self, forKey: .controlsDelay) ?? 4
    seekInterval = try values.decodeIfPresent(Int.self, forKey: .seekInterval) ?? 10
    preferredAudioTrack = try values.decodeIfPresent(
      TVPlaybackTrackPreference.self, forKey: .preferredAudioTrack)
    preferredSubtitleTrack = try values.decodeIfPresent(
      TVPlaybackTrackPreference.self, forKey: .preferredSubtitleTrack)
    let legacy = try values.decodeIfPresent(Bool.self, forKey: .nightMode) ?? false
    volumeLeveling =
      try values.decodeIfPresent(VolumeLeveling.self, forKey: .volumeLeveling)
      ?? (legacy ? .standard : .off)
    dialogueBoost = try values.decodeIfPresent(DialogueBoost.self, forKey: .dialogueBoost) ?? .off
    streamingQuality =
      (try? values.decodeIfPresent(TVStreamingQuality.self, forKey: .streamingQuality)) ?? .original
    introSkipping =
      (try? values.decodeIfPresent(TVIntroSkipping.self, forKey: .introSkipping)) ?? .button
    upNextAtCredits = try values.decodeIfPresent(Bool.self, forKey: .upNextAtCredits) ?? true
    cinemaMode = try values.decodeIfPresent(Bool.self, forKey: .cinemaMode) ?? false
    cinemaAds = try values.decodeIfPresent(Bool.self, forKey: .cinemaAds) ?? true
    cinemaTrailers = try values.decodeIfPresent(Int.self, forKey: .cinemaTrailers) ?? 2
    playSuggestionsAutomatically =
      try values.decodeIfPresent(Bool.self, forKey: .playSuggestionsAutomatically) ?? false
    showGoodNightOnSleepTimer =
      try values.decodeIfPresent(Bool.self, forKey: .showGoodNightOnSleepTimer) ?? false
    subtitleTrackChosen =
      try values.decodeIfPresent(Bool.self, forKey: .subtitleTrackChosen) ?? false
    defaultAudioLanguage =
      try values.decodeIfPresent(String.self, forKey: .defaultAudioLanguage)
      ?? TVPlaybackLanguage.original
    defaultSubtitleLanguage =
      try values.decodeIfPresent(String.self, forKey: .defaultSubtitleLanguage)
      ?? TVPlaybackLanguage.off
    subtitleSize =
      (try? values.decodeIfPresent(TVSubtitleSize.self, forKey: .subtitleSize)) ?? .medium
    subtitleBackground =
      (try? values.decodeIfPresent(TVSubtitleBackground.self, forKey: .subtitleBackground))
      ?? .transparent
    subtitleColor =
      (try? values.decodeIfPresent(TVSubtitleColor.self, forKey: .subtitleColor)) ?? .white
    subtitleEdge =
      (try? values.decodeIfPresent(TVSubtitleEdge.self, forKey: .subtitleEdge)) ?? .outline
    subtitlePosition =
      (try? values.decodeIfPresent(TVSubtitlePosition.self, forKey: .subtitlePosition)) ?? .bottom
    seekBackInterval =
      (try? values.decodeIfPresent(Int.self, forKey: .seekBackInterval)) ?? seekInterval
    showRemainingTime =
      (try? values.decodeIfPresent(Bool.self, forKey: .showRemainingTime)) ?? false
    nightSoundAtHours =
      (try? values.decodeIfPresent(Bool.self, forKey: .nightSoundAtHours)) ?? false
    nightSoundFrom = (try? values.decodeIfPresent(Int.self, forKey: .nightSoundFrom)) ?? 22
    nightSoundUntil = (try? values.decodeIfPresent(Int.self, forKey: .nightSoundUntil)) ?? 7
    introLandingLead = (try? values.decodeIfPresent(Double.self, forKey: .introLandingLead)) ?? 1
    introSkipDelay = (try? values.decodeIfPresent(Int.self, forKey: .introSkipDelay)) ?? 0
    softIntroSkip = (try? values.decodeIfPresent(Bool.self, forKey: .softIntroSkip)) ?? true
  }

  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(automaticResume, forKey: .automaticResume)
    try values.encode(automaticallyPlayNextEpisode, forKey: .automaticallyPlayNextEpisode)
    try values.encode(defaultPlaybackRate, forKey: .defaultPlaybackRate)
    try values.encode(controlsDelay, forKey: .controlsDelay)
    try values.encode(seekInterval, forKey: .seekInterval)
    try values.encode(preferredAudioTrack, forKey: .preferredAudioTrack)
    try values.encode(preferredSubtitleTrack, forKey: .preferredSubtitleTrack)
    try values.encode(nightMode, forKey: .nightMode)
    try values.encode(dialogueBoost, forKey: .dialogueBoost)
    try values.encode(volumeLeveling, forKey: .volumeLeveling)
    try values.encode(streamingQuality, forKey: .streamingQuality)
    try values.encode(introSkipping, forKey: .introSkipping)
    try values.encode(upNextAtCredits, forKey: .upNextAtCredits)
    try values.encode(cinemaMode, forKey: .cinemaMode)
    try values.encode(cinemaAds, forKey: .cinemaAds)
    try values.encode(cinemaTrailers, forKey: .cinemaTrailers)
    try values.encode(playSuggestionsAutomatically, forKey: .playSuggestionsAutomatically)
    try values.encode(showGoodNightOnSleepTimer, forKey: .showGoodNightOnSleepTimer)
    try values.encode(subtitleTrackChosen, forKey: .subtitleTrackChosen)
    try values.encode(defaultAudioLanguage, forKey: .defaultAudioLanguage)
    try values.encode(defaultSubtitleLanguage, forKey: .defaultSubtitleLanguage)
    try values.encode(subtitleSize, forKey: .subtitleSize)
    try values.encode(subtitleBackground, forKey: .subtitleBackground)
    try values.encode(subtitleColor, forKey: .subtitleColor)
    try values.encode(subtitleEdge, forKey: .subtitleEdge)
    try values.encode(subtitlePosition, forKey: .subtitlePosition)
    try values.encode(seekBackInterval, forKey: .seekBackInterval)
    try values.encode(showRemainingTime, forKey: .showRemainingTime)
    try values.encode(nightSoundAtHours, forKey: .nightSoundAtHours)
    try values.encode(nightSoundFrom, forKey: .nightSoundFrom)
    try values.encode(nightSoundUntil, forKey: .nightSoundUntil)
    try values.encode(introLandingLead, forKey: .introLandingLead)
    try values.encode(introSkipDelay, forKey: .introSkipDelay)
    try values.encode(softIntroSkip, forKey: .softIntroSkip)
  }

  /// Resets only the settings on Settings › Playback, keeping subtitle and intro choices intact.
  func resettingPlaybackDefaults() -> Self {
    var value = self
    let defaults = Self.defaultValue
    value.automaticResume = defaults.automaticResume
    value.automaticallyPlayNextEpisode = defaults.automaticallyPlayNextEpisode
    value.showGoodNightOnSleepTimer = defaults.showGoodNightOnSleepTimer
    value.playSuggestionsAutomatically = defaults.playSuggestionsAutomatically
    value.cinemaMode = defaults.cinemaMode
    value.cinemaAds = defaults.cinemaAds
    value.cinemaTrailers = defaults.cinemaTrailers
    value.dialogueBoost = defaults.dialogueBoost
    value.nightSoundAtHours = defaults.nightSoundAtHours
    value.nightSoundFrom = defaults.nightSoundFrom
    value.nightSoundUntil = defaults.nightSoundUntil
    value.volumeLeveling = defaults.volumeLeveling
    value.streamingQuality = defaults.streamingQuality
    value.defaultPlaybackRate = defaults.defaultPlaybackRate
    value.controlsDelay = defaults.controlsDelay
    value.seekBackInterval = defaults.seekBackInterval
    value.seekInterval = defaults.seekInterval
    value.showRemainingTime = defaults.showRemainingTime
    return value
  }

  /// Resets only the settings on Settings › Subtitles & Intros, keeping playback settings intact.
  func resettingSubtitleDefaults() -> Self {
    var value = self
    let defaults = Self.defaultValue
    value.defaultAudioLanguage = defaults.defaultAudioLanguage
    value.defaultSubtitleLanguage = defaults.defaultSubtitleLanguage
    value.subtitleSize = defaults.subtitleSize
    value.subtitleBackground = defaults.subtitleBackground
    value.subtitleColor = defaults.subtitleColor
    value.subtitleEdge = defaults.subtitleEdge
    value.subtitlePosition = defaults.subtitlePosition
    value.introSkipping = defaults.introSkipping
    value.introLandingLead = defaults.introLandingLead
    value.introSkipDelay = defaults.introSkipDelay
    value.softIntroSkip = defaults.softIntroSkip
    value.upNextAtCredits = defaults.upNextAtCredits
    return value
  }

  /// These preferences with a series' own track choices, where it has them.
  func applying(_ choice: TVSeriesTrackChoice?) -> Self {
    guard let choice else { return self }
    var value = self
    if let audio = choice.audio { value.preferredAudioTrack = audio }
    if choice.subtitleChosen {
      value.preferredSubtitleTrack = choice.subtitle
      value.subtitleTrackChosen = true
    }
    return value
  }
}

/// Audio and subtitle choices made in one series. `subtitleChosen` tells "subtitles off" apart
/// from "never chosen here".
struct TVSeriesTrackChoice: Codable, Equatable, Sendable {
  var audio: TVPlaybackTrackPreference?
  var subtitle: TVPlaybackTrackPreference?
  var subtitleChosen = false
  var updatedAt: Date
}

@MainActor
final class TVPlaybackPreferencesStore {
  static let shared = TVPlaybackPreferencesStore()
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) { self.defaults = defaults }

  func preferences(serverID: UUID, profileID: UUID) -> TVPlaybackPreferences {
    guard let data = defaults.data(forKey: key(serverID: serverID, profileID: profileID)),
      data.count <= 4_096,
      let value = try? JSONDecoder().decode(TVPlaybackPreferences.self, from: data)
    else { return .defaultValue }
    return value.normalized
  }

  @discardableResult
  func save(_ value: TVPlaybackPreferences, serverID: UUID, profileID: UUID) -> Bool {
    guard let data = try? JSONEncoder().encode(value.normalized), data.count <= 4_096 else {
      return false
    }
    let storageKey = key(serverID: serverID, profileID: profileID)
    defaults.set(data, forKey: storageKey)
    return defaults.data(forKey: storageKey) == data
  }

  /// The most recently used series are kept; older ones fall back to the profile's last choice.
  static let seriesLimit = 200

  func seriesChoice(seriesID: UUID, serverID: UUID, profileID: UUID) -> TVSeriesTrackChoice? {
    seriesChoices(serverID: serverID, profileID: profileID)[seriesID.uuidString]
  }

  func updateSeriesChoice(
    seriesID: UUID, serverID: UUID, profileID: UUID, _ change: (inout TVSeriesTrackChoice) -> Void
  ) {
    var choices = seriesChoices(serverID: serverID, profileID: profileID)
    var choice = choices[seriesID.uuidString] ?? TVSeriesTrackChoice(updatedAt: Date())
    change(&choice)
    choice.updatedAt = Date()
    choices[seriesID.uuidString] = choice
    if choices.count > Self.seriesLimit {
      for key in choices.sorted(by: { $0.value.updatedAt < $1.value.updatedAt })
        .prefix(choices.count - Self.seriesLimit).map(\.key)
      {
        choices.removeValue(forKey: key)
      }
    }
    if let data = try? JSONEncoder().encode(choices) {
      defaults.set(data, forKey: seriesKey(serverID: serverID, profileID: profileID))
    }
  }

  func forgetSeriesChoices(serverID: UUID, profileID: UUID) {
    defaults.removeObject(forKey: seriesKey(serverID: serverID, profileID: profileID))
  }

  private func seriesChoices(serverID: UUID, profileID: UUID) -> [String: TVSeriesTrackChoice] {
    defaults.data(forKey: seriesKey(serverID: serverID, profileID: profileID)).flatMap {
      try? JSONDecoder().decode([String: TVSeriesTrackChoice].self, from: $0)
    } ?? [:]
  }

  /// Set once this profile took the household's languages, so a later connection never
  /// overwrites a choice made since.
  func householdLanguagesAdopted(serverID: UUID, profileID: UUID) -> Bool {
    defaults.bool(forKey: householdKey(serverID: serverID, profileID: profileID))
  }

  func markHouseholdLanguagesAdopted(serverID: UUID, profileID: UUID) {
    defaults.set(true, forKey: householdKey(serverID: serverID, profileID: profileID))
  }

  private func key(serverID: UUID, profileID: UUID) -> String {
    "tv.playback.preferences.v1.\(serverID.uuidString).\(profileID.uuidString)"
  }

  private func householdKey(serverID: UUID, profileID: UUID) -> String {
    "tv.playback.householdLanguagesAdopted.v1.\(serverID.uuidString).\(profileID.uuidString)"
  }

  private func seriesKey(serverID: UUID, profileID: UUID) -> String {
    "tv.playback.seriesTracks.v1.\(serverID.uuidString).\(profileID.uuidString)"
  }
}

/// Which stream the player opens: the original file, or the server's adaptive HLS stream,
/// converted live in memory, in the best quality the connection carries or up to a fixed size.
enum TVStreamingQuality: String, Codable, CaseIterable, Identifiable, Sendable {
  case original
  case automatic = "auto"
  case p1080 = "1080p"
  case p720 = "720p"
  case p480 = "480p"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .original: "Original"
    case .automatic: "Automatic"
    case .p1080: "Up to 1080p"
    case .p720: "Up to 720p"
    case .p480: "Up to 480p"
    }
  }

  var maximumHeight: Int? {
    switch self {
    case .original, .automatic: nil
    case .p1080: 1080
    case .p720: 720
    case .p480: 480
    }
  }

  func effective(serverSupports: Bool) -> Self { serverSupports ? self : .original }

  /// The relay's stream itself, or its HLS master playlist below it.
  func playbackURL(for stream: URL) -> URL {
    guard self != .original else { return stream }
    return stream.appendingPathComponent("hls").appendingPathComponent("master.m3u8")
  }

  /// VLC's options: more buffer for HLS, and a fixed quality caps the size and keeps to the best below it.
  var vlcOptions: [String] {
    guard self != .original else { return [":network-caching=500"] }
    var options = [":network-caching=1500"]
    if let maximumHeight {
      options.append(":adaptive-maxheight=\(maximumHeight)")
      options.append(":adaptive-logic=highest")
    }
    return options
  }
}
