import AppKit
import CoreText
import SwiftUI
import os

// Tarven's design tokens (DESIGN.md): one slate palette for dark and light, one accent that the
// person may choose, corner radii by role, and the interface fonts. Views read colours through the
// `TarvenColor` shape style, which resolves against the environment, so a change of theme, accent
// or contrast reaches every view at once.

// MARK: - Choices kept in Settings › Appearance

enum TarvenThemeChoice: String, CaseIterable, Identifiable, Sendable {
  case dark, light, auto
  var id: String { rawValue }
  var title: String {
    switch self {
    case .dark: "Dark"
    case .light: "Light"
    case .auto: "Auto"
    }
  }
  /// The scheme SwiftUI is asked for; `nil` follows the Mac's own light or dark setting.
  var colorScheme: ColorScheme? {
    switch self {
    case .dark: .dark
    case .light: .light
    case .auto: nil
    }
  }
}

enum TarvenCorners: String, CaseIterable, Identifiable, Sendable {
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

enum TarvenMarkChoice: String, CaseIterable, Identifiable, Sendable {
  case cabin, litWindow, pier
  var id: String { rawValue }
  var title: String {
    switch self {
    case .cabin: "Cabin"
    case .litWindow: "Lit window"
    case .pier: "Pier"
    }
  }
}

struct TarvenAccentPreset: Identifiable, Sendable, Equatable {
  let name: String
  let hex: String
  var id: String { hex }

  static let fjordBlue = TarvenAccentPreset(name: "Fjord blue", hex: "#1F6F8B")
  static let all: [TarvenAccentPreset] = [
    fjordBlue,
    TarvenAccentPreset(name: "Cloudberry", hex: "#AF5D0E"),
    TarvenAccentPreset(name: "Moss", hex: "#4F7A3A"),
    TarvenAccentPreset(name: "Heather", hex: "#7A4F9E"),
    TarvenAccentPreset(name: "Cabin red", hex: "#B5352C"),
    TarvenAccentPreset(name: "Slate", hex: "#566673"),
  ]
}

enum AppearancePreferenceKeys {
  static let theme = "appearance.theme"
  static let accent = "appearance.accent"
  static let corners = "appearance.corners"
  static let mark = "appearance.appIcon"
}

/// What Settings › Appearance stores on this Mac.
struct TarvenAppearance: Equatable, Sendable {
  var theme: TarvenThemeChoice = .dark
  var accent: TarvenRGB = TarvenRGB(hex: TarvenAccentPreset.fjordBlue.hex) ?? .fjordBlue
  var corners: TarvenCorners = .medium
  var mark: TarvenMarkChoice = .cabin

  static let standard = TarvenAppearance()

  static func load(from defaults: UserDefaults = .standard) -> TarvenAppearance {
    var appearance = TarvenAppearance()
    if let raw = defaults.string(forKey: AppearancePreferenceKeys.theme),
      let theme = TarvenThemeChoice(rawValue: raw)
    {
      appearance.theme = theme
    }
    if let raw = defaults.string(forKey: AppearancePreferenceKeys.accent),
      let accent = TarvenRGB(hex: raw)
    {
      appearance.accent = accent
    }
    if let raw = defaults.string(forKey: AppearancePreferenceKeys.corners),
      let corners = TarvenCorners(rawValue: raw)
    {
      appearance.corners = corners
    }
    if let raw = defaults.string(forKey: AppearancePreferenceKeys.mark),
      let mark = TarvenMarkChoice(rawValue: raw)
    {
      appearance.mark = mark
    }
    return appearance
  }
}

// MARK: - Colour arithmetic

/// An sRGB colour with the arithmetic the accent rules need (WCAG contrast and mixing).
struct TarvenRGB: Equatable, Hashable, Sendable {
  var red: Double
  var green: Double
  var blue: Double
  var alpha: Double = 1

  static let fjordBlue = TarvenRGB(red: 31 / 255, green: 111 / 255, blue: 139 / 255)
  static let white = TarvenRGB(red: 1, green: 1, blue: 1)
  static let black = TarvenRGB(red: 0, green: 0, blue: 0)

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
    let parts = [red, green, blue].map { Int(($0 * 255).rounded()) }
    return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
  }

  func withAlpha(_ alpha: Double) -> TarvenRGB {
    TarvenRGB(red: red, green: green, blue: blue, alpha: alpha)
  }

  /// `amount` of `other` mixed into this colour (0 keeps it, 1 gives `other`).
  func mixed(with other: TarvenRGB, amount: Double) -> TarvenRGB {
    func channel(_ a: Double, _ b: Double) -> Double {
      ((a + (b - a) * amount) * 255).rounded() / 255
    }
    return TarvenRGB(
      red: channel(red, other.red), green: channel(green, other.green),
      blue: channel(blue, other.blue))
  }

