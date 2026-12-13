import SwiftUI

/// People ("people-v1"): everyone TMDB identified in the library's credits, those in the most
/// titles first, with a search by the TV keyboard or dictation.
struct TVPeopleView: View {
  @EnvironmentObject private var model: TVAppModel
  @State private var query = ""
  @State private var people: [TVPersonSummary] = []
  @State private var total = 0
  @State private var loading = false
  @State private var error: String?
  private let columns = Array(repeating: GridItem(.fixed(220), spacing: 48), count: 6)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 34) {
        TextField("Search people", text: $query)
          .frame(width: 900)
          .padding(.horizontal, TVDesign.pagePadding)
          .accessibilityIdentifier("people-search")
        if let error { TVErrorText(message: error).padding(.horizontal, TVDesign.pagePadding) }
        if people.isEmpty, !loading, error == nil {
          ContentUnavailableView(
            query.isEmpty ? "No people yet" : "No one found", systemImage: "person.2",
            description: Text(
              query.isEmpty
                ? "People appear once TMDB identified the cast and crew of the library."
                : "Try another name."))
        }
        LazyVGrid(columns: columns, alignment: .leading, spacing: 50) {
          ForEach(people) { person in
            NavigationLink {
              TVPersonDetailView(name: person.name, personKey: person.personKey)
            } label: {
              TVPeopleCard(person: person)
            }
            .buttonStyle(TVContentButtonStyle())
            .accessibilityIdentifier("people-\(person.personKey)")
            .onAppear {
              if person.id == people.last?.id, people.count < total { Task { await more() } }
            }
          }
        }
        .padding(.horizontal, TVDesign.pagePadding)
        if loading { ProgressView().frame(maxWidth: .infinity) }
      }
      .padding(.vertical, 40)
    }
    .background(TVDesign.canvas.ignoresSafeArea())
    .task(id: query) {
      // A short pause while the name is still being typed or spoken.
      if !query.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
      guard !Task.isCancelled else { return }
      await reload()
    }
  }

  private func reload() async {
    people = []
    total = 0
    await more()
  }

  private func more() async {
    guard let client = model.client, !loading else { return }
    loading = true
    defer { loading = false }
    do {
      let page = try await client.people(
        query: query, offset: people.count, limit: TVPeoplePresentation.pageSize)
      let known = Set(people.map(\.id))
      people += page.items.filter { !known.contains($0.id) }
      total = page.total
      error = nil
    } catch {
      if !(error is CancellationError) { self.error = error.localizedDescription }
    }
  }
}

private struct TVPeopleCard: View {
  @Environment(\.isFocused) private var focused
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let person: TVPersonSummary

  var body: some View {
    VStack(spacing: 14) {
      TVArtworkView(
        artwork: person.profile, width: 320, symbol: "person.fill", placeholderTitle: person.name
      )
      .frame(width: 170, height: 170)
      .clipShape(Circle())
      .overlay { Circle().strokeBorder(.tarvenLine, lineWidth: 1) }
      .overlay {
        if focused {
          Circle()
            .strokeBorder(.tarvenAccentText, lineWidth: 4)
            .padding(-6)
            .allowsHitTesting(false)
        }
      }
      .scaleEffect(reduceMotion ? 1 : (focused ? 1.07 : 1))
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)

      VStack(spacing: 4) {
        Text(person.name)
          .font(TVType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(1)
        Text(TVPeoplePresentation.role(person))
          .font(TVType.caption)
          .foregroundStyle(.tarvenTextMuted)
          .lineLimit(1)
      }
      .offset(y: (!reduceMotion && focused) ? 12 : 0)
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
    }
    .frame(width: 220)
  }
}
