import CoreText
import SwiftUI
import UIKit
import os

// Tarven's design tokens for Apple TV (DESIGN.md): one slate palette for dark and light that
// follows the TV's own appearance setting, fixed Fjord blue accent, fixed Medium corners, fixed
// Cabin mark, and the TV typography scale (nothing below 23 pt).

// MARK: - Fixed corners (Medium, DESIGN.md 221)

enum TVCorners {
  /// Sheets and panels.
  static let panel: CGFloat = 12
  /// Posters, stills and episode pictures.
  static let artwork: CGFloat = 10
  /// Buttons, fields and rows.
  static let control: CGFloat = 6
}

// MARK: - Colour arithmetic

/// An sRGB colour with the arithmetic the palette rules use.
struct TVRGB: Equatable, Hashable, Sendable {
  var red: Double
  var green: Double
  var blue: Double
  var alpha: Double = 1

  static let fjordBlue = TVRGB(red: 31 / 255, green: 111 / 255, blue: 139 / 255)
  static let white = TVRGB(red: 1, green: 1, blue: 1)
  static let black = TVRGB(red: 0, green: 0, blue: 0)

  init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
    self.red = red
    self.green = green
    self.blue = blue
    self.alpha = alpha
  }

  init?(hex: String) {
    var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("#") { text.removeFirst() }
    guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
    red = Double((value >> 16) & 0xFF) / 255
    green = Double((value >> 8) & 0xFF) / 255
    blue = Double(value & 0xFF) / 255
  }

  func withAlpha(_ alpha: Double) -> TVRGB {
    TVRGB(red: red, green: green, blue: blue, alpha: alpha)
  }

  var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
  var uiColor: UIColor {
    UIColor(red: red, green: green, blue: blue, alpha: alpha)
  }
}

// MARK: - Palette

enum TVToken: CaseIterable, Sendable {
  case text, textMuted, window, sidebar, field, line, hover, controlOff
  case accent, onAccent, accentText, danger, dangerText, warningText, scrim
}

/// Every token for Apple TV in light or dark mode (fixed Fjord blue accent).
struct TVPalette: Equatable, Sendable {
  let dark: Bool
  var increasedContrast = false

  static let darkWindow = TVRGB(hex: "#1C262E")!
  static let lightWindow = TVRGB(hex: "#FBFCFD")!
  /// The scrim over artwork, the same in light and dark.
  static let darkScrim = Color(.sRGB, red: 7 / 255, green: 15 / 255, blue: 24 / 255)
  /// The dark window colour, for places that are always dark (the player, the cinema).
  static let darkWindowColor = Color(.sRGB, red: 28 / 255, green: 38 / 255, blue: 46 / 255)
  /// Hero text colours over dark artwork scrim, the same in both themes (DESIGN.md › Artwork).
  static let heroText = Color(.sRGB, red: 230 / 255, green: 237 / 255, blue: 242 / 255)
  static let heroMetadata = Color(.sRGB, red: 199 / 255, green: 211 / 255, blue: 220 / 255)

  func rgb(_ token: TVToken) -> TVRGB {
    switch token {
    case .text: dark ? TVRGB(hex: "#E6EDF2")! : TVRGB(hex: "#1E2A33")!
    case .textMuted: dark ? TVRGB(hex: "#A3B3BF")! : TVRGB(hex: "#51616D")!
    case .window: dark ? Self.darkWindow : Self.lightWindow
    case .sidebar: dark ? TVRGB(hex: "#151E25")! : TVRGB(hex: "#DCE5EB")!
    case .field: dark ? TVRGB(hex: "#26333D")! : TVRGB(hex: "#EEF2F5")!
    case .line:
      (dark ? TVRGB.white : TVRGB(hex: "#1E2A33")!)
        .withAlpha(increasedContrast ? 0.24 : (dark ? 0.12 : 0.15))
    case .hover: (dark ? TVRGB.white : TVRGB(hex: "#1E2A33")!).withAlpha(0.06)
    case .controlOff: TVRGB(hex: "#7E8E9A")!
    case .accent: TVRGB.fjordBlue
    case .onAccent: TVRGB.white
    case .accentText: dark ? TVRGB(hex: "#79A9B9")! : TVRGB(hex: "#1F6F8B")!
    case .danger: TVRGB(hex: "#B5352C")!
    case .dangerText: dark ? TVRGB(hex: "#E07A70")! : TVRGB(hex: "#B5352C")!
    case .warningText: dark ? TVRGB(hex: "#D9A441")! : TVRGB(hex: "#775A24")!
    case .scrim: TVRGB(hex: "#070F18")!
    }
  }

