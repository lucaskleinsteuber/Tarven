import SwiftUI
import UIKit

/// Visual tokens and shared building blocks for iPhone and iPad (DESIGN.md).
/// Colours come from `IOSTheme` (`IOSColor` / `IOSDynamicColor`), corners from
/// `@Environment(\.tarvenCorners)`, type from `IOSType`, and icons from `TarvenIcon`.
@MainActor
enum IOSDesign {
  static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  /// "iPad" or "iPhone", for text that names this device.
  static var deviceName: String { isPad ? "iPad" : "iPhone" }

  static let canvas = IOSDynamicColor.color(.window)
  static let surface = IOSDynamicColor.color(.field)
  static let raised = IOSDynamicColor.color(.field)
  static let hairline = IOSDynamicColor.color(.line)
  /// Row fill for grouped forms and lists: deep Nordic slate in dark mode, white in light mode.
  static let groupedRowBackground = Color(
    uiColor: UIColor { traits in
      if traits.userInterfaceStyle == .dark {
        return IOSPalette(dark: true, accentColor: .fjordBlue).rgb(.sidebar).uiColor
      }
      return .white
    })

  /// The side margin of every screen, adapting to compact iPad Slide Over / Split View.
  static var margin: CGFloat { isPad ? 28 : 16 }
  static func margin(for sizeClass: UserInterfaceSizeClass?) -> CGFloat {
    IOSLayoutMetrics.margin(isRegularWidth: sizeClass == .regular)
  }

  /// Default Medium artwork radius for non-environment contexts; views read `@Environment(\.tarvenCorners)`.
  static let cardRadius: CGFloat = IOSCorners.medium.artwork
  static var posterWidth: CGFloat { isPad ? 150 : 112 }
  static func posterWidth(
    for sizeClass: UserInterfaceSizeClass?, typeSize: DynamicTypeSize
  ) -> CGFloat {
    IOSLayoutMetrics.posterWidth(
      isRegularWidth: sizeClass == .regular, isAccessibilitySize: typeSize.isAccessibilitySize)
  }

  static var landscapeWidth: CGFloat { isPad ? 340 : 272 }
  static func landscapeWidth(
    for sizeClass: UserInterfaceSizeClass?, availableWidth: CGFloat? = nil
  ) -> CGFloat {
    IOSLayoutMetrics.landscapeCardWidth(
      isRegularWidth: sizeClass == .regular, availableWidth: availableWidth)
  }

  static func wideCardWidth(
    for sizeClass: UserInterfaceSizeClass?, availableWidth: CGFloat? = nil
  ) -> CGFloat {
    IOSLayoutMetrics.wideCardWidth(
      isRegularWidth: sizeClass == .regular, availableWidth: availableWidth)
  }

  static var shelfSpacing: CGFloat { isPad ? 16 : 14 }
  static func shelfSpacing(for sizeClass: UserInterfaceSizeClass?) -> CGFloat {
    sizeClass == .regular ? 16 : 14
  }

  /// Poster grids: three columns on an iPhone in portrait, more where there is room, and wider
  /// columns at accessibility text sizes so titles do not break into narrow fragments.
  static var gridColumns: [GridItem] {
    [GridItem(.adaptive(minimum: isPad ? 140 : 100), spacing: 14, alignment: .top)]
  }

  static func gridColumns(
    for sizeClass: UserInterfaceSizeClass?, typeSize: DynamicTypeSize
  ) -> [GridItem] {
    let minimum = IOSLayoutMetrics.posterGridMinimum(
      isRegularWidth: sizeClass == .regular, isAccessibilitySize: typeSize.isAccessibilitySize)
    return [GridItem(.adaptive(minimum: minimum), spacing: 14, alignment: .top)]
  }
}

/// Adds a Done button above number pads, which have no Return key on iPhone.
struct IOSNumberPadDoneToolbar: ViewModifier {
  let action: () -> Void
  func body(content: Content) -> some View {
    content.toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done", action: action)
      }
    }
  }
}

extension View {
  func iosNumberPadDone(_ action: @escaping () -> Void) -> some View {
    modifier(IOSNumberPadDoneToolbar(action: action))
  }
}

/// Plain metadata words separated by 16 pt of space instead of dots (DESIGN.md › Title pages),
/// wrapping cleanly across lines on narrow screens and large Dynamic Type sizes.
struct IOSMetadataLine: View {
  let parts: [String]
  var onArtwork = false
  var alignment: HorizontalAlignment = .leading

  var body: some View {
    if !parts.isEmpty {
      IOSWrapLayout(horizontalSpacing: 16, verticalSpacing: 4, alignment: alignment) {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
          Text(part)
        }
      }
      .font(IOSType.caption)
      .foregroundStyle(
        onArtwork ? AnyShapeStyle(IOSPalette.heroMetadata) : AnyShapeStyle(.tarvenTextMuted)
      )
    }
  }
}

