import SwiftUI
import UIKit

/// Profile photos, loaded once per picture revision with this Apple TV's credential, so the
/// picker shows them before a profile is unlocked. Photos are chosen on other devices.
@MainActor
final class TVProfilePhotoCache: ObservableObject {
  static let shared = TVProfilePhotoCache()

  @Published private var images: [String: UIImage] = [:]
  private var loading: Set<String> = []
  var loader: (@MainActor (UUID, Int64) async throws -> Data)?

  func image(id: UUID, revision: Int64) -> UIImage? { images[Self.key(id, revision)] }

  func load(id: UUID, revision: Int64) {
    let key = Self.key(id, revision)
    guard images[key] == nil, !loading.contains(key), let loader else { return }
    loading.insert(key)
    Task {
      defer { loading.remove(key) }
      guard let data = try? await loader(id, revision), let image = UIImage(data: data) else {
        return
      }
      images[key] = image
    }
  }

  private static func key(_ id: UUID, _ revision: Int64) -> String {
    "\(id.uuidString)-\(revision)"
  }
}

/// A built-in picture's symbol in white.
struct TVProfileSymbol: View {
  let symbol: String
  let size: CGFloat

  var body: some View {
    Group {
      if symbol == "rocket" {
        TVRocketShape().fill(.white, style: FillStyle(eoFill: true))
          .frame(width: size * 0.5, height: size * 0.5)
      } else {
        TarvenIcon(TVProfilePictures.systemImage(for: symbol), size: size * 0.42)
          .foregroundStyle(.white)
      }
    }
  }
}

/// The rocket of the built-in pictures, on the same 24-point grid as the other clients.
struct TVRocketShape: Shape {
  func path(in rect: CGRect) -> Path {
    let scale = min(rect.width, rect.height) / 24
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
    }
    var path = Path()
    path.move(to: point(12, 2))
    path.addCurve(to: point(16.5, 13), control1: point(15.5, 4.5), control2: point(17, 8.5))
    path.addLine(to: point(18.5, 16))
    path.addLine(to: point(16.5, 19))
    path.addLine(to: point(15, 16.5))
    path.addLine(to: point(9, 16.5))
    path.addLine(to: point(7.5, 19))
    path.addLine(to: point(5.5, 16))
    path.addLine(to: point(7.5, 13))
    path.addCurve(to: point(12, 2), control1: point(7, 8.5), control2: point(8.5, 4.5))
    path.closeSubpath()
    path.addEllipse(
      in: CGRect(origin: point(10.2, 7.2), size: CGSize(width: 3.6 * scale, height: 3.6 * scale)))
    path.move(to: point(10, 17.6))
    path.addLine(to: point(14, 17.6))
    path.addLine(to: point(12, 22))
    path.closeSubpath()
    return path
  }
}

/// About Tarven on the Apple TV: the version, the source and the legal notes (in the test edition
/// also the introduction and tour again).
struct TVAboutView: View {
  @EnvironmentObject private var model: TVAppModel
  @Environment(\.dismiss) private var dismiss
  static let repository = "github.com/lucaskleinsteuber/Tarven"