  var relativeLuminance: Double {
    func linear(_ c: Double) -> Double {
      c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }

  func contrast(with other: TarvenRGB) -> Double {
    let a = relativeLuminance
    let b = other.relativeLuminance
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
  var nsColor: NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
  }
}

// MARK: - Palette

enum TarvenToken: CaseIterable, Sendable {
  case text, textMuted, window, sidebar, field, line, hover, controlOff
  case accent, onAccent, accentText, danger, dangerText, warningText, scrim
}

/// Every token for one combination of light or dark, accent and contrast.
struct TarvenPalette: Equatable, Sendable {
  let dark: Bool
  let accentColor: TarvenRGB
  var increasedContrast = false

  static let minimumTextContrast = 5.0

  static let darkWindow = TarvenRGB(hex: "#1C262E")!
  /// The scrim over artwork, the same in light and dark.
  static let darkScrim = Color(red: 7 / 255, green: 15 / 255, blue: 24 / 255)
  /// The dark window colour, for places that are always dark (the player, the cinema).
  static let darkWindowColor = Color(red: 28 / 255, green: 38 / 255, blue: 46 / 255)
  static let lightWindow = TarvenRGB(hex: "#FBFCFD")!

  func rgb(_ token: TarvenToken) -> TarvenRGB {
    switch token {
    case .text: dark ? TarvenRGB(hex: "#E6EDF2")! : TarvenRGB(hex: "#1E2A33")!
    case .textMuted: dark ? TarvenRGB(hex: "#A3B3BF")! : TarvenRGB(hex: "#51616D")!
    case .window: dark ? Self.darkWindow : Self.lightWindow
    case .sidebar: dark ? TarvenRGB(hex: "#151E25")! : TarvenRGB(hex: "#DCE5EB")!
    case .field: dark ? TarvenRGB(hex: "#26333D")! : TarvenRGB(hex: "#EEF2F5")!
    case .line:
      (dark ? TarvenRGB.white : TarvenRGB(hex: "#1E2A33")!)
        .withAlpha(increasedContrast ? 0.24 : (dark ? 0.12 : 0.15))
    case .hover: (dark ? TarvenRGB.white : TarvenRGB(hex: "#1E2A33")!).withAlpha(0.06)
    case .controlOff: TarvenRGB(hex: "#7E8E9A")!
    case .accent: accentColor
    case .onAccent: Self.onAccent(for: accentColor)
    case .accentText: Self.accentText(for: accentColor, dark: dark)
    case .danger: TarvenRGB(hex: "#B5352C")!
    case .dangerText: dark ? TarvenRGB(hex: "#E07A70")! : TarvenRGB(hex: "#B5352C")!
    case .warningText: dark ? TarvenRGB(hex: "#D9A441")! : TarvenRGB(hex: "#775A24")!
    case .scrim: TarvenRGB(hex: "#070F18")!
    }
  }

  func color(_ token: TarvenToken) -> Color { rgb(token).color }

  /// The accent as text: on dark slate mixed with white (from 40 % in 5 % steps), on light slate
  /// mixed with black (from 0 %), until it reaches 5:1 against the window.
  static func accentText(for accent: TarvenRGB, dark: Bool) -> TarvenRGB {
    let window = dark ? darkWindow : lightWindow
    let toward = dark ? TarvenRGB.white : TarvenRGB.black
    var amount = dark ? 0.4 : 0
    var candidate = accent.mixed(with: toward, amount: amount)
    while candidate.contrast(with: window) < minimumTextContrast, amount < 1 {
      amount = min(1, amount + 0.05)
      candidate = accent.mixed(with: toward, amount: amount)
    }
    return candidate
  }

  /// White or black, whichever reads better on the accent.
  static func onAccent(for accent: TarvenRGB) -> TarvenRGB {
    accent.contrast(with: .white) >= accent.contrast(with: .black) ? .white : .black
  }
}

// MARK: - Environment

private struct TarvenAppearanceKey: EnvironmentKey {
  static let defaultValue = TarvenAppearance.standard
}

extension EnvironmentValues {
  /// Settings › Appearance, injected at the app root.
  var tarvenAppearance: TarvenAppearance {
    get { self[TarvenAppearanceKey.self] }
    set { self[TarvenAppearanceKey.self] = newValue }
  }

  /// The tokens for the scheme, accent and contrast in effect here.
  var tarvenPalette: TarvenPalette {
    TarvenPalette(
      dark: colorScheme == .dark, accentColor: tarvenAppearance.accent,
      increasedContrast: tarvenContrast == .increased)
  }

