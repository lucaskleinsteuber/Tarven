import CoreText
import SwiftUI
import UIKit
import os

// Tarven's design tokens for iPhone and iPad (DESIGN.md): one slate palette for dark and light,
// one accent that the person may choose, corner radii by role, Dynamic Type scales for the
// bundled interface fonts, and motion curves. Views read colours through the `IOSColor` shape
// style, which resolves against the environment, so a change of theme, accent or contrast reaches
// every view at once.

// MARK: - Choices kept in Settings › Appearance

enum IOSThemeChoice: String, CaseIterable, Identifiable, Sendable {
  case dark, light, auto
  var id: String { rawValue }
  var title: String {
    switch self {
    case .dark: "Dark"
    case .light: "Light"
    case .auto: "Auto"
    }
  }
  /// The scheme SwiftUI is asked for; `nil` follows the device's own light or dark setting.
  var colorScheme: ColorScheme? {
    switch self {
    case .dark: .dark
    case .light: .light
    case .auto: nil
    }
  }
}

enum IOSCorners: String, CaseIterable, Identifiable, Sendable {
  case square, sharp, medium, round
  var id: String { rawValue }
  var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

  /// Windows, sheets, panels and popovers.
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
  /// Buttons, fields, rows, segmented controls and small pictures.
  var control: CGFloat {
    switch self {
    case .square: 0
    case .sharp: 2
    case .medium: 6
    case .round: 10
    }
  }
}

enum IOSMarkChoice: String, CaseIterable, Identifiable, Sendable {
  case cabin, litWindow, pier
  var id: String { rawValue }
  var title: String {
    switch self {
    case .cabin: "Cabin"
    case .litWindow: "Lit window"
    case .pier: "Pier"
    }
  }
  /// Alternate app icon name passed to `UIApplication.setAlternateIconName`; `nil` is the primary Cabin icon.
  var alternateIconName: String? {
    switch self {
    case .cabin: nil
    case .litWindow: "TarvenAppIconLitWindow"
    case .pier: "TarvenAppIconPier"
    }
  }
}

struct IOSAccentPreset: Identifiable, Sendable, Equatable {
  let name: String
  let hex: String
  var id: String { hex }

  static let fjordBlue = IOSAccentPreset(name: "Fjord blue", hex: "#1F6F8B")
  static let all: [IOSAccentPreset] = [
    fjordBlue,
    IOSAccentPreset(name: "Cloudberry", hex: "#AF5D0E"),
    IOSAccentPreset(name: "Moss", hex: "#4F7A3A"),
    IOSAccentPreset(name: "Heather", hex: "#7A4F9E"),
    IOSAccentPreset(name: "Cabin red", hex: "#B5352C"),
    IOSAccentPreset(name: "Slate", hex: "#566673"),
  ]
}

enum IOSAppearancePreferenceKeys {
  static let theme = "appearance.theme"
  static let accent = "appearance.accent"
  static let corners = "appearance.corners"
  static let mark = "appearance.appIcon"
}

/// What Settings › Appearance stores on this device.
struct IOSAppearance: Equatable, Sendable {
  var theme: IOSThemeChoice = .dark
  var accent: IOSRGB = IOSRGB(hex: IOSAccentPreset.fjordBlue.hex) ?? .fjordBlue
  var corners: IOSCorners = .medium
  var mark: IOSMarkChoice = .cabin

  static let standard = IOSAppearance()

  static func load(from defaults: UserDefaults = .standard) -> IOSAppearance {
    var appearance = IOSAppearance()
    if let raw = defaults.string(forKey: IOSAppearancePreferenceKeys.theme),
      let theme = IOSThemeChoice(rawValue: raw)
    {
      appearance.theme = theme
    }
    if let raw = defaults.string(forKey: IOSAppearancePreferenceKeys.accent),
      let accent = IOSRGB(hex: raw)
    {
      appearance.accent = accent
    }
    if let raw = defaults.string(forKey: IOSAppearancePreferenceKeys.corners),
      let corners = IOSCorners(rawValue: raw)
    {
      appearance.corners = corners
    }
    if let raw = defaults.string(forKey: IOSAppearancePreferenceKeys.mark),
      let mark = IOSMarkChoice(rawValue: raw)
    {
      appearance.mark = mark
    }
    return appearance
  }
}