/// Flows short items horizontally and wraps to the next line when the container is narrower.
struct IOSWrapLayout: Layout {
  var horizontalSpacing: CGFloat = 16
  var verticalSpacing: CGFloat = 4
  var alignment: HorizontalAlignment = .leading

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let maxWidth = proposal.width ?? .infinity
    let rows = arrange(maxWidth: maxWidth, subviews: subviews)
    let width = rows.map(\.width).max() ?? 0
    let height =
      rows.map(\.height).reduce(0, +)
      + CGFloat(max(0, rows.count - 1)) * verticalSpacing
    return CGSize(width: min(width, maxWidth), height: height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let rows = arrange(maxWidth: bounds.width, subviews: subviews)
    var y = bounds.minY
    for row in rows {
      var x: CGFloat
      switch alignment {
      case .center: x = bounds.minX + max(0, (bounds.width - row.width) / 2)
      case .trailing: x = bounds.maxX - row.width
      default: x = bounds.minX
      }
      for entry in row.entries {
        let subProposal = ProposedViewSize(
          width: min(entry.size.width, bounds.width), height: entry.size.height)
        subviews[entry.index].place(
          at: CGPoint(x: x, y: y + (row.height - entry.size.height) / 2),
          anchor: .topLeading, proposal: subProposal)
        x += entry.size.width + horizontalSpacing
      }
      y += row.height + verticalSpacing
    }
  }

  private struct Row {
    struct Entry {
      let index: Int
      let size: CGSize
    }
    var entries: [Entry] = []
    var width: CGFloat = 0
    var height: CGFloat = 0
  }

  private func arrange(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
    var rows: [Row] = []
    var current = Row()
    for (index, subview) in subviews.enumerated() {
      let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
      let added = current.entries.isEmpty ? size.width : horizontalSpacing + size.width
      if !current.entries.isEmpty && current.width + added > maxWidth {
        rows.append(current)
        current = Row()
      }
      if !current.entries.isEmpty { current.width += horizontalSpacing }
      current.entries.append(.init(index: index, size: size))
      current.width += size.width
      current.height = max(current.height, size.height)
    }
    if !current.entries.isEmpty { rows.append(current) }
    return rows
  }
}

/// A shelf title with its quiet item count and, when the shelf continues, "See all".
struct IOSSectionHeader<Destination: View>: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var typeSize
  let title: String
  var count: Int?
  let destination: Destination?

  var body: some View {
    let margin = IOSDesign.margin(for: sizeClass)
    Group {
      if typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 6) {
          heading
          seeAll
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          heading
          Spacer(minLength: 8)
          seeAll
        }
      }
    }
    .padding(.horizontal, margin)
    .accessibilityElement(children: .contain)
  }

  private var heading: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(title)
        .font(IOSType.section)
        .foregroundStyle(.tarvenText)
        .accessibilityAddTraits(.isHeader)
      if let count {
        Text("\(count)")
          .font(IOSType.caption)
          .monospacedDigit()
          .foregroundStyle(.tarvenTextMuted)
      }
    }
  }

  @ViewBuilder
  private var seeAll: some View {
    if let destination {
      NavigationLink {
        destination
      } label: {
        HStack(spacing: 4) {
          Text("See all")
          TarvenIcon("chevron.right", size: 16).accessibilityHidden(true)
        }
        .font(IOSType.captionEmphasis)
        .foregroundStyle(.tarvenAccentText)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(IOSContentButtonStyle())
      .accessibilityLabel("See all \(title)")
    }
  }
}

extension IOSSectionHeader where Destination == EmptyView {
  init(title: String, count: Int? = nil) {
    self.init(title: title, count: count, destination: nil)
  }
}

/// Progress pill: on artwork uses a white 28 % track and `accentText` (dark) / white (light)
/// fill (DESIGN.md › Artwork); on the page canvas uses `line` and `accent` so it reads in both
/// themes.
struct IOSProgressBar: View {
  let fraction: Double
  var onArtwork = true
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        Capsule()
          .fill(onArtwork ? AnyShapeStyle(Color.white.opacity(0.28)) : AnyShapeStyle(.tarvenLine))
        Capsule()
          .fill(fillStyle)
          .frame(width: geometry.size.width * min(1, max(0, fraction)))
      }
    }
    .frame(height: 4)
    .accessibilityHidden(true)
  }

  private var fillStyle: AnyShapeStyle {
    guard onArtwork else { return AnyShapeStyle(.tarvenAccent) }
    return colorScheme == .dark ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.white)
  }
}