  func color(_ token: TVToken) -> Color { rgb(token).color }
}

// MARK: - Environment & ShapeStyle

extension EnvironmentValues {
  /// The tokens for the TV's light or dark appearance and contrast setting.
  var tarvenPalette: TVPalette {
    TVPalette(dark: colorScheme == .dark, increasedContrast: colorSchemeContrast == .increased)
  }
}

/// A token as a shape style: `.foregroundStyle(.tarvenTextMuted)`, `.fill(.tarvenAccent)`.
struct TVColor: ShapeStyle {
  let token: TVToken

  func resolve(in environment: EnvironmentValues) -> Color {
    environment.tarvenPalette.color(token)
  }
}

extension ShapeStyle where Self == TVColor {
  static var tarvenText: TVColor { TVColor(token: .text) }
  static var tarvenTextMuted: TVColor { TVColor(token: .textMuted) }
  static var tarvenWindow: TVColor { TVColor(token: .window) }
  static var tarvenSidebar: TVColor { TVColor(token: .sidebar) }
  static var tarvenField: TVColor { TVColor(token: .field) }
  static var tarvenLine: TVColor { TVColor(token: .line) }
  static var tarvenHover: TVColor { TVColor(token: .hover) }
  static var tarvenControlOff: TVColor { TVColor(token: .controlOff) }
  static var tarvenAccent: TVColor { TVColor(token: .accent) }
  static var tarvenOnAccent: TVColor { TVColor(token: .onAccent) }
  static var tarvenAccentText: TVColor { TVColor(token: .accentText) }
  static var tarvenDanger: TVColor { TVColor(token: .danger) }
  static var tarvenDangerText: TVColor { TVColor(token: .dangerText) }
  static var tarvenWarningText: TVColor { TVColor(token: .warningText) }
  static var tarvenScrim: TVColor { TVColor(token: .scrim) }
}

/// Token colours that follow the TV's light or dark appearance for places needing a `Color`.
enum TVDynamicColor {
  static func uiColor(_ token: TVToken) -> UIColor {
    UIColor { traits in
      let dark = traits.userInterfaceStyle == .dark
      let contrast = traits.accessibilityContrast == .high
      return TVPalette(dark: dark, increasedContrast: contrast).rgb(token).uiColor
    }
  }

  static func color(_ token: TVToken) -> Color { Color(uiColor: uiColor(token)) }
}

// MARK: - Type

/// Schibsted Grotesk for the interface and JetBrains Mono for technical text, both shipped in the
/// app (SIL Open Font License, docs/licenses). Two weights only: regular and medium.
enum TVFonts {
  static let family = "Schibsted Grotesk"
  static let monoFamily = "JetBrains Mono"

  private static let registration = OSAllocatedUnfairLock(initialState: false)