// MARK: - Colour arithmetic

/// An sRGB colour with the arithmetic the accent rules need (WCAG contrast and mixing).
struct IOSRGB: Equatable, Hashable, Sendable {
  var red: Double
  var green: Double
  var blue: Double
  var alpha: Double = 1

  static let fjordBlue = IOSRGB(red: 31 / 255, green: 111 / 255, blue: 139 / 255)
  static let white = IOSRGB(red: 1, green: 1, blue: 1)
  static let black = IOSRGB(red: 0, green: 0, blue: 0)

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

  init?(uiColor: UIColor) {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    guard uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    red = min(max(Double(r), 0), 1)
    green = min(max(Double(g), 0), 1)
    blue = min(max(Double(b), 0), 1)
    alpha = min(max(Double(a), 0), 1)
  }

  var hex: String {
    let parts = [red, green, blue].map { Int(($0 * 255).rounded()) }
    return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
  }

  func withAlpha(_ alpha: Double) -> IOSRGB {
    IOSRGB(red: red, green: green, blue: blue, alpha: alpha)
  }

  /// `amount` of `other` mixed into this colour (0 keeps it, 1 gives `other`).
  func mixed(with other: IOSRGB, amount: Double) -> IOSRGB {
    func channel(_ a: Double, _ b: Double) -> Double {
      ((a + (b - a) * amount) * 255).rounded() / 255
    }
    return IOSRGB(
      red: channel(red, other.red), green: channel(green, other.green),
      blue: channel(blue, other.blue))
  }

