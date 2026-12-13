import SwiftUI
import UIKit

/// Settings › Appearance (DESIGN.md): theme, accent color, corners and home screen icon,
/// kept on this iPhone or iPad.
struct IOSAppearanceSettingsView: View {
  @ObservedObject private var store = IOSAppearanceStore.shared
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  @State private var iconError: String?
  private let standard = IOSAppearance.standard

  var body: some View {
    IOSAdminForm(title: "Appearance") {
      IOSAdminPageHeader(
        page: .appearance,
        text: "Theme, accent color, corners and app icon on this \(IOSDesign.deviceName)."
      )

      Section {
        IOSAppearanceSegmented(
          label: "Theme",
          options: IOSThemeChoice.allCases,
          selection: binding(\.theme),
          title: \.title
        )
        .accessibilityIdentifier("appearance-theme")
      } header: {
        sectionHeader("Theme", reset: resetIfChanged(\.theme))
      } footer: {
        Text("Auto follows this \(IOSDesign.deviceName)'s light or dark setting.")
      }

      Section {
        IOSWrapLayout(horizontalSpacing: 4, verticalSpacing: 4) {
          ForEach(IOSAccentPreset.all) { preset in
            let presetColor = IOSRGB(hex: preset.hex) ?? .fjordBlue
            IOSAccentSwatch(
              color: presetColor,
              name: preset.name,
              selected: store.appearance.accent.hex == preset.hex
            ) {
              store.update { $0.accent = presetColor }
            }
          }
          ColorPicker("Custom color", selection: customColor, supportsOpacity: false)
            .labelsHidden()
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Custom accent color")
            .accessibilityIdentifier("appearance-accent-custom")
        }
        .padding(.vertical, 2)
      } header: {
        sectionHeader("Accent color", reset: resetIfChanged(\.accent))
      } footer: {
        Text(
          "Used for the Play button, selected rows, switches and progress. Only one color is ever on screen."
        )
      }

      Section {
        IOSAppearanceSegmented(
          label: "Corners",
          options: IOSCorners.allCases,
          selection: binding(\.corners),
          title: \.title
        )
        .accessibilityIdentifier("appearance-corners")
      } header: {
        sectionHeader("Corners", reset: resetIfChanged(\.corners))
      } footer: {
        Text("How round windows, artwork and buttons are. Square has no rounding at all.")
      }

      Section {
        appIconPicker
          .accessibilityIdentifier("appearance-app-icon")
        if let iconError {
          Text(iconError)
            .font(IOSType.caption)
            .foregroundStyle(.tarvenWarningText)
        }
      } header: {
        sectionHeader(
          "App icon",
          reset: store.appearance.mark != standard.mark ? { selectIcon(.cabin) } : nil)
      } footer: {
        Text(
          "The home screen icon for Tarven on this \(IOSDesign.deviceName). iOS shows a short confirmation when it changes."
        )
      }
    }
    .onAppear(perform: syncActiveAppIcon)
  }