  /// Registers the bundled fonts for this process; safe to call more than once.
  static func register(bundle: Bundle = .main) {
    registration.withLock { registered in
      guard !registered else { return }
      registered = true
      let urls =
        (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
        + (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
      for url in urls {
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
      }
    }
  }
}

/// Apple TV type scale (DESIGN.md 188): hero 76, section 38, body 29, metadata 25, nothing below 23 pt.
enum TVType {
  /// Title pages and the Home feature (76 / 80, weight 500).
  static let hero = Font.custom(TVFonts.family, fixedSize: 76).weight(.medium)
  /// Standalone page titles such as profile picker or setup (52 / 58, weight 500).
  static let pageTitle = Font.custom(TVFonts.family, fixedSize: 52).weight(.medium)
  /// Rows on Home, seasons, groups (38 / 46, weight 500).
  static let section = Font.custom(TVFonts.family, fixedSize: 38).weight(.medium)
  /// Body text, list rows, buttons (29 / 36, weight 400).
  static let body = Font.custom(TVFonts.family, fixedSize: 29)
  /// Titles of tiles and rows, button labels (29 / 36, weight 500).
  static let bodyEmphasis = Font.custom(TVFonts.family, fixedSize: 29).weight(.medium)
  /// Explanations, metadata, counts (25 / 32, weight 400).
  static let caption = Font.custom(TVFonts.family, fixedSize: 25)
  static let captionEmphasis = Font.custom(TVFonts.family, fixedSize: 25).weight(.medium)
  /// Logs, paths, codes and diagnostics (JetBrains Mono, at least 23 pt).
  static let mono = Font.custom(TVFonts.monoFamily, fixedSize: 25)

  /// A size the scale above does not name (clamped to at least 23 pt).
  static func size(_ size: CGFloat, emphasized: Bool = false) -> Font {
    let font = Font.custom(TVFonts.family, fixedSize: max(23, size))
    return emphasized ? font.weight(.medium) : font
  }

  /// Monospace at a chosen size (pairing codes, device fingerprints, clamped to at least 23 pt).
  static func mono(size: CGFloat) -> Font {
    Font.custom(TVFonts.monoFamily, fixedSize: max(23, size))
  }
}

extension Font {
  /// The Tarven TV role for a system text style.
  static func tarven(_ style: Font.TextStyle, emphasized: Bool) -> Font {
    guard emphasized else { return tarven(style) }
    switch style {
    case .largeTitle, .title, .title2, .title3: return tarven(style)
    case .headline, .body, .callout: return TVType.bodyEmphasis
    default: return TVType.captionEmphasis
    }
  }

  static func tarven(_ style: Font.TextStyle) -> Font {
    switch style {
    case .largeTitle: TVType.pageTitle
    case .title, .title2, .title3: TVType.section
    case .headline: TVType.bodyEmphasis
    case .body, .callout: TVType.body
    case .subheadline, .footnote, .caption, .caption2: TVType.caption
    @unknown default: TVType.body
    }
  }
}

// MARK: - Motion

/// Tarven's motion (DESIGN.md): short ease-out curves, no springs or overshoot.
enum TVMotion {
  static let press = Animation.easeOut(duration: 0.12)
  static let quick = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.15)
  static let standard = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18)
  static let page = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)
  static let reduced = Animation.easeOut(duration: 0.1)

  static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation {
    reduceMotion ? reduced : animation
  }
}

// MARK: - Cabin mark

/// The default Cabin mark from DESIGN.md, drawn on a 32-unit grid.
struct TVMarkShape: Shape {
  private static let cabin =
    "M16 2.5 L29 12.5 H26 V20.5 H6 V12.5 H3 Z M13.6 11.2 V18.8 L19.7 15 Z"
  private static let reflection = "M6 22.5 H26 V24.1 L19.6 27.7 L17.7 26.6 L15.7 30.5 L6 24.1 Z"

  func path(in rect: CGRect) -> Path {
    let scale = min(rect.width, rect.height) / 32
    let origin = CGPoint(x: rect.midX - 16 * scale, y: rect.midY - 16 * scale)
    return Self.parse(Self.cabin + " " + Self.reflection).applying(
      CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: scale))
  }

  private static func parse(_ source: String) -> Path {
    var path = Path()
    var tokens = source.replacingOccurrences(of: ",", with: " ")
      .split(separator: " ").map(String.init)[...]
    var current = CGPoint.zero
    var command = "M"
    func number() -> CGFloat { CGFloat(Double(tokens.popFirst() ?? "0") ?? 0) }
    while let token = tokens.first {
      if let letter = token.first, letter.isLetter, token.count >= 1 {
        command = String(letter)
        tokens.removeFirst()
        let rest = token.dropFirst()
        if !rest.isEmpty { tokens.insert(String(rest), at: tokens.startIndex) }
        if command == "Z" {
          path.closeSubpath()
          continue
        }
      }
      switch command {
      case "M":
        current = CGPoint(x: number(), y: number())
        path.move(to: current)
        command = "L"
      case "L":
        current = CGPoint(x: number(), y: number())
        path.addLine(to: current)
      case "H":
        current.x = number()
        path.addLine(to: current)
      case "V":
        current.y = number()
        path.addLine(to: current)
      default:
        tokens.removeFirst()
      }
    }
    return path
  }
}
