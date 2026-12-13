import AppKit
import Foundation
import Testing

@testable import Tarven

/// DESIGN.md's colour rules: every text token reads at 5:1, the accent presets give the published
/// text colours, and the corner sets keep their order.
struct TarvenThemeTests {
  private let presetTexts: [String: (dark: String, light: String)] = [
    "#1F6F8B": ("#79A9B9", "#1F6F8B"),
    "#AF5D0E": ("#CF9E6E", "#A6580D"),
    "#4F7A3A": ("#95AF89", "#4B7437"),
    "#7A4F9E": ("#AF95C5", "#7A4F9E"),
    "#B5352C": ("#D38680", "#B5352C"),
    "#566673": ("#9AA3AB", "#566673"),
  ]

  @Test
  func accentPresetsGiveThePublishedTextColours() throws {
    #expect(TarvenAccentPreset.all.count == 6)
    for preset in TarvenAccentPreset.all {
      let accent = try #require(TarvenRGB(hex: preset.hex))
      let expected = try #require(presetTexts[preset.hex])
      #expect(TarvenPalette.accentText(for: accent, dark: true).hex == expected.dark)
      #expect(TarvenPalette.accentText(for: accent, dark: false).hex == expected.light)
      #expect(TarvenPalette.onAccent(for: accent) == .white)
    }
  }

  @Test(arguments: [true, false])
  func textTokensReadAtFiveToOne(dark: Bool) {
    let palette = TarvenPalette(dark: dark, accentColor: .fjordBlue)
    let window = palette.rgb(.window)
    for token in [TarvenToken.text, .textMuted, .accentText, .dangerText, .warningText] {
      #expect(
        palette.rgb(token).contrast(with: window) >= 5, "\(token) in \(dark ? "dark" : "light")")
    }
  }

  @Test
  func customAccentsAreLiftedToFiveToOne() throws {
    for hex in ["#000000", "#FFFFFF", "#12345F", "#FFD400", "#3A0CA3"] {
      let accent = try #require(TarvenRGB(hex: hex))
      for dark in [true, false] {
        let window = dark ? TarvenPalette.darkWindow : TarvenPalette.lightWindow
        let text = TarvenPalette.accentText(for: accent, dark: dark)
        // Mixing all the way to white or black is the end; pure white or black always reaches it.
        #expect(text.contrast(with: window) >= 5, "\(hex) \(dark)")
      }
    }
  }

  @Test
  func increasedContrastStrengthensLines() {
    let standard = TarvenPalette(dark: true, accentColor: .fjordBlue)
    let increased = TarvenPalette(dark: true, accentColor: .fjordBlue, increasedContrast: true)
    #expect(standard.rgb(.line).alpha == 0.12)
    #expect(increased.rgb(.line).alpha == 0.24)
  }

  @Test
  func cornerSetsGrowFromSquareToRound() {
    let order = TarvenCorners.allCases
    #expect(order == [.square, .sharp, .medium, .round])
    for (smaller, larger) in zip(order, order.dropFirst()) {
      #expect(smaller.panel < larger.panel)
      #expect(smaller.artwork < larger.artwork)
      #expect(smaller.control < larger.control)
    }
    #expect(TarvenCorners.square.panel == 0)
    #expect(TarvenCorners.medium.panel == 12)
  }

  @Test
  func appearanceDefaultsToDarkFjordMediumCabin() throws {
    let suite = "TarvenThemeTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let loaded = TarvenAppearance.load(from: defaults)
    #expect(loaded == .standard)
    #expect(loaded.theme == .dark)
    #expect(loaded.accent.hex == "#1F6F8B")
    #expect(loaded.corners == .medium)
    #expect(loaded.mark == .cabin)

    defaults.set("light", forKey: AppearancePreferenceKeys.theme)
    defaults.set("#4F7A3A", forKey: AppearancePreferenceKeys.accent)
    defaults.set("round", forKey: AppearancePreferenceKeys.corners)
    defaults.set("pier", forKey: AppearancePreferenceKeys.mark)
    let changed = TarvenAppearance.load(from: defaults)
    #expect(changed.theme == .light)
    #expect(changed.accent.hex == "#4F7A3A")
    #expect(changed.corners == .round)
    #expect(changed.mark == .pier)
  }

  @Test
  func windowAppearanceFollowsTheTheme() {
    #expect(
      TarvenWindowAppearance.resolved(increaseContrast: false, theme: .dark)?.name == .darkAqua)
    #expect(TarvenWindowAppearance.resolved(increaseContrast: false, theme: .light)?.name == .aqua)
    #expect(TarvenWindowAppearance.resolved(increaseContrast: false, theme: .auto) == nil)
    #expect(
      TarvenWindowAppearance.name(increaseContrast: true, dark: false)
        == .accessibilityHighContrastAqua)
  }

  @Test
  func bundledFontsRegister() {
    TarvenFonts.register(bundle: Bundle(for: AppModel.self))
    #expect(NSFont(name: "SchibstedGrotesk-Regular", size: 15) != nil)
    #expect(
      NSFontManager.shared.availableMembers(ofFontFamily: TarvenFonts.family)?.isEmpty == false)
    #expect(
      NSFontManager.shared.availableMembers(ofFontFamily: TarvenFonts.monoFamily)?.isEmpty == false)
  }
}
