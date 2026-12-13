import AppKit
import SwiftUI

/// Settings › Appearance (DESIGN.md): theme, accent colour, corners and app icon, kept on this Mac.
struct AppearanceSettingsSections: View {
  @ObservedObject private var store = TarvenAppearanceStore.shared
  private let standard = TarvenAppearance.standard

  var body: some View {
    TarvenSettingsSection(
      "Appearance",
      symbol: "paintpalette",
      description: "Theme, accent colour, corners and app icon on this Mac."
    ) {
      VStack(spacing: 0) {
        TarvenSettingRow(
          title: "Theme", description: "Auto follows this Mac's light or dark setting.",
          reset: resetIfChanged(\.theme)
        ) {
          TarvenSegmented(
            options: TarvenThemeChoice.allCases, selection: binding(\.theme), title: \.title
          )
          .accessibilityIdentifier("appearance-theme")
        }

        TarvenSettingRow(
          title: "Accent colour",
          description:
            "Used for the Play button, selected rows, switches and progress. Only one colour is ever on screen.",
          reset: resetIfChanged(\.accent)
        ) {
          HStack(spacing: 6) {
            ForEach(TarvenAccentPreset.all) { preset in
              AccentSwatch(
                color: TarvenRGB(hex: preset.hex) ?? .fjordBlue, name: preset.name,
                selected: store.appearance.accent.hex == preset.hex
              ) {
                store.update { $0.accent = TarvenRGB(hex: preset.hex) ?? .fjordBlue }
              }
            }
            ColorPicker("Custom colour", selection: customColor, supportsOpacity: false)
              .labelsHidden()
              .fixedSize()
              .help("Custom colour")
              .accessibilityIdentifier("appearance-accent-custom")
          }
        }

        TarvenSettingRow(
          title: "Corners",
          description: "How round windows, artwork and buttons are. Square has no rounding at all.",
          reset: resetIfChanged(\.corners)
        ) {
          TarvenSegmented(
            options: TarvenCorners.allCases, selection: binding(\.corners), title: \.title
          )
          .accessibilityIdentifier("appearance-corners")
        }

        TarvenSettingRow(
          title: "App icon",
          description: "The picture for Tarven in the Dock while it is open.",
          reset: resetIfChanged(\.mark)
        ) {
          TarvenSegmented(
            options: TarvenMarkChoice.allCases, selection: binding(\.mark), title: \.title
          )
          .accessibilityIdentifier("appearance-app-icon")
        }
      }
    }
  }

  private var customColor: Binding<Color> {
    Binding(
      get: { store.appearance.accent.color },
      set: { color in
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        store.update {
          $0.accent = TarvenRGB(
            red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
            blue: Double(rgb.blueComponent))
        }
      })
  }

  private func resetIfChanged<Value: Equatable>(
    _ path: WritableKeyPath<TarvenAppearance, Value>
  ) -> (() -> Void)? {
    guard store.appearance[keyPath: path] != standard[keyPath: path] else { return nil }
    return { store.update { $0[keyPath: path] = standard[keyPath: path] } }
  }

  private func binding<Value>(_ path: WritableKeyPath<TarvenAppearance, Value>) -> Binding<Value> {
    Binding(
      get: { store.appearance[keyPath: path] },
      set: { value in store.update { $0[keyPath: path] = value } })
  }
}

private struct AccentSwatch: View {
  let color: TarvenRGB
  let name: String
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Circle()
        .fill(color.color)
        .frame(width: 28, height: 28)
        .overlay {
          Circle().strokeBorder(
            selected ? AnyShapeStyle(.tarvenText) : AnyShapeStyle(Color.clear), lineWidth: 2
          )
          .padding(-4)
        }
        .padding(4)
    }
    .buttonStyle(TarvenPressableButtonStyle())
    .help(name)
    .accessibilityLabel(name)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// The app icon: the white mark on a slate tile (DESIGN.md › App icon).
struct TarvenAppIconTile: View {
  let mark: TarvenMarkChoice

  var body: some View {
    GeometryReader { geometry in
      let side = min(geometry.size.width, geometry.size.height)
      ZStack {
        RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
          .fill(Color(red: 28 / 255, green: 38 / 255, blue: 46 / 255))
        TarvenMarkShape(mark: mark)
          .fill(.white, style: FillStyle(eoFill: true))
          .frame(width: side * 0.57, height: side * 0.57)
      }
      .frame(width: side, height: side)
    }
    .aspectRatio(1, contentMode: .fit)
  }
}

/// The three marks from DESIGN.md, drawn on a 32-unit grid.
struct TarvenMarkShape: Shape {
  let mark: TarvenMarkChoice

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

/// The Dock icon while Tarven runs: the bundle's own for the cabin, a drawn tile for the others.
@MainActor
enum TarvenDockIcon {
  static func apply(_ mark: TarvenMarkChoice) {
    guard mark != .cabin else {
      NSApp?.applicationIconImage = nil
      return
    }
    let renderer = ImageRenderer(
      content: TarvenAppIconTile(mark: mark).padding(52).frame(width: 512, height: 512))
    renderer.scale = 2
    if let image = renderer.nsImage { NSApp?.applicationIconImage = image }
  }
}
