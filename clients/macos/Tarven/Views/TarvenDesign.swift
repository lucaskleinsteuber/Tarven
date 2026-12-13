import AppKit
import SwiftUI
import SystemConfiguration

/// Cached device name without DNS/mDNS resolution (`Host.current()` blocks on slow networks).
enum TarvenDeviceName {
  static let current: String = resolve()

  static func resolve(
    computerName: String? = SCDynamicStoreCopyComputerName(nil, nil) as String?,
    hostName: String = ProcessInfo.processInfo.hostName
  ) -> String {
    if let computerName {
      let trimmed = computerName.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty { return trimmed }
    }
    let fallback = hostName.replacingOccurrences(of: ".local", with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return fallback.isEmpty ? "Mac" : fallback
  }
}

/// Consistent singular/plural count phrasing across library, editor, and server views.
enum TarvenCountText {
  static func format(_ count: Int, singular: String, plural: String? = nil) -> String {
    "\(count) \(count == 1 ? singular : (plural ?? "\(singular)s"))"
  }
}

/// Keeps sheets inside smaller screens (e.g. 1280x800) so bottom Save/Cancel bars stay reachable.
enum TarvenSheetLayout {
  static func clampedHeight(
    ideal: CGFloat, minimum: CGFloat, visibleScreenHeight: CGFloat?
  ) -> CGFloat {
    guard let visibleScreenHeight, visibleScreenHeight > 0 else { return ideal }
    let budget = floor(visibleScreenHeight * 0.86)
    return max(min(minimum, budget), min(ideal, budget))
  }

  @MainActor
  static var currentVisibleScreenHeight: CGFloat? {
    (NSApp?.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.height
  }
}

extension View {
  func tarvenSheetFrame(
    minWidth: CGFloat, idealWidth: CGFloat, minHeight: CGFloat, idealHeight: CGFloat
  ) -> some View {
    let screenHeight = TarvenSheetLayout.currentVisibleScreenHeight
    let resolvedHeight = TarvenSheetLayout.clampedHeight(
      ideal: idealHeight, minimum: minHeight, visibleScreenHeight: screenHeight)
    let resolvedMinHeight = min(minHeight, resolvedHeight)
    return frame(
      minWidth: minWidth, idealWidth: idealWidth,
      minHeight: resolvedMinHeight, idealHeight: resolvedHeight,
      maxHeight: max(resolvedHeight, idealHeight))
  }
}

enum TarvenDesign {
  /// The dark `window` token, slate #1C262E (DESIGN.md).
  static let canvasRGB = (red: UInt8(28), green: UInt8(38), blue: UInt8(46))
  static let pagePadding: CGFloat = 32
  /// How far a detail page scrolls before the compact header (Back and title) appears: the moment the
  /// hero's own round Back button (page padding plus its 44 pt circle) has scrolled away.
  static let compactHeaderThreshold: CGFloat = 64
  static let homeRailLeadingInset: CGFloat = 32
  // Detail sections line up with the hero title and About/Information (the page padding).
  static let detailRailLeadingInset: CGFloat = pagePadding
  static let sectionSpacing: CGFloat = 30
  static let rowSpacing: CGFloat = 20
  // Corner radii: tiny for tags and thumbnails, small for rows and fields, compact for tiles,
  // card for cards and panels, hero for hero artwork. Literal radii map to the nearest one.
  // These follow the Medium corner set (DESIGN.md); views that read `tarvenCorners` follow the
  // person's choice in Settings › Appearance.
  static let cardRadius: CGFloat = TarvenCorners.medium.artwork
  static let tinyRadius: CGFloat = TarvenCorners.medium.control / 2
  static let smallRadius: CGFloat = TarvenCorners.medium.control
  static let compactRadius: CGFloat = TarvenCorners.medium.control
  static let heroRadius: CGFloat = TarvenCorners.medium.panel
  static let sidebarWidth: CGFloat = 236
  static let sidebarMinWidth: CGFloat = 210
  static let sidebarMaxWidth: CGFloat = 300
  static let settingsMaxContentWidth: CGFloat = 820
  static let settingsDetailTextMaxWidth: CGFloat = 620
  /// Canvas tint over the sidebar's blur; keeps labels legible above bright artwork.
  static let sidebarTint: Double = 0.66
  static let minimumControlSize: CGFloat = 44

  // Older names for the DESIGN.md roles; new code uses TarvenType and the TarvenColor styles.
  static let pageTitle = TarvenType.pageTitle
  static let heroTitle = TarvenType.hero
  static let sectionTitle = TarvenType.section

  // Token colours that follow the window's light or dark appearance (TarvenTheme.swift).
  static let canvas = TarvenDynamicColor.color(.window)
  static let canvasTop = TarvenDynamicColor.color(.window)
  static let surface = TarvenDynamicColor.color(.field)
  static let raisedSurface = TarvenDynamicColor.color(.field)
  static let hairline = TarvenDynamicColor.color(.line)
  static let hover = TarvenDynamicColor.color(.hover)
  static let selection = TarvenDynamicColor.color(.hover)
  static let subduedText = TarvenDynamicColor.color(.textMuted)

  static func hairline(for contrast: ColorSchemeContrast) -> Color {
    contrast == .increased ? Color.white.opacity(0.24) : hairline
  }

  static func cardStroke(for contrast: ColorSchemeContrast, hovering: Bool = false) -> Color {
    contrast == .increased ? Color.white.opacity(0.24) : Color.white.opacity(0.06)
  }

  static func controlBorder(for contrast: ColorSchemeContrast, selected: Bool = false) -> Color {
    hairline(for: contrast)
  }

  static func strokeWidth(for contrast: ColorSchemeContrast, hovering: Bool = false) -> CGFloat {
    contrast == .increased ? 1.5 : 1
  }

  static func mutedText(for contrast: ColorSchemeContrast) -> Color {
    subduedText
  }

  static func subtleText(for contrast: ColorSchemeContrast) -> Color {
    subduedText
  }

  static func disabledOpacity(for contrast: ColorSchemeContrast) -> Double {
    contrast == .increased ? 0.62 : 0.45
  }

  static func clampedSidebarWidth(_ width: CGFloat) -> CGFloat {
    min(max(width, sidebarMinWidth), sidebarMaxWidth)
  }

  static let responsiveSpring = TarvenMotion.quick
}

/// Tarven's motion (DESIGN.md): short ease-out curves, no overshoot. `press` for a button or card
/// under the pointer, `quick` for hover and small toggles, `standard` for content that changes in
/// place, `page` for pages and full-window layers, `emphasis` for a moment worth marking. With
/// Reduce Motion every one of them becomes the same short fade (`reduced`).
enum TarvenMotion {
  static let curve = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.15)
  static let press = Animation.easeOut(duration: 0.12)
  static let quick = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.15)
  static let standard = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18)
  static let page = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)
  static let emphasis = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)
  static let reduced = Animation.easeOut(duration: 0.1)

  static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation {
    reduceMotion ? reduced : animation
  }

  /// Content arriving in place: a fade with a short rise; with Reduce Motion only the fade.
  static func arrival(reduceMotion: Bool) -> AnyTransition {
    reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8))
  }
}

