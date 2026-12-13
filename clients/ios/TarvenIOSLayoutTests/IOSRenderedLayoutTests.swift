import SwiftUI
import Testing
import UIKit

@testable import TarvenIOS

/// Renders real SwiftUI iPhone and iPad screens inside UIHostingController across compact iPhones,
/// Landscape, iPad Slide Over (320 pt), iPad Split View, iPad Pro 13-inch, and Dynamic Type AX5 to
/// catch horizontal overflow, crushed columns, and clipped controls automatically.
@Suite("iOS & iPad Rendered Screen Layout")
@MainActor
struct IOSRenderedLayoutTests {
  struct Viewport: Sendable {
    let name: String
    let size: CGSize
    let horizontal: UserInterfaceSizeClass
    let vertical: UserInterfaceSizeClass
    let dynamicType: DynamicTypeSize
    let contentSizeCategory: UIContentSizeCategory

    static let phoneMatrix: [Viewport] = [
      .init(
        name: "iPhone SE Portrait",
        size: CGSize(width: 375, height: 667),
        horizontal: .compact, vertical: .regular,
        dynamicType: .large, contentSizeCategory: .large),
      .init(
        name: "iPhone SE Landscape",
        size: CGSize(width: 667, height: 375),
        horizontal: .compact, vertical: .compact,
        dynamicType: .large, contentSizeCategory: .large),
      .init(
        name: "iPhone 17 Pro Portrait",
        size: CGSize(width: 402, height: 874),
        horizontal: .compact, vertical: .regular,
        dynamicType: .large, contentSizeCategory: .large),
      .init(
        name: "iPhone SE AX5",
        size: CGSize(width: 375, height: 667),
        horizontal: .compact, vertical: .regular,
        dynamicType: .accessibility5,
        contentSizeCategory: .accessibilityExtraExtraExtraLarge),
    ]

    static let padMatrix: [Viewport] = [
      .init(
        name: "iPad Slide Over 320pt",
        size: CGSize(width: 320, height: 744),
        horizontal: .compact, vertical: .regular,
        dynamicType: .large, contentSizeCategory: .large),
      .init(
        name: "iPad Split View Compact xxxLarge",
        size: CGSize(width: 375, height: 1024),
        horizontal: .compact, vertical: .regular,
        dynamicType: .xxxLarge, contentSizeCategory: .extraExtraExtraLarge),
      .init(
        name: "iPad Pro 13-inch Portrait",
        size: CGSize(width: 1032, height: 1376),
        horizontal: .regular, vertical: .regular,
        dynamicType: .large, contentSizeCategory: .large),
      .init(
        name: "iPad Pro 13-inch AX3",
        size: CGSize(width: 1032, height: 1376),
        horizontal: .regular, vertical: .regular,
        dynamicType: .accessibility3,
        contentSizeCategory: .accessibilityExtraLarge),
    ]

    static let all: [Viewport] = phoneMatrix + padMatrix
  }

  private struct LayoutAuditResult {
    var renderedViewCount = 0
    var verticalScrollOverflows: [String] = []
    var outOfBoundsControls: [String] = []
    var crushedTextViews: [String] = []
  }