/// Watched (24 pt accent circle with a check), favourite (26 pt scrim circle with a star), and
/// unavailable markers on artwork (DESIGN.md › Artwork).
struct IOSArtworkMarker: View {
  enum Kind { case watched, favorite, unavailable }
  let kind: Kind

  var body: some View {
    switch kind {
    case .watched:
      TarvenIcon("checkmark", size: 13)
        .foregroundStyle(.tarvenOnAccent)
        .frame(width: 24, height: 24)
        .background(.tarvenAccent, in: Circle())
        .accessibilityLabel("Watched")
    case .favorite:
      TarvenIcon("star", size: 14)
        .foregroundStyle(.white)
        .frame(width: 26, height: 26)
        .background(.tarvenScrim.opacity(0.6), in: Circle())
        .accessibilityLabel("Favorite")
    case .unavailable:
      TarvenIcon("exclamationmark", size: 13)
        .foregroundStyle(.black)
        .frame(width: 24, height: 24)
        .background(.tarvenWarningText, in: Circle())
    }
  }
}

/// A horizontal shelf with the screen margin on both ends.
struct IOSShelf<Content: View>: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @ViewBuilder let content: Content
  var body: some View {
    ScrollView(.horizontal) {
      LazyHStack(alignment: .top, spacing: IOSDesign.shelfSpacing(for: sizeClass)) { content }
        .padding(.horizontal, IOSDesign.margin(for: sizeClass))
    }
    .scrollIndicators(.hidden)
    .scrollClipDisabled()
  }
}

extension IOSCatalogItem {
  var progressFraction: Double? {
    guard let progress, progress.durationMilliseconds > 0, !progress.isCompleted,
      progress.positionMilliseconds > 0
    else { return nil }
    return Double(progress.positionMilliseconds) / Double(progress.durationMilliseconds)
  }
  var isWatched: Bool { watchState == "completed" || progress?.isCompleted == true }
}

/// Cards and plain buttons dim to 85 % while pressed; nothing scales or bounces (DESIGN.md › Motion).
struct IOSContentButtonStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.85 : 1)
      .animation(reduceMotion ? nil : IOSMotion.press, value: configuration.isPressed)
  }
}

/// iOS buttons in Tarven's look (DESIGN.md › Buttons):
/// `primary` is an accent fill with `onAccent` label; `secondary` is `field` with a 1 px `line`;
/// `onArtwork` is white at 14 % over the hero scrim; `destructive` is `danger` red;
/// `icon` is a circular button over artwork or surfaces; `row` is a plain full-width cell.
struct IOSButtonStyle: ButtonStyle {
  enum Kind { case primary, secondary, onArtwork, destructive, icon, row }
  var kind: Kind = .secondary
  var fullWidth = false
  @Environment(\.isEnabled) private var enabled
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  func makeBody(configuration: Configuration) -> some View {
    // Allow labels to wrap on narrow widths and larger text sizes instead of ending in "…".
    let wraps = kind != .icon && (typeSize.isAccessibilitySize || typeSize >= .xLarge)
    let controlShape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    configuration.label
      .font(kind == .row ? IOSType.body : IOSType.bodyEmphasis)
      .dynamicTypeSize(
        kind == .icon ? (...DynamicTypeSize.xxxLarge) : (...DynamicTypeSize.accessibility5)
      )
      .lineLimit(kind == .icon ? 1 : (typeSize.isAccessibilitySize ? nil : (wraps ? 2 : 1)))
      .multilineTextAlignment(kind == .row ? .leading : .center)
      .padding(.horizontal, kind == .icon || kind == .row ? 0 : 20)
      .padding(.vertical, wraps && kind != .row ? 10 : 0)
      .frame(maxWidth: fullWidth ? .infinity : nil)
      .frame(width: kind == .icon ? 48 : nil, height: kind == .icon ? 48 : nil)
      .frame(minHeight: kind == .icon ? nil : (kind == .row ? 44 : 48))
      .foregroundStyle(foregroundStyle)
      .background {
        switch kind {
        case .primary:
          controlShape.fill(.tarvenAccent)
        case .secondary:
          controlShape.fill(.tarvenField)
            .overlay { controlShape.strokeBorder(.tarvenLine, lineWidth: 1) }
        case .onArtwork:
          controlShape.fill(Color.white.opacity(0.14))
        case .destructive:
          controlShape.fill(.tarvenDanger)
        case .icon:
          Circle().fill(.tarvenScrim.opacity(0.55))
            .overlay { Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }
        case .row:
          Color.clear
        }
      }
      .contentShape(kind == .icon ? AnyShape(Circle()) : AnyShape(controlShape))
      .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .animation(reduceMotion ? nil : IOSMotion.press, value: configuration.isPressed)
  }