  private var version: String {
    let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    return "Version \(short ?? "") (Build \(build ?? ""))"
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 40) {
        VStack(spacing: 12) {
          TVMarkShape()
            .fill(.tarvenText, style: FillStyle(eoFill: true))
            .frame(width: 72, height: 72)
            .accessibilityHidden(true)
          Text("Tarven for Apple TV").font(TVType.pageTitle).foregroundStyle(.tarvenText)
          Text(version).font(TVType.caption).foregroundStyle(.tarvenTextMuted)
            .accessibilityIdentifier("about-version")
        }
        NavigationLink {
          TVGuideView()
        } label: {
          Label("Tarven tour", tarvenIcon: "sparkles").frame(width: 560)
        }
        .buttonStyle(TVButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("about-tour")
        // Seeing the introduction again is for trying it out in the test edition; the real app
        // shows it once, at setup.
        if TVTestEdition.isActive {
          VStack(spacing: 18) {
            Text("See again how Tarven works, or take the short tour.")
              .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
            HStack(spacing: 22) {
              Button("Show introduction") {
                NotificationCenter.default.post(name: .tvShowIntroduction, object: nil)
              }
              .buttonStyle(TVButtonStyle()).focusEffectDisabled()
              Button("Show tour") {
                model.setupGuide.requestTour()
                dismiss()
              }
              .buttonStyle(TVButtonStyle()).focusEffectDisabled()
            }
          }
          .focusSection()
        }
        HStack(alignment: .center, spacing: 40) {
          if let image = TVQRCode.image(for: "https://\(Self.repository)") {
            Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
              .frame(width: 180, height: 180).padding(14)
              .background(
                .white, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous))
          }
          VStack(alignment: .leading, spacing: 12) {
            Text("Source code").font(TVType.bodyEmphasis).foregroundStyle(.tarvenText)
            Text("Tarven is open source. Its code, releases and full change history are at")
              .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
            Text(Self.repository).font(TVType.mono).foregroundStyle(.tarvenText)
          }
          .frame(maxWidth: 760, alignment: .leading)
        }
        VStack(spacing: 18) {
          Text("© 2026 Lucas Kleinsteuber").font(TVType.caption).foregroundStyle(.tarvenTextMuted)
          HStack(spacing: 22) {
            NavigationLink("Tarven license (MIT)") {
              TVLicenseView(title: "Tarven", resource: "LICENSE", source: nil)
            }
            .buttonStyle(TVButtonStyle()).focusEffectDisabled()
            NavigationLink("TVVLCKit (LGPL 2.1 or later)") {
              TVLicenseView(
                title: "TVVLCKit", resource: "TVVLCKit-COPYING.txt",
                source: "code.videolan.org/videolan/VLCKit")
            }
            .buttonStyle(TVButtonStyle()).focusEffectDisabled()
            NavigationLink("Privacy policy") {
              TVLicenseView(
                title: "Privacy policy", resource: "PRIVACY.md",
                source: "github.com/lucaskleinsteuber/Tarven/blob/main/docs/PRIVACY.md",
                sourceTitle: "Online", prose: true)
            }
            .buttonStyle(TVButtonStyle()).focusEffectDisabled()
          }
          .accessibilityIdentifier("about-licenses")
          Text(
            "Movie and series details and pictures can come from TMDB when the server's owner turns it on; subtitles can come from OpenSubtitles. This product uses the TMDB API but is not endorsed or certified by TMDB, and Tarven is not endorsed by OpenSubtitles."
          )
          .font(TVType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 1200)
        .focusSection()
      }
      .padding(TVDesign.pagePadding)
      .frame(maxWidth: .infinity)
    }
    .background(TVDesign.canvas.ignoresSafeArea())
  }
}

/// A license text bundled with the app, in full. Each paragraph can take focus, so the remote
/// scrolls through it; where the license asks for the source, its address and a QR code show.
private struct TVLicenseView: View {
  let title: String
  let resource: String
  let source: String?
  /// What the QR code leads to: the component's source, or the same text online.
  var sourceTitle = "Source code"
  /// Markdown (the privacy policy) rather than a plain license text.
  var prose = false

  private var paragraphs: [String] {
    guard let url = Bundle.main.url(forResource: resource, withExtension: nil),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else { return ["The license text is missing from this build."] }
    return text.components(separatedBy: "\n\n").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    .filter { !$0.isEmpty }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Text(title).font(TVType.pageTitle).foregroundStyle(.tarvenText)
        if let source {
          HStack(spacing: 30) {
            if let image = TVQRCode.image(for: "https://\(source)") {
              Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
                .frame(width: 150, height: 150).padding(12)
                .background(
                  .white, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 8) {
              Text(sourceTitle).font(TVType.bodyEmphasis).foregroundStyle(.tarvenText)
              Text(source).font(TVType.mono).foregroundStyle(.tarvenTextMuted)
            }
          }
        }
        ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
          TVLicenseParagraph(text: paragraph, prose: prose)
        }
      }
      .padding(TVDesign.pagePadding)
      .frame(maxWidth: 1500, alignment: .leading)
    }
    .background(TVDesign.canvas.ignoresSafeArea())
  }
}