/// Animates changes of `value` with one of Tarven's curves, honoring Reduce Motion.
struct TarvenAnimated<Value: Equatable>: ViewModifier {
  let animation: Animation
  let value: Value
  @Environment(\.tarvenReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content.animation(TarvenMotion.resolved(animation, reduceMotion: reduceMotion), value: value)
  }
}

/// For buttons that draw their own look: they give way a little under the pointer, like cards,
/// instead of doing nothing (the plain style) or dimming.
/// Pressing dims a control to 85 %; nothing scales or springs (DESIGN.md › Motion).
struct TarvenPressableButtonStyle: ButtonStyle {
  @Environment(\.tarvenReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.85 : 1)
      .animation(reduceMotion ? nil : TarvenMotion.press, value: configuration.isPressed)
  }
}

/// A dark, blurred panel like the Apple TV app's sidebar: artwork and rails that pass beneath it
/// stay softly visible. Reduce Transparency falls back to the opaque canvas.
/// The sidebar: the `sidebar` slate at 66 % over a blur, so hero artwork passes beneath it softly;
/// opaque with Reduce Transparency.
struct TarvenSidebarBackground: View {
  @Environment(\.tarvenReduceTransparency) private var reduceTransparency
  @Environment(\.tarvenContrast) private var contrast

  var body: some View {
    Group {
      if reduceTransparency {
        Rectangle().fill(.tarvenSidebar)
      } else {
        ZStack {
          Rectangle().fill(.ultraThinMaterial)
          Rectangle().fill(.tarvenSidebar).opacity(TarvenDesign.sidebarTint)
        }
      }
    }
    .overlay(alignment: .trailing) {
      if contrast == .increased {
        Rectangle().fill(.tarvenLine).frame(width: 1)
      }
    }
  }
}

/// The window: flat `window` slate, no gradient.
struct TarvenBackdrop: View {
  var body: some View {
    Rectangle().fill(.tarvenWindow)
      .ignoresSafeArea()
  }
}

struct TarvenHorizontalRail<Content: View>: View {
  let spacing: CGFloat
  let alignment: VerticalAlignment
  let leadingInset: CGFloat
  let cardWidth: CGFloat
  let itemCount: Int
  let title: String
  let arrowHeight: CGFloat?
  let content: Content
  @Environment(\.tarvenSidebarOverlap) private var sidebarOverlap
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @State private var position = ScrollPosition()
  @State private var metrics = RailNavigationMetrics()
  @State private var hovering = false
  @State private var visibleRowWidth: CGFloat = 0
  @FocusState private var focusedArrow: String?

  init(
    spacing: CGFloat = TarvenDesign.rowSpacing,
    alignment: VerticalAlignment = .top,
    leadingInset: CGFloat = 0,
    cardWidth: CGFloat = 154,
    itemCount: Int,
    title: String = "Items",
    arrowHeight: CGFloat? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.spacing = spacing
    self.alignment = alignment
    self.leadingInset = leadingInset
    self.cardWidth = cardWidth
    self.itemCount = itemCount
    self.title = title
    self.arrowHeight = arrowHeight
    self.content = content()
  }

  var body: some View {
    ScrollView(.horizontal) {
      LazyHStack(alignment: alignment, spacing: spacing) {
        content
      }
      .scrollTargetLayout()
      .padding(.vertical, 8)
      .padding(.trailing, TarvenDesign.pagePadding)
    }
    .contentMargins(
      .leading, sidebarOverlap + TarvenDesign.pagePadding + leadingInset, for: .scrollContent
    )
    .contentMargins(.trailing, TarvenDesign.pagePadding, for: .scrollContent)
    .scrollIndicators(.never, axes: .horizontal)
    .defaultScrollAnchor(.leading)
    .scrollPosition($position)
    .onScrollGeometryChange(for: RailNavigationMetrics.self) { geometry in
      RailNavigationMetrics(
        offset: max(0, geometry.contentOffset.x + geometry.contentInsets.leading),
        maximumOffset: max(
          0,
          CGFloat(itemCount) * cardWidth + CGFloat(max(0, itemCount - 1)) * spacing
            + TarvenDesign.pagePadding - geometry.containerSize.width),
        visibleWidth: max(0, geometry.containerSize.width - sidebarOverlap),
        contentInset: geometry.contentInsets.leading)
    } action: { old, new in
      metrics = new
      if old.maximumOffset > new.maximumOffset, new.offset > new.maximumOffset + 1 {
        position.scrollTo(x: new.maximumOffset)
      }
    }
    .padding(.leading, -sidebarOverlap)
    .padding(.horizontal, -TarvenDesign.pagePadding)
    .scrollClipDisabled()
    .scrollBounceBehavior(.basedOnSize)
    .overlay {
      GeometryReader { geometry in
        HStack {
          if metrics.canGoBack {
            RailArrow(forward: false, title: title) { move(forward: false) }
              .focused($focusedArrow, equals: "previous")
          }
          Spacer(minLength: 0)
          if metrics.canGoForward {
            RailArrow(forward: true, title: title) { move(forward: true) }
              .focused($focusedArrow, equals: "next")
          }
        }
        .padding(.horizontal, 4)
        .frame(height: 60)
        .position(
          x: geometry.size.width / 2,
          y: min(geometry.size.height / 2, (arrowHeight ?? geometry.size.height) / 2 + 8)
        )
        // Keep navigation discoverable to keyboards/VoiceOver without idle chrome.
        .opacity(hovering || focusedArrow != nil ? 1 : 0)
      }
    }
    .background(RailHoverRegion { hovering = $0 }.allowsHitTesting(false))
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      visibleRowWidth = $0
    }
    .onDisappear { hovering = false }
    .focusSection()
    .onKeyPress(.leftArrow) {
      move(forward: false)
      return .handled
    }
    .onKeyPress(.rightArrow) {
      move(forward: true)
      return .handled
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
    .accessibilityIdentifier("rail-scroll-\(title)")
    .accessibilityAction(named: "Next \(title)") { move(forward: true) }
    .accessibilityAction(named: "Previous \(title)") { move(forward: false) }
    .tarvenOverlayScrollbars()
  }

  private func move(forward: Bool) {
    var navigation = metrics
    // This is the unobscured column. Scroll geometry includes the deliberately
    // extended region beneath the sidebar and is not the visible paging width.
    navigation.visibleWidth = visibleRowWidth
    let target = navigation.destination(
      forward: forward, cardWidth: cardWidth, spacing: spacing,
      inset: TarvenDesign.pagePadding + leadingInset)
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
      // ScrollPosition uses an inset-relative offset, unlike contentOffset.
      position.scrollTo(x: target)
    }
  }

}

struct TarvenWindowChrome: NSViewRepresentable {
  var theme: TarvenThemeChoice = .dark

  func makeNSView(context: Context) -> WindowChromeView { WindowChromeView() }
  func updateNSView(_ nsView: WindowChromeView, context: Context) {
    nsView.theme = theme
    nsView.apply()
  }

