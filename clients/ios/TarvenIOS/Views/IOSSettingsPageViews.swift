import SwiftUI

/// Settings › Activity, as on the Mac: Statistics or History, chosen at the top.
struct IOSActivitySettingsView: View {
  enum Page: String, CaseIterable, Identifiable {
    case statistics = "Statistics"
    case history = "History"
    var id: String { rawValue }
  }

  @AppStorage("tarven.settings.activityPage") private var page = Page.statistics

  var body: some View {
    VStack(spacing: 0) {
      Picker("Show", selection: $page) {
        ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
      }
      .pickerStyle(.segmented)
      .padding(.horizontal, 16)
      .padding(.vertical, 8)
      .accessibilityIdentifier("activity-page")
      switch page {
      case .statistics: IOSStatisticsView(showNavigationTitle: false)
      case .history: IOSWatchHistoryView(showNavigationTitle: false)
      }
    }
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle("Activity")
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// Settings › Profile, as on the Mac: the name and picture, and the PIN that keeps it private.
struct IOSProfileSettingsView: View {
  enum Page: String, CaseIterable, Identifiable {
    case nameAndPicture = "Name and Picture"
    case pin = "PIN"
    var id: String { rawValue }
  }

  @EnvironmentObject private var model: IOSAppModel
  @State private var page = Page.nameAndPicture

  var body: some View {
    // Servers without profile pictures and names only offer the PIN.
    if model.supportsProfilePersonalization {
      VStack(spacing: 0) {
        Picker("Show", selection: $page) {
          ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityIdentifier("profile-page")
        switch page {
        case .nameAndPicture: IOSNameAndPictureView(showNavigationTitle: false)
        case .pin: IOSProfilePINView(showNavigationTitle: false)
        }
      }
      .background(IOSDesign.canvas.ignoresSafeArea())
      .navigationTitle("Profile")
      .navigationBarTitleDisplayMode(.inline)
    } else {
      IOSProfilePINView(showNavigationTitle: false)
    }
  }
}
