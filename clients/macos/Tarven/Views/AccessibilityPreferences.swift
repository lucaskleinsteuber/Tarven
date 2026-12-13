import AppKit
import SwiftUI

enum TarvenAccessibilityFixture {
  static var enabled: Bool {
    #if DEBUG
      let environment = ProcessInfo.processInfo.environment
      return environment["TARVEN_UI_TEST_MODE"] == "library-admin"
        && environment["TARVEN_CINEMA_UI_TESTS"] == "1"
        && environment["TARVEN_CINEMA_ACCESSIBILITY"] == "1"
    #else
      return false
    #endif
  }
}

/// The window's appearance from Settings › Appearance: dark (the default) or light, or the Mac's
/// own setting for Auto (`nil`), each in its high-contrast form when Increase Contrast is on.
enum TarvenWindowAppearance {
  static func name(increaseContrast: Bool, dark: Bool = true) -> NSAppearance.Name {
    switch (dark, increaseContrast) {
    case (true, true): .accessibilityHighContrastDarkAqua
    case (true, false): .darkAqua
    case (false, true): .accessibilityHighContrastAqua
    case (false, false): .aqua
    }
  }

  static func resolved(increaseContrast: Bool, theme: TarvenThemeChoice = .dark) -> NSAppearance? {
    switch theme {
    case .dark: NSAppearance(named: name(increaseContrast: increaseContrast, dark: true))
    case .light: NSAppearance(named: name(increaseContrast: increaseContrast, dark: false))
    case .auto: nil
    }
  }
}

private struct TarvenAppReduceMotionKey: EnvironmentKey {
  static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
  // Native preferences remain authoritative in production. The opt-in DEBUG fixture
  // exercises the same rendering branches without changing macOS preferences.
  private var cinemaAccessibilityFixture: Bool {
    TarvenAccessibilityFixture.enabled
  }

  /// Reactive mirror of `GeneralPreferenceKeys.reduceHeroMotion` injected at the app root.
  var tarvenAppReduceMotion: Bool? {
    get { self[TarvenAppReduceMotionKey.self] }
    set { self[TarvenAppReduceMotionKey.self] = newValue }
  }

  var tarvenReduceTransparency: Bool {
    #if DEBUG
      if auditRenderReduceTransparency { return true }
    #endif
    return accessibilityReduceTransparency || cinemaAccessibilityFixture
  }

  /// The system setting, or Settings › General › Reduce Motion in Tarven.
  var tarvenReduceMotion: Bool {
    accessibilityReduceMotion || cinemaAccessibilityFixture
      || (tarvenAppReduceMotion ?? LibraryDisplayPreferences.reducesMotion())
  }

  var tarvenContrast: ColorSchemeContrast {
    #if DEBUG
      if auditRenderIncreasedContrast { return .increased }
    #endif
    return cinemaAccessibilityFixture ? .increased : colorSchemeContrast
  }
}

#if DEBUG
  // scripts/tools/audit-render-screens.sh draws screens offscreen with these set on the hosting view's
  // environment only; the Mac's own accessibility settings are never changed.
  private struct AuditRenderReduceTransparencyKey: EnvironmentKey {
    static let defaultValue = false
  }
  private struct AuditRenderIncreasedContrastKey: EnvironmentKey {
    static let defaultValue = false
  }

  extension EnvironmentValues {
    var auditRenderReduceTransparency: Bool {
      get { self[AuditRenderReduceTransparencyKey.self] }
      set { self[AuditRenderReduceTransparencyKey.self] = newValue }
    }
    var auditRenderIncreasedContrast: Bool {
      get { self[AuditRenderIncreasedContrastKey.self] }
      set { self[AuditRenderIncreasedContrastKey.self] = newValue }
    }
  }
#endif