  final class WindowChromeView: NSView {
    var theme: TarvenThemeChoice = .dark
    private var configuredFixtureSize = false
    private let controls = TarvenWindowControls()
    private var accessibilityObserver: NSObjectProtocol?

    isolated deinit {
      if let accessibilityObserver {
        NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
      }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      installAccessibilityObserverIfNeeded()
      apply()
    }

    func apply() {
      DispatchQueue.main.async { [weak self] in
        self?.applyAttachedWindow()
      }
    }

    private func installAccessibilityObserverIfNeeded() {
      guard accessibilityObserver == nil else { return }
      accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.applyAttachedWindow() }
      }
    }

    private func applyAttachedWindow() {
      guard let window else { return }
      window.styleMask.insert(.fullSizeContentView)
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.titlebarSeparatorStyle = .none
      window.toolbar?.isVisible = false
      window.isMovableByWindowBackground = true
      window.backgroundColor = TarvenDynamicColor.nsColor(.window)
      let increaseContrast =
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        || TarvenAccessibilityFixture.enabled
      let appearance = TarvenWindowAppearance.resolved(
        increaseContrast: increaseContrast, theme: theme)
      if window.appearance?.name != appearance?.name {
        window.appearance = appearance
      }
      controls.attach(to: window)
      window.contentView?.needsLayout = true
      #if DEBUG
        if !configuredFixtureSize, ShowcaseUITestFixture.enabled {
          configuredFixtureSize = true
          window.setContentSize(NSSize(width: 1440, height: 900))
          window.center()
        }
        if !configuredFixtureSize, CinemaUITestFixture.enabled {
          configuredFixtureSize = true
          let minimum = ProcessInfo.processInfo.environment["TARVEN_CINEMA_MINIMUM_WINDOW"] == "1"
          window.setContentSize(NSSize(width: minimum ? 760 : 1470, height: minimum ? 560 : 916))
        }
      #endif
    }
  }
}

extension View {
  @ViewBuilder
  func tarvenFullWindowCanvas() -> some View {
    if #available(macOS 15.0, *) {
      containerBackground(for: .window) { TarvenBackdrop() }
    } else {
      self
    }
  }

  @ViewBuilder
  func tarvenRemoveEmptyWindowToolbar() -> some View {
    if #available(macOS 15.0, *) {
      self
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar(removing: .sidebarToggle)
        .toolbar(removing: .title)
    } else {
      self
    }
  }
}

/// A panel: `field` slate with the panel radius and a line. Settings use rows instead.
struct TarvenSurface<Content: View>: View {
  @Environment(\.tarvenReduceTransparency) private var reduceTransparency
  @Environment(\.tarvenCorners) private var corners
  let material: Bool
  let radius: CGFloat?
  let padding: CGFloat
  let content: Content

  init(
    material: Bool = false,
    radius: CGFloat? = nil,
    padding: CGFloat = 20,
    @ViewBuilder content: () -> Content
  ) {
    self.material = material
    self.radius = radius
    self.padding = padding
    self.content = content()
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: radius ?? corners.panel, style: .continuous)
    content
      .padding(padding)
      .background {
        if material && !reduceTransparency {
          Rectangle().fill(.regularMaterial)
        } else {
          Rectangle().fill(.tarvenField)
        }
      }
      .clipShape(shape)
      .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
  }
}

/// Shared glass chrome with consistent Reduce Transparency fallback and High Contrast border.
struct TarvenGlassBackground<S: InsettableShape>: ViewModifier {
  @Environment(\.tarvenReduceTransparency) private var reduceTransparency
  @Environment(\.tarvenContrast) private var contrast
  let shape: S
  let material: Material
  let opaqueFill: Color
  let selected: Bool

  func body(content: Content) -> some View {
    content
      .background {
        if reduceTransparency {
          shape.fill(opaqueFill)
        } else {
          shape.fill(material)
        }
      }
      .clipShape(shape)
      .overlay {
        shape.strokeBorder(
          TarvenDesign.controlBorder(for: contrast, selected: selected),
          lineWidth: TarvenDesign.strokeWidth(for: contrast))
      }
  }
}

extension View {
  func tarvenGlass<S: InsettableShape>(
    in shape: S,
    material: Material = .ultraThinMaterial,
    opaqueFill: Color = TarvenDesign.raisedSurface,
    selected: Bool = false
  ) -> some View {
    modifier(
      TarvenGlassBackground(
        shape: shape, material: material, opaqueFill: opaqueFill, selected: selected))
  }
}

// Kept as a compatibility entry point for existing settings and setup views.
struct CinemaMaterialCard<Content: View>: View {
  let content: Content

  init(@ViewBuilder content: () -> Content) { self.content = content() }

  var body: some View {
    TarvenSurface(material: false) { content }
  }
}

/// Readable count pill beside page and section headings (replaces dim 10 pt tertiary numerals).
/// A count beside a title: plain muted figures, no pill.
struct TarvenCountBadge: View {
  let count: Int

  var body: some View {
    Text(String(count))
      .font(TarvenType.caption)
      .monospacedDigit()
      .foregroundStyle(.tarvenTextMuted)
  }
}

/// Consistent header for every top-level sidebar destination (34 pt bold title + optional count).
struct TarvenPageHeader<Trailing: View>: View {
  let title: String
  var subtitle: String? = nil
  var count: Int? = nil
  var titleIdentifier: String? = nil
  @ViewBuilder let trailing: () -> Trailing

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .center, spacing: 10) {
        headerTitle
        if let count {
          TarvenCountBadge(count: count)
        }
        Spacer(minLength: 12)
        trailing()
      }
      if let subtitle {
        Text(subtitle)
          .font(TarvenType.body)
          .foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @ViewBuilder
  private var headerTitle: some View {
    let text = Text(title)
      .font(TarvenType.pageTitle)
      .foregroundStyle(.tarvenText)
      .accessibilityAddTraits(.isHeader)
    if let titleIdentifier {
      text.accessibilityIdentifier(titleIdentifier)
    } else {
      text
    }
  }
}

extension TarvenPageHeader where Trailing == EmptyView {
  init(
    title: String,
    subtitle: String? = nil,
    count: Int? = nil,
    titleIdentifier: String? = nil
  ) {
    self.init(
      title: title, subtitle: subtitle, count: count, titleIdentifier: titleIdentifier,
      trailing: { EmptyView() })
  }
}

/// Unified empty and error state so placement, spacing, and button styling match across pages.
struct TarvenUnavailableAction {
  let title: String
  var prominent = true
  var identifier: String? = nil
  var shortcut: KeyboardShortcut? = nil
  let action: () -> Void
}

struct TarvenUnavailableView: View {
  let title: String
  let systemImage: String
  var message: String? = nil
  var primaryAction: TarvenUnavailableAction? = nil
  var secondaryAction: TarvenUnavailableAction? = nil
  var minHeight: CGFloat = 320

