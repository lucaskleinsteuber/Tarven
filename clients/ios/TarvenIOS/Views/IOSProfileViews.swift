import SwiftUI

/// "Who's watching?" on iPhone and iPad (DESIGN.md): calm window canvas, round avatars, and
/// system keyboard PIN entry matching the Mac app.
struct IOSProfilesView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    ZStack {
      if let profile = model.selectedProfile {
        IOSPINView(profile: profile).id(profile.id)
          .transition(.opacity)
      } else if model.waitsForStartingProfile {
        // The chosen profile opens by itself: only the quiet canvas until its library.
        ProgressView().accessibilityLabel("Opening profile")
      } else {
        picker.transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { IOSAmbientBackground() }
    .animation(
      IOSMotion.resolved(IOSMotion.page, reduceMotion: reduceMotion),
      value: model.selectedProfile?.id)
  }

  private var picker: some View {
    IOSCenteredScrollView {
      VStack(spacing: 32) {
        Text("Who’s watching?")
          .font(IOSType.hero)
          .foregroundStyle(.tarvenText)
          .multilineTextAlignment(.center)
        IOSProfileRows(minimumColumnWidth: dynamicTypeSize.isAccessibilitySize ? 260 : 140) {
          ForEach(model.profiles) { profile in
            Button {
              model.openProfile(profile)
            } label: {
              IOSProfileEntry(profile: profile)
            }
            .buttonStyle(IOSContentButtonStyle())
            // Screen time closes a children's profile until its wake time.
            .disabled(model.isBusy || profile.needsPinSetup || profile.closedUntil != nil)
            .opacity(profile.needsPinSetup || profile.closedUntil != nil ? 0.45 : 1)
            .contextMenu {
              Toggle(
                "Start with this profile",
                isOn: Binding(
                  get: { model.defaultProfileIDs.contains(profile.id) },
                  set: { model.setDefaultProfile(profile, $0) }))
            }
            .accessibilityIdentifier("profile-\(profile.id)")
            .accessibilityLabel(profile.name)
            .accessibilityValue(
              IOSScreenTimeText.closedLabel(profile.closedUntil)
                ?? (profile.needsPinSetup
                  ? "PIN setup required"
                  : profile.pinProtectionEnabled ? "PIN protected" : "No PIN"))
          }
        }
        .frame(maxWidth: 560)
        VStack(spacing: 14) {
          if let error = model.error {
            IOSErrorText(message: error)
            Button("Try again") { Task { await model.refreshProfiles() } }
              .buttonStyle(IOSButtonStyle()).disabled(model.isBusy)
          }
          ProgressView().opacity(model.isBusy ? 1 : 0).accessibilityHidden(!model.isBusy)
        }
      }
      .padding(.horizontal, IOSDesign.margin(for: sizeClass)).padding(.vertical, 40)
    }
  }
}

/// Center each row, including a single profile and the last partially filled row; also the
/// offline mode's "Watch downloads" chooser, so both pickers look alike.
struct IOSProfileRows: Layout {
  var minimumColumnWidth: CGFloat = 140

  private func dimensions(_ proposal: ProposedViewSize, count: Int) -> (
    width: CGFloat, columns: Int
  ) {
    let raw = proposal.width ?? 560
    let finiteWidth = raw.isFinite ? max(0, raw) : 560
    let width = min(560, finiteWidth)
    let columns = max(1, min(max(1, count), Int((width + 20) / max(100, minimumColumnWidth))))
    let maxCellWidth: CGFloat = columns == 1 ? width : max(160, minimumColumnWidth)
    return (
      min(maxCellWidth, max(0, (width - CGFloat(columns - 1) * 20) / CGFloat(columns))), columns
    )
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let (width, columns) = dimensions(proposal, count: subviews.count)
    let heights = subviews.map { $0.sizeThatFits(.init(width: width, height: nil)).height }
    let rows = stride(from: 0, to: subviews.count, by: columns).map { start in
      heights[start..<min(start + columns, heights.count)].max() ?? 0
    }
    let fallbackWidth = max(0, CGFloat(columns) * (width + 20) - 20)
    let proposed = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil }
    return CGSize(
      width: min(560, proposed ?? fallbackWidth),
      height: max(0, rows.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * 28))
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let (width, columns) = dimensions(
      .init(width: bounds.width, height: nil), count: subviews.count)
    var y = bounds.minY
    for start in stride(from: 0, to: subviews.count, by: columns) {
      let end = min(start + columns, subviews.count)
      let rowWidth = CGFloat(end - start) * width + CGFloat(end - start - 1) * 20
      let heights = (start..<end).map {
        subviews[$0].sizeThatFits(.init(width: width, height: nil)).height
      }
      for index in start..<end {
        subviews[index].place(
          at: CGPoint(x: bounds.midX - rowWidth / 2 + CGFloat(index - start) * (width + 20), y: y),
          anchor: .topLeading, proposal: .init(width: width, height: heights[index - start]))
      }
      y += (heights.max() ?? 0) + 28
    }
  }
}

