import SwiftUI

/// "Who's watching?" on Apple TV (DESIGN.md): calm window canvas, round avatars, and system
/// keyboard PIN entry matching the Mac app.
struct TVProfilesView: View {
  @EnvironmentObject private var model: TVAppModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      TVAmbientBackground()
      if let profile = model.selectedProfile {
        TVPINView(profile: profile).id(profile.id)
          .transition(.opacity)
      } else if model.waitsForStartingProfile {
        // The chosen profile opens by itself: only the quiet canvas until its library.
        ProgressView().accessibilityLabel("Opening profile")
      } else {
        picker.transition(.opacity)
      }
    }
    .animation(
      TVMotion.resolved(TVMotion.page, reduceMotion: reduceMotion),
      value: model.selectedProfile?.id)
  }

  private var picker: some View {
    VStack(spacing: 72) {
      Text("Who’s watching?")
        .font(TVType.pageTitle)
        .foregroundStyle(.tarvenText)
      TVCenteredFlowLayout(spacing: 72, rowSpacing: 56) {
        ForEach(model.profiles) { profile in
          Button {
            model.openProfile(profile)
          } label: {
            TVProfileEntry(profile: profile)
          }
          .buttonStyle(TVAvatarButtonStyle(ringDiameter: TVProfileEntry.avatarSize + 20))
          // Screen time closes a children's profile until its wake time.
          .disabled(model.isBusy || profile.needsPinSetup || profile.closedUntil != nil)
          .opacity(profile.closedUntil != nil ? 0.45 : 1)
          .contextMenu {
            let isDefault = model.defaultProfileIDs.contains(profile.id)
            Button {
              model.setDefaultProfile(profile, !isDefault)
            } label: {
              Label(
                isDefault ? "Don’t start with this profile" : "Start with this profile",
                systemImage: isDefault ? "checkmark.circle.fill" : "circle")
            }
          }
          .accessibilityIdentifier("profile-\(profile.id)")
          .accessibilityLabel(profile.name)
          .accessibilityValue(
            TVScreenTimeText.closedLabel(profile.closedUntil)
              ?? (profile.needsPinSetup
                ? "PIN setup required"
                : profile.pinProtectionEnabled ? "PIN protected" : "No PIN"))
        }
      }.frame(maxWidth: 1500).focusSection()
      VStack(spacing: 24) {
        if let error = model.error {
          TVErrorText(message: error)
          Button("Try again") { Task { await model.refreshProfiles() } }
            .buttonStyle(TVButtonStyle()).disabled(model.isBusy)
        }
        ProgressView().opacity(model.isBusy ? 1 : 0)
      }
    }
    .padding(TVDesign.pagePadding).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// Avatar with the name below and a small lock beside it, as on the Mac.
private struct TVProfileEntry: View {
  static let avatarSize: CGFloat = 200
  let profile: TVWatchingProfile

  var body: some View {
    VStack(spacing: 24) {
      TVProfilePicture(
        id: profile.id, name: profile.name, size: Self.avatarSize, pictureKey: profile.pictureKey,
        pictureRevision: profile.pictureRevision)
      HStack(spacing: 8) {
        Text(profile.name)
          .font(TVType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(2)
          .minimumScaleFactor(0.85)
          .multilineTextAlignment(.center)
        if profile.pinProtectionEnabled || profile.needsPinSetup {
          TarvenIcon("lock.fill", size: 22)
            .foregroundStyle(.tarvenTextMuted)
        }
      }
      if let asleep = TVScreenTimeText.closedLabel(profile.closedUntil) {
        Label(asleep, tarvenIcon: "moon.fill")
          .font(TVType.caption)
          .foregroundStyle(.tarvenTextMuted)
      }
      if profile.needsPinSetup {
        Text("Set up a PIN on the server computer")
          .font(TVType.caption)
          .foregroundStyle(.tarvenTextMuted)
          .multilineTextAlignment(.center)
      }
    }
    .frame(width: 260)
  }
}

/// A round profile picture: the profile's photo, a built-in picture (a symbol on a colour), or
/// the initial in the same colour the Mac app gives that profile.
struct TVProfilePicture: View {
  let id: UUID?
  let name: String
  var size: CGFloat = 200
  var pictureKey: String? = nil
  var pictureRevision: Int64 = 0
  @ObservedObject private var photos = TVProfilePhotoCache.shared

  init(
    id: UUID?, name: String, size: CGFloat = 200, pictureKey: String? = nil,
    pictureRevision: Int64 = 0
  ) {
    self.id = id
    self.name = name
    self.size = size
    self.pictureKey = pictureKey
    self.pictureRevision = pictureRevision
  }

  static let palettes: [(Color, Color)] = [
    (Color(red: 0.36, green: 0.62, blue: 1.0), Color(red: 0.13, green: 0.36, blue: 0.86)),
    (Color(red: 0.74, green: 0.49, blue: 1.0), Color(red: 0.44, green: 0.22, blue: 0.82)),
    (Color(red: 1.0, green: 0.55, blue: 0.6), Color(red: 0.84, green: 0.24, blue: 0.4)),
    (Color(red: 1.0, green: 0.72, blue: 0.36), Color(red: 0.9, green: 0.42, blue: 0.14)),
    (Color(red: 0.36, green: 0.84, blue: 0.8), Color(red: 0.1, green: 0.52, blue: 0.56)),
    (Color(red: 0.5, green: 0.86, blue: 0.48), Color(red: 0.18, green: 0.56, blue: 0.3)),
    (Color(red: 0.55, green: 0.6, blue: 1.0), Color(red: 0.28, green: 0.3, blue: 0.8)),
  ]

  /// Built-in pictures' colours: the seven hues above plus red.
  static func namedPalette(_ name: String) -> (Color, Color) {
    let index = TVProfilePictures.paletteIndex(named: name)
    if index < palettes.count { return palettes[index] }
    return (Color(red: 1.0, green: 0.48, blue: 0.42), Color(red: 0.79, green: 0.19, blue: 0.17))
  }

  var body: some View {
    let builtin = TVProfilePictures.parse(pictureKey)
    let colors =
      builtin.map { Self.namedPalette($0.palette) }
      ?? Self.palettes[TVProfileColor.index(for: id) % Self.palettes.count]
    let photo =
      pictureKey == TVProfilePictures.photoKey
      ? id.flatMap { photos.image(id: $0, revision: pictureRevision) } : nil
    Circle()
      .fill(colors.1)
      .overlay {
        if let photo {
          Image(uiImage: photo).resizable().scaledToFill().clipShape(Circle())
        } else if let builtin {
          TVProfileSymbol(symbol: builtin.symbol, size: size)
        } else {
          Text(TVProfileColor.initial(of: name))
            .font(TVType.size(max(23, size * 0.42), emphasized: true))
            .foregroundStyle(.white)
        }
      }
      .overlay { Circle().strokeBorder(.tarvenLine, lineWidth: 1.5) }
      .frame(width: size, height: size)
      .accessibilityHidden(true)
      .task(id: "\(id?.uuidString ?? "")-\(pictureKey ?? "")-\(pictureRevision)") {
        if pictureKey == TVProfilePictures.photoKey, let id {
          photos.load(id: id, revision: pictureRevision)
        }
      }
  }
}

/// Calm flat window canvas behind the profile picker and PIN entry (DESIGN.md).
struct TVAmbientBackground: View {
  var body: some View {
    Rectangle()
      .fill(.tarvenWindow)
      .ignoresSafeArea()
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

/// The focused profile lifts to 107 % with a 4 px `accentText` ring around its avatar (DESIGN.md 311).
private struct TVAvatarButtonStyle: ButtonStyle {
  let ringDiameter: CGFloat
  @Environment(\.isFocused) private var focused
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .overlay(alignment: .top) {
        Circle()
          .strokeBorder(.tarvenAccentText.opacity(focused && enabled ? 1 : 0), lineWidth: 4)
          .frame(width: ringDiameter, height: ringDiameter)
          .offset(y: -10)
          .allowsHitTesting(false)
      }
      .opacity(enabled ? (configuration.isPressed ? 0.85 : (focused ? 1 : 0.85)) : 0.45)
      .scaleEffect(reduceMotion ? 1 : (focused ? 1.07 : 1))
      .animation(reduceMotion ? nil : TVMotion.quick, value: focused)
      .animation(reduceMotion ? nil : TVMotion.press, value: configuration.isPressed)
  }
}

/// Centers every row, including a single profile or an incomplete last row.
private struct TVCenteredFlowLayout: Layout {
  var spacing: CGFloat
  var rowSpacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
    let height =
      rows.map(\.height).reduce(0, +) + rowSpacing * CGFloat(max(0, rows.count - 1))
    return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    var y = bounds.minY
    for row in rows(width: bounds.width, subviews: subviews) {
      var x = bounds.midX - row.width / 2
      for index in row.indices {
        let size = subviews[index].sizeThatFits(.unspecified)
        subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
        x += size.width + spacing
      }
      y += row.height + rowSpacing
    }
  }

  private struct Row {
    var indices: [Int] = []
    var width: CGFloat = 0
    var height: CGFloat = 0
  }

  private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
    var rows: [Row] = []
    var current = Row()
    for index in subviews.indices {
      let size = subviews[index].sizeThatFits(.unspecified)
      let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
      if !current.indices.isEmpty, needed > width {
        rows.append(current)
        current = Row()
      }
      current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
      current.height = max(current.height, size.height)
      current.indices.append(index)
    }
    if !current.indices.isEmpty { rows.append(current) }
    return rows
  }
}

/// PIN entry matching the Mac app: single centered column with the system numeric keypad on click.
///
/// Digits only, up to 8 characters. Nothing hints at how long the PIN is, and a PIN of the wrong
/// length is answered like any wrong PIN.
struct TVPINView: View {
  @EnvironmentObject private var model: TVAppModel
  let profile: TVWatchingProfile
  @State private var pin = ""
  @State private var attempts = 0
  @State private var showingRecovery = false
  @FocusState private var pinFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Longer input is not kept; this is the general rule, not this profile's PIN length.
  private static let maximumLength = 8

  var body: some View {
    VStack(spacing: 28) {
      Button {
        model.cancelProfileSelection()
      } label: {
        TVProfilePicture(
          id: profile.id, name: profile.name, size: 170, pictureKey: profile.pictureKey,
          pictureRevision: profile.pictureRevision)
      }
      .buttonStyle(TVAvatarButtonStyle(ringDiameter: 190))
      .disabled(model.isBusy)
      .accessibilityLabel("Choose another profile")
      .accessibilityIdentifier("profile-back")

      VStack(spacing: 10) {
        Text(profile.name)
          .font(TVType.section)
          .foregroundStyle(.tarvenText)
          .multilineTextAlignment(.center)
          .lineLimit(2)
        Text("Enter your PIN")
          .font(TVType.body)
          .foregroundStyle(.tarvenTextMuted)
      }

      SecureField("PIN", text: $pin)
        .keyboardType(.numberPad)
        .font(TVType.bodyEmphasis)
        .multilineTextAlignment(.center)
        .frame(width: 440)
        .focused($pinFocused)
        .disabled(model.isBusy)
        .onChange(of: pin) { _, value in
          let digits = String(value.filter(\.isNumber).prefix(Self.maximumLength))
          if digits != value { pin = digits }
        }
        .onSubmit { submit() }
        .modifier(TVShakeEffect(travel: reduceMotion ? 0 : CGFloat(attempts)))
        .accessibilityLabel("Profile PIN")
        .accessibilityIdentifier("profile-pin")

      ZStack {
        if model.isBusy {
          ProgressView().accessibilityLabel("Checking PIN")
        } else if let error = model.error {
          TVErrorText(message: error).accessibilityIdentifier("profile-pin-error")
        }
      }
      .frame(minHeight: 44)

      Button("Forgot PIN?") { showingRecovery = true }
        .buttonStyle(TVPlainButtonStyle())
        .disabled(model.isBusy)
        .accessibilityIdentifier("profile-forgot-pin")

      VStack(spacing: 16) {
        let isDefault = model.defaultProfileIDs.contains(profile.id)
        Button {
          model.setDefaultProfile(profile, !isDefault)
        } label: {
          HStack(spacing: 14) {
            TarvenIcon(isDefault ? "checkmark.circle.fill" : "circle", size: 26)
              .foregroundStyle(
                isDefault ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenTextMuted))
            Text("Start with this profile")
              .font(TVType.body)
              .foregroundStyle(.tarvenText)
          }
        }
        .buttonStyle(TVPlainButtonStyle(muted: true))
        .disabled(model.isBusy)
        .accessibilityValue(isDefault ? "On" : "Off")
        .accessibilityIdentifier("profile-start-with")

        Button("Choose another profile") { model.cancelProfileSelection() }
          .buttonStyle(TVPlainButtonStyle(muted: true))
          .disabled(model.isBusy)
          .accessibilityIdentifier("profile-choose-another")
      }
    }
    .padding(TVDesign.pagePadding)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .defaultFocus($pinFocused, true)
    .task(id: profile.id) {
      await Task.yield()
      pinFocused = true
    }
    .onChange(of: model.pinRejections) { _, _ in
      pin = ""
      withAnimation(reduceMotion ? nil : .linear(duration: 0.4)) { attempts += 1 }
      Task {
        await Task.yield()
        pinFocused = true
      }
    }
    .onExitCommand { model.cancelProfileSelection() }
    .alert("Forgot PIN?", isPresented: $showingRecovery) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(
        profile.role == "owner"
          ? "On the Mac or Linux PC that runs your server, open Tarven there and choose Forgot PIN? on the owner profile; it asks for the server password. On a server without a screen, run sudo tarven reset-pin on it."
          : "Ask the server owner to set a new PIN for this profile in Settings › Profiles and devices."
      )
    }
  }

  private func submit() {
    guard !model.isBusy else { return }
    model.openProfile(profile, pin: pin)
  }
}

/// Horizontal shake after a rejected PIN.
private struct TVShakeEffect: GeometryEffect {
  var travel: CGFloat
  var animatableData: CGFloat {
    get { travel }
    set { travel = newValue }
  }
  func effectValue(size: CGSize) -> ProjectionTransform {
    ProjectionTransform(CGAffineTransform(translationX: 12 * sin(travel * .pi * 6), y: 0))
  }
}