private struct TVLicenseParagraph: View {
  let text: String
  var prose = false
  @FocusState private var focused: Bool

  var body: some View {
    content
      .foregroundStyle(focused ? AnyShapeStyle(.tarvenText) : AnyShapeStyle(.tarvenTextMuted))
      .frame(maxWidth: .infinity, alignment: .leading)
      .focusable()
      .focused($focused)
  }

  @ViewBuilder private var content: some View {
    if !prose {
      Text(text).font(TVType.mono)
    } else if text.hasPrefix("#") {
      Text(text.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))
        .font(TVType.section)
    } else {
      Text(
        (try? AttributedString(
          markdown: text,
          options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
          ?? AttributedString(text)
      ).font(TVType.body)
    }
  }
}

extension Notification.Name {
  static let tvShowIntroduction = Notification.Name("TarvenTVShowIntroduction")
}

/// The setup assistant's start on the Apple TV: "Connect to My Server" or "I'm New to Tarven".
/// New users learn how Tarven works, then "Do you have a Tarven server?". Without one, a short
/// guide with a QR code and a way back to that question.
struct TVSetupIntroductionView: View {
  enum Page { case welcome, howItWorks, server, noServer }

  @EnvironmentObject private var model: TVAppModel
  @ObservedObject var guide: TVSetupGuide
  var replay = false
  var closed: (() -> Void)? = nil
  @State private var page: Page = .welcome
  /// Each page's main button. A new page replaces the focused one, and tvOS would leave nothing
  /// focused, so the first press of the remote did nothing.
  @FocusState private var primaryFocused: Bool

  var body: some View {
    VStack(spacing: 44) {
      switch page {
      case .welcome: welcome
      case .howItWorks: howItWorks
      case .server: server
      case .noServer: noServer
      }
    }
    .id(page)
    .padding(80)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(TVDesign.canvas.ignoresSafeArea())
    .onAppear { if replay { page = .howItWorks } }
    .defaultFocus($primaryFocused, true)
    .onChange(of: page) { _, _ in
      Task { @MainActor in primaryFocused = true }
    }
    .onExitCommand {
      switch page {
      case .welcome: break
      case .howItWorks: if replay { closed?() } else { page = .welcome }
      case .server: page = .howItWorks
      case .noServer: page = .server
      }
    }
    .accessibilityIdentifier("setup-introduction")
  }

  private var welcome: some View {
    VStack(spacing: 40) {
      TVMarkShape()
        .fill(.tarvenText, style: FillStyle(eoFill: true))
        .frame(width: 84, height: 84)
        .accessibilityHidden(true)
      heading(
        "Welcome to Tarven",
        "Your movies and shows from your own server, on this Apple TV. New here? A few steps set everything up."
      )
      TVWelcomeActions(browser: model.browser, guide: guide, primaryFocused: $primaryFocused) {
        page = .howItWorks
      }
    }
  }

  private var howItWorks: some View {
    VStack(spacing: 50) {
      heading(
        "How Tarven works", "One computer serves your library. Everything else just watches.")
      HStack(alignment: .top, spacing: 40) {
        station("externaldrive.fill", "Your files", "Movies and shows stay where they are.")
        station("server.rack", "Tarven server", "Runs on a Mac or Linux computer at home.")
        station("appletv.fill", "This Apple TV", "Plays from the server on your home network.")
      }
      Button(replay ? "Done" : "Continue") {
        if replay { closed?() } else { page = .server }
      }
      .buttonStyle(TVButtonStyle(kind: .primary))
      .focusEffectDisabled()
      .focused($primaryFocused)
      .accessibilityIdentifier("setup-continue")
    }
  }

