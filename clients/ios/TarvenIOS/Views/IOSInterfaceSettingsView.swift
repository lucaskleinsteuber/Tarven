import SwiftUI

/// Settings › General (the start screen, posters, alerts and stored artwork) and Settings › Home
/// (which rows Home shows and in which order), for this profile on this device, as on the Mac.
struct IOSInterfaceSettingsView: View {
  enum Part { case general, home }
  var part: Part
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var value = IOSInterfacePreferences()
  @State private var loaded = false

  var body: some View {
    Form {
      switch part {
      case .general:
        general
        IOSDeviceSettingsSections()
      case .home:
        home
      }
    }
    .environment(\.editMode, .constant(part == .home ? .active : .inactive))
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle(part == .general ? "General" : "Home")
    .onAppear {
      value = model.interface
      loaded = true
    }
    .onChange(of: value) { _, value in
      guard loaded else { return }
      model.saveInterface(value)
    }
  }

  @ViewBuilder private var general: some View {
    Section {
      Picker("Start Screen", selection: $value.startScreen) {
        ForEach(IOSStartScreen.allCases) { Text($0.title).tag($0) }
      }.accessibilityIdentifier("interface-start-screen")
      Toggle("Show Watched Titles in Rows", isOn: $value.showWatchedInRows)
        .accessibilityIdentifier("interface-show-watched")
      if sizeClass == .regular {
        Picker("Poster Size", selection: $value.posterSize) {
          ForEach(IOSPosterSize.allCases) { Text($0.title).tag($0) }
        }.accessibilityIdentifier("interface-poster-size")
      }
    } footer: {
      Text("Rows on Home leave out finished titles when Show Watched Titles is off.")
    }
  }

  // Rows are sorted by dragging their handle (owner, 30.11.2026: no arrow buttons); the list
  // stays in edit mode so the handles always show, and VoiceOver offers moving them too.
  @ViewBuilder private var home: some View {
    Section {
      ForEach(value.normalized.homeRowOrder, id: \.self) { row in
        let binding = Binding(
          get: { !value.hiddenHomeRows.contains(row) },
          set: { shown in
            if shown {
              value.hiddenHomeRows.remove(row)
            } else {
              value.hiddenHomeRows.insert(row)
            }
          })
        if dynamicTypeSize.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 8) {
            Text(row.title).fixedSize(horizontal: false, vertical: true)
            Toggle(row.title, isOn: binding).labelsHidden()
          }
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("interface-home-row-\(row.rawValue)")
        } else {
          Toggle(row.title, isOn: binding)
            .accessibilityIdentifier("interface-home-row-\(row.rawValue)")
        }
      }
      .onMove { value.moveRows(fromOffsets: $0, toOffset: $1) }
    } header: {
      Text("Rows")
    } footer: {
      Text("Drag a row by its handle to move it. Switch a row off to hide it.")
    }
    Section {
      if dynamicTypeSize.isAccessibilitySize {
        Picker("Remove from Continue Watching After", selection: $value.continueWatchingMonths) {
          ForEach(IOSInterfacePreferences.continueWatchingMonthChoices, id: \.self) { months in
            Text(months == 0 ? "Never" : months == 1 ? "1 Month" : "\(months) Months").tag(months)
          }
        }
        .pickerStyle(.navigationLink)
        .accessibilityIdentifier("interface-continue-watching-months")
      } else {
        Picker("Remove from Continue Watching After", selection: $value.continueWatchingMonths) {
          ForEach(IOSInterfacePreferences.continueWatchingMonthChoices, id: \.self) { months in
            Text(months == 0 ? "Never" : months == 1 ? "1 Month" : "\(months) Months").tag(months)
          }
        }.accessibilityIdentifier("interface-continue-watching-months")
      }
      Button("Reset Home to Defaults") {
        value.homeRowOrder = IOSHomeRow.allCases
        value.hiddenHomeRows = []
        value.continueWatchingMonths = 0
      }
      .accessibilityIdentifier("interface-home-reset")
    } footer: {
      Text(
        "A title nobody played for the chosen time leaves Continue Watching; its progress stays. These settings apply to this profile on this device."
      )
    }
  }
}
