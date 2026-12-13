import CoreText
import SwiftUI
import UIKit
import os

// Tarven's design tokens for Apple TV (DESIGN.md): one slate palette for dark and light,
// configurable theme, accent colour and corners via Settings › Appearance (no app icon choice),
// fixed Cabin mark, and the TV typography scale (nothing below 23 pt).

// MARK: - Appearance choices

enum TVThemeChoice: String, CaseIterable, Identifiable, Sendable {
  case dark
  case light
  case auto

  var id: String { rawValue }

  var title: String {
    switch self {
    case .dark: "Dark"
    case .light: "Light"
    case .auto: "Auto"
    }
  }

  var colorScheme: ColorScheme? {
    switch self {
    case .dark: .dark
    case .light: .light
    case .auto: nil
    }
  }
}

enum TVCorners: String, CaseIterable, Identifiable, Sendable {
  case square
  case sharp
  case medium
  case round

  var id: String { rawValue }

  var title: String {
    switch self {
    case .square: "Square"
    case .sharp: "Sharp"
    case .medium: "Medium"
    case .round: "Round"
    }
  }

  /// Sheets and panels.
  var panel: CGFloat {
    switch self {
    case .square: 0
    case .sharp: 4
    case .medium: 12
    case .round: 20
    }
  }

  /// Posters, stills and episode pictures.
  var artwork: CGFloat {
    switch self {
    case .square: 0
    case .sharp: 3
    case .medium: 10
    case .round: 17
    }
  }

  /// Buttons, fields and rows.
  var control: CGFloat {
    switch self {
    case .square: 0
    case .sharp: 2
    case .medium: 6
    case .round: 10
    }
  }

  private static let activeLock = OSAllocatedUnfairLock(initialState: TVCorners.medium)

  static var active: TVCorners {
    get { activeLock.withLock { $0 } }
    set { activeLock.withLock { $0 = newValue } }
  }

  /// Current active radii for views that read static `TVCorners.panel` / `.artwork` / `.control`.
  static var panel: CGFloat { active.panel }
  static var artwork: CGFloat { active.artwork }
  static var control: CGFloat { active.control }
}

struct TVAccentPreset: Identifiable, Equatable, Sendable {
  let id: String
  let name: String
  let hex: String

  static let all: [TVAccentPreset] = [
    .init(id: "fjord", name: "Fjord blue", hex: "#1F6F8B"),
    .init(id: "amber", name: "Amber", hex: "#9E5D20"),
    .init(id: "forest", name: "Forest", hex: "#44743A"),
    .init(id: "dusk", name: "Dusk", hex: "#674692"),
    .init(id: "rust", name: "Rust", hex: "#9E3427"),
    .init(id: "slate", name: "Slate", hex: "#5B6975"),
  ]

  static let defaultHex = "#1F6F8B"
}

struct TVAppearance: Equatable, Sendable {
  var theme: TVThemeChoice = .auto
  var accent: TVRGB = .fjordBlue
  var corners: TVCorners = .medium

  static let standard = TVAppearance()

  static func load(from defaults: UserDefaults = .standard) -> TVAppearance {
    let theme =
      defaults.string(forKey: TVAppearancePreferenceKeys.theme)
      .flatMap(TVThemeChoice.init(rawValue:)) ?? standard.theme
    let accent =
      defaults.string(forKey: TVAppearancePreferenceKeys.accent)
      .flatMap(TVRGB.init(hex:)) ?? standard.accent
    let corners =
      defaults.string(forKey: TVAppearancePreferenceKeys.corners)
      .flatMap(TVCorners.init(rawValue:)) ?? standard.corners
    return TVAppearance(theme: theme, accent: accent, corners: corners)
  }
}

enum TVAppearancePreferenceKeys {
  static let theme = "tarven.tv.appearance.theme"
  static let accent = "tarven.tv.appearance.accent"
  static let corners = "tarven.tv.appearance.corners"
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

  var hex: String {
    let r = Int((min(max(red, 0), 1) * 255).rounded())
    let g = Int((min(max(green, 0), 1) * 255).rounded())
    let b = Int((min(max(blue, 0), 1) * 255).rounded())
    return String(format: "#%02X%02X%02X", r, g, b)
  }

  func withAlpha(_ alpha: Double) -> TVRGB {
    TVRGB(red: red, green: green, blue: blue, alpha: alpha)
  }

