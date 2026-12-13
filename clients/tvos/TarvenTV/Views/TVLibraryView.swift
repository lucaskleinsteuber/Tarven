import SwiftUI
import UIKit

/// Poster tile (DESIGN.md › Artwork): artwork with progress pill and markers, title and subtitle
/// underneath. Focused tiles lift to 107 % with a 4 px `accentText` ring 6 px away, and the title
/// shifts down so nothing overlaps.
struct TVPosterLabel: View {
  @Environment(\.isFocused) private var focused
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let item: TVCatalogItem

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: TVCorners.artwork, style: .continuous)
    VStack(alignment: .leading, spacing: 16) {
      ZStack(alignment: .bottom) {
        TVArtworkView(
          artwork: item.poster, width: 640, symbol: item.kind == .series ? "tv" : "film",
          placeholderTitle: item.title)
        if item.isWatched {
          Rectangle().fill(.tarvenScrim).opacity(0.35)
        }
        if let fraction = item.progressFraction {
          TVProgressBar(fraction: fraction).padding(.horizontal, 12).padding(.bottom, 12)
        }
      }
      .aspectRatio(2 / 3, contentMode: .fit)
      .overlay(alignment: .topTrailing) { TVItemBadges(item: item).padding(12) }
      .clipShape(shape)
      .overlay { shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }
      .overlay {
        if focused {
          RoundedRectangle(cornerRadius: TVCorners.artwork + 6, style: .continuous)
            .strokeBorder(.tarvenAccentText, lineWidth: 4)
            .padding(-6)
            .allowsHitTesting(false)
        }
      }
      .scaleEffect(reduceMotion ? 1 : (focused ? 1.07 : 1))
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)

      VStack(alignment: .leading, spacing: 4) {
        Text(item.title)
          .font(TVType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(1)
        Text(subtitle)
          .font(TVType.caption)
          .foregroundStyle(
            item.availabilityMessage != nil
              ? AnyShapeStyle(.tarvenWarningText) : AnyShapeStyle(.tarvenTextMuted)
          )
          .lineLimit(1)
      }
      .offset(y: (!reduceMotion && focused) ? 16 : 0)
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var subtitle: String {
    if let message = item.availabilityMessage { return message }
    if item.kind == .episode {
      let parts = [item.parentTitle, item.episodeLabel].compactMap { $0 }
      if !parts.isEmpty { return parts.joined(separator: "  ") }
    }
    return item.year.map(String.init) ?? item.kindLabel
  }
}

/// Favorite, unavailable and watched markers in the artwork's top-right corner (DESIGN.md).
struct TVItemBadges: View {
  let item: TVCatalogItem
  var body: some View {
    if item.isFavorite || item.availabilityMessage != nil || item.isWatched {
      VStack(spacing: 8) {
        if item.isFavorite { TVArtworkMarker(kind: .favorite) }
        if item.availabilityMessage != nil { TVArtworkMarker(kind: .unavailable) }
        if item.isWatched { TVArtworkMarker(kind: .watched) }
      }
      .accessibilityHidden(true)
    }
  }
}

struct TVArtworkView: View {
  @EnvironmentObject private var model: TVAppModel
  let artwork: TVArtwork?
  let width: Int
  var symbol: String? = "film"
  var placeholderTitle: String? = nil
  @State private var image: UIImage?

  var body: some View {
    ZStack {
      Rectangle().fill(.tarvenField)
      if let image {
        Image(uiImage: image).resizable().scaledToFill()
      } else if let placeholderTitle,
        let initial = placeholderTitle.trimmingCharacters(in: .whitespaces).first
      {
        GeometryReader { geometry in
          Text(String(initial).uppercased())
            .font(TVType.size(max(36, geometry.size.width * 0.34), emphasized: true))
            .foregroundStyle(.tarvenTextMuted)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
      } else if let symbol {
        TarvenIcon(symbol, size: 54)
          .foregroundStyle(.tarvenTextMuted)
          .accessibilityHidden(true)
      }
    }
    .clipped()
    .task(id: key) {
      image = nil
      guard let artwork, let api = model.client, key != nil else { return }
      let sessionID = model.session?.sessionId
      do {
        let decoded = try await model.artwork.image(artwork: artwork, width: requestWidth, api: api)
        guard !Task.isCancelled, model.session?.sessionId == sessionID else { return }
        image = decoded
      } catch {}
    }
  }

  /// The server renders only these widths; any other request is rejected.
  private var requestWidth: Int { [320, 640, 1280, 1920].first { $0 >= width } ?? 1920 }

  private var key: String? {
    guard let artwork, let connection = model.connection, let session = model.session else {
      return nil
    }
    return
      "\(connection.serverID):\(session.sessionId):\(artwork.cacheIdentity):\(artwork.revision ?? 0):\(requestWidth)"
  }
}