  var body: some View {
    VStack(spacing: 16) {
      Image(systemName: systemImage)
        .font(.system(size: 40, weight: .light))
        .symbolRenderingMode(.monochrome)
        .foregroundStyle(.tarvenTextMuted)
        .accessibilityHidden(true)
      VStack(spacing: 8) {
        Text(title)
          .font(TarvenType.section)
          .foregroundStyle(.tarvenText)
          .multilineTextAlignment(.center)
        if let message, !message.isEmpty {
          Text(message)
            .font(TarvenType.body)
            .foregroundStyle(.tarvenTextMuted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 460)
        }
      }
      if primaryAction != nil || secondaryAction != nil {
        HStack(spacing: 12) {
          if let secondaryAction {
            actionButton(secondaryAction)
          }
          if let primaryAction {
            actionButton(primaryAction)
          }
        }
        .padding(.top, 4)
      }
    }
    .padding(32)
    .frame(maxWidth: .infinity, minHeight: minHeight)
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder
  private func actionButton(_ spec: TarvenUnavailableAction) -> some View {
    let base = Button(spec.title, action: spec.action)
    let styled = Group {
      if spec.prominent {
        base.buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
      } else {
        base.buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
      }
    }
    let withShortcut = Group {
      if let shortcut = spec.shortcut {
        styled.keyboardShortcut(shortcut)
      } else {
        styled
      }
    }
    if let identifier = spec.identifier {
      withShortcut.accessibilityIdentifier(identifier)
    } else {
      withShortcut
    }
  }
}

struct TarvenSectionHeading: View {
  let title: String
  var count: Int?
  var trailing: AnyView?

  init(title: String, count: Int? = nil) {
    self.title = title
    self.count = count
    trailing = nil
  }

  init<Trailing: View>(title: String, count: Int? = nil, @ViewBuilder trailing: () -> Trailing) {
    self.title = title
    self.count = count
    self.trailing = AnyView(trailing())
  }

  var body: some View {
    HStack(alignment: .center, spacing: 8) {
      Text(title)
        .font(TarvenType.section)
        .foregroundStyle(.tarvenText)
      if let count {
        TarvenCountBadge(count: count)
      }
      Spacer(minLength: 12)
      trailing
    }
  }
}

/// Settings rows line their control up with the middle of the title's first line, not with its
/// baseline (macOS 26's taller pop-up buttons then sat higher than "Intros") and not with the middle
/// of a title plus its explanation below.
extension VerticalAlignment {
  private enum TarvenSettingTitleLine: AlignmentID {
    static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
      dimensions[VerticalAlignment.center]
    }
  }

  static let tarvenSettingTitleLine = VerticalAlignment(TarvenSettingTitleLine.self)
}

enum TarvenSettingRowAlignment {
  /// Controls up to this height (pop-up buttons, steppers, switches, one line of text) are centred
  /// as a whole; taller content (wrapped text) lines up by its own first line.
  static let singleLineHeight: CGFloat = 34

  /// From a line's baseline up to the middle of its capitals, in the body font Settings uses.
  static var baselineToLineMiddle: CGFloat {
    NSFont.preferredFont(forTextStyle: .body).capHeight / 2
  }

  /// Where the title's first line has its middle.
  static func titleLine(_ dimensions: ViewDimensions) -> CGFloat {
    dimensions[.firstTextBaseline] - baselineToLineMiddle
  }

  /// Where a control has its middle, or a taller text block its first line.
  static func control(_ dimensions: ViewDimensions) -> CGFloat {
    dimensions.height <= singleLineHeight
      ? dimensions[VerticalAlignment.center] : titleLine(dimensions)
  }
}

/// Settings rows read the same on every page: the label (and its explanation below it) on the
/// left, the switch on the right, as on the server pages. Set once for all of Settings.
struct TarvenSettingToggleStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .tarvenSettingTitleLine, spacing: 16) {
      configuration.label
        .frame(maxWidth: .infinity, alignment: .leading)
        .alignmentGuide(.tarvenSettingTitleLine, computeValue: TarvenSettingRowAlignment.titleLine)
      Toggle("", isOn: configuration.$isOn)
        .labelsHidden()
        .toggleStyle(.switch)
        .alignmentGuide(.tarvenSettingTitleLine, computeValue: TarvenSettingRowAlignment.control)
    }
    .accessibilityRepresentation {
      Toggle(isOn: configuration.$isOn) { configuration.label }
        .toggleStyle(.switch)
    }
  }
}

/// A labeled value or menu in Settings: the label on the left, the control flush to the right edge
/// so menus and switches share one clean trailing column.
struct TarvenSettingLabeledContentStyle: LabeledContentStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .tarvenSettingTitleLine, spacing: 16) {
      configuration.label
        .frame(maxWidth: .infinity, alignment: .leading)
        .alignmentGuide(.tarvenSettingTitleLine, computeValue: TarvenSettingRowAlignment.titleLine)
      configuration.content
        .multilineTextAlignment(.trailing)
        .alignmentGuide(.tarvenSettingTitleLine, computeValue: TarvenSettingRowAlignment.control)
    }
  }
}

/// Right-aligned pop-up menu for Settings rows so every picker ends on the same trailing edge as
/// the switches above and below it.
struct TarvenSettingPicker<SelectionValue: Hashable, Content: View>: View {
  let title: String
  @Binding var selection: SelectionValue
  @ViewBuilder let content: () -> Content

  init(
    _ title: String,
    selection: Binding<SelectionValue>,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.title = title
    _selection = selection
    self.content = content
  }

  var body: some View {
    Picker(title, selection: $selection, content: content)
      .labelsHidden()
      .fixedSize()
  }
}

extension View {
  /// The shared row layout for Settings and its sheets.
  func tarvenSettingRows() -> some View {
    toggleStyle(TarvenSettingToggleStyle())
      .labeledContentStyle(TarvenSettingLabeledContentStyle())
  }