  @ViewBuilder
  private var appIconPicker: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
      : AnyLayout(HStackLayout(spacing: 10))
    layout {
      ForEach(IOSMarkChoice.allCases) { mark in
        let selected = store.appearance.mark == mark
        Button {
          selectIcon(mark)
        } label: {
          Group {
            if dynamicTypeSize.isAccessibilitySize {
              HStack(spacing: 14) {
                IOSAppIconTile(mark: mark).frame(width: 52, height: 52)
                Text(mark.title)
                  .font(IOSType.bodyEmphasis)
                  .foregroundStyle(.tarvenText)
                Spacer(minLength: 8)
                if selected {
                  TarvenIcon("checkmark", size: 16).foregroundStyle(.tarvenAccentText)
                }
              }
            } else {
              VStack(spacing: 8) {
                IOSAppIconTile(mark: mark).frame(width: 56, height: 56)
                HStack(spacing: 4) {
                  if selected {
                    TarvenIcon("checkmark", size: 13).foregroundStyle(.tarvenAccentText)
                  }
                  Text(mark.title)
                    .font(IOSType.captionEmphasis)
                    .foregroundStyle(
                      selected ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenText)
                    )
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                }
              }
            }
          }
          .padding(10)
          .frame(maxWidth: .infinity)
          .background(
            .tarvenField,
            in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: corners.control, style: .continuous)
              .strokeBorder(
                selected ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenLine),
                lineWidth: selected ? 1.5 : 1)
          }
          .contentShape(RoundedRectangle(cornerRadius: corners.control, style: .continuous))
        }
        .buttonStyle(IOSPlainButtonStyle())
        .accessibilityLabel("\(mark.title) app icon")
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .padding(.vertical, 4)
  }

  @ViewBuilder
  private func sectionHeader(_ title: String, reset: (() -> Void)?) -> some View {
    HStack(spacing: 10) {
      Text(title)
      if let reset {
        Button("Reset", action: reset)
          .font(IOSType.captionEmphasis)
          .foregroundStyle(.tarvenAccentText)
          .textCase(nil)
          .buttonStyle(IOSPlainButtonStyle())
          .accessibilityLabel("Reset \(title.lowercased())")
      }
    }
  }

  private var customColor: Binding<Color> {
    Binding(
      get: { store.appearance.accent.color },
      set: { color in
        guard let rgb = IOSRGB(uiColor: UIColor(color)) else { return }
        store.update { $0.accent = rgb }
      })
  }

  private func resetIfChanged<Value: Equatable>(
    _ path: WritableKeyPath<IOSAppearance, Value>
  ) -> (() -> Void)? {
    guard store.appearance[keyPath: path] != standard[keyPath: path] else { return nil }
    return { store.update { $0[keyPath: path] = standard[keyPath: path] } }
  }

  private func binding<Value>(_ path: WritableKeyPath<IOSAppearance, Value>) -> Binding<Value> {
    Binding(
      get: { store.appearance[keyPath: path] },
      set: { value in store.update { $0[keyPath: path] = value } })
  }

  private func syncActiveAppIcon() {
    guard UIApplication.shared.supportsAlternateIcons else { return }
    let activeName = UIApplication.shared.alternateIconName
    if let match = IOSMarkChoice.allCases.first(where: { $0.alternateIconName == activeName }),
      match != store.appearance.mark
    {
      store.update { $0.mark = match }
    }
  }

  private func selectIcon(_ mark: IOSMarkChoice) {
    let previous = store.appearance.mark
    guard mark != previous else { return }
    iconError = nil
    store.update { $0.mark = mark }
    guard UIApplication.shared.supportsAlternateIcons else { return }
    let targetName = mark.alternateIconName
    Task { @MainActor in
      do {
        try await UIApplication.shared.setAlternateIconName(targetName)
      } catch {
        store.update { $0.mark = previous }
        iconError = "Could not change the app icon right now. Try again."
      }
    }
  }
}

/// Accent preset swatch (DESIGN.md): 28 pt circle inside a 44 pt tap target with a 2 pt `text` ring when chosen.
private struct IOSAccentSwatch: View {
  let color: IOSRGB
  let name: String
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Circle()
        .fill(color.color)
        .frame(width: 28, height: 28)
        .overlay {
          Circle()
            .strokeBorder(
              selected ? AnyShapeStyle(.tarvenText) : AnyShapeStyle(Color.clear), lineWidth: 2
            )
            .padding(-4)
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(IOSPlainButtonStyle())
    .accessibilityLabel(name)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// Segmented control (DESIGN.md): `field` track with 1 px `line`, selected segment filled `accent`
/// with `on-accent` text; falls back to a menu Picker at large Dynamic Type sizes so labels never clip.
private struct IOSAppearanceSegmented<Option: Identifiable & Hashable>: View {
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let label: String
  let options: [Option]
  @Binding var selection: Option
  let title: (Option) -> String

  private var useMenu: Bool {
    dynamicTypeSize.isAccessibilitySize || (options.count > 3 && dynamicTypeSize >= .xxLarge)
  }

  var body: some View {
    if useMenu {
      Picker(label, selection: $selection) {
        ForEach(options) { option in
          Text(title(option)).tag(option)
        }
      }
      .pickerStyle(.menu)
    } else {
      HStack(spacing: 3) {
        ForEach(options) { option in
          let selected = option == selection
          Button {
            withAnimation(IOSMotion.resolved(IOSMotion.quick, reduceMotion: reduceMotion)) {
              selection = option
            }
          } label: {
            Text(title(option))
              .font(IOSType.captionEmphasis)
              .foregroundStyle(
                selected ? AnyShapeStyle(.tarvenOnAccent) : AnyShapeStyle(.tarvenText)
              )
              .lineLimit(1)
              .minimumScaleFactor(0.85)
              .frame(maxWidth: .infinity, minHeight: 38)
              .padding(.horizontal, 6)
              .background(
                selected ? AnyShapeStyle(.tarvenAccent) : AnyShapeStyle(Color.clear),
                in: RoundedRectangle(cornerRadius: max(0, corners.control - 2), style: .continuous)
              )
              .contentShape(
                RoundedRectangle(cornerRadius: max(0, corners.control - 2), style: .continuous))
          }
          .buttonStyle(IOSPlainButtonStyle())
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      .padding(3)
      .background(
        .tarvenField, in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: corners.control, style: .continuous)
          .strokeBorder(.tarvenLine, lineWidth: 1)
      }
    }
  }
}