  var tarvenCorners: TarvenCorners { tarvenAppearance.corners }
}

/// A token as a shape style: `.foregroundStyle(.tarvenTextMuted)`, `.fill(.tarvenAccent)`.
struct TarvenColor: ShapeStyle {
  let token: TarvenToken

  func resolve(in environment: EnvironmentValues) -> Color {
    environment.tarvenPalette.color(token)
  }
}

extension ShapeStyle where Self == TarvenColor {
  static var tarvenText: TarvenColor { TarvenColor(token: .text) }
  static var tarvenTextMuted: TarvenColor { TarvenColor(token: .textMuted) }
  static var tarvenWindow: TarvenColor { TarvenColor(token: .window) }
  static var tarvenSidebar: TarvenColor { TarvenColor(token: .sidebar) }
  static var tarvenField: TarvenColor { TarvenColor(token: .field) }
  static var tarvenLine: TarvenColor { TarvenColor(token: .line) }
  static var tarvenHover: TarvenColor { TarvenColor(token: .hover) }
  static var tarvenControlOff: TarvenColor { TarvenColor(token: .controlOff) }
  static var tarvenAccent: TarvenColor { TarvenColor(token: .accent) }
  static var tarvenOnAccent: TarvenColor { TarvenColor(token: .onAccent) }
  static var tarvenAccentText: TarvenColor { TarvenColor(token: .accentText) }
  static var tarvenDanger: TarvenColor { TarvenColor(token: .danger) }
  static var tarvenDangerText: TarvenColor { TarvenColor(token: .dangerText) }
  static var tarvenWarningText: TarvenColor { TarvenColor(token: .warningText) }
  static var tarvenScrim: TarvenColor { TarvenColor(token: .scrim) }
}

/// Holds the stored appearance and publishes changes made in Settings.
@MainActor
final class TarvenAppearanceStore: ObservableObject {
  static let shared = TarvenAppearanceStore()

  @Published private(set) var appearance: TarvenAppearance
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    appearance = TarvenAppearance.load(from: defaults)
  }

  #if DEBUG
    /// The offscreen screen renderer draws light and dark without saving anything.
    func preview(theme: TarvenThemeChoice) {
      appearance.theme = theme
    }
  #endif

  func update(_ change: (inout TarvenAppearance) -> Void) {
    var next = appearance
    change(&next)
    guard next != appearance else { return }
    appearance = next
    defaults.set(next.theme.rawValue, forKey: AppearancePreferenceKeys.theme)
    defaults.set(next.accent.hex, forKey: AppearancePreferenceKeys.accent)
    defaults.set(next.corners.rawValue, forKey: AppearancePreferenceKeys.corners)
    defaults.set(next.mark.rawValue, forKey: AppearancePreferenceKeys.mark)
  }
}

extension View {
  /// The theme, accent, corners, body font and tint at the root of a window.
  func tarvenAppearanceRoot(_ appearance: TarvenAppearance) -> some View {
    preferredColorScheme(appearance.theme.colorScheme)
      .environment(\.tarvenAppearance, appearance)
      .font(TarvenType.body)
      .tint(appearance.accent.color)
  }
}

// MARK: - Dynamic colours for AppKit and older call sites

/// Token colours that follow the window's light or dark appearance, for AppKit (window
/// backgrounds) and for places that need a `Color` value rather than a shape style. They use the
/// default accent; views use `TarvenColor` so a chosen accent reaches them.
enum TarvenDynamicColor {
  static func nsColor(_ token: TarvenToken) -> NSColor {
    NSColor(name: nil) { appearance in
      let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      let contrast = appearance.name.rawValue.contains("HighContrast")
      return TarvenPalette(dark: dark, accentColor: .fjordBlue, increasedContrast: contrast)
        .rgb(token).nsColor
    }
  }

  static func color(_ token: TarvenToken) -> Color { Color(nsColor: nsColor(token)) }
}

// MARK: - Type

/// Schibsted Grotesk for the interface and JetBrains Mono for technical text, both shipped in the
/// app (SIL Open Font License, docs/licenses). Two weights only: regular and medium.
/// Every font carries a CoreText cascade list so characters the bundled fonts omit (such as
/// fullwidth punctuation ｜ ： ／ and mathematical solidus ⧸ used in filenames) fall back cleanly
/// to macOS system fonts instead of rendering missing-glyph boxes.
enum TarvenFonts {
  static let family = "Schibsted Grotesk"
  static let monoFamily = "JetBrains Mono"

  private struct CacheKey: Hashable, Sendable {
    let family: String
    let size: Double
    let weightRaw: Double
  }

  private struct CachedFont: @unchecked Sendable {
    let font: NSFont
  }

  private static let registration = OSAllocatedUnfairLock(initialState: false)
  private static let fontCache = OSAllocatedUnfairLock(initialState: [CacheKey: CachedFont]())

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

