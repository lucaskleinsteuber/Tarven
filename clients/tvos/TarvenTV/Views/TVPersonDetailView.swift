import SwiftUI

struct TVPersonDetailView: View {
  @EnvironmentObject private var model: TVAppModel
  let name: String
  var personKey: String? = nil
  @State private var person: TVPersonDetailResponse?
  @State private var profile: TVPersonProfile?
  @State private var wishing: String?
  @State private var wishMessage: String?
  @State private var loading = true
  @State private var error: String?
  @State private var showingBiography = false
  @FocusState private var focused: Focus?

  private enum Focus: Hashable {
    case header
    case work(UUID)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 32) {
        if let person {
          personHeader(person)
            .padding(.horizontal, TVDesign.pagePadding)
            .padding(.top, 28)
            .focusSection()

          if !person.items.isEmpty {
            VStack(alignment: .leading, spacing: 24) {
              TVSectionHeader(title: "Appears in", count: person.items.count)
                .padding(.horizontal, TVDesign.pagePadding)
              ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                  ForEach(person.items) { item in
                    NavigationLink {
                      TVDetailView(id: item.detailID, initial: item)
                    } label: {
                      TVPosterLabel(item: item).frame(width: TVDesign.posterWidth)
                    }
                    .buttonStyle(TVContentButtonStyle())
                    .focused($focused, equals: .work(item.id))
                    .accessibilityIdentifier("person-work-\(item.id)")
                  }
                }
                .padding(.horizontal, TVDesign.pagePadding)
                .padding(.vertical, 20)
              }
              .scrollIndicators(.hidden)
              .scrollClipDisabled()
              .focusSection()
            }
          } else {
            ContentUnavailableView("No titles found", systemImage: "film")
              .padding(.top, 60)
          }
          if let knownFor = profile?.knownFor, !knownFor.isEmpty {
            knownForRow(knownFor)
          }
        } else if loading {
          ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.top, 120)
        } else if let error {
          VStack(alignment: .leading, spacing: 20) {
            TVErrorText(message: error)
            Button("Try again") {
              Task { await load() }
            }
            .buttonStyle(TVButtonStyle())
          }
          .padding(.horizontal, TVDesign.pagePadding)
          .padding(.top, 60)
        }
      }
      .padding(.bottom, 60)
    }
    .background(TVDesign.canvas.ignoresSafeArea())
    .defaultFocus($focused, .header)
    .onChange(of: person?.name) { _, loaded in
      if loaded != nil, focused == nil { focused = .header }
    }
    .sheet(isPresented: $showingBiography) {
      if let person {
        TVPersonBiographySheet(person: person, about: profile?.about)
      }
    }
    .task { await load() }
  }

  /// Focusable top header so opening a person's page never scrolls the portrait off the top edge.
  @ViewBuilder
  private func personHeader(_ person: TVPersonDetailResponse) -> some View {
    let hasBiography = !(profile?.about?.biography?.isEmpty ?? true)
    Button {
      if hasBiography { showingBiography = true }
    } label: {
      HStack(alignment: .center, spacing: 36) {
        if let profile = person.profile {
          TVArtworkView(
            artwork: profile, width: 240, symbol: "person.fill", placeholderTitle: person.name
          )
          .frame(width: 200, height: 200)
          .clipShape(Circle())
          .overlay { Circle().strokeBorder(.tarvenLine, lineWidth: 1) }
        }
        VStack(alignment: .leading, spacing: 10) {
          Text(person.name)
            .font(TVType.pageTitle)
            .foregroundStyle(.tarvenText)
          if let subtitle = person.subtitle, !subtitle.isEmpty {
            Text(subtitle)
              .font(TVType.bodyEmphasis)
              .foregroundStyle(.tarvenTextMuted)
          }
          if let life = TVPeoplePresentation.life(profile?.about) {
            Text(life).font(TVType.caption).foregroundStyle(.tarvenTextMuted)
          }
          if let biography = profile?.about?.biography, !biography.isEmpty {
            Text(biography)
              .font(TVType.caption)
              .foregroundStyle(.tarvenTextMuted)
              .lineLimit(3)
              .multilineTextAlignment(.leading)
              .frame(maxWidth: 1200, alignment: .leading)
          }
        }
        Spacer(minLength: 0)
      }
      .padding(24)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(TVButtonStyle(kind: .row))
    .focused($focused, equals: .header)
    .accessibilityIdentifier("person-header")
  }

  /// Titles TMDB knows this person for that the library doesn't have, each to wish for.
  private func knownForRow(_ hits: [TVWishSearchHit]) -> some View {
    VStack(alignment: .leading, spacing: 24) {
      TVSectionHeader(title: "Known for", count: hits.count)
        .padding(.horizontal, TVDesign.pagePadding)
      if let wishMessage {
        TVErrorText(message: wishMessage).padding(.horizontal, TVDesign.pagePadding)
      }
      ScrollView(.horizontal) {
        LazyHStack(alignment: .top, spacing: 40) {
          ForEach(hits) { hit in
            Button {
              Task { await wish(hit) }
            } label: {
              TVKnownForCard(hit: hit, isWishing: wishing == hit.id)
            }
            .buttonStyle(TVContentButtonStyle())
            .disabled(wishing != nil || (hit.alreadyWished && hit.supportedByCaller))
            .accessibilityIdentifier("known-for-\(hit.id)")
          }
        }
        .padding(.horizontal, TVDesign.pagePadding)
        .padding(.vertical, 20)
      }
      .scrollIndicators(.hidden)
      .scrollClipDisabled()
      .focusSection()
    }
  }

  private func load() async {
    guard let client = model.client else { return }
    loading = true
    error = nil
    do {
      person = try await client.personDetail(name: name, key: personKey)
    } catch {
      self.error = error.localizedDescription
    }
    loading = false
    // Without TMDB, or while it is away, the page shows the library's titles only.
    if model.capabilities?.supportsPeople == true, TVPeoplePresentation.hasProfile(personKey),
      let personKey, let loaded = try? await client.personProfile(key: personKey)
    {
      profile = loaded
    }
  }

  private func wish(_ hit: TVWishSearchHit) async {
    guard let client = model.client else { return }
    wishing = hit.id
    wishMessage = nil
    defer { wishing = nil }
    do {
      switch try await TVWishActions.wish(hit, client: client) {
      case .wished(let id):
        if let current = profile {
          profile = TVPersonProfile(
            about: current.about,
            knownFor: current.knownFor.map {
              $0.id == hit.id ? TVPeoplePresentation.wished($0, wishId: id) : $0
            })
        }
        await model.refreshWishSummary()
      case .inLibrary(let message):
        wishMessage = message
      }
    } catch {
      if !(error is CancellationError) { wishMessage = error.localizedDescription }
    }
  }
}

