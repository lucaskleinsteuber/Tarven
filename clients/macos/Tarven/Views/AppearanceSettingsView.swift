import AppKit
import SwiftUI

/// Settings › Appearance (DESIGN.md): theme, accent colour, corners and app icon, kept on this Mac.
struct AppearanceSettingsSections: View {
  @ObservedObject private var store = TarvenAppearanceStore.shared

  var body: some View {
    TarvenSettingsSection(
      "Theme",
      description: "Dark is Tarven's own look. Auto follows this Mac's light or dark setting."
    ) {
      Picker("Theme", selection: binding(\.theme)) {
        ForEach(TarvenThemeChoice.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      .accessibilityIdentifier("appearance-theme")
    }

    TarvenSettingsSection(
      "Accent colour",
      description: "Used for the selected place, the main button, switches and progress."
    ) {
      HStack(spacing: 12) {
        ForEach(TarvenAccentPreset.all) { preset in
          AccentSwatch(
            color: TarvenRGB(hex: preset.hex) ?? .fjordBlue, name: preset.name,
            selected: store.appearance.accent.hex == preset.hex
          ) {
            store.update { $0.accent = TarvenRGB(hex: preset.hex) ?? .fjordBlue }
          }
        }
        ColorPicker(
          "Custom",
          selection: Binding(
            get: { store.appearance.accent.color },
            set: { color in
              guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
              store.update {
                $0.accent = TarvenRGB(
                  red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
                  blue: Double(rgb.blueComponent))
              }
            }),
          supportsOpacity: false
        )
        .labelsHidden()
        .fixedSize()
        .help("Custom colour")
        .accessibilityIdentifier("appearance-accent-custom")
        Spacer(minLength: 0)
      }
      Text(accentName)
        .font(TarvenType.caption)
        .foregroundStyle(.tarvenTextMuted)
      if store.appearance.accent.hex != TarvenAccentPreset.fjordBlue.hex {
        Button("Reset to fjord blue") {
          store.update {
            $0.accent = TarvenRGB(hex: TarvenAccentPreset.fjordBlue.hex) ?? .fjordBlue
          }
        }
        .buttonStyle(TarvenPlainButtonStyle())
      }
    }

    TarvenSettingsSection(
      "Corners", description: "How round windows, pictures and buttons are."
    ) {
      Picker("Corners", selection: binding(\.corners)) {
        ForEach(TarvenCorners.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      .accessibilityIdentifier("appearance-corners")
      CornerPreview(corners: store.appearance.corners)
    }

    TarvenSettingsSection(
      "App icon",
      description: "The Dock shows this icon while Tarven is open. Finder keeps the cabin."
    ) {
      HStack(spacing: 16) {
        ForEach(TarvenMarkChoice.allCases) { mark in
          Button {
            store.update { $0.mark = mark }
          } label: {
            VStack(spacing: 8) {
              TarvenAppIconTile(mark: mark)
                .frame(width: 64, height: 64)
                .overlay {
                  RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                      store.appearance.mark == mark
                        ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(Color.clear),
                      lineWidth: 2
                    )
                    .padding(-4)
                }
              Text(mark.title)
                .font(TarvenType.caption)
                .foregroundStyle(store.appearance.mark == mark ? .tarvenText : .tarvenTextMuted)
            }
          }
          .buttonStyle(TarvenPressableButtonStyle())
          .accessibilityLabel(mark.title)
          .accessibilityAddTraits(store.appearance.mark == mark ? .isSelected : [])
        }
      }
    }
  }

  private var accentName: String {
    TarvenAccentPreset.all.first { $0.hex == store.appearance.accent.hex }?.name
      ?? "Custom, \(store.appearance.accent.hex)"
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

private struct CornerPreview: View {
  let corners: TarvenCorners

  var body: some View {
    HStack(alignment: .bottom, spacing: 16) {
      RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
        .fill(.tarvenField)
        .overlay {
          RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
            .strokeBorder(.tarvenLine)
        }
        .frame(width: 60, height: 90)
      VStack(alignment: .leading, spacing: 8) {
        Text("Play").padding(.horizontal, 16).frame(height: 32)
          .font(TarvenType.bodyEmphasis)
          .foregroundStyle(.tarvenOnAccent)
          .background(.tarvenAccent, in: RoundedRectangle(cornerRadius: corners.control))
        RoundedRectangle(cornerRadius: corners.control, style: .continuous)
          .fill(.tarvenField)
          .overlay {
            RoundedRectangle(cornerRadius: corners.control, style: .continuous)
              .strokeBorder(.tarvenLine)
          }
          .frame(width: 160, height: 32)
      }
    }
    .accessibilityHidden(true)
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