  /// Keeps settings explanation lines within a comfortable reading measure on wide windows.
  func tarvenSettingsDescriptionWidth() -> some View {
    frame(maxWidth: TarvenDesign.settingsDetailTextMaxWidth, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// A group of settings rows: a heading, an optional sentence, the rows, and a line below. Never a
/// card (DESIGN.md › Settings). `symbol` is kept for call sites and not drawn.
struct TarvenSettingsSection<Content: View>: View {
  let title: String
  let symbol: String?
  let description: String?
  let content: Content

  init(
    _ title: String,
    symbol: String? = nil,
    description: String? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.symbol = symbol
    self.description = description
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(TarvenType.body)
          .foregroundStyle(.tarvenTextMuted)
          .accessibilityAddTraits(.isHeader)
        if let description {
          Text(description)
            .font(TarvenType.caption)
            .foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }
      }
      .padding(.bottom, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .overlay(alignment: .bottom) {
        Rectangle().fill(.tarvenLine).frame(height: 1)
      }
      content
    }
    .padding(.top, 24)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The destructive group at the end of a page: the same rows, with the heading in `dangerText`.
struct TarvenDangerZoneSection<Content: View>: View {
  let title: String
  let description: String?
  let content: Content

  init(
    _ title: String = "Danger zone",
    description: String? =
      "These actions can't be undone. They ask for the server password.",
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.description = description
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(TarvenType.section)
          .foregroundStyle(.tarvenDangerText)
          .accessibilityAddTraits(.isHeader)
        if let description {
          Text(description)
            .font(TarvenType.caption)
            .foregroundStyle(.tarvenTextMuted)
            .tarvenSettingsDescriptionWidth()
        }
      }
      content
    }
    .padding(.vertical, 24)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Shared search field used across Library, Movies, TV Shows, People, Wishes, and Settings.
struct TarvenSearchField: View {
  @Environment(\.tarvenCorners) private var corners
  let prompt: String
  @Binding var text: String
  var focus: FocusState<Bool>.Binding? = nil
  var identifier: String? = nil
  var compact = false
  var onSubmit: (() -> Void)? = nil

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(.tarvenTextMuted)
      field
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .foregroundStyle(.tarvenTextMuted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear search")
      }
    }
    .font(TarvenType.body)
    .padding(.horizontal, 12)
    .frame(height: compact ? 32 : 38)
    .background(.tarvenField, in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
  }

  @ViewBuilder
  private var field: some View {
    let base = TextField(prompt, text: $text)
      .textFieldStyle(.plain)
      .onSubmit { onSubmit?() }
    let withFocus = Group {
      if let focus {
        base.focused(focus)
      } else {
        base
      }
    }
    if let identifier {
      withFocus.accessibilityIdentifier(identifier)
    } else {
      withFocus
    }
  }
}

struct TarvenIconControl: View {
  @Environment(\.tarvenContrast) private var contrast
  @Environment(\.isEnabled) private var isEnabled
  let symbol: String
  let label: String
  var selected = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 15, weight: .regular))
        .frame(width: TarvenDesign.minimumControlSize, height: TarvenDesign.minimumControlSize)
        .tarvenGlass(in: Circle(), selected: selected)
        .opacity(isEnabled ? 1 : TarvenDesign.disabledOpacity(for: contrast))
    }
    .buttonStyle(TarvenPressableButtonStyle())
    .accessibilityLabel(label)
  }
}

/// A quiet title-bar glyph like the system's own sidebar button: no circle, regular weight, only a
/// soft highlight on hover and press. The whole 44 pt square stays clickable, centred on the
/// traffic lights by its caller.
struct TarvenTitleBarGlyphButton: View {
  @Environment(\.tarvenContrast) private var contrast
  let symbol: String
  let label: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 16, weight: .regular))
        .frame(width: TarvenDesign.minimumControlSize, height: TarvenDesign.minimumControlSize)
        .contentShape(Rectangle())
    }
    .buttonStyle(TarvenTitleBarGlyphStyle(contrast: contrast))
    .accessibilityLabel(label)
  }
}

private struct TarvenTitleBarGlyphStyle: ButtonStyle {
  let contrast: ColorSchemeContrast
  @State private var hovering = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(hovering || configuration.isPressed ? .primary : .secondary)
      .background {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
          .fill(.white.opacity(highlight(pressed: configuration.isPressed)))
          .frame(width: 32, height: 26)
      }
      .onHover { hovering = $0 }
  }

  private func highlight(pressed: Bool) -> Double {
    let strong = contrast == .increased
    if pressed { return strong ? 0.22 : 0.14 }
    return hovering ? (strong ? 0.14 : 0.08) : 0
  }
}

/// A round glass menu button. `.button` with a plain style draws the full circle and keeps the
/// whole 44 pt circle clickable; the borderless style shrinks custom labels to the bare glyph.
struct TarvenIconMenu<Content: View>: View {
  let symbol: String
  let label: String
  @ViewBuilder let content: () -> Content

  var body: some View {
    Menu(content: content) {
      Image(systemName: symbol)
        .font(.system(size: 15, weight: .regular))
        .frame(width: TarvenDesign.minimumControlSize, height: TarvenDesign.minimumControlSize)
        .tarvenGlass(in: Circle())
        .contentShape(Circle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityLabel(label)
  }
}

/// The one main button of a page, sheet or row: white on the dark canvas. `compact` fits a row of
/// a list (wishes, notes) next to regular buttons.
/// The one main button of a page, sheet or row: the accent with `onAccent` text (DESIGN.md ›
/// Buttons). `compact` fits a row of a list (32 pt) next to regular buttons (38 pt).
struct TarvenPrimaryActionButtonStyle: ButtonStyle {
  var compact = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    configuration.label
      .font(TarvenType.bodyEmphasis)
      .foregroundStyle(.tarvenOnAccent)
      .padding(.horizontal, compact ? 12 : 16)
      .frame(minHeight: compact ? 32 : 38)
      .background(.tarvenAccent, in: shape)
      .contentShape(shape)
      .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .animation(reduceMotion ? nil : TarvenMotion.press, value: configuration.isPressed)
  }
}

/// Matching secondary capsule button so toolbar and action-bar buttons share one height and shape.
/// A secondary button: `field` slate with a line, the same height and shape as the primary one.
struct TarvenSecondaryActionButtonStyle: ButtonStyle {
  var compact = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    configuration.label
      .font(TarvenType.bodyEmphasis)
      .foregroundStyle(.tarvenText)
      .padding(.horizontal, compact ? 12 : 16)
      .frame(minHeight: compact ? 32 : 38)
      .background(.tarvenField, in: shape)
      .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
      .contentShape(shape)
      .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .animation(reduceMotion ? nil : TarvenMotion.press, value: configuration.isPressed)
  }
}

/// A button laid over artwork (the hero): white at 14 % with white text, so it reads on any picture.
struct TarvenOnArtworkButtonStyle: ButtonStyle {
  var compact = false
  /// 46 pt beside a hero's Play button (DESIGN.md › Buttons).
  var large = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    configuration.label
      .font(TarvenType.bodyEmphasis)
      .foregroundStyle(.white)
      .padding(.horizontal, compact ? 12 : 16)
      .frame(minHeight: large ? 46 : (compact ? 32 : 38))
      .background(Color.white.opacity(0.14), in: shape)
      .contentShape(shape)
      .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
      .animation(reduceMotion ? nil : TarvenMotion.press, value: configuration.isPressed)
  }
}

/// A destructive button: the `danger` red with white text. Its title repeats the verb.
struct TarvenDestructiveButtonStyle: ButtonStyle {
  var compact = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.tarvenCorners) private var corners

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    configuration.label
      .font(TarvenType.bodyEmphasis)
      .foregroundStyle(.white)
      .padding(.horizontal, compact ? 12 : 16)
      .frame(minHeight: compact ? 32 : 38)
      .background(.tarvenDanger, in: shape)
      .contentShape(shape)
      .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
  }
}

/// A text button without a surface, in `accentText` (Reset, Show all).
struct TarvenPlainButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(TarvenType.bodyEmphasis)
      .foregroundStyle(.tarvenAccentText)
      .contentShape(Rectangle())
      .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
  }
}

