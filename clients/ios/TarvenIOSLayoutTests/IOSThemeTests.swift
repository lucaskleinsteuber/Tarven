import Foundation
import Testing
import UIKit

@testable import TarvenIOS

/// DESIGN.md's colour rules on iPhone and iPad: every text token reads at 5:1, the accent presets
/// give the published text colours, the corner sets grow monotonically, and both bundled fonts
/// register in UIKit.
@Suite("iOS Nordic Theme")
struct IOSThemeTests {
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
    #expect(IOSAccentPreset.all.count == 6)
    for preset in IOSAccentPreset.all {
      let accent = try #require(IOSRGB(hex: preset.hex))
      let expected = try #require(presetTexts[preset.hex])
      #expect(IOSPalette.accentText(for: accent, dark: true).hex == expected.dark)
      #expect(IOSPalette.accentText(for: accent, dark: false).hex == expected.light)
      #expect(IOSPalette.onAccent(for: accent) == .white)
    }
  }

  @Test(arguments: [true, false])
  func textTokensReadAtFiveToOne(dark: Bool) {
    let palette = IOSPalette(dark: dark, accentColor: .fjordBlue)
    let window = palette.rgb(.window)
    for token in [IOSToken.text, .textMuted, .accentText, .dangerText, .warningText] {
      #expect(
        palette.rgb(token).contrast(with: window) >= 5, "\(token) in \(dark ? "dark" : "light")")
    }
  }

  @Test
  func customAccentsAreLiftedToFiveToOne() throws {
    for hex in ["#000000", "#FFFFFF", "#12345F", "#FFD400", "#3A0CA3"] {
      let accent = try #require(IOSRGB(hex: hex))
      for dark in [true, false] {
        let window = dark ? IOSPalette.darkWindow : IOSPalette.lightWindow
        let text = IOSPalette.accentText(for: accent, dark: dark)
        #expect(text.contrast(with: window) >= 5, "\(hex) \(dark)")
      }
    }
  }

  @Test
  func increasedContrastStrengthensLines() {
    let standard = IOSPalette(dark: true, accentColor: .fjordBlue)
    let increased = IOSPalette(dark: true, accentColor: .fjordBlue, increasedContrast: true)
    #expect(standard.rgb(.line).alpha == 0.12)
    #expect(increased.rgb(.line).alpha == 0.24)
  }

  @Test
  func cornerSetsGrowFromSquareToRound() {
    let order = IOSCorners.allCases
    #expect(order == [.square, .sharp, .medium, .round])
    for (smaller, larger) in zip(order, order.dropFirst()) {
      #expect(smaller.panel < larger.panel)
      #expect(smaller.artwork < larger.artwork)
      #expect(smaller.control < larger.control)
    }
    #expect(IOSCorners.square.panel == 0)
    #expect(IOSCorners.medium.panel == 12)
  }

  @Test
  func appearanceDefaultsToDarkFjordMediumCabin() throws {
    let suite = "IOSThemeTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let loaded = IOSAppearance.load(from: defaults)
    #expect(loaded == .standard)
    #expect(loaded.theme == .dark)
    #expect(loaded.accent.hex == "#1F6F8B")
    #expect(loaded.corners == .medium)
    #expect(loaded.mark == .cabin)

    defaults.set("light", forKey: IOSAppearancePreferenceKeys.theme)
    defaults.set("#4F7A3A", forKey: IOSAppearancePreferenceKeys.accent)
    defaults.set("round", forKey: IOSAppearancePreferenceKeys.corners)
    defaults.set("pier", forKey: IOSAppearancePreferenceKeys.mark)
    let changed = IOSAppearance.load(from: defaults)
    #expect(changed.theme == .light)
    #expect(changed.accent.hex == "#4F7A3A")
    #expect(changed.corners == .round)
    #expect(changed.mark == .pier)
  }

  @Test
  func bundledFontsRegister() {
    IOSFonts.register(bundle: Bundle(for: IOSAppModel.self))
    #expect(!UIFont.fontNames(forFamilyName: IOSFonts.family).isEmpty)
    #expect(!UIFont.fontNames(forFamilyName: IOSFonts.monoFamily).isEmpty)
  }
}
