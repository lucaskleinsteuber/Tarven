import SwiftUI

/// Visual tokens and shared building blocks for Apple TV (DESIGN.md).
/// Colours come from `TVTheme` (`TVColor` / `TVDynamicColor`), corners are fixed at Medium
/// (`TVCorners`), type uses `TVType` (nothing below 23 pt), and icons use `TarvenIcon`.
enum TVDesign {
  static let canvas = TVDynamicColor.color(.window)
  static let canvasTop = TVDynamicColor.color(.window)
  static let surface = TVDynamicColor.color(.field)
  static let cardRadius: CGFloat = TVCorners.artwork
  static let panelRadius: CGFloat = TVCorners.panel
  static let controlRadius: CGFloat = TVCorners.control
  static let pagePadding: CGFloat = 80
  static let posterWidth: CGFloat = 250
  static let landscapeWidth: CGFloat = 470
  static let iconButtonGlyphSize: CGFloat = 26
}

/// Plain metadata words separated by 16 pt of space instead of dots (DESIGN.md › Title pages).
struct TVMetadataLine: View {
  let parts: [String]
  var onArtwork = false

  var body: some View {
    if !parts.isEmpty {
      HStack(spacing: 16) {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
          Text(part)
        }
      }
      .font(TVType.caption)
      .foregroundStyle(
        onArtwork ? AnyShapeStyle(TVPalette.heroMetadata) : AnyShapeStyle(.tarvenTextMuted)
      )
      .lineLimit(1)
    }
  }
}

/// Section title (38 pt weight 500) with its quiet item count (25 pt `textMuted`).
struct TVSectionHeader: View {
  let title: String
  var count: Int?
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 14) {
      Text(title)
        .font(TVType.section)
        .foregroundStyle(.tarvenText)
      if let count {
        Text("\(count)")
          .font(TVType.caption)
          .monospacedDigit()
          .foregroundStyle(.tarvenTextMuted)
      }
    }
  }
}

/// Progress on artwork: a 4 px pill, white 28 % track, `accentText` fill (white in light mode).
struct TVProgressBar: View {
  let fraction: Double
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.white.opacity(0.28))
        Capsule()
          .fill(colorScheme == .dark ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.white))
          .frame(width: geometry.size.width * min(1, max(0, fraction)))
      }
    }
    .frame(height: 4)
    .accessibilityHidden(true)
  }
}

/// Watched (accent circle with a check), favourite (scrim circle with a star), and unavailable
/// markers on artwork (DESIGN.md › Artwork).
struct TVArtworkMarker: View {
  enum Kind { case watched, favorite, unavailable }
  let kind: Kind

  var body: some View {
    switch kind {
    case .watched:
      TarvenIcon("checkmark", size: 18)
        .foregroundStyle(.tarvenOnAccent)
        .frame(width: 34, height: 34)
        .background(.tarvenAccent, in: Circle())
        .accessibilityLabel("Watched")
    case .favorite:
      TarvenIcon("star", size: 20)
        .foregroundStyle(.white)
        .frame(width: 36, height: 36)
        .background(.tarvenScrim.opacity(0.6), in: Circle())
        .accessibilityLabel("Favorite")
    case .unavailable:
      TarvenIcon("exclamationmark", size: 18)
        .foregroundStyle(.black)
        .frame(width: 34, height: 34)
        .background(.tarvenWarningText, in: Circle())
    }
  }
}

extension TVCatalogItem {
  var progressFraction: Double? {
    guard let progress, progress.durationMilliseconds > 0, !progress.isCompleted,
      progress.positionMilliseconds > 0
    else { return nil }
    return Double(progress.positionMilliseconds) / Double(progress.durationMilliseconds)
  }
  var isWatched: Bool { watchState == "completed" || progress?.isCompleted == true }
  var kindLabel: String {
    switch kind {
    case .series: "TV show"
    case .episode: "Episode"
    case .movie: "Movie"
    default: "Video"
    }
  }
}

/// Unfocused content stays quiet; press dims to 85 % without scaling.
struct TVContentButtonStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.85 : 1)
      .animation(reduceMotion ? nil : TVMotion.press, value: configuration.isPressed)
  }
}