struct AuthenticatedArtwork: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.displayScale) private var displayScale
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  let artwork: ArtworkSummary?
  let symbol: String
  var contentMode: ContentMode = .fill
  var placeholderSymbolSize: CGFloat = 36
  /// The title a poster without a picture shows, as the browser and the Linux app do.
  var placeholderTitle: String? = nil
  @State private var image: NSImage?

  var body: some View {
    GeometryReader { geometry in
      let width = ArtworkVariantRequest.width(for: geometry.size.width, scale: displayScale)
      // Artwork already in memory is drawn in the first frame, without a placeholder.
      let shown = cachedImage(width: width) ?? image
      ZStack {
        MediaArtworkPlaceholder(
          symbol: symbol, symbolSize: placeholderSymbolSize,
          title: shown == nil ? placeholderTitle : nil
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Artwork placeholder")
        .accessibilityIdentifier("artwork-placeholder")
        if let shown {
          Image(nsImage: shown)
            .resizable()
            .aspectRatio(contentMode: contentMode)
            .transition(.opacity)
        }
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
      .clipped()
      .task(id: taskID(width: width)) {
        if let cached = cachedImage(width: width) {
          image = cached
          return
        }
        image = nil
        guard let artwork, let profile = model.profile else { return }
        do {
          let loaded = try await model.artworkLoader.image(
            for: artwork, profile: profile,
            width: model.libraryCapabilities.contains("artwork-variants-v1") ? width : nil)
          try Task.checkCancellation()
          // Newly loaded artwork fades in; artwork already in memory is drawn at once.
          withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { image = loaded }
        } catch is CancellationError {
          return
        } catch {
          image = nil
        }
      }
    }
    .accessibilityElement(children: .contain)
  }

  private func cachedImage(width: Int) -> NSImage? {
    guard let artwork, let profile = model.profile else { return nil }
    return model.artworkLoader.cachedImage(
      for: artwork, profile: profile,
      width: model.libraryCapabilities.contains("artwork-variants-v1") ? width : nil)
  }

  private func taskID(width: Int) -> String {
    "\(model.profile?.serverId.uuidString ?? "none"):\(model.profile?.sessionId.uuidString ?? "none"):\(artwork?.id.uuidString ?? "none"):r\(artwork?.revision ?? 0):w\(width):variants\(model.libraryCapabilities.contains("artwork-variants-v1"))"
  }
}

/// Artwork that has not loaded or does not exist: `field` slate with the title's first letter, or
/// the symbol when there is no title.
struct MediaArtworkPlaceholder: View {
  let symbol: String
  var symbolSize: CGFloat = 36
  /// Shown when there is no picture, so a poster still says what it is.
  var title: String? = nil

  var body: some View {
    ZStack {
      Rectangle().fill(.tarvenField)
      if let title, let initial = title.trimmingCharacters(in: .whitespaces).first {
        GeometryReader { geometry in
          VStack(spacing: geometry.size.width * 0.05) {
            Text(String(initial).uppercased())
              .font(TarvenType.size(max(20, geometry.size.width * 0.32), emphasized: true))
              .foregroundStyle(.tarvenTextMuted)
            Text(title)
              .font(TarvenType.size(max(13, geometry.size.width * 0.09)))
              .foregroundStyle(.tarvenTextMuted)
              .multilineTextAlignment(.center)
              .lineLimit(3)
              .minimumScaleFactor(0.7)
          }
          .padding(geometry.size.width * 0.1)
          .frame(width: geometry.size.width, height: geometry.size.height)
        }
      } else {
        Image(systemName: symbol)
          .font(.system(size: symbolSize, weight: .light))
          .foregroundStyle(.tarvenTextMuted)
      }
    }
  }
}

/// Content that fades in when it first appears. It used to glide up on a staggered spring and
/// the hero artwork settled from a zoom for 1.1 s; each frame of that updated the whole window
/// and made opening a page stutter, so a page now arrives with one short fade.
/// `order` is kept for the call sites; it no longer delays anything.
struct TarvenRiseIn: ViewModifier {
  let order: Int
  @State private var shown = false

  func body(content: Content) -> some View {
    content
      .opacity(shown ? 1 : 0)
      .onAppear {
        guard !shown else { return }
        withAnimation(.easeOut(duration: 0.15)) { shown = true }
      }
  }
}

/// Lets a grid or rail move its cards to their new places when the list changes.
struct TarvenListMotion<ID: Equatable>: ViewModifier {
  let ids: ID
  @Environment(\.tarvenReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content.animation(reduceMotion ? nil : TarvenMotion.standard, value: ids)
  }
}

extension View {
  func tarvenAnimation<Value: Equatable>(_ animation: Animation, value: Value) -> some View {
    modifier(TarvenAnimated(animation: animation, value: value))
  }
  func tarvenRiseIn(_ order: Int = 0) -> some View { modifier(TarvenRiseIn(order: order)) }
  func tarvenListMotion<ID: Equatable>(_ ids: ID) -> some View {
    modifier(TarvenListMotion(ids: ids))
  }
}

/// A spinner that appears only when loading takes longer than a moment, so fast loads never
/// flash a progress indicator.
struct TarvenDelayedProgress: View {
  var controlSize: ControlSize = .large
  @State private var visible = false

  var body: some View {
    ProgressView()
      .controlSize(controlSize)
      .opacity(visible ? 1 : 0)
      .task {
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.25)) { visible = true }
      }
  }
}

/// Cards stay fully lit when pressed and sink slightly with a spring instead of dimming.
/// Cards dim to 85 % when pressed; nothing sinks or springs.
struct TarvenCardButtonStyle: ButtonStyle {
  @Environment(\.tarvenReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.85 : 1)
      .animation(reduceMotion ? nil : TarvenMotion.press, value: configuration.isPressed)
  }
}

/// Progress on artwork: a 4 pt pill, white 28 % track, `accentText` fill (white in light mode).
struct TarvenProgressPill: View {
  let fraction: Double
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    GeometryReader { geometry in
      Capsule()
        .fill(Color.white.opacity(0.28))
        .overlay(alignment: .leading) {
          Capsule()
            .fill(colorScheme == .dark ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.white))
            .frame(width: geometry.size.width * min(max(fraction, 0), 1))
        }
    }
    .frame(height: 4)
    .accessibilityElement()
    .accessibilityLabel("\(Int((fraction * 100).rounded())) percent watched")
  }
}

/// Watched (24 pt accent circle with a check) and favourite (26 pt circle with a star) markers.
struct TarvenArtworkMarker: View {
  enum Kind { case watched, favorite, unavailable }
  let kind: Kind

  var body: some View {
    switch kind {
    case .watched:
      Image(systemName: "checkmark")
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(.tarvenOnAccent)
        .frame(width: 24, height: 24)
        .background(.tarvenAccent, in: Circle())
        .accessibilityLabel("Watched")
    case .favorite:
      Image(systemName: "star.fill")
        .font(.system(size: 12))
        .foregroundStyle(.white)
        .frame(width: 26, height: 26)
        .background(Color.black.opacity(0.45), in: Circle())
        .accessibilityLabel("Favorite")
    case .unavailable:
      Image(systemName: "exclamationmark")
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(.black)
        .frame(width: 24, height: 24)
        .background(.tarvenWarningText, in: Circle())
    }
  }
}