  /// Resolves a bundled font with a full macOS system fallback cascade list.
  static func nsFont(
    family: String = TarvenFonts.family, size: CGFloat, weight: NSFont.Weight = .regular
  ) -> NSFont {
    register()
    let clampedSize = max(13, size)
    let key = CacheKey(
      family: family, size: Double(clampedSize), weightRaw: Double(weight.rawValue))
    if let cached = fontCache.withLock({ $0[key] }) {
      return cached.font
    }
    let systemFont =
      family == monoFamily
      ? NSFont.monospacedSystemFont(ofSize: clampedSize, weight: weight)
      : NSFont.systemFont(ofSize: clampedSize, weight: weight)
    let systemCascade =
      (CTFontCopyDefaultCascadeListForLanguages(systemFont as CTFont, nil) as? [CTFontDescriptor])
      ?? []
    var cascade: [NSFontDescriptor] = [systemFont.fontDescriptor]
    cascade.reserveCapacity(systemCascade.count + 4)
    for descriptor in systemCascade {
      cascade.append(descriptor as NSFontDescriptor)
    }
    cascade.append(NSFontDescriptor(name: "Apple Symbols", size: clampedSize))
    cascade.append(NSFontDescriptor(name: "PingFang SC", size: clampedSize))
    cascade.append(NSFontDescriptor(name: "Hiragino Sans", size: clampedSize))

    var attributes: [NSFontDescriptor.AttributeName: Any] = [
      .family: family,
      .cascadeList: cascade,
    ]
    if weight != .regular {
      attributes[.traits] = [NSFontDescriptor.TraitKey.weight: weight]
    }
    let descriptor = NSFontDescriptor(fontAttributes: attributes)
    let resolved = NSFont(descriptor: descriptor, size: clampedSize) ?? systemFont
    let entry = CachedFont(font: resolved)
    fontCache.withLock { $0[key] = entry }
    return resolved
  }

  static func font(
    family: String = TarvenFonts.family, size: CGFloat, weight: NSFont.Weight = .regular
  ) -> Font {
    Font(nsFont(family: family, size: size, weight: weight) as CTFont)
  }
}

enum TarvenType {
  /// Title pages and the Home feature.
  static var hero: Font { TarvenFonts.font(size: 48, weight: .medium) }
  /// Settings pages, library pages, sheets.
  static var pageTitle: Font { TarvenFonts.font(size: 24, weight: .medium) }
  /// Rows on Home, seasons, groups.
  static var section: Font { TarvenFonts.font(size: 20, weight: .medium) }
  /// Body text, list rows, buttons.
  static var body: Font { TarvenFonts.font(size: 15, weight: .regular) }
  /// Titles of tiles and rows, button labels.
  static var bodyEmphasis: Font { TarvenFonts.font(size: 15, weight: .medium) }
  /// Explanations, metadata, counts.
  static var caption: Font { TarvenFonts.font(size: 13, weight: .regular) }
  static var captionEmphasis: Font { TarvenFonts.font(size: 13, weight: .medium) }
  /// Logs, paths, codes and diagnostics.
  static var mono: Font {
    TarvenFonts.font(family: TarvenFonts.monoFamily, size: 13, weight: .regular)
  }

  /// A size the scale above does not name (the player, the cinema pre-show, Wrapped).
  static func size(_ size: CGFloat, emphasized: Bool = false) -> Font {
    TarvenFonts.font(size: max(13, size), weight: emphasized ? .medium : .regular)
  }

  /// Line spacing that gives each role its line height from DESIGN.md.
  static func lineSpacing(for size: CGFloat) -> CGFloat {
    switch size {
    case ..<14: 5  // 13 / 18
    case ..<16: 7  // 15 / 22
    case ..<21: 8  // 20 / 28
    case ..<25: 8  // 24 / 32
    default: 4  // 48 / 52
    }
  }
}

extension Font {
  /// The Tarven role for a system text style, so existing `.font(.headline)` call sites move over
  /// one to one: headings to medium, everything at least 13 px.
  static func tarven(_ style: Font.TextStyle, emphasized: Bool) -> Font {
    guard emphasized else { return tarven(style) }
    switch style {
    case .largeTitle, .title, .title2: return tarven(style)
    case .title3, .headline, .body, .callout: return TarvenType.bodyEmphasis
    default: return TarvenType.captionEmphasis
    }
  }

  static func tarven(_ style: Font.TextStyle) -> Font {
    switch style {
    case .largeTitle, .title: TarvenType.pageTitle
    case .title2: TarvenType.section
    case .title3, .headline: TarvenType.bodyEmphasis
    case .body, .callout: TarvenType.body
    case .subheadline, .footnote, .caption, .caption2: TarvenType.caption
    @unknown default: TarvenType.body
    }
  }
}
