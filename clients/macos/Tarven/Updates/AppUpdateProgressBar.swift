import AppKit
import SwiftUI

/// While an update downloads (the app's own, or a server installation Settings › Server Updates
/// follows), the Dock icon carries a small bar, so it can be followed without a window in the way.
/// The bar is drawn by hand at the exact fraction: an `NSProgressIndicator` animates between values,
/// so the Dock's snapshot caught it far behind (about 5 % at more than half), and macOS 26 drew it thin.
@MainActor
enum TarvenDockProgress {
  enum Source: Hashable { case appUpdate, serverUpdate }

  /// A fraction from 0 to 1, or nil while the size is not known yet (an empty track).
  private static var readings: [Source: Double?] = [:]
  private static var tileView: DockProgressTileView?
  private static var lastDrawn: Date?
  private static var pendingDraw: Task<Void, Never>?

  static func show(_ fraction: Double?, for source: Source) {
    readings[source] = .some(fraction)
    refresh()
  }

  static func clear(_ source: Source) {
    guard readings.removeValue(forKey: source) != nil else { return }
    refresh()
  }

  /// The app's own update comes first; a server update shows when it is the only one.
  private static var current: Double?? {
    readings[.appUpdate] ?? readings[.serverUpdate]
  }

  private static func refresh() {
    let tile = NSApp.dockTile
    guard let reading = current else {
      pendingDraw?.cancel()
      pendingDraw = nil
      lastDrawn = nil
      if tileView != nil {
        tileView = nil
        tile.contentView = nil
        tile.display()
      }
      return
    }
    if tileView == nil {
      let view = DockProgressTileView(frame: NSRect(origin: .zero, size: tile.size))
      tile.contentView = view
      tileView = view
    }
    tileView?.fraction = reading
    guard pendingDraw == nil else { return }
    let wait = DockProgressPacing.wait(
      sinceLastDraw: lastDrawn.map { Date().timeIntervalSince($0) })
    guard wait > 0 else { return draw() }
    // At most a few redraws a second; the newest reading is drawn when the wait is over.
    pendingDraw = Task { @MainActor in
      try? await Task.sleep(for: .seconds(wait))
      guard !Task.isCancelled else { return }
      pendingDraw = nil
      if tileView != nil { draw() }
    }
  }

  private static func draw() {
    lastDrawn = Date()
    NSApp.dockTile.display()
  }
}

/// How often the Dock tile is redrawn while a bar shows.
enum DockProgressPacing {
  static let minimumInterval: TimeInterval = 0.25

  /// How long to wait before the next redraw: nothing for the first one or after a pause.
  static func wait(sinceLastDraw elapsed: TimeInterval?) -> TimeInterval {
    guard let elapsed, elapsed >= 0 else { return 0 }
    return max(0, minimumInterval - elapsed)
  }
}

/// Where the bar sits on the Dock icon and how much of it is filled.
enum DockProgressBarGeometry {
  /// A rounded track across the foot of the icon, in the tile's own coordinates (origin bottom left).
  static func track(in bounds: CGRect) -> CGRect {
    let inset = (bounds.width * 0.1).rounded()
    let height = max(8, (bounds.height * 0.11).rounded())
    return CGRect(
      x: bounds.minX + inset, y: bounds.minY + (bounds.height * 0.07).rounded(),
      width: max(0, bounds.width - inset * 2), height: height)
  }

  /// The filled part at exactly this fraction; empty while the size is unknown.
  static func fill(of track: CGRect, fraction: Double?) -> CGRect {
    guard let fraction, fraction.isFinite else {
      return CGRect(x: track.minX, y: track.minY, width: 0, height: track.height)
    }
    let share = CGFloat(min(max(fraction, 0), 1))
    return CGRect(x: track.minX, y: track.minY, width: track.width * share, height: track.height)
  }
}

/// The app icon with the bar drawn over its foot.
final class DockProgressTileView: NSView {
  var fraction: Double? {
    didSet { needsDisplay = true }
  }

  override func draw(_ dirtyRect: NSRect) {
    NSApp.applicationIconImage?.draw(in: bounds)
    let track = DockProgressBarGeometry.track(in: bounds)
    let radius = track.height / 2
    let trackPath = NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius)
    NSColor.black.withAlphaComponent(0.62).setFill()
    trackPath.fill()
    let fill = DockProgressBarGeometry.fill(of: track, fraction: fraction)
    if fill.width > 0 {
      NSGraphicsContext.saveGraphicsState()
      trackPath.addClip()
      NSColor.white.setFill()
      NSBezierPath(rect: fill).fill()
      NSGraphicsContext.restoreGraphicsState()
    }
    let edge = NSBezierPath(
      roundedRect: track.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
    edge.lineWidth = 1
    NSColor.white.withAlphaComponent(0.45).setStroke()
    edge.stroke()
  }
}

/// The bar and the line under it in Settings › Updates.
struct AppUpdateProgressBar: View {
  @ObservedObject var updater: AppUpdater

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if updater.state == .downloading, let fraction = updater.progress?.fraction {
        ProgressView(value: fraction)
          .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
      } else {
        ProgressView().progressViewStyle(.linear)
      }
      Text(detail)
        .font(.callout)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("update-progress")
  }

  private var detail: String {
    switch updater.state {
    case .downloading:
      guard let progress = updater.progress, progress.received > 0 else {
        return "Connecting to GitHub…"
      }
      if let fraction = progress.fraction {
        return "\(progress.text) (\(Int((fraction * 100).rounded()))%)"
      }
      return progress.text
    case .installing:
      return "Tarven closes and opens again by itself in a moment. Your library and settings stay."
    default:
      return ""
    }
  }

  static func headline(_ updater: AppUpdater) -> String {
    let name =
      updater.installingRelease.map {
        "Tarven \($0.version)\($0.isBeta ? " Beta" : "")"
      } ?? "the update"
    return updater.state == .installing ? "Installing \(name)…" : "Downloading \(name)…"
  }
}