  var relativeLuminance: Double {
    func linear(_ c: Double) -> Double {
      c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }

  func contrast(with other: IOSRGB) -> Double {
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

enum IOSToken: CaseIterable, Sendable {
  case text, textMuted, window, sidebar, field, line, hover, controlOff
  case accent, onAccent, accentText, danger, dangerText, warningText, scrim
}

/// Every token for one combination of light or dark, accent and contrast.
struct IOSPalette: Equatable, Sendable {
  let dark: Bool
  let accentColor: IOSRGB
  var increasedContrast = false

  static let minimumTextContrast = 5.0

  static let darkWindow = IOSRGB(hex: "#1C262E")!
  /// The scrim over artwork, the same in light and dark.
  static let darkScrim = Color(.sRGB, red: 7 / 255, green: 15 / 255, blue: 24 / 255)
  /// The dark window colour, for places that are always dark (the player, the cinema).
  static let darkWindowColor = Color(.sRGB, red: 28 / 255, green: 38 / 255, blue: 46 / 255)
  /// Hero text colours over dark artwork scrim, the same in both themes (DESIGN.md › Artwork).
  static let heroText = Color(.sRGB, red: 230 / 255, green: 237 / 255, blue: 242 / 255)
  static let heroMetadata = Color(.sRGB, red: 199 / 255, green: 211 / 255, blue: 220 / 255)
  static let lightWindow = IOSRGB(hex: "#FBFCFD")!

  func rgb(_ token: IOSToken) -> IOSRGB {
    switch token {
    case .text: dark ? IOSRGB(hex: "#E6EDF2")! : IOSRGB(hex: "#1E2A33")!
    case .textMuted: dark ? IOSRGB(hex: "#A3B3BF")! : IOSRGB(hex: "#51616D")!
    case .window: dark ? Self.darkWindow : Self.lightWindow
    case .sidebar: dark ? IOSRGB(hex: "#151E25")! : IOSRGB(hex: "#DCE5EB")!
    case .field: dark ? IOSRGB(hex: "#26333D")! : IOSRGB(hex: "#EEF2F5")!
    case .line:
      (dark ? IOSRGB.white : IOSRGB(hex: "#1E2A33")!)
        .withAlpha(increasedContrast ? 0.24 : (dark ? 0.12 : 0.15))
    case .hover: (dark ? IOSRGB.white : IOSRGB(hex: "#1E2A33")!).withAlpha(0.06)
    case .controlOff: IOSRGB(hex: "#7E8E9A")!
    case .accent: accentColor
    case .onAccent: Self.onAccent(for: accentColor)
    case .accentText: Self.accentText(for: accentColor, dark: dark)
    case .danger: IOSRGB(hex: "#B5352C")!
    case .dangerText: dark ? IOSRGB(hex: "#E07A70")! : IOSRGB(hex: "#B5352C")!
    case .warningText: dark ? IOSRGB(hex: "#D9A441")! : IOSRGB(hex: "#775A24")!
    case .scrim: IOSRGB(hex: "#070F18")!
    }
  }

  func color(_ token: IOSToken) -> Color { rgb(token).color }

  /// The accent as text: on dark slate mixed with white (from 40 % in 5 % steps), on light slate
  /// mixed with black (from 0 %), until it reaches 5:1 against the window.
  static func accentText(for accent: IOSRGB, dark: Bool) -> IOSRGB {
    let window = dark ? darkWindow : lightWindow
    let toward = dark ? IOSRGB.white : IOSRGB.black
    var amount = dark ? 0.4 : 0
    var candidate = accent.mixed(with: toward, amount: amount)
    while candidate.contrast(with: window) < minimumTextContrast, amount < 1 {
      amount = min(1, amount + 0.05)
      candidate = accent.mixed(with: toward, amount: amount)
    }
    return candidate
  }

  /// White or black, whichever reads better on the accent.
  static func onAccent(for accent: IOSRGB) -> IOSRGB {
    accent.contrast(with: .white) >= accent.contrast(with: .black) ? .white : .black
  }
}

// MARK: - Environment

private struct IOSAppearanceKey: EnvironmentKey {
  static let defaultValue = IOSAppearance.standard
}

extension EnvironmentValues {
  /// Settings › Appearance, injected at the app root.
  var tarvenAppearance: IOSAppearance {
    get { self[IOSAppearanceKey.self] }
    set { self[IOSAppearanceKey.self] = newValue }
  }

  /// The tokens for the scheme, accent and contrast in effect here.
  var tarvenPalette: IOSPalette {
    IOSPalette(
      dark: colorScheme == .dark, accentColor: tarvenAppearance.accent,
      increasedContrast: colorSchemeContrast == .increased)
  }

  var tarvenCorners: IOSCorners { tarvenAppearance.corners }
}

/// A token as a shape style: `.foregroundStyle(.tarvenTextMuted)`, `.fill(.tarvenAccent)`.
struct IOSColor: ShapeStyle {
  let token: IOSToken

  func resolve(in environment: EnvironmentValues) -> Color {
    environment.tarvenPalette.color(token)
  }
}

extension ShapeStyle where Self == IOSColor {
  static var tarvenText: IOSColor { IOSColor(token: .text) }
  static var tarvenTextMuted: IOSColor { IOSColor(token: .textMuted) }
  static var tarvenWindow: IOSColor { IOSColor(token: .window) }
  static var tarvenSidebar: IOSColor { IOSColor(token: .sidebar) }
  static var tarvenField: IOSColor { IOSColor(token: .field) }
  static var tarvenLine: IOSColor { IOSColor(token: .line) }
  static var tarvenHover: IOSColor { IOSColor(token: .hover) }
  static var tarvenControlOff: IOSColor { IOSColor(token: .controlOff) }
  static var tarvenAccent: IOSColor { IOSColor(token: .accent) }
  static var tarvenOnAccent: IOSColor { IOSColor(token: .onAccent) }
  static var tarvenAccentText: IOSColor { IOSColor(token: .accentText) }
  static var tarvenDanger: IOSColor { IOSColor(token: .danger) }
  static var tarvenDangerText: IOSColor { IOSColor(token: .dangerText) }
  static var tarvenWarningText: IOSColor { IOSColor(token: .warningText) }
  static var tarvenScrim: IOSColor { IOSColor(token: .scrim) }
}

/// Holds the stored appearance and publishes changes made in Settings.
@MainActor
final class IOSAppearanceStore: ObservableObject {
  static let shared = IOSAppearanceStore()

  @Published private(set) var appearance: IOSAppearance
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    appearance = IOSAppearance.load(from: defaults)
  }

  func update(_ change: (inout IOSAppearance) -> Void) {
    var next = appearance
    change(&next)
    guard next != appearance else { return }
    appearance = next
    defaults.set(next.theme.rawValue, forKey: IOSAppearancePreferenceKeys.theme)
    defaults.set(next.accent.hex, forKey: IOSAppearancePreferenceKeys.accent)
    defaults.set(next.corners.rawValue, forKey: IOSAppearancePreferenceKeys.corners)
    defaults.set(next.mark.rawValue, forKey: IOSAppearancePreferenceKeys.mark)
  }
}

extension View {
  /// The theme, accent, corners, body font and readable tint at the root of a window.
  func tarvenAppearanceRoot(_ appearance: IOSAppearance) -> some View {
    preferredColorScheme(appearance.theme.colorScheme)
      .environment(\.tarvenAppearance, appearance)
      .font(IOSType.body)
      .tint(IOSDynamicColor.accentTextColor(for: appearance.accent))
  }
}

// MARK: - Dynamic colours for UIKit and places requiring a Color

/// Token colours that follow the trait collection's light or dark appearance.
enum IOSDynamicColor {
  static func uiColor(_ token: IOSToken, accent: IOSRGB = .fjordBlue) -> UIColor {
    UIColor { traits in
      let dark = traits.userInterfaceStyle == .dark
      let contrast = traits.accessibilityContrast == .high
      return IOSPalette(dark: dark, accentColor: accent, increasedContrast: contrast)
        .rgb(token).uiColor
    }
  }

  static func color(_ token: IOSToken, accent: IOSRGB = .fjordBlue) -> Color {
    Color(uiColor: uiColor(token, accent: accent))
  }

  /// Dynamic `accent-text` colour for system controls (tab bars, navigation bars, text buttons).
  static func accentTextColor(for accent: IOSRGB) -> Color {
    color(.accentText, accent: accent)
  }
}

// MARK: - Type

/// Schibsted Grotesk for the interface and JetBrains Mono for technical text, both shipped in the
/// app (SIL Open Font License, docs/licenses). Two weights only: regular and medium.
enum IOSFonts {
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

/// iPhone and iPad type scale (DESIGN.md 184): one step larger than desktop, scaled with Dynamic Type.
enum IOSType {
  /// Title pages and the Home feature (34 / 38, weight 500).
  static let hero = Font.custom(IOSFonts.family, size: 34, relativeTo: .largeTitle).weight(.medium)
  /// Settings pages, library pages, sheets (28 / 34, weight 500).
  static let pageTitle = Font.custom(IOSFonts.family, size: 28, relativeTo: .title).weight(.medium)
  /// Rows on Home, seasons, groups (22 / 28, weight 500).
  static let section = Font.custom(IOSFonts.family, size: 22, relativeTo: .title2).weight(.medium)
  /// Body text, list rows, buttons (17 / 24, weight 400).
  static let body = Font.custom(IOSFonts.family, size: 17, relativeTo: .body)
  /// Titles of tiles and rows, button labels (17 / 24, weight 500).
  static let bodyEmphasis = Font.custom(IOSFonts.family, size: 17, relativeTo: .body).weight(
    .medium)
  /// Explanations, metadata, counts (15 / 20, weight 400).
  static let caption = Font.custom(IOSFonts.family, size: 15, relativeTo: .subheadline)
  static let captionEmphasis = Font.custom(IOSFonts.family, size: 15, relativeTo: .subheadline)
    .weight(.medium)
  /// Logs, paths, codes and diagnostics (JetBrains Mono).
  static let mono = Font.custom(IOSFonts.monoFamily, size: 15, relativeTo: .subheadline)
  static let monoCompact = Font.custom(IOSFonts.monoFamily, size: 13, relativeTo: .footnote)

  /// A Dynamic Type size the scale above does not name (clamped to at least 13 pt).
  static func size(
    _ size: CGFloat, relativeTo style: Font.TextStyle = .body, emphasized: Bool = false
  ) -> Font {
    let font = Font.custom(IOSFonts.family, size: max(13, size), relativeTo: style)
    return emphasized ? font.weight(.medium) : font
  }

  /// A fixed size for places that do not scale with Dynamic Type (avatars, player controls).
  static func fixed(_ size: CGFloat, emphasized: Bool = false) -> Font {
    let font = Font.custom(IOSFonts.family, fixedSize: max(13, size))
    return emphasized ? font.weight(.medium) : font
  }

  /// Monospace at a chosen size (pairing codes, diagnostics).
  static func mono(size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
    Font.custom(IOSFonts.monoFamily, size: max(13, size), relativeTo: style)
  }
}

extension Font {
  /// The Tarven role for a system text style on iPhone and iPad.
  static func tarven(_ style: Font.TextStyle, emphasized: Bool) -> Font {
    guard emphasized else { return tarven(style) }
    switch style {
    case .largeTitle, .title, .title2: return tarven(style)
    case .title3, .headline, .body, .callout: return IOSType.bodyEmphasis
    default: return IOSType.captionEmphasis
    }
  }

  static func tarven(_ style: Font.TextStyle) -> Font {
    switch style {
    case .largeTitle: IOSType.hero
    case .title: IOSType.pageTitle
    case .title2: IOSType.section
    case .title3, .headline: IOSType.bodyEmphasis
    case .body, .callout: IOSType.body
    case .subheadline, .footnote, .caption, .caption2: IOSType.caption
    @unknown default: IOSType.body
    }
  }
}

// MARK: - Motion

/// Tarven's motion (DESIGN.md): short ease-out curves, no springs or overshoot.
enum IOSMotion {
  static let press = Animation.easeOut(duration: 0.12)
  static let quick = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.15)
  static let standard = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18)
  static let page = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)
  static let reduced = Animation.easeOut(duration: 0.1)