/// Focus style for artwork tiles and cards: lifts to 107 % with a 4 px `accentText` outline
/// 6 px away, no shadow or glow, and press dims to 85 % (DESIGN.md 311).
struct TVCardButtonStyle: ButtonStyle {
  var cornerRadius: CGFloat = TVCorners.artwork
  var liftScale: CGFloat = 1.07
  @Environment(\.isFocused) private var focused
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .overlay {
        if focused {
          RoundedRectangle(cornerRadius: cornerRadius + 6, style: .continuous)
            .strokeBorder(.tarvenAccentText, lineWidth: 4)
            .padding(-6)
            .allowsHitTesting(false)
        }
      }
      .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .scaleEffect(reduceMotion ? 1 : (focused ? liftScale : 1))
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
      .animation(reduceMotion ? nil : TVMotion.press, value: configuration.isPressed)
  }
}

/// Apple TV buttons (DESIGN.md › Buttons & Focus):
/// `primary` is `accent` fill with `onAccent` text; `action` and `row` are `field` fill with a
/// 1 px `line` and `text` label; `onArtwork` is white at 14 % over the hero scrim; `destructive`
/// is `danger` red; `icon` is a 64 pt circle. Focused buttons lift to 107 % (103 % on wide rows)
/// and show a 4 px `accentText` outline 6 px away; press dims to 85 %.
struct TVButtonStyle: ButtonStyle {
  enum Kind { case action, primary, onArtwork, destructive, icon, row }
  var kind: Kind = .action
  @Environment(\.isFocused) private var focused
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    let lift: CGFloat = kind == .row ? 1.03 : 1.07
    return configuration.label
      .font(TVType.bodyEmphasis)
      .padding(.horizontal, kind == .icon || kind == .row ? 0 : 32)
      .frame(width: kind == .icon ? 64 : nil, height: kind == .icon ? 64 : nil)
      .frame(minHeight: kind == .icon || kind == .row ? nil : 64)
      .foregroundStyle(foregroundStyle)
      .background { background(shape: shape) }
      .overlay {
        if focused {
          if kind == .icon {
            Circle()
              .strokeBorder(.tarvenAccentText, lineWidth: 4)
              .padding(-6)
              .allowsHitTesting(false)
          } else {
            RoundedRectangle(cornerRadius: corners.control + 6, style: .continuous)
              .strokeBorder(.tarvenAccentText, lineWidth: 4)
              .padding(-6)
              .allowsHitTesting(false)
          }
        }
      }
      .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .scaleEffect(reduceMotion ? 1 : (focused ? lift : 1))
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
      .animation(reduceMotion ? nil : TVMotion.press, value: configuration.isPressed)
  }

  private var foregroundStyle: AnyShapeStyle {
    switch kind {
    case .primary: AnyShapeStyle(.tarvenOnAccent)
    case .action, .row: AnyShapeStyle(.tarvenText)
    case .onArtwork: AnyShapeStyle(TVPalette.heroText)
    case .destructive, .icon: AnyShapeStyle(.white)
    }
  }

  @ViewBuilder
  private func background(shape: RoundedRectangle) -> some View {
    switch kind {
    case .primary:
      shape.fill(.tarvenAccent)
    case .action, .row:
      shape.fill(.tarvenField)
        .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    case .onArtwork:
      shape.fill(Color.white.opacity(0.14))
    case .destructive:
      shape.fill(.tarvenDanger)
    case .icon:
      Circle()
        .fill(.tarvenScrim.opacity(0.55))
        .overlay { Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }
    }
  }
}

/// Text-only action in `accentText` (e.g. "Forgot PIN?", "Choose another profile") that shows
/// the 4 px `accentText` focus outline when focused on Apple TV.
struct TVPlainButtonStyle: ButtonStyle {
  var muted = false
  @Environment(\.isFocused) private var focused
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    configuration.label
      .font(muted ? TVType.body : TVType.bodyEmphasis)
      .foregroundStyle(muted ? AnyShapeStyle(.tarvenTextMuted) : AnyShapeStyle(.tarvenAccentText))
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .background {
        if focused {
          shape.fill(.tarvenField)
        }
      }
      .overlay {
        if focused {
          RoundedRectangle(cornerRadius: corners.control + 6, style: .continuous)
            .strokeBorder(.tarvenAccentText, lineWidth: 4)
            .padding(-6)
            .allowsHitTesting(false)
        }
      }
      .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .scaleEffect(reduceMotion ? 1 : (focused ? 1.07 : 1))
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
      .animation(reduceMotion ? nil : TVMotion.press, value: configuration.isPressed)
  }
}
