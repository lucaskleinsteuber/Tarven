import SwiftUI

/// Settings › Interface: the start screen, Home's rows and posters, for this profile on this device.
struct IOSInterfaceSettingsView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @State private var value = IOSInterfacePreferences()
  @State private var loaded = false

  var body: some View {
    Form {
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
      Section {
        let rows = value.normalized.homeRowOrder
        ForEach(Array(rows.enumerated()), id: \.element) { index, row in
          HStack {
            Toggle(
              row.title,
              isOn: Binding(
                get: { !value.hiddenHomeRows.contains(row) },
                set: { shown in
                  if shown {
                    value.hiddenHomeRows.remove(row)
                  } else {
                    value.hiddenHomeRows.insert(row)
                  }
                })
            )
            .accessibilityIdentifier("interface-home-row-\(row.rawValue)")
            Button {
              value.move(row, by: -1)
            } label: {
              Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)
            .accessibilityLabel("Move \(row.title) Up")
            Button {
              value.move(row, by: 1)
            } label: {
              Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .disabled(index == rows.count - 1)
            .accessibilityLabel("Move \(row.title) Down")
          }
        }
        Picker("Remove from Continue Watching After", selection: $value.continueWatchingMonths) {
          ForEach(IOSInterfacePreferences.continueWatchingMonthChoices, id: \.self) { months in
            Text(months == 0 ? "Never" : months == 1 ? "1 Month" : "\(months) Months").tag(months)
          }
        }.accessibilityIdentifier("interface-continue-watching-months")
        Button("Reset Home to Defaults") {
          value.homeRowOrder = IOSHomeRow.allCases
          value.hiddenHomeRows = []
          value.continueWatchingMonths = 0
        }
        .accessibilityIdentifier("interface-home-reset")
      } header: {
        Text("Customize Home")
      } footer: {
        Text(
          "Choose which rows Home shows and in which order. A title nobody played for the chosen time leaves Continue Watching; its progress stays. These settings apply to this profile on this device."
        )
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle("Interface")
    .onAppear {
      value = model.interface
      loaded = true
    }
    .onChange(of: value) { _, value in
      guard loaded else { return }
      model.saveInterface(value)
    }
  }
}