  private var server: some View {
    VStack(spacing: 44) {
      heading(
        "Do you have a Tarven server?",
        "It runs in Tarven on a Mac, or on a Linux computer at home.")
      HStack(spacing: 30) {
        Button("Yes, connect to it") { guide.start() }
          .buttonStyle(TVButtonStyle(kind: .primary))
          .focusEffectDisabled()
          .focused($primaryFocused)
          .accessibilityIdentifier("setup-has-server")
        Button("Not yet") { page = .noServer }
          .buttonStyle(TVButtonStyle())
          .focusEffectDisabled()
          .accessibilityIdentifier("setup-no-server")
      }
    }
  }

  private var noServer: some View {
    HStack(spacing: 70) {
      if let image = TVQRCode.image(for: TVQRCode.downloadPage.absoluteString, scale: 14) {
        Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
          .frame(width: 320, height: 320).padding(20)
          .background(
            .white, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
          )
          .accessibilityLabel("QR code for the Tarven download page")
      }
      VStack(alignment: .leading, spacing: 30) {
        Text("Set up a server first").font(TVType.pageTitle).foregroundStyle(.tarvenText)
        Text(
          "Install Tarven on the Mac or Linux computer whose drives hold your movies and shows, and choose to use it as the server."
        )
        .font(TVType.body).foregroundStyle(.tarvenTextMuted)
        // Apple TV has no browser, so the GitHub page is reached by the code or its address.
        VStack(alignment: .leading, spacing: 8) {
          Text("Scan the code with your iPhone or iPad, or open on the computer:")
            .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
          Text(TVAboutView.repository).font(TVType.mono).foregroundStyle(.tarvenText)
            .accessibilityIdentifier("setup-no-server-github")
        }
        Text("When the server runs, go back and choose Yes, connect to it.")
          .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
        Button("Back") { page = .server }
          .buttonStyle(TVButtonStyle())
          .focusEffectDisabled()
          .focused($primaryFocused)
          .accessibilityIdentifier("setup-no-server-back")
      }
      .frame(maxWidth: 900, alignment: .leading)
    }
  }

  private func heading(_ title: String, _ detail: String) -> some View {
    VStack(spacing: 16) {
      Text(title).font(TVType.pageTitle).foregroundStyle(.tarvenText).multilineTextAlignment(
        .center)
      Text(detail).font(TVType.body).foregroundStyle(.tarvenTextMuted)
        .multilineTextAlignment(.center).frame(maxWidth: 1200)
    }
  }

  private func station(_ symbol: String, _ title: String, _ detail: String) -> some View {
    VStack(spacing: 18) {
      TarvenIcon(symbol, size: 52)
        .foregroundStyle(.tarvenAccentText)
        .frame(width: 130, height: 130)
        .background(
          .tarvenField, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
            .strokeBorder(.tarvenLine, lineWidth: 1)
        }
      Text(title).font(TVType.bodyEmphasis).foregroundStyle(.tarvenText)
      Text(detail).font(TVType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(
        .center)
    }
    .frame(width: 380)
    .accessibilityElement(children: .combine)
  }
}

/// The first page's buttons: a server found on this network with Connect ("Tarven found
/// “Living Room” in your network"), the connection screen, and the guide for new people. A found
/// server's Connect takes the focus, so one press of the remote starts connecting.
private struct TVWelcomeActions: View {
  @EnvironmentObject private var model: TVAppModel
  @ObservedObject var browser: TVBonjourBrowser
  @ObservedObject var guide: TVSetupGuide
  var primaryFocused: FocusState<Bool>.Binding
  let showAround: () -> Void

