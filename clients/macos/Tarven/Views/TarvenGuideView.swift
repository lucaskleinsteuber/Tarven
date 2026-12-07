import SwiftUI

/// One page of the tour: a picture, a title, a few sentences and the settings it talks about.
struct TarvenGuidePage: Identifiable, Equatable, Sendable {
  let id: String
  let symbol: String
  let title: String
  let text: String
  let settings: SettingsCategory?
}

/// The tour (owner, 30.11.2026): what Tarven does, in short pages. Offered once after the first
/// connection and any time from Help › Tarven Tour.
enum TarvenGuide {
  static func pages(owner: Bool, downloads: Bool = true) -> [TarvenGuidePage] {
    var pages = [
      TarvenGuidePage(
        id: "home", symbol: "house.fill", title: "Home and Continue Watching",
        text:
          "Home shows what you were watching, what is new and what Tarven suggests. Continue Watching picks up where you stopped, on every device.",
        settings: .home),
      TarvenGuidePage(
        id: "library", symbol: "square.grid.2x2.fill", title: "Library, Collections and Wishes",
        text:
          "Browse movies and shows, filter and sort them. Collections keep series of films together, and Wishes let everyone ask for what is missing.",
        settings: nil),
      TarvenGuidePage(
        id: "playback", symbol: "play.rectangle.fill", title: "Playing",
        text:
          "Skip Intro jumps past openings. Subtitles and sound are in the player's menu, Night Sound keeps voices clear at night, and after two episodes nobody touched Tarven asks “Still watching?”.",
        settings: .playback),
      TarvenGuidePage(
        id: "profiles", symbol: "person.2.fill", title: "Profiles, PINs and Screen Time",
        text:
          "Everyone gets a profile with their own progress, favorites and watchlist. A PIN keeps a profile private, and children's profiles can have a bedtime and a daily limit.",
        settings: .profile),
    ]
    if downloads {
      pages.append(
        TarvenGuidePage(
          id: "downloads", symbol: "arrow.down.circle.fill", title: "Downloads",
          text:
            "Download a title to watch it without the server, on a train or a plane. Downloads stay on this Mac until you remove them.",
          settings: .downloads))
    }
    pages.append(
      TarvenGuidePage(
        id: "settings", symbol: "gearshape.fill", title: "Settings",
        text:
          "Every page in Settings says what it is for, and Search finds any setting by its name.",
        settings: .general))
    if owner {
      pages.append(
        TarvenGuidePage(
          id: "server", symbol: "server.rack", title: "Your Server",
          text:
            "As the owner you choose the Storage Locations Tarven reads, how it writes subtitles and finds intros, its Backups, and when it sleeps to save power.",
          settings: .library))
    }
    return pages
  }
}

struct TarvenGuideSheet: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  let pages: [TarvenGuidePage]
  let onSkip: () -> Void
  @State private var index = 0

  var body: some View {
    let page = pages[index]
    VStack(spacing: 18) {
      Image(systemName: page.symbol)
        .font(.system(size: 52, weight: .semibold))
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(.white)
        .frame(width: 108, height: 108)
        .background(
          LinearGradient(
            colors: [
              Color(red: 0.2, green: 0.26, blue: 0.62), Color(red: 0.05, green: 0.38, blue: 0.44),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing),
          in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .accessibilityHidden(true)
        .id(page.id)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
      Text(page.title).font(.title2.weight(.bold)).multilineTextAlignment(.center)
      Text(page.text)
        .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 420)
      if let settings = page.settings {
        Button("Open Settings › \(settings.rawValue)") {
          dismiss()
          model.openSettings(settings)
        }
        .buttonStyle(.link)
        .accessibilityIdentifier("guide-open-settings")
      }
      HStack(spacing: 6) {
        ForEach(pages.indices, id: \.self) { at in
          Circle().fill(at == index ? Color.primary : Color.secondary.opacity(0.35))
            .frame(width: 6, height: 6)
        }
      }
      .accessibilityHidden(true)
      HStack {
        Button("Skip Tour") {
          onSkip()
          dismiss()
        }
        .buttonStyle(.link)
        .keyboardShortcut(.cancelAction)
        Text("\(index + 1) of \(pages.count)").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Back") { move(-1) }
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .disabled(index == 0)
        Button(index == pages.count - 1 ? "Start Watching" : "Next") {
          if index == pages.count - 1 { dismiss() } else { move(1) }
        }
        .keyboardShortcut(.defaultAction)
        .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
        .accessibilityIdentifier("guide-next")
      }
    }
    .padding(28)
    .tarvenSheetFrame(minWidth: 480, idealWidth: 540, minHeight: 380, idealHeight: 440)
    .background(TarvenBackdrop())
    .accessibilityIdentifier("tarven-guide")
  }

  private func move(_ offset: Int) {
    let target = index + offset
    guard pages.indices.contains(target) else { return }
    withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { index = target }
  }
}