  private func assertScreenFits<Content: View>(
    screenName: String,
    viewport: Viewport,
    model: IOSAppModel,
    theme: IOSThemeChoice = .dark,
    @ViewBuilder content: () -> Content
  ) async throws {
    var appearance = IOSAppearance.standard
    appearance.theme = theme
    let root = content()
      .environmentObject(model)
      .tarvenAppearanceRoot(appearance)
      .environment(\.horizontalSizeClass, viewport.horizontal)
      .environment(\.verticalSizeClass, viewport.vertical)
      .environment(\.dynamicTypeSize, viewport.dynamicType)

    let style: UIUserInterfaceStyle = theme == .light ? .light : .dark
    let controller = UIHostingController(rootView: root)
    controller.traitOverrides.userInterfaceStyle = style
    controller.traitOverrides.horizontalSizeClass =
      viewport.horizontal == .regular ? .regular : .compact
    controller.traitOverrides.verticalSizeClass =
      viewport.vertical == .compact ? .compact : .regular
    controller.traitOverrides.preferredContentSizeCategory = viewport.contentSizeCategory

    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
      "Expected an active UIWindowScene in hosted iOS Simulator test runner")
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(origin: .zero, size: viewport.size)
    window.overrideUserInterfaceStyle = style
    window.rootViewController = controller
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      window.rootViewController = nil
    }

    controller.view.frame = window.bounds
    controller.view.setNeedsLayout()
    controller.view.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(80))
    controller.view.setNeedsLayout()
    controller.view.layoutIfNeeded()

    if let dumpDir = ProcessInfo.processInfo.environment["TARVEN_IOS_RENDER_DIR"], !dumpDir.isEmpty
    {
      let safeViewport = viewport.name.replacingOccurrences(of: " ", with: "-")
      let filename = "\(screenName)_\(theme.rawValue)_\(safeViewport).png"
      let url = URL(fileURLWithPath: dumpDir, isDirectory: true).appendingPathComponent(filename)
      let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
      let image = renderer.image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      }
      if let png = image.pngData() {
        try? FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? png.write(to: url)
      }
    }

    var audit = LayoutAuditResult()
    inspect(
      view: controller.view,
      in: window,
      viewportWidth: viewport.size.width,
      insideHorizontalCarousel: false,
      result: &audit)

    #expect(
      audit.renderedViewCount > 1,
      "\(screenName) on \(viewport.name) rendered an empty view hierarchy")
    #expect(
      audit.verticalScrollOverflows.isEmpty,
      "\(screenName) on \(viewport.name) overflows horizontally in vertical ScrollView: \(audit.verticalScrollOverflows)"
    )
    #expect(
      audit.outOfBoundsControls.isEmpty,
      "\(screenName) on \(viewport.name) places controls/text outside viewport [0, \(viewport.size.width)]: \(audit.outOfBoundsControls)"
    )
    #expect(
      audit.crushedTextViews.isEmpty,
      "\(screenName) on \(viewport.name) crushes text into ultra-narrow column: \(audit.crushedTextViews)"
    )
  }

  private func inspect(
    view: UIView,
    in window: UIWindow,
    viewportWidth: CGFloat,
    insideHorizontalCarousel: Bool,
    result: inout LayoutAuditResult
  ) {
    guard !view.isHidden, view.alpha > 0.01 else { return }
    if view.bounds.width > 0, view.bounds.height > 0 {
      result.renderedViewCount += 1
    }

    var inCarousel = insideHorizontalCarousel
    if let scrollView = view as? UIScrollView {
      let boundsW = scrollView.bounds.width
      let contentW = scrollView.contentSize.width
      let contentH = scrollView.contentSize.height
      let isHorizontalShelf =
        !scrollView.alwaysBounceVertical && contentW > boundsW + 2
        && contentH <= scrollView.bounds.height + 2
      if isHorizontalShelf {
        inCarousel = true
      } else if boundsW > 0, contentW > boundsW + 2 {
        result.verticalScrollOverflows.append(
          "\(type(of: scrollView)) contentWidth=\(Int(contentW)) > boundsWidth=\(Int(boundsW))")
      }
    }

    if !inCarousel, view.bounds.width > 0, view.bounds.height > 0 {
      let frame = view.convert(view.bounds, to: window)
      let isCheckedControl =
        view is UILabel || view is UIControl || view is UITextField || view is UITextView
      if isCheckedControl {
        if frame.minX < -2 || frame.maxX > viewportWidth + 2 {
          result.outOfBoundsControls.append(
            "\(type(of: view)) frame=(\(Int(frame.minX))..\(Int(frame.maxX)))")
        }
        if view is UILabel, frame.width < 16, frame.height > 44 {
          result.crushedTextViews.append(
            "\(type(of: view)) size=\(Int(frame.width))x\(Int(frame.height))")
        }
      }
    }

    for subview in view.subviews {
      inspect(
        view: subview,
        in: window,
        viewportWidth: viewportWidth,
        insideHorizontalCarousel: inCarousel,
        result: &result)
    }
  }

  @Test func onboardingConnectionAndPairingScreensFitEveryViewport() async throws {
    for viewport in Viewport.all {
      let connectionModel = await IOSAppModel.layoutFixture(
        scenario: .library, phase: .connection)
      try await assertScreenFits(
        screenName: "SetupIntroduction", viewport: viewport, model: connectionModel
      ) {
        IOSSetupIntroductionView(guide: connectionModel.setupGuide)
      }
      try await assertScreenFits(
        screenName: "Connection", viewport: viewport, model: connectionModel
      ) {
        NavigationStack { IOSConnectionView(browser: connectionModel.browser) }
      }

      let pairingModel = await IOSAppModel.layoutFixture(scenario: .library, phase: .pairing)
      try await assertScreenFits(
        screenName: "Pairing", viewport: viewport, model: pairingModel
      ) {
        IOSPairingView()
      }
    }
  }

  @Test func profilePickerAndPinEntryFitEveryViewportIncludingSlideOverAndLandscape() async throws {
    let profilesModel = await IOSAppModel.layoutFixture(scenario: .profiles, phase: .profiles)
    #expect(!profilesModel.profiles.isEmpty)

    for viewport in Viewport.all {
      profilesModel.selectedProfile = nil
      try await assertScreenFits(
        screenName: "ProfilePicker", viewport: viewport, model: profilesModel
      ) {
        IOSProfilesView()
      }

      profilesModel.selectedProfile = profilesModel.profiles.first
      try await assertScreenFits(
        screenName: "PINEntry", viewport: viewport, model: profilesModel
      ) {
        IOSProfilesView()
      }
    }
  }

  @Test func homeDetailWishesDownloadsAndSettingsFitPhonePadSlideOverAndAX5() async throws {
    let libraryModel = await IOSAppModel.layoutFixture(scenario: .library, phase: .library)
    let adminModel = await IOSAppModel.layoutFixture(scenario: .admin, phase: .library)
    let initialSeries = try #require(
      libraryModel.home?.recentlyAdded.first(where: { $0.kind == .series })
        ?? libraryModel.home?.continueWatching.first)

    for viewport in Viewport.all {
      try await assertScreenFits(
        screenName: "Home", viewport: viewport, model: libraryModel
      ) {
        NavigationStack { IOSHomeView() }
      }

      try await assertScreenFits(
        screenName: "SeriesDetail", viewport: viewport, model: libraryModel
      ) {
        NavigationStack {
          IOSDetailView(id: initialSeries.detailID, initial: initialSeries)
        }
      }

      try await assertScreenFits(
        screenName: "FamilyWishes", viewport: viewport, model: adminModel
      ) {
        NavigationStack { IOSWishesView() }
      }

      try await assertScreenFits(
        screenName: "Downloads", viewport: viewport, model: libraryModel
      ) {
        NavigationStack { IOSDownloadsView(store: libraryModel.offline) }
      }

      try await assertScreenFits(
        screenName: "AdminSettings", viewport: viewport, model: adminModel
      ) {
        IOSSettingsTab()
      }

      try await assertScreenFits(
        screenName: "Appearance", viewport: viewport, model: libraryModel
      ) {
        NavigationStack { IOSAppearanceSettingsView() }
      }
    }

    // Light mode verification across key phone, AX5, and iPad screens.
    for viewport in [Viewport.phoneMatrix[2], Viewport.phoneMatrix[3], Viewport.padMatrix[2]] {
      try await assertScreenFits(
        screenName: "Home", viewport: viewport, model: libraryModel, theme: .light
      ) {
        NavigationStack { IOSHomeView() }
      }
      try await assertScreenFits(
        screenName: "SeriesDetail", viewport: viewport, model: libraryModel, theme: .light
      ) {
        NavigationStack {
          IOSDetailView(id: initialSeries.detailID, initial: initialSeries)
        }
      }
      try await assertScreenFits(
        screenName: "Appearance", viewport: viewport, model: libraryModel, theme: .light
      ) {
        NavigationStack { IOSAppearanceSettingsView() }
      }
      try await assertScreenFits(
        screenName: "AdminSettings", viewport: viewport, model: adminModel, theme: .light
      ) {
        IOSSettingsTab()
      }
    }

    let profilesModel = await IOSAppModel.layoutFixture(scenario: .profiles, phase: .profiles)
    profilesModel.selectedProfile = profilesModel.profiles.first
    try await assertScreenFits(
      screenName: "PINEntry", viewport: Viewport.phoneMatrix[2], model: profilesModel, theme: .light
    ) {
      IOSProfilesView()
    }
  }

  @Test func tourFitsPhoneSEAX5AndMaintenanceLoadsForNonOwnerAdmin() async throws {
    let libraryModel = await IOSAppModel.layoutFixture(scenario: .library, phase: .library)
    let adminModel = await IOSAppModel.layoutFixture(scenario: .admin, phase: .library)

    // F-04: Tarven Tour scrolls cleanly at AX5 on iPhone SE and in iPad Slide Over.
    for viewport in [Viewport.phoneMatrix[3], Viewport.padMatrix[0]] {
      try await assertScreenFits(
        screenName: "TarvenTour", viewport: viewport, model: libraryModel
      ) {
        NavigationStack { IOSGuideView() }
      }
    }

    // F-03: Attaching or changing profiles increments IOSAdministrationModel.revision so
    // mounted loaders always re-run with the active role and permissions.
    let adminState = IOSAdministrationModel()
    let beforeAttach = adminState.revision
    adminState.attach(adminModel)
    #expect(adminState.revision > beforeAttach)
    let afterFirstAttach = adminState.revision
    adminState.attach(adminModel)
    #expect(adminState.revision == afterFirstAttach)
    adminState.attach(libraryModel)
    #expect(adminState.revision > afterFirstAttach)

    // F-01 & F-32: Library Maintenance and Server admin pages render without errors in fixture.
    for page in [
      IOSSettingsPage.maintenance, .backups, .performance, .diagnostics, .network, .move,
    ] {
      let state = IOSAdministrationModel()
      state.attach(adminModel)
      try await assertScreenFits(
        screenName: "Admin-\(page.rawValue)", viewport: Viewport.phoneMatrix[2], model: adminModel
      ) {
        NavigationStack { IOSSettingsDestination(page: page) }.environmentObject(state)
      }
    }
  }
}