/// Avatar with the name below and a small lock beside it, as on the Mac.
private struct IOSProfileEntry: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let profile: IOSWatchingProfile

  var body: some View {
    VStack(spacing: 10) {
      IOSProfilePicture(
        id: profile.id, name: profile.name, size: 96, pictureKey: profile.pictureKey,
        pictureRevision: profile.pictureRevision)
      HStack(spacing: 6) {
        Text(profile.name)
          .font(IOSType.bodyEmphasis)
          .foregroundStyle(.tarvenText)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
          .multilineTextAlignment(.center)
        if profile.pinProtectionEnabled || profile.needsPinSetup {
          TarvenIcon("lock.fill", size: 15)
            .foregroundStyle(.tarvenTextMuted)
        }
      }
      if let asleep = IOSScreenTimeText.closedLabel(profile.closedUntil) {
        Label(asleep, tarvenIcon: "moon.fill")
          .font(IOSType.caption)
          .foregroundStyle(.tarvenTextMuted)
      }
      if profile.needsPinSetup {
        Text("Set up a PIN on the server computer")
          .font(IOSType.caption)
          .foregroundStyle(.tarvenTextMuted)
          .multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
  }
}

/// A round profile picture: the profile's photo, a built-in picture (a symbol on a colour), or
/// the initial in the same colour the Mac app gives that profile.
struct IOSProfilePicture: View {
  let id: UUID?
  let name: String
  var size: CGFloat = 200
  var pictureKey: String? = nil
  var pictureRevision: Int64 = 0
  @ObservedObject private var photos = IOSProfilePhotoCache.shared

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
    let index = IOSProfilePictures.paletteIndex(named: name)
    if index < palettes.count { return palettes[index] }
    return (Color(red: 1.0, green: 0.48, blue: 0.42), Color(red: 0.79, green: 0.19, blue: 0.17))
  }

  var body: some View {
    let builtin = IOSProfilePictures.parse(pictureKey)
    let colors =
      builtin.map { Self.namedPalette($0.palette) }
      ?? Self.palettes[IOSProfileColor.index(for: id) % Self.palettes.count]
    let photo =
      pictureKey == IOSProfilePictures.photoKey
      ? id.flatMap { photos.image(id: $0, revision: pictureRevision) } : nil
    Circle()
      .fill(colors.1)
      .overlay {
        if let photo {
          Image(uiImage: photo).resizable().scaledToFill().clipShape(Circle())
        } else if let builtin {
          IOSProfileSymbol(symbol: builtin.symbol, size: size)
        } else {
          Text(IOSProfileColor.initial(of: name))
            .font(IOSType.fixed(max(13, size * 0.42), emphasized: true))
            .foregroundStyle(.white)
        }
      }
      .overlay { Circle().strokeBorder(.tarvenLine, lineWidth: 1.5) }
      .frame(width: size, height: size)
      .accessibilityHidden(true)
      .task(id: "\(id?.uuidString ?? "")-\(pictureKey ?? "")-\(pictureRevision)") {
        if pictureKey == IOSProfilePictures.photoKey, let id {
          photos.load(id: id, revision: pictureRevision)
        }
      }
  }
}

