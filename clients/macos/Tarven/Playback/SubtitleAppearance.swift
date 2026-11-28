import Foundation

/// How large subtitles are (Settings › Playback), as in the browser and the Linux app.
enum SubtitleSize: String, Codable, CaseIterable, Identifiable, Sendable {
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

/// What is behind the subtitles (Settings › Playback), as in the browser and the Linux app.
enum SubtitleBackground: String, Codable, CaseIterable, Identifiable, Sendable {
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

/// The color of the subtitle text (Settings › Playback), as in every Tarven app.
enum SubtitleColor: String, Codable, CaseIterable, Identifiable, Sendable {
  case white, yellow

  var id: String { rawValue }
  var title: String { self == .white ? "White" : "Yellow" }
  /// VLC's text color as 0xRRGGBB.
  var rgb: Int { self == .white ? 0xFFFFFF : 0xFFE34D }
}

/// What sets the letters apart from the picture: VLC's outline, a drop shadow, or nothing.
enum SubtitleEdge: String, Codable, CaseIterable, Identifiable, Sendable {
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
enum SubtitlePosition: String, Codable, CaseIterable, Identifiable, Sendable {
  case bottom, raised

  var id: String { rawValue }
  var title: String { self == .bottom ? "Bottom" : "Raised" }
}

/// VLC draws subtitles into the picture, so their look is an option of the player, which is made
/// for every title: a change applies from the next title. The defaults are VLC's own look and add
/// nothing.
enum SubtitleAppearance {
  static func vlcOptions(
    size: SubtitleSize, background: SubtitleBackground, color: SubtitleColor = .white,
    edge: SubtitleEdge = .outline, position: SubtitlePosition = .bottom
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