  private var foregroundStyle: AnyShapeStyle {
    switch kind {
    case .primary: AnyShapeStyle(.tarvenOnAccent)
    case .secondary, .row: AnyShapeStyle(.tarvenText)
    case .onArtwork: AnyShapeStyle(IOSPalette.heroText)
    case .destructive, .icon: AnyShapeStyle(.white)
    }
  }
}

/// Plain text action in `accentText` (Reset, Forgot PIN?).
struct IOSPlainButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(IOSType.bodyEmphasis)
      .foregroundStyle(.tarvenAccentText)
      .contentShape(Rectangle())
      .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .animation(reduceMotion ? nil : IOSMotion.press, value: configuration.isPressed)
  }
}

/// Native iOS switch tinted with the user's accent colour (DESIGN.md › Controls).
struct IOSSwitchToggleStyle: ToggleStyle {
  @Environment(\.tarvenAppearance) private var appearance

  func makeBody(configuration: Configuration) -> some View {
    Toggle(isOn: configuration.$isOn) { configuration.label }
      .toggleStyle(.switch)
      .tint(appearance.accent.color)
  }
}

/// One setting row (DESIGN.md › Settings): title, optional Reset link, one-line explanation,
/// control below or trailing depending on available width, separated by a 1 px `line`.
struct IOSSettingRow<Control: View>: View {
  let title: String
  let description: String
  var reset: (() -> Void)? = nil
  var stackControl = false
  @ViewBuilder let control: () -> Control
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if stackControl || typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 10) {
          header
          control()
        }
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .center, spacing: 16) {
            header
            Spacer(minLength: 8)
            control()
          }
          VStack(alignment: .leading, spacing: 10) {
            header
            control()
          }
        }
      }
    }
    .padding(.vertical, 14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .bottom) {
      Rectangle().fill(.tarvenLine).frame(height: 1)
    }
    .accessibilityElement(children: .contain)
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 12) {
        Text(title)
          .font(IOSType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
        if let reset {
          Button("Reset", action: reset)
            .buttonStyle(IOSPlainButtonStyle())
            .underline()
            .frame(minHeight: 44)
            .accessibilityLabel("Reset \(title)")
        }
      }
      Text(description)
        .font(IOSType.caption)
        .foregroundStyle(.tarvenTextMuted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: 620, alignment: .leading)
  }
}

/// A segmented choice (DESIGN.md › Controls): `field` track with a 1 px `line`, the chosen
/// segment filled with `accent` and `onAccent` text. Stacks cleanly at large text sizes.
struct IOSSegmented<Value: Hashable>: View {
  let options: [Value]
  @Binding var selection: Value
  let title: (Value) -> String
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let outer = RoundedRectangle(cornerRadius: corners.control + 3, style: .continuous)
    Group {
      if typeSize.isAccessibilitySize {
        stackedOptions
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
              segmentButton(option, expand: false)
            }
          }
          stackedOptions
        }
      }
    }
    .padding(3)
    .background(.tarvenField, in: outer)
    .overlay { outer.strokeBorder(.tarvenLine, lineWidth: 1) }
    .animation(reduceMotion ? nil : IOSMotion.quick, value: selection)
  }

  private var stackedOptions: some View {
    VStack(spacing: 2) {
      ForEach(options, id: \.self) { option in
        segmentButton(option, expand: true)
      }
    }
  }

  private func segmentButton(_ option: Value, expand: Bool) -> some View {
    let chosen = option == selection
    return Button {
      selection = option
    } label: {
      Text(title(option))
        .font(IOSType.captionEmphasis)
        .foregroundStyle(
          chosen ? AnyShapeStyle(.tarvenOnAccent) : AnyShapeStyle(.tarvenTextMuted)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: expand ? .infinity : nil, minHeight: 38)
        .background(
          RoundedRectangle(cornerRadius: corners.control, style: .continuous)
            .fill(chosen ? AnyShapeStyle(.tarvenAccent) : AnyShapeStyle(Color.clear))
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(IOSContentButtonStyle())
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

/// A scroll view whose content sits in the middle while it fits, and scrolls from the top when it
/// doesn't (large text sizes), instead of being squeezed to one screen and ending in "…".
struct IOSCenteredScrollView<Content: View>: View {
  @ViewBuilder var content: Content
  @State private var visibleHeight: CGFloat = 0

  var body: some View {
    ScrollView {
      content.frame(maxWidth: .infinity, minHeight: visibleHeight)
    }
    .onScrollGeometryChange(for: CGFloat.self) { geometry in
      geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
    } action: { _, height in
      visibleHeight = max(0, height)
    }
    .scrollBounceBehavior(.basedOnSize)
  }
}