/// Calm flat window canvas behind the profile picker and PIN entry (DESIGN.md).
struct IOSAmbientBackground: View {
  var body: some View {
    Rectangle()
      .fill(.tarvenWindow)
      .ignoresSafeArea()
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

/// PIN entry matching the Mac app: single centered column above the system numeric keyboard.
///
/// Digits only, up to 8 characters. Nothing hints at how long the PIN is, and a PIN of the wrong
/// length is answered like any wrong PIN.
struct IOSPINView: View {
  @EnvironmentObject private var model: IOSAppModel
  let profile: IOSWatchingProfile
  @State private var pin = ""
  @State private var attempts = 0
  @State private var showingRecovery = false
  @FocusState private var pinFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.tarvenCorners) private var corners

  /// Longer input is not kept; this is the general rule, not this profile's PIN length.
  private static let maximumLength = 8

  var body: some View {
    IOSCenteredScrollView {
      VStack(spacing: 16) {
        Button {
          model.cancelProfileSelection()
        } label: {
          IOSProfilePicture(
            id: profile.id, name: profile.name, size: 88, pictureKey: profile.pictureKey,
            pictureRevision: profile.pictureRevision)
        }
        .buttonStyle(IOSContentButtonStyle())
        .disabled(model.isBusy)
        .accessibilityLabel("Choose another profile")
        .accessibilityIdentifier("profile-back")

        VStack(spacing: 4) {
          Text(profile.name)
            .font(IOSType.section)
            .foregroundStyle(.tarvenText)
            .multilineTextAlignment(.center)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
          Text("Enter your PIN")
            .font(IOSType.caption)
            .foregroundStyle(.tarvenTextMuted)
        }

        IOSPINEntry(
          pin: $pin, focus: $pinFocused, isBusy: model.isBusy,
          maximumLength: Self.maximumLength, corners: corners,
          onSubmit: submit
        )
        .modifier(IOSShakeEffect(travel: reduceMotion ? 0 : CGFloat(attempts)))
        .padding(.top, 4)

        ZStack {
          if model.isBusy {
            ProgressView().accessibilityLabel("Checking PIN")
          } else if let error = model.error {
            IOSErrorText(message: error).accessibilityIdentifier("profile-pin-error")
          }
        }
        .frame(minHeight: 22)

        Button("Forgot PIN?") { showingRecovery = true }
          .buttonStyle(IOSPlainButtonStyle())
          .frame(minHeight: 44)
          .disabled(model.isBusy)
          .accessibilityIdentifier("profile-forgot-pin")

        Toggle(
          "Start with this profile",
          isOn: Binding(
            get: { model.defaultProfileIDs.contains(profile.id) },
            set: { model.setDefaultProfile(profile, $0) })
        )
        .toggleStyle(IOSSwitchToggleStyle())
        .font(IOSType.caption)
        .foregroundStyle(.tarvenText)
        .frame(maxWidth: 280)
        .disabled(model.isBusy)
        .accessibilityHint("Opens this profile by itself when Tarven starts on this device")
        .accessibilityIdentifier("profile-start-with")

        Button("Choose another profile") { model.cancelProfileSelection() }
          .buttonStyle(IOSContentButtonStyle())
          .font(IOSType.caption)
          .foregroundStyle(.tarvenTextMuted)
          .frame(minHeight: 44)
          .contentShape(Rectangle())
          .disabled(model.isBusy)
          .accessibilityIdentifier("profile-choose-another")
      }
      .frame(maxWidth: 320)
      .padding(.horizontal, IOSDesign.margin(for: horizontalSizeClass))
      .padding(.vertical, 24)
    }
    .scrollDismissesKeyboard(.interactively)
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
    .iosBackCommand { model.cancelProfileSelection() }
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

/// The PIN field matching the Mac's `TarvenPINEntry`: centred dots with equal padding on both
/// sides and a trailing arrow button once a digit is typed, because iPhone's number pad has no
/// Return key.
private struct IOSPINEntry: View {
  private static let arrowButtonSize: CGFloat = 44
  private static let arrowGlyphSize: CGFloat = 26

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Binding var pin: String
  var focus: FocusState<Bool>.Binding
  let isBusy: Bool
  let maximumLength: Int
  let corners: IOSCorners
  let onSubmit: () -> Void

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corners.control, style: .continuous)
    SecureField("PIN", text: $pin)
      .keyboardType(.numberPad)
      .font(IOSType.size(20, relativeTo: .title3, emphasized: true))
      .foregroundStyle(.tarvenText)
      .multilineTextAlignment(.center)
      .focused(focus)
      .disabled(isBusy)
      .onSubmit(onSubmit)
      .onChange(of: pin) { _, value in
        let digits = String(value.filter(\.isNumber).prefix(maximumLength))
        if digits != value { pin = digits }
      }
      .padding(.horizontal, Self.arrowButtonSize + 4)
      .padding(.vertical, 12)
      .frame(maxWidth: 280, minHeight: 52)
      .background(.tarvenField, in: shape)
      .overlay {
        shape.strokeBorder(
          focus.wrappedValue ? AnyShapeStyle(.tarvenAccentText) : AnyShapeStyle(.tarvenLine),
          lineWidth: focus.wrappedValue ? 2 : 1)
      }
      .overlay(alignment: .trailing) {
        if !pin.isEmpty {
          Button(action: onSubmit) {
            TarvenIcon("arrow.right.circle.fill", size: Self.arrowGlyphSize)
              .foregroundStyle(.tarvenAccentText)
              .frame(width: Self.arrowButtonSize, height: Self.arrowButtonSize)
              .contentShape(Rectangle())
          }
          .buttonStyle(IOSContentButtonStyle())
          .disabled(isBusy)
          .padding(.trailing, 4)
          .accessibilityLabel("Open profile")
          .accessibilityIdentifier("profile-unlock")
          .transition(.opacity)
        }
      }
      .animation(reduceMotion ? nil : IOSMotion.quick, value: pin.isEmpty)
      .accessibilityLabel("Profile PIN")
      .accessibilityIdentifier("profile-pin")
  }
}

/// Horizontal shake after a rejected PIN.
private struct IOSShakeEffect: GeometryEffect {
  var travel: CGFloat
  var animatableData: CGFloat {
    get { travel }
    set { travel = newValue }
  }
  func effectValue(size: CGSize) -> ProjectionTransform {
    ProjectionTransform(CGAffineTransform(translationX: 12 * sin(travel * .pi * 6), y: 0))
  }
}