struct MediaPosterCard: View {
  @EnvironmentObject private var model: AppModel
  let item: CatalogItemSummary
  var width: CGFloat = 154
  @State private var hovering = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    VStack(alignment: .leading, spacing: 8) {
      ZStack(alignment: .bottom) {
        AuthenticatedArtwork(
          artwork: item.poster, symbol: item.kind == .movie ? "film" : "tv",
          placeholderTitle: item.title)
        if MediaWatchPresentation.isWatched(item) {
          Rectangle().fill(.tarvenScrim).opacity(0.35)
        }
        if let progress = item.progressFraction {
          TarvenProgressPill(fraction: progress).padding(8)
        }
      }
      .frame(width: width, height: width * 1.5)
      .clipShape(shape)
      .overlay(alignment: .topTrailing) {
        if hasBadges { badges }
      }
      .overlay {
        shape.strokeBorder(
          hovering ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenLine),
          lineWidth: hovering ? 2 : 1)
      }

      VStack(alignment: .leading, spacing: 2) {
        Text(item.title)
          .font(TarvenType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(1)
        Text(secondaryLine)
          .font(TarvenType.caption)
          .foregroundStyle(
            MediaAvailabilityPresentation.message(for: item) != nil
              ? AnyShapeStyle(.tarvenWarningText) : AnyShapeStyle(.tarvenTextMuted)
          )
          .lineLimit(1)
      }
      .frame(width: width, alignment: .leading)
    }
    .contentShape(Rectangle())
    .animation(reduceMotion ? nil : TarvenMotion.quick, value: hovering)
    .onHover { hovering = $0 }
    .task(id: hovering) {
      // Once the pointer rests on a title, prepare its detail page so it opens complete.
      guard hovering else { return }
      try? await Task.sleep(for: .milliseconds(100))
      guard !Task.isCancelled else { return }
      model.prepareDetail(for: item)
    }
  }

  /// Favorite, unavailable and watched markers, drawn only when one applies.
  private var hasBadges: Bool {
    item.isFavorite || MediaAvailabilityPresentation.message(for: item) != nil
      || MediaWatchPresentation.isWatched(item)
  }

  private var badges: some View {
    VStack(spacing: 6) {
      if item.isFavorite { TarvenArtworkMarker(kind: .favorite) }
      if MediaAvailabilityPresentation.message(for: item) != nil {
        TarvenArtworkMarker(kind: .unavailable)
          .accessibilityLabel(
            MediaAvailabilityPresentation.message(for: item) ?? "Media unavailable")
      }
      if MediaWatchPresentation.isWatched(item) { TarvenArtworkMarker(kind: .watched) }
    }
    .padding(8)
  }

  private var secondaryLine: String {
    if let message = MediaAvailabilityPresentation.message(for: item) { return message }
    if let year = item.year { return String(year) }
    return item.kind.displayName
  }
}

/// A wide card (Continue watching, episodes): the still, then the title and one line below it.
/// `eyebrow` (an episode number, "Up next") becomes that line instead of a label on the picture.
struct LandscapeMediaCard: View {
  let item: CatalogItemSummary
  var width: CGFloat = 320
  var eyebrow: String?
  @State private var hovering = false
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenCorners) private var corners

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    VStack(alignment: .leading, spacing: 8) {
      ZStack(alignment: .bottom) {
        AuthenticatedArtwork(
          artwork: item.backdrop ?? item.poster,
          symbol: item.kind == .movie ? "film" : item.kind == .episode ? "play.rectangle" : "tv",
          placeholderTitle: item.title)
        if MediaWatchPresentation.isWatched(item) {
          Rectangle().fill(.tarvenScrim).opacity(0.35)
        }
        if let progress = item.progressFraction {
          TarvenProgressPill(fraction: progress).padding(.horizontal, 10).padding(.bottom, 8)
        }
      }
      .frame(width: width, height: width * 0.5625)
      .clipShape(shape)
      .overlay(alignment: .topTrailing) {
        HStack(spacing: 6) {
          AvailabilityBadge(
            availability: item.availability, libraryAvailability: item.libraryAvailability)
          if MediaWatchPresentation.isWatched(item) { TarvenArtworkMarker(kind: .watched) }
        }
        .padding(8)
      }
      .overlay {
        shape.strokeBorder(
          hovering ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenLine),
          lineWidth: hovering ? 2 : 1)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(item.title)
          .font(TarvenType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(1)
        Text(eyebrow ?? item.year.map(String.init) ?? item.kind.displayName)
          .font(TarvenType.caption)
          .foregroundStyle(.tarvenTextMuted)
          .lineLimit(1)
      }
      .frame(width: width, alignment: .leading)
    }
    .contentShape(Rectangle())
    .animation(reduceMotion ? nil : TarvenMotion.quick, value: hovering)
    .onHover { hovering = $0 }
  }
}

struct AvailabilityBadge: View {
  @Environment(\.tarvenCorners) private var corners
  let availability: MediaAvailability
  var libraryAvailability: LibraryAvailability? = nil

  var body: some View {
    if let message = MediaAvailabilityPresentation.message(
      availability: availability, libraryAvailability: libraryAvailability)
    {
      Label(message, systemImage: "exclamationmark.triangle")
        .font(TarvenType.caption)
        .foregroundStyle(.tarvenWarningText)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
          .tarvenScrim.opacity(0.82),
          in: RoundedRectangle(cornerRadius: corners.control, style: .continuous))
    }
  }
}

enum MediaAvailabilityPresentation {
  static let offlineDetailNotice = "This file is offline; its details and progress are kept."

  static func isOffline(_ item: CatalogItemSummary) -> Bool {
    item.availability != .available || item.libraryAvailability == .unavailable
  }

  static func message(for item: CatalogItemSummary) -> String? {
    message(availability: item.availability, libraryAvailability: item.libraryAvailability)
  }

  static func message(
    availability: MediaAvailability, libraryAvailability: LibraryAvailability?
  ) -> String? {
    switch libraryAvailability {
    case .unavailable: return "Media drive disconnected"
    case .error: return "Media access unavailable"
    case .unknown, .available, nil: break
    }
    switch availability {
    case .available: return nil
    case .missing: return "Media file unavailable"
    case .error: return "Media access unavailable"
    }
  }

  static func canPlay(_ item: CatalogItemSummary) -> Bool {
    item.kind != .series && message(for: item) == nil
  }
}

enum MediaWatchPresentation {
  static func isWatched(_ item: CatalogItemSummary) -> Bool {
    if let state = item.watchState { return state == .completed }
    return item.progress?.isCompleted == true
  }
}

/// A short question before an action that can't be undone with one click. Modal, so it also works
/// from menus and sheets.
@MainActor
enum TarvenConfirm {
  static func ask(_ title: String, _ message: String, action: String) -> Bool {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: action).hasDestructiveAction = true
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }
}

/// Done in a sheet that only shows things: Return and Escape both close it, as every sheet does.
struct TarvenSheetDoneButton: View {
  var title = "Done"
  let action: () -> Void

