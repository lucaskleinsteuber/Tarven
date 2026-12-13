import SwiftUI

/// The actual identity being edited, separate from the controls that choose a picture.
struct IOSAdminProfileIdentity: View {
  let name: String
  let role: String
  let picture: String?
  var id: UUID?
  var pictureRevision: Int64 = 0

  private var shownName: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "New profile" : trimmed
  }

  var body: some View {
    HStack(spacing: 16) {
      IOSProfilePicture(
        id: id, name: shownName, size: 72, pictureKey: picture,
        pictureRevision: pictureRevision)
      VStack(alignment: .leading, spacing: 4) {
        Text(shownName).font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
        Text(IOSAdminText.role(role)).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
      }
    }
    .padding(.vertical, 8)
    .accessibilityElement(children: .combine)
  }
}

/// Keep the name label visible after the field has a value.
struct IOSAdminProfileNameField: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Binding var name: String

  var body: some View {
    LabeledContent("Name") {
      TextField("Name", text: $name, prompt: Text("Required"))
        .textContentType(.name)
        .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
    }
  }
}

/// Built-in picture controls: colors show colors, symbols show symbols. The profile above
/// previews the result, so this grid does not repeat a whole decorated avatar in every cell.
struct IOSAdminPicturePicker: View {
  @Environment(\.tarvenAppearance) private var appearance
  @Environment(\.tarvenCorners) private var corners
  @Binding var selection: String?
  let name: String
  @State private var palette = IOSProfilePictures.palettes[0]

  private var parsed: (symbol: String, palette: String)? { IOSProfilePictures.parse(selection) }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 6) {
        Text("Color").font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 4) {
            ForEach(IOSProfilePictures.palettes, id: \.self) { color in
              colorButton(color)
            }
          }
        }
      }
      VStack(alignment: .leading, spacing: 8) {
        Text("Symbol").font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 44, maximum: 52), spacing: 8)],
          alignment: .leading, spacing: 8
        ) {
          symbolButton(nil)
          ForEach(IOSProfilePictures.symbols, id: \.self) { symbol in symbolButton(symbol) }
        }
      }
    }
    .padding(.vertical, 6)
    .onAppear { if let parsed { palette = parsed.palette } }
    .onChange(of: selection) { _, _ in if let parsed { palette = parsed.palette } }
  }

  private func colorButton(_ color: String) -> some View {
    let colors = IOSProfilePicture.namedPalette(color)
    let selected = parsed?.palette == color
    return Button {
      palette = color
      selection = IOSProfilePictures.builtin(symbol: parsed?.symbol ?? "star", palette: color)
    } label: {
      Circle()
        .fill(LinearGradient(colors: [colors.0, colors.1], startPoint: .top, endPoint: .bottom))
        .overlay {
          if selected {
            TarvenIcon("checkmark", size: 14)
              .foregroundStyle(.white)
          }
        }
        .frame(width: 30, height: 30)
        .padding(3)
        .overlay {
          if selected {
            Circle().strokeBorder(.tarvenText, lineWidth: 2)
          }
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(IOSPlainButtonStyle())
    .accessibilityLabel("\(color.capitalized) color")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func symbolButton(_ symbol: String?) -> some View {
    let selected = symbol.map { parsed?.symbol == $0 } ?? (selection == nil)
    let color: AnyShapeStyle =
      selected ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenText)
    return Button {
      selection = symbol.map { IOSProfilePictures.builtin(symbol: $0, palette: palette) }
    } label: {
      Group {
        if let symbol {
          if symbol == "rocket" {
            IOSRocketShape().fill(color, style: FillStyle(eoFill: true))
              .frame(width: 24, height: 24)
          } else {
            Image(systemName: IOSProfilePictures.systemImage(for: symbol))
              .font(IOSType.fixed(22))
          }
        } else {
          Text(IOSProfileColor.initial(of: name.isEmpty ? "A" : name))
            .font(IOSType.fixed(22, emphasized: true))
        }
      }
      .foregroundStyle(color)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(
        selected
          ? AnyShapeStyle(appearance.accent.color.opacity(0.14)) : AnyShapeStyle(.tarvenField),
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
    .accessibilityLabel(Self.symbolLabel(symbol))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private static func symbolLabel(_ symbol: String?) -> String {
    guard let symbol else { return "Use initial" }
    switch symbol {
    case "gamecontroller": return "Game controller"
    default: return symbol.capitalized
    }
  }
}
