import SwiftUI

/// Settings › Appearance on Apple TV (DESIGN.md): theme, accent colour and corners.
/// App icon is intentionally omitted.
struct TVAppearanceSettingsView: View {
  @ObservedObject private var store = TVAppearanceStore.shared
  @Environment(\.tarvenCorners) private var corners
  private let standard = TVAppearance.standard

  var body: some View {
    HStack(alignment: .top, spacing: 90) {
      VStack(spacing: 26) {
        TarvenIcon("paintpalette", size: 120)
          .foregroundStyle(.tarvenAccentText)
        Text("Appearance")
          .font(TVType.pageTitle)
          .foregroundStyle(.tarvenText)
        Text("Theme, accent colour and corners on this Apple TV.")
          .font(TVType.caption)
          .foregroundStyle(.tarvenTextMuted)
          .multilineTextAlignment(.center)
      }
      .frame(width: 560)
      .padding(.top, 140)

      ScrollView {
        VStack(alignment: .leading, spacing: 44) {
          settingBlock(
            title: "Theme",
            description: "Auto follows this Apple TV's light or dark setting.",
            reset: resetIfChanged(\.theme)
          ) {
            HStack(spacing: 16) {
              ForEach(TVThemeChoice.allCases) { choice in
                let selected = store.appearance.theme == choice
                Button(choice.title) {
                  store.update { $0.theme = choice }
                }
                .buttonStyle(TVButtonStyle(kind: selected ? .primary : .action))
                .accessibilityIdentifier("tv-appearance-theme-\(choice.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
              }
            }
          }
          .focusSection()

          settingBlock(
            title: "Accent colour",
            description:
              "Used for the Play button, selected rows, switches and progress. Only one colour is ever on screen.",
            reset: resetIfChanged(\.accent)
          ) {
            HStack(spacing: 26) {
              ForEach(TVAccentPreset.all) { preset in
                let rgb = TVRGB(hex: preset.hex) ?? .fjordBlue
                TVAccentSwatchButton(
                  color: rgb,
                  name: preset.name,
                  selected: store.appearance.accent.hex == preset.hex
                ) {
                  store.update { $0.accent = rgb }
                }
                .accessibilityIdentifier("tv-appearance-accent-\(preset.id)")
              }
            }
            .padding(.vertical, 10)
          }
          .focusSection()

          settingBlock(
            title: "Corners",
            description:
              "How round windows, artwork and buttons are. Square has no rounding at all.",
            reset: resetIfChanged(\.corners)
          ) {
            HStack(spacing: 16) {
              ForEach(TVCorners.allCases) { choice in
                let selected = store.appearance.corners == choice
                Button(choice.title) {
                  store.update { $0.corners = choice }
                }
                .buttonStyle(TVButtonStyle(kind: selected ? .primary : .action))
                .accessibilityIdentifier("tv-appearance-corners-\(choice.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
              }
            }
          }
          .focusSection()
        }
        .padding(.vertical, 60)
        .padding(.horizontal, 20)
      }
      .scrollClipDisabled()
      .frame(maxWidth: .infinity)
    }
    .padding(.horizontal, TVDesign.pagePadding)
    .background(TVDesign.canvas.ignoresSafeArea())
  }

  @ViewBuilder
  private func settingBlock<Control: View>(
    title: String,
    description: String,
    reset: (() -> Void)?,
    @ViewBuilder control: () -> Control
  ) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .firstTextBaseline, spacing: 24) {
        Text(title)
          .font(TVType.section)
          .foregroundStyle(.tarvenText)
        if let reset {
          Button("Reset", action: reset)
            .buttonStyle(TVPlainButtonStyle())
            .accessibilityLabel("Reset \(title.lowercased())")
        }
      }
      Text(description)
        .font(TVType.caption)
        .foregroundStyle(.tarvenTextMuted)
        .fixedSize(horizontal: false, vertical: true)
      control()
      Rectangle()
        .fill(.tarvenLine)
        .frame(height: 1)
        .padding(.top, 10)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func resetIfChanged<Value: Equatable>(
    _ path: WritableKeyPath<TVAppearance, Value>
  ) -> (() -> Void)? {
    guard store.appearance[keyPath: path] != standard[keyPath: path] else { return nil }
    return { store.update { $0[keyPath: path] = standard[keyPath: path] } }
  }
}

/// Focusable circular accent swatch for Apple TV (DESIGN.md).
private struct TVAccentSwatchButton: View {
  let color: TVRGB
  let name: String
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Circle()
        .fill(color.color)
        .frame(width: 60, height: 60)
        .overlay {
          if selected {
            Circle()
              .strokeBorder(.tarvenText, lineWidth: 3)
              .padding(-7)
          }
        }
    }
    .buttonStyle(TVSwatchButtonStyle())
    .accessibilityLabel(name)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

private struct TVSwatchButtonStyle: ButtonStyle {
  @Environment(\.isFocused) private var focused
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(8)
      .overlay {
        if focused {
          Circle()
            .strokeBorder(.tarvenAccentText, lineWidth: 4)
            .padding(-4)
            .allowsHitTesting(false)
        }
      }
      .opacity(configuration.isPressed ? 0.85 : 1)
      .scaleEffect(reduceMotion ? 1 : (focused ? 1.07 : 1))
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
      .animation(reduceMotion ? nil : TVMotion.press, value: configuration.isPressed)
  }
}