  func mixed(with other: TVRGB, fraction: Double) -> TVRGB {
    let t = min(max(fraction, 0), 1)
    return TVRGB(
      red: red + (other.red - red) * t,
      green: green + (other.green - green) * t,
      blue: blue + (other.blue - blue) * t,
      alpha: alpha + (other.alpha - alpha) * t)
  }

  /// Relative luminance per WCAG 2.1.
  var relativeLuminance: Double {
    func linear(_ c: Double) -> Double {
      c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.722 * linear(blue)
  }

  func contrast(with other: TVRGB) -> Double {
    let a = relativeLuminance
    let b = other.relativeLuminance
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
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

/// Every token for one combination of light or dark, accent and contrast.
struct TVPalette: Equatable, Sendable {
  let dark: Bool
  var accentColor: TVRGB = .fjordBlue
  var increasedContrast = false

  static let minimumTextContrast = 5.0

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
    case .accent: accentColor
    case .onAccent: Self.onAccent(for: accentColor)
    case .accentText: Self.accentText(for: accentColor, dark: dark)
    case .danger: TVRGB(hex: "#B5352C")!
    case .dangerText: dark ? TVRGB(hex: "#E07A70")! : TVRGB(hex: "#B5352C")!
    case .warningText: dark ? TVRGB(hex: "#D9A441")! : TVRGB(hex: "#775A24")!
    case .scrim: TVRGB(hex: "#070F18")!
    }
  }

  func color(_ token: TVToken) -> Color { rgb(token).color }

  /// The accent as text: on dark slate mixed with white (from 40 % in 5 % steps), on light slate
  /// mixed with black (from 0 %), until it reaches 5:1 against the window.
  static func accentText(for accent: TVRGB, dark: Bool) -> TVRGB {
    let background = dark ? darkWindow : lightWindow
    let toward = dark ? TVRGB.white : TVRGB.black
    var mix = dark ? 0.40 : 0.0
    while mix < 1.0 {
      let candidate = accent.mixed(with: toward, fraction: mix)
      if candidate.contrast(with: background) >= minimumTextContrast { return candidate }
      mix = (mix * 100 + 5).rounded() / 100
    }
    return toward
  }

  /// White or black text on the accent fill, whichever contrasts more.
  static func onAccent(for accent: TVRGB) -> TVRGB {
    accent.contrast(with: .white) >= accent.contrast(with: .black) ? .white : .black
  }
}

// MARK: - Environment & ShapeStyle

private struct TVAppearanceKey: EnvironmentKey {
  static let defaultValue = TVAppearance.standard
}

extension EnvironmentValues {
  /// Settings › Appearance, injected at the app root.
  var tarvenAppearance: TVAppearance {
    get { self[TVAppearanceKey.self] }
    set { self[TVAppearanceKey.self] = newValue }
  }

  /// The tokens for the TV's light or dark appearance, accent and contrast setting.
  var tarvenPalette: TVPalette {
    TVPalette(
      dark: colorScheme == .dark, accentColor: tarvenAppearance.accent,
      increasedContrast: colorSchemeContrast == .increased)
  }

  var tarvenCorners: TVCorners { tarvenAppearance.corners }
}

/// Holds the stored appearance and publishes changes made in Settings.
@MainActor
final class TVAppearanceStore: ObservableObject {
  static let shared = TVAppearanceStore()

  @Published private(set) var appearance: TVAppearance
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let loaded = TVAppearance.load(from: defaults)
    appearance = loaded
    TVCorners.active = loaded.corners
  }

  func update(_ change: (inout TVAppearance) -> Void) {
    var next = appearance
    change(&next)
    guard next != appearance else { return }
    appearance = next
    TVCorners.active = next.corners
    defaults.set(next.theme.rawValue, forKey: TVAppearancePreferenceKeys.theme)
    defaults.set(next.accent.hex, forKey: TVAppearancePreferenceKeys.accent)
    defaults.set(next.corners.rawValue, forKey: TVAppearancePreferenceKeys.corners)
  }
}

extension View {
  /// The theme, accent, corners, body font and readable tint at the root of the TV app.
  func tarvenAppearanceRoot(_ appearance: TVAppearance) -> some View {
    preferredColorScheme(appearance.theme.colorScheme)
      .environment(\.tarvenAppearance, appearance)
      .font(TVType.body)
      .tint(TVDynamicColor.accentTextColor(for: appearance.accent))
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

  static func accentTextColor(for accent: TVRGB) -> Color {
    Color(
      uiColor: UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        return TVPalette.accentText(for: accent, dark: dark).uiColor
      })
  }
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
