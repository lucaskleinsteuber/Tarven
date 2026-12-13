import SwiftUI
import UIKit

/// Downloads go on in the background; the system wakes Tarven when a file is complete.
final class IOSAppDelegate: NSObject, UIApplicationDelegate {
  func application(
    _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    guard identifier == IOSOfflineDownloader.identifier else {
      completionHandler()
      return
    }
    // Touching the store reconnects to the transfers, whose events then arrive.
    IOSOfflineStore.shared.backgroundCompletion = completionHandler
  }
}

@main
struct TarvenIOSApp: App {
  @UIApplicationDelegateAdaptor(IOSAppDelegate.self) private var appDelegate
  @StateObject private var model = IOSAppModel()
  @StateObject private var appearanceStore = IOSAppearanceStore.shared
  @Environment(\.scenePhase) private var scenePhase

  init() {
    IOSFonts.register()
  }

  var body: some Scene {
    WindowGroup {
      if IOSAppEnvironment.isRunningHostedUnitTests {
        Color.clear
      } else {
        IOSRootView()
          .environmentObject(model)
          .tarvenAppearanceRoot(appearanceStore.appearance)
          .task {
            let appModel = model
            IOSWishNotificationCenter.shared.installDelegateIfNeeded { [weak appModel] in
              appModel?.openWishesFromNotification()
            }
            await model.start()
            IOSVideoEngine.warmUp()
          }
          .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.enterBackground() }
            if phase == .active { model.enterForeground() }
          }
      }
    }
  }
}
