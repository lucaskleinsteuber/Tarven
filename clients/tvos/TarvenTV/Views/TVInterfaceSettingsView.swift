import SwiftUI

/// Settings › Interface: the start screen, Home's rows and posters, for this profile on this
/// Apple TV. Rows work like Playback Settings: Select switches or moves to the next value.
struct TVInterfaceSettingsView: View {
  @EnvironmentObject private var model: TVAppModel
  @State private var value = TVInterfacePreferences()
  @State private var loaded = false

  var body: some View {
    HStack(alignment: .top, spacing: 90) {
      VStack(spacing: 26) {
        Image(systemName: "rectangle.3.group.fill").font(.system(size: 150))
          .symbolRenderingMode(.hierarchical).foregroundStyle(.white.opacity(0.85))
        Text("Interface").font(.system(size: 48, weight: .bold))
        Text("These settings apply to this profile on this Apple TV.")
          .font(.system(size: 24)).foregroundStyle(.secondary).multilineTextAlignment(.center)
      }.frame(width: 560).padding(.top, 140)
      ScrollView {
        VStack(spacing: 14) {
          row("Start Screen", value: value.startScreen.title, id: "interface-start-screen") {
            value.startScreen = Self.next(after: value.startScreen, in: TVStartScreen.allCases)
          }
          row(
            "Show Watched Titles in Rows", value: value.showWatchedInRows ? "On" : "Off",
            id: "interface-show-watched"
          ) { value.showWatchedInRows.toggle() }
          row("Poster Size", value: value.posterSize.title, id: "interface-poster-size") {
            value.posterSize = Self.next(after: value.posterSize, in: TVPosterSize.allCases)
          }
          row(
            "Remove from Continue Watching After",
            value: monthsTitle(value.continueWatchingMonths),
            id: "interface-continue-watching-months"
          ) {
            value.continueWatchingMonths = Self.next(
              after: value.continueWatchingMonths,
              in: TVInterfacePreferences.continueWatchingMonthChoices)
          }
          Text("Customize Home").font(.system(size: 30, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
            .padding(.top, 24)
          ForEach(Array(value.normalized.homeRowOrder.enumerated()), id: \.element) { index, row in
            HStack(spacing: 14) {
              self.row(
                row.title, value: value.hiddenHomeRows.contains(row) ? "Hidden" : "Shown",
                id: "interface-home-row-\(row.rawValue)"
              ) {
                if value.hiddenHomeRows.contains(row) {
                  value.hiddenHomeRows.remove(row)
                } else {
                  value.hiddenHomeRows.insert(row)
                }
              }
              Button {
                value.move(row, by: -1)
              } label: {
                Image(systemName: "chevron.up").frame(width: 72, height: 72)
              }
              .buttonStyle(TVButtonStyle(kind: .row))
              .disabled(index == 0)
              .accessibilityLabel("Move \(row.title) Up")
            }
          }
          Text(
            "Select shows or hides a row; the arrow moves it up. A title nobody played for the chosen time leaves Continue Watching, and its progress stays."
          )
          .font(.system(size: 22)).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
          row("Reset Home to Defaults", value: nil, id: "interface-home-reset") {
            value.homeRowOrder = TVHomeRow.allCases
            value.hiddenHomeRows = []
            value.continueWatchingMonths = 0
          }
        }.padding(.vertical, 30).padding(.horizontal, 20)
      }.frame(maxWidth: .infinity).focusSection()
    }.padding(.horizontal, TVDesign.pagePadding).padding(.top, 20)
      .background(TVDesign.canvas.ignoresSafeArea())
      .onAppear {
        value = model.interface
        loaded = true
      }
      .onChange(of: value) { _, value in
        guard loaded else { return }
        model.saveInterface(value)
      }
  }

  private func monthsTitle(_ months: Int) -> String {
    months == 0 ? "Never" : months == 1 ? "1 Month" : "\(months) Months"
  }

  private func row(_ title: String, value: String?, id: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      HStack(spacing: 20) {
        Text(title)
        Spacer(minLength: 20)
        if let value { Text(value).opacity(0.7) }
      }.padding(.horizontal, 30).frame(maxWidth: .infinity, minHeight: 72)
    }
    .buttonStyle(TVButtonStyle(kind: .row)).accessibilityIdentifier(id)
    .accessibilityValue(value ?? "")
  }

  private static func next<Value: Equatable>(after current: Value, in values: [Value]) -> Value {
    guard let index = values.firstIndex(of: current) else { return values[0] }
    return values[(index + 1) % values.count]
  }
}