  var body: some View {
    Button(title, action: action)
      .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
      .keyboardShortcut(.defaultAction)
      .background {
        Button("Close", action: action)
          .keyboardShortcut(.cancelAction)
          .opacity(0)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
  }
}

/// The one way Tarven shows a problem: an orange sign, what went wrong and, where it helps, Try
/// Again. Floating over a page by default; `inline` places it in a settings section or a sheet.
/// The one way Tarven shows a problem: a sign in `warningText`, what went wrong and, where it helps,
/// Try again. Floating over a page by default; `inline` places it in a settings group or a sheet.
struct ErrorBanner: View {
  let message: String
  var retry: (() -> Void)?
  var retryLabel = "Try again"
  var retryDisabled = false
  var inline = false
  @Environment(\.tarvenCorners) private var corners

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    let banner = HStack(spacing: 12) {
      Image(systemName: "exclamationmark.triangle")
        .foregroundStyle(.tarvenWarningText)
        .accessibilityHidden(true)
      Text(message)
        .font(TarvenType.body)
        .foregroundStyle(.tarvenText)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      if let retry {
        Button(retryLabel, action: retry)
          .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
          .disabled(retryDisabled)
      }
    }
    .padding(12)
    .background(.tarvenField, in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .accessibilityElement(children: .contain)
    if inline {
      banner.frame(maxWidth: .infinity, alignment: .leading)
    } else {
      banner
        .frame(maxWidth: 760)
        .padding(.horizontal, TarvenDesign.pagePadding)
        .padding(.bottom, 16)
    }
  }
}

/// The header every sheet shares: a symbol tile, the title and one sentence saying what it is for.
/// The header every sheet shares: the title and one sentence saying what it is for. `symbol` is
/// kept for call sites and not drawn.
struct TarvenSheetHeader: View {
  let title: String
  let subtitle: String
  let symbol: String

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(TarvenType.pageTitle)
        .foregroundStyle(.tarvenText)
        .accessibilityAddTraits(.isHeader)
      Text(subtitle).font(TarvenType.body).foregroundStyle(.tarvenTextMuted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(24)
  }
}

/// The main button of a sheet: Return runs it, it shows its busy title while it works.
struct TarvenSheetAction {
  let title: String
  var busyTitle: String?
  var isBusy = false
  var isDisabled = false
  var role: ButtonRole?
  let action: () -> Void
}

/// The frame every sheet shares: a header saying what it is for, the content, an error banner
/// above the footer, and a footer with an optional note or side action, Cancel (Escape) and the
/// main action (Return). Without a main action the footer shows Done, which Escape also closes.
struct TarvenSheet<Content: View, Leading: View>: View {
  let title: String
  let subtitle: String
  let symbol: String
  var errorMessage: String?
  var retry: (() -> Void)?
  var primary: TarvenSheetAction?
  var cancelTitle = "Cancel"
  let onCancel: () -> Void
  @ViewBuilder var leading: () -> Leading
  @ViewBuilder var content: () -> Content

  var body: some View {
    VStack(spacing: 0) {
      TarvenSheetHeader(title: title, subtitle: subtitle, symbol: symbol)
      Divider()
      content()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      if let errorMessage {
        ErrorBanner(message: errorMessage, retry: retry, inline: true)
          .padding(.horizontal, 20)
          .padding(.vertical, 10)
      }
      Divider()
      HStack(spacing: 10) {
        leading()
        Spacer(minLength: 12)
        if let primary {
          Button(cancelTitle, action: onCancel)
            .buttonStyle(TarvenSecondaryActionButtonStyle(compact: true))
            .keyboardShortcut(.cancelAction)
            .disabled(primary.isBusy)
          Button(role: primary.role, action: primary.action) {
            HStack(spacing: 6) {
              if primary.isBusy { ProgressView().controlSize(.small) }
              Text(primary.isBusy ? (primary.busyTitle ?? primary.title) : primary.title)
            }
          }
          .buttonStyle(TarvenPrimaryActionButtonStyle(compact: true))
          .keyboardShortcut(.defaultAction)
          .disabled(primary.isDisabled || primary.isBusy)
        } else {
          TarvenSheetDoneButton(
            title: cancelTitle == "Cancel" ? "Done" : cancelTitle, action: onCancel)
        }
      }
      .padding(16)
    }
    .background(.tarvenWindow)
    .interactiveDismissDisabled(primary?.isBusy == true)
  }
}

extension TarvenSheet where Leading == EmptyView {
  init(
    title: String, subtitle: String, symbol: String, errorMessage: String? = nil,
    retry: (() -> Void)? = nil, primary: TarvenSheetAction? = nil, cancelTitle: String = "Cancel",
    onCancel: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content
  ) {
    self.init(
      title: title, subtitle: subtitle, symbol: symbol, errorMessage: errorMessage, retry: retry,
      primary: primary, cancelTitle: cancelTitle, onCancel: onCancel, leading: { EmptyView() },
      content: content)
  }
}

/// One setting (DESIGN.md › Settings): the title, a Reset link once the value differs from its
/// default, and one line saying what it does on the left; the control on the right; a line below.
struct TarvenSettingRow<Control: View>: View {
  let title: String
  let description: String
  var reset: (() -> Void)? = nil
  @ViewBuilder let control: () -> Control

  var body: some View {
    HStack(alignment: .center, spacing: 24) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 12) {
          Text(title).font(TarvenType.size(16)).foregroundStyle(.tarvenText)
          if let reset {
            Button("Reset", action: reset)
              .buttonStyle(TarvenPlainButtonStyle())
              .underline()
              .accessibilityLabel("Reset \(title)")
          }
        }
        Text(description)
          .font(TarvenType.body)
          .foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: 520, alignment: .leading)
      Spacer(minLength: 0)
      control()
    }
    .padding(.vertical, 16)
    .overlay(alignment: .bottom) {
      Rectangle().fill(.tarvenLine).frame(height: 1)
    }
    .accessibilityElement(children: .contain)
  }
}

/// A segmented choice: `field` slate with a line, the chosen segment filled with the accent.
struct TarvenSegmented<Value: Hashable>: View {
  let options: [Value]
  @Binding var selection: Value
  let title: (Value) -> String
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenReduceMotion) private var reduceMotion

  var body: some View {
    let outer = RoundedRectangle(cornerRadius: corners.control + 3, style: .continuous)
    HStack(spacing: 2) {
      ForEach(options, id: \.self) { option in
        let chosen = option == selection
        Button {
          selection = option
        } label: {
          Text(title(option))
            .font(TarvenType.body)
            .foregroundStyle(
              chosen ? AnyShapeStyle(.tarvenOnAccent) : AnyShapeStyle(.tarvenTextMuted)
            )
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .background(
              RoundedRectangle(cornerRadius: corners.control, style: .continuous)
                .fill(chosen ? AnyShapeStyle(.tarvenAccent) : AnyShapeStyle(Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
      }
    }
    .padding(3)
    .background(.tarvenField, in: outer)
    .overlay { outer.strokeBorder(.tarvenLine, lineWidth: 1) }
    .animation(reduceMotion ? nil : TarvenMotion.quick, value: selection)
    .fixedSize()
  }
}
