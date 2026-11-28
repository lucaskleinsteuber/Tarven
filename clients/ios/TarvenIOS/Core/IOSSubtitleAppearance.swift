import Foundation

/// How large subtitles are (Settings › Playback), as on the Mac, in Linux and in the browser.
enum IOSSubtitleSize: String, Codable, CaseIterable, Identifiable, Sendable {
  case small, medium, large, extraLarge

  var id: String { rawValue }
  var title: String {
    switch self {
    case .small: "Small"
    case .medium: "Medium"
    case .large: "Large"
    case .extraLarge: "Extra Large"
    }
  }
  /// VLC's text scale in percent.
  var textScale: Int {
    switch self {
    case .small: 70
    case .medium: 100
    case .large: 140
    case .extraLarge: 180
    }
  }
}

/// What is behind the subtitles (Settings › Playback).
enum IOSSubtitleBackground: String, Codable, CaseIterable, Identifiable, Sendable {
  case transparent, semiTransparent, solid

  var id: String { rawValue }
  var title: String {
    switch self {
    case .transparent: "Transparent"
    case .semiTransparent: "Semi-Transparent"
    case .solid: "Solid Black"
    }
  }
  /// VLC's background opacity, 0…255, behind black.
  var opacity: Int {
    switch self {
    case .transparent: 0
    case .semiTransparent: 140
    case .solid: 255
    }
  }
}

/// VLC draws subtitles into the picture, so their look is an option of the player, which is made
/// for every title: a change applies from the next title. Medium on a transparent background is
/// VLC's own look and adds nothing.
enum IOSSubtitleAppearance {
  static func vlcOptions(
    size: IOSSubtitleSize, background: IOSSubtitleBackground, color: IOSSubtitleColor = .white,
    edge: IOSSubtitleEdge = .outline, position: IOSSubtitlePosition = .bottom
  ) -> [String] {
    var options: [String] = []
    if size != .medium || background != .transparent {
      options += [
        "--sub-text-scale=\(size.textScale)",
        "--freetype-background-opacity=\(background.opacity)",
        "--freetype-background-color=0",
      ]
    }
    if color != .white { options.append("--freetype-color=\(color.rgb)") }
    switch edge {
    case .outline: break
    case .shadow:
      options += [
        "--freetype-outline-thickness=0", "--freetype-shadow-opacity=255",
        "--freetype-shadow-distance=0.08",
      ]
    case .none: options += ["--freetype-outline-thickness=0", "--freetype-shadow-opacity=0"]
    }
    if position == .raised { options.append("--sub-margin=110") }
    return options
  }
}

/// The color of the subtitle text (Settings › Playback), as in every Tarven app.
enum IOSSubtitleColor: String, Codable, CaseIterable, Identifiable, Sendable {
  case white, yellow

  var id: String { rawValue }
  var title: String { self == .white ? "White" : "Yellow" }
  /// VLC's text color as 0xRRGGBB.
  var rgb: Int { self == .white ? 0xFFFFFF : 0xFFE34D }
}

/// What sets the letters apart from the picture: VLC's outline, a drop shadow, or nothing.
enum IOSSubtitleEdge: String, Codable, CaseIterable, Identifiable, Sendable {
  case outline, shadow, none

  var id: String { rawValue }
  var title: String {
    switch self {
    case .outline: "Outline"
    case .shadow: "Drop Shadow"
    case .none: "None"
    }
  }
}

/// Raised subtitles sit higher, clear of text that is part of the picture.
enum IOSSubtitlePosition: String, Codable, CaseIterable, Identifiable, Sendable {
  case bottom, raised

  var id: String { rawValue }
  var title: String { self == .bottom ? "Bottom" : "Raised" }
}

/// The default languages of Settings › Playback, matched against VLC's "[eng]" track tags. They
/// apply until a track is chosen for a series or anywhere on this profile, as on the Mac.
enum IOSPlaybackLanguage {
  static let choices = [
    "en", "de", "fr", "es", "it", "nl", "pt", "pl", "sv", "da", "no", "fi", "tr", "ru", "ja", "ko",
    "zh", "ar",
  ]
  static let original = "original"
  static let off = "off"
  private static let aliases: [String: Set<String>] = [
    "en": ["en", "eng"], "de": ["de", "deu", "ger"], "fr": ["fr", "fra", "fre"],
    "es": ["es", "spa"], "it": ["it", "ita"], "ja": ["ja", "jpn"], "nl": ["nl", "nld", "dut"],
    "pt": ["pt", "por"], "pl": ["pl", "pol"], "sv": ["sv", "swe"], "da": ["da", "dan"],
    "no": ["no", "nor", "nb", "nob", "nn", "nno"], "fi": ["fi", "fin"], "tr": ["tr", "tur"],
    "ru": ["ru", "rus"], "ko": ["ko", "kor"], "zh": ["zh", "zho", "chi"], "ar": ["ar", "ara"],
  ]
  private static let names: [String: String] = [
    "en": "English", "de": "German", "fr": "French", "es": "Spanish", "it": "Italian",
    "nl": "Dutch", "pt": "Portuguese", "pl": "Polish", "sv": "Swedish", "da": "Danish",
    "no": "Norwegian", "fi": "Finnish", "tr": "Turkish", "ru": "Russian", "ja": "Japanese",
    "ko": "Korean", "zh": "Chinese", "ar": "Arabic",
  ]

  static func title(_ language: String) -> String {
    if language == off { return "Off" }
    return names[language] ?? "Original"
  }

  static func normalized(_ value: String, fallback: String) -> String {
    choices.contains(value) ? value : fallback
  }

  static func matches(_ code: String?, _ language: String) -> Bool {
    guard let code = code?.split(whereSeparator: { $0 == "-" || $0 == "_" }).first else {
      return false
    }
    return aliases[language, default: [language]].contains(code.lowercased())
  }

  /// The first track in that language, avoiding forced subtitles, or nil for "original", "off"
  /// or no match.
  static func track(in tracks: [IOSPlaybackTrack], for language: String) -> IOSPlaybackTrack? {
    guard choices.contains(language) else { return nil }
    let matching = tracks.filter { matches($0.preference.language, language) }
    return matching.first { !$0.title.localizedCaseInsensitiveContains("forced") }
      ?? matching.first
  }
}

/// Which tracks a title opens with: a remembered choice (the series' own first), else the default
/// language of Settings › Playback.
enum IOSTrackSelection: Equatable, Sendable {
  /// Keep waiting: the remembered track may still appear in a later parse update.
  case wait
  /// Leave the file's own choice.
  case keep
  case track(Int32)
  /// Subtitles off.
  case off

  static func audio(_ preferences: IOSPlaybackPreferences, tracks: [IOSPlaybackTrack]) -> Self {
    if let preferred = preferences.preferredAudioTrack {
      return IOSPlaybackTrack.matching(preferred, in: tracks).map { .track($0.id) } ?? .wait
    }
    return IOSPlaybackLanguage.track(in: tracks, for: preferences.defaultAudioLanguage)
      .map { .track($0.id) } ?? .keep
  }

  static func subtitle(_ preferences: IOSPlaybackPreferences, tracks: [IOSPlaybackTrack]) -> Self {
    if preferences.subtitleTrackChosen || preferences.preferredSubtitleTrack != nil {
      guard let preferred = preferences.preferredSubtitleTrack else { return .off }
      return IOSPlaybackTrack.matching(preferred, in: tracks).map { .track($0.id) } ?? .wait
    }
    return IOSPlaybackLanguage.track(in: tracks, for: preferences.defaultSubtitleLanguage)
      .map { .track($0.id) } ?? .off
  }
}