  var body: some View {
    let found = TVFoundServers(browser.servers)
    VStack(spacing: 40) {
      if let headline = found.headline {
        VStack(spacing: 24) {
          Label(headline, tarvenIcon: "server.rack")
            .font(TVType.bodyEmphasis).foregroundStyle(.tarvenText).multilineTextAlignment(.center)
          HStack(spacing: 30) {
            ForEach(Array(found.servers.enumerated()), id: \.element.id) { position, server in
              Button(found.servers.count == 1 ? "Connect" : "Connect to \(server.name)") {
                // The guided connection starts with this server: its fingerprint comes next.
                guide.start()
                model.inspect(address: server.baseURL.absoluteString)
              }
              .buttonStyle(TVButtonStyle(kind: .primary))
              .focusEffectDisabled()
              .modifier(TVPrimaryFocus(active: position == 0, focus: primaryFocused))
              .disabled(model.isBusy)
              .accessibilityIdentifier("setup-found-server")
            }
          }
        }
        .padding(36)
        .background(
          .tarvenField, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
            .strokeBorder(.tarvenLine, lineWidth: 1)
        }
        .focusSection()
        .accessibilityIdentifier("setup-found-servers")
      }
      HStack(spacing: 30) {
        Button(found.otherServerTitle) { guide.start() }
          .buttonStyle(TVButtonStyle(kind: found == .none ? .primary : .action))
          .focusEffectDisabled()
          .modifier(TVPrimaryFocus(active: found == .none, focus: primaryFocused))
          .accessibilityIdentifier("setup-connect")
        Button("I'm new to Tarven", action: showAround)
          .buttonStyle(TVButtonStyle())
          .focusEffectDisabled()
          .accessibilityIdentifier("setup-show-me-around")
      }
      .focusSection()
    }
    .onChange(of: found.servers.first?.id) { before, first in
      // A server found while the page shows: its Connect takes the focus.
      guard before == nil, first != nil else { return }
      Task { @MainActor in primaryFocused.wrappedValue = true }
    }
  }
}

/// The page's main button takes the focus first; only one button may carry it.
private struct TVPrimaryFocus: ViewModifier {
  let active: Bool
  var focus: FocusState<Bool>.Binding

  func body(content: Content) -> some View {
    if active { content.focused(focus) } else { content }
  }
}

/// The guided connection's progress at the top of each screen.
struct TVSetupStepBar: View {
  let current: TVSetupStep

  var body: some View {
    let steps = TVSetupStep.allCases
    let index = steps.firstIndex(of: current) ?? 0
    HStack(spacing: 22) {
      ForEach(Array(steps.enumerated()), id: \.element) { position, step in
        HStack(spacing: 12) {
          ZStack {
            Circle().fill(
              position <= index ? AnyShapeStyle(.tarvenAccent) : AnyShapeStyle(.tarvenLine))
            if position < index {
              TarvenIcon("checkmark", size: 18).foregroundStyle(.tarvenOnAccent)
            } else {
              Text("\(position + 1)")
                .font(TVType.captionEmphasis)
                .foregroundStyle(
                  position <= index
                    ? AnyShapeStyle(.tarvenOnAccent) : AnyShapeStyle(.tarvenTextMuted))
            }
          }
          .frame(width: 40, height: 40)
          Text(step.title)
            .font(position == index ? TVType.captionEmphasis : TVType.caption)
            .foregroundStyle(
              position == index ? AnyShapeStyle(.tarvenText) : AnyShapeStyle(.tarvenTextMuted))
        }
      }
    }
    .padding(.horizontal, 26).padding(.vertical, 14)
    .background(
      .tarvenField, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
        .strokeBorder(.tarvenLine, lineWidth: 1)
    }
    .accessibilityIdentifier("setup-step-bar")
  }
}

/// "You're all set" after the guided connection, then the tour.
struct TVSetupDoneView: View {
  @EnvironmentObject private var model: TVAppModel
  @ObservedObject var guide: TVSetupGuide

