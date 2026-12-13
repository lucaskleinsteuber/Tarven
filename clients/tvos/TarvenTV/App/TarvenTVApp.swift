import SwiftUI

@main
struct TarvenTVApp: App {
  @StateObject private var model = TVAppModel()
  @Environment(\.scenePhase) private var scenePhase

  init() {
    TVFonts.register()
  }

  var body: some Scene {
    WindowGroup {
      TVRootView()
        .environmentObject(model)
        .font(TVType.body)
        .tint(TVDynamicColor.color(.accentText))
        .task {
          await model.start()
          TVVideoEngine.warmUp()
        }
        .onChange(of: scenePhase) { _, phase in
          if phase == .background { model.enterBackground() }
          if phase == .active { model.enterForeground() }
        }
    }
  }
}