private struct TVKnownForCard: View {
  @Environment(\.isFocused) private var focused
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let hit: TVWishSearchHit
  let isWishing: Bool

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: TVCorners.artwork, style: .continuous)
    VStack(alignment: .leading, spacing: 14) {
      TVWishPosterThumbnail(posterPath: hit.posterPath, kind: hit.kind)
        .frame(width: TVDesign.posterWidth, height: TVDesign.posterWidth * 1.5)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
        .overlay {
          if focused {
            RoundedRectangle(cornerRadius: TVCorners.artwork + 6, style: .continuous)
              .strokeBorder(.tarvenAccentText, lineWidth: 4)
              .padding(-6)
              .allowsHitTesting(false)
          }
        }
        .scaleEffect(reduceMotion ? 1 : (focused ? 1.07 : 1))
        .animation(reduceMotion ? nil : TVMotion.quick, value: focused)

      VStack(alignment: .leading, spacing: 4) {
        Text(hit.title)
          .font(TVType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(1)
        Label(
          isWishing ? "Wishing…" : TVWishActions.label(hit),
          tarvenIcon: hit.alreadyWished && hit.supportedByCaller ? "checkmark" : "gift"
        )
        .font(TVType.caption)
        .foregroundStyle(.tarvenTextMuted)
      }
      .offset(y: (!reduceMotion && focused) ? 16 : 0)
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
    }
    .frame(width: TVDesign.posterWidth, alignment: .leading)
  }
}

/// Full biography sheet opened when selecting a person's header on Apple TV.
private struct TVPersonBiographySheet: View {
  let person: TVPersonDetailResponse
  let about: TVPersonAbout?
  @Environment(\.dismiss) private var dismiss
  @FocusState private var doneFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 28) {
      VStack(alignment: .leading, spacing: 8) {
        Text(person.name)
          .font(TVType.pageTitle)
          .foregroundStyle(.tarvenText)
        if let life = TVPeoplePresentation.life(about) {
          Text(life)
            .font(TVType.caption)
            .foregroundStyle(.tarvenTextMuted)
        }
      }
      ScrollView {
        Text(about?.biography ?? "")
          .font(TVType.body)
          .foregroundStyle(.tarvenText)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: 1200, alignment: .leading)
      }
      .scrollBounceBehavior(.basedOnSize)
      .contentMargins(.all, 0, for: .scrollContent)
      Button("Done") { dismiss() }
        .buttonStyle(TVButtonStyle(kind: .primary))
        .focused($doneFocused)
        .accessibilityIdentifier("person-biography-done")
    }
    .padding(52)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(TVDesign.canvas.ignoresSafeArea())
    .defaultFocus($doneFocused, true)
    .onAppear { doneFocused = true }
  }
}