  var body: some View {
    VStack(spacing: 44) {
      TarvenIcon("checkmark", size: 80)
        .foregroundStyle(.tarvenAccentText)
      Text("You're all set").font(TVType.pageTitle).foregroundStyle(.tarvenText)
      VStack(alignment: .leading, spacing: 18) {
        check("This Apple TV is connected to \(model.connection?.name ?? "your server").")
        if let user = model.session?.user { check("You watch as \(user.shownName).") }
        check("Progress, favorites and your watchlist follow you to every device.")
      }
      .padding(36)
      .background(
        .tarvenField, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
          .strokeBorder(.tarvenLine, lineWidth: 1)
      }
      Button("Start watching") { guide.finish() }
        .buttonStyle(TVButtonStyle(kind: .primary))
        .focusEffectDisabled()
        .accessibilityIdentifier("setup-start-watching")
    }
    .padding(TVDesign.pagePadding)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(TVDesign.canvas.ignoresSafeArea())
    .accessibilityIdentifier("setup-done")
  }

  private func check(_ text: String) -> some View {
    HStack(spacing: 16) {
      TarvenIcon("checkmark.circle.fill", size: 28).foregroundStyle(.tarvenAccentText)
      Text(text).font(TVType.body).foregroundStyle(.tarvenText)
    }
  }
}

/// The tour after setup: it opens each tab in turn and explains it in a short note.
struct TVLibraryTour: View {
  struct Stop: Equatable {
    let tab: Int
    let title: String
    let text: String
  }

  static let stops: [Stop] = [
    Stop(
      tab: 0, title: "Home",
      text: "Continue watching, new titles and your favorites. Select a poster to see its details."),
    Stop(
      tab: 1, title: "Movies and TV shows",
      text: "Your whole library. Press and hold a poster for more actions."),
    Stop(tab: 3, title: "Search", text: "Find titles, people and genres in your library."),
    Stop(
      tab: 4, title: "Your profile",
      text: "Playback, watch history, statistics, switching profiles and About Tarven."),
  ]

  @Binding var tab: Int
  let finished: () -> Void
  @State private var index = 0
  @FocusState private var nextFocused: Bool

  var body: some View {
    ZStack(alignment: .bottom) {
      TVPalette.darkScrim.opacity(0.6).ignoresSafeArea()
      VStack(alignment: .leading, spacing: 18) {
        Text(Self.stops[index].title).font(TVType.section).foregroundStyle(.tarvenText)
        Text(Self.stops[index].text).font(TVType.body).foregroundStyle(.tarvenTextMuted)
        HStack(spacing: 24) {
          Text("\(index + 1) of \(Self.stops.count)").font(TVType.caption)
            .foregroundStyle(.tarvenTextMuted)
          Spacer()
          Button("Skip tour") { finished() }
            .buttonStyle(TVButtonStyle())
            .focusEffectDisabled()
            .accessibilityIdentifier("tour-skip")
          Button(index == Self.stops.count - 1 ? "Done" : "Next") { advance() }
            .buttonStyle(TVButtonStyle(kind: .primary))
            .focusEffectDisabled()
            .focused($nextFocused)
            .accessibilityIdentifier("tour-next")
        }
      }
      .padding(44)
      .frame(width: 1100)
      .background(
        .tarvenWindow,
        in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
          .strokeBorder(.tarvenLine, lineWidth: 1)
      }
      .padding(.bottom, 80)
      .focusSection()
    }
    .onAppear {
      tab = Self.stops[0].tab
      nextFocused = true
    }
    .onExitCommand { finished() }
    .accessibilityIdentifier("library-tour")
  }

  private func advance() {
    if index + 1 >= Self.stops.count {
      finished()
    } else {
      index += 1
      tab = Self.stops[index].tab
    }
  }
}

/// A round choice (a picture or a color) that grows and lifts when focused. The system card style
/// put a gray rounded platter behind each circle, which showed as a gray rim.
