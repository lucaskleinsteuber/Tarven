import SwiftUI
import UIKit

/// A poster with its title and year below (DESIGN.md › Artwork).
struct IOSPosterLabel: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  let item: IOSCatalogItem

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    VStack(alignment: .leading, spacing: 6) {
      ZStack(alignment: .bottom) {
        IOSArtworkView(
          artwork: item.poster, width: 320,
          symbol: item.kind == .series || item.kind == .episode ? "tv" : "film",
          placeholderTitle: item.parentTitle ?? item.title)
        if item.isWatched {
          Rectangle().fill(.tarvenScrim).opacity(0.35)
        }
        if let fraction = item.progressFraction {
          IOSProgressBar(fraction: fraction).padding(.horizontal, 8).padding(.bottom, 8)
        }
      }
      .aspectRatio(2 / 3, contentMode: .fit)
      .overlay(alignment: .topTrailing) { IOSItemBadges(item: item).padding(6) }
      .clipShape(shape)
      .overlay { shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1) }

      VStack(alignment: .leading, spacing: 2) {
        Text(item.title)
          .font(IOSType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        Text(item.cardSubtitle)
          .font(IOSType.caption)
          .foregroundStyle(.tarvenTextMuted)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : (item.kind == .episode ? 2 : 1))
        if item.kind == .episode, let availability = item.availabilityMessage {
          Text(availability)
            .font(IOSType.caption)
            .foregroundStyle(.tarvenWarningText)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .opacity(item.isPlayable || item.kind == .series ? 1 : 0.72)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(item.title)
    .accessibilityValue(item.accessibilitySummary)
  }
}

/// Favorite, unavailable and watched markers in the artwork's top-right corner (DESIGN.md).
struct IOSItemBadges: View {
  let item: IOSCatalogItem
  var body: some View {
    if item.isFavorite || item.availabilityMessage != nil || item.isWatched {
      VStack(spacing: 4) {
        if item.isFavorite { IOSArtworkMarker(kind: .favorite) }
        if item.availabilityMessage != nil { IOSArtworkMarker(kind: .unavailable) }
        if item.isWatched { IOSArtworkMarker(kind: .watched) }
      }
      .accessibilityHidden(true)
    }
  }
}

struct IOSArtworkView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.displayScale) private var displayScale
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let artwork: IOSArtwork?
  let width: Int
  var symbol: String? = "film"
  var placeholderTitle: String?
  var onUnavailable: (() -> Void)?
  @State private var image: UIImage?

  var body: some View {
    // The picture is an overlay: filling its frame must never widen the layout around it.
    Rectangle()
      .fill(.tarvenField)
      .overlay {
        if let image {
          Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            .accessibilityHidden(true)
        } else if let placeholderTitle,
          let initial = placeholderTitle.trimmingCharacters(in: .whitespaces).first
        {
          GeometryReader { geometry in
            Text(String(initial).uppercased())
              .font(IOSType.fixed(max(20, geometry.size.width * 0.34), emphasized: true))
              .foregroundStyle(.tarvenTextMuted)
              .frame(width: geometry.size.width, height: geometry.size.height)
          }
          .accessibilityHidden(true)
        } else if let symbol {
          TarvenIcon(symbol, size: 28)
            .foregroundStyle(.tarvenTextMuted)
            .accessibilityHidden(true)
        }
      }
      .clipped()
      .animation(reduceMotion ? nil : IOSMotion.quick, value: image != nil)
      .task(id: key) {
        image = nil
        guard let artwork, let api = model.client, key != nil else { return }
        let sessionID = model.session?.sessionId
        do {
          let decoded = try await model.artwork.image(
            artwork: artwork, width: requestWidth, api: api.background)
          guard !Task.isCancelled, model.session?.sessionId == sessionID else { return }
          image = decoded
        } catch {
          guard !Task.isCancelled, model.session?.sessionId == sessionID else { return }
          onUnavailable?()
        }
      }
  }

  /// The server renders only these widths; any other request is rejected. A phone screen has
  /// two or three pixels per point, so the request asks for that much more.
  private var requestWidth: Int {
    let pixels = width * Int(displayScale.rounded()) / 2
    return [320, 640, 1280, 1920].first { $0 >= pixels } ?? 1920
  }

  private var key: String? {
    guard let artwork, let connection = model.connection, let session = model.session else {
      return nil
    }
    return
      "\(connection.serverID):\(session.sessionId):\(artwork.cacheIdentity):\(artwork.revision ?? 0):\(requestWidth)"
  }
}