  static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation {
    reduceMotion ? reduced : animation
  }
}

// MARK: - Mark shapes

/// The three marks from DESIGN.md, drawn on a 32-unit grid.
struct IOSMarkShape: Shape {
  let mark: IOSMarkChoice

  private static let cabin =
    "M16 2.5 L29 12.5 H26 V20.5 H6 V12.5 H3 Z M13.6 11.2 V18.8 L19.7 15 Z"
  private static let reflection = "M6 22.5 H26 V24.1 L19.6 27.7 L17.7 26.6 L15.7 30.5 L6 24.1 Z"
  private static let windows =
    "M12.6 11.4 H15.6 V14.4 H12.6 Z M16.4 11.4 H19.4 V14.4 H16.4 Z M12.6 15.2 H15.6 V18.2 H12.6 Z M16.4 15.2 H19.4 V18.2 H16.4 Z"
  private static let house = "M16 2.5 L29 12.5 H26 V20.5 H6 V12.5 H3 Z"
  private static let pier =
    "M3 8.8 L16 5.2 L29 8.8 V12.4 H3 Z M13.4 12.4 H18.6 V21 H13.4 Z M13.4 22.6 H18.6 V24.2 H13.4 Z M13.8 25.9 H18.2 L17.7 27.4 H14.3 Z M14.6 28.9 H17.4 L17 30.1 H15 Z"

  func path(in rect: CGRect) -> Path {
    let source: String
    switch mark {
    case .cabin: source = Self.cabin + " " + Self.reflection
    case .litWindow: source = Self.house + " " + Self.windows + " " + Self.reflection
    case .pier: source = Self.pier
    }
    let scale = min(rect.width, rect.height) / 32
    let origin = CGPoint(x: rect.midX - 16 * scale, y: rect.midY - 16 * scale)
    return Self.parse(source).applying(
      CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: scale))
  }

  /// Absolute M, L, H, V and Z commands, which is all the marks use.
  static func parse(_ source: String) -> Path {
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

/// The app icon preview tile: white mark on a flat slate square (DESIGN.md › App icon).
struct IOSAppIconTile: View {
  let mark: IOSMarkChoice

  var body: some View {
    GeometryReader { geometry in
      let side = min(geometry.size.width, geometry.size.height)
      ZStack {
        RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
          .fill(IOSPalette.darkWindowColor)
        IOSMarkShape(mark: mark)
          .fill(.white, style: FillStyle(eoFill: true))
          .frame(width: side * 0.57, height: side * 0.57)
      }
      .frame(width: side, height: side)
    }
    .aspectRatio(1, contentMode: .fit)
  }
}
