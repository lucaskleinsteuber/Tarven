import SwiftUI

/// The setup assistant's start: "New to Tarven?", how Tarven works in one picture, then three
/// quick questions that set up the rest: where the media lives, who watches, and which other
/// devices follow. "I Know Tarven" leads to the plain welcome choice instead.
struct SetupIntroductionView: View {
  enum Page: Int, CaseIterable {
    case welcome, howItWorks, mediaLocation, audience, devices
  }

  @EnvironmentObject private var model: AppModel
  @ObservedObject var guide: SetupGuide
  /// Settings › About › Show Introduction: only the explanation, then `closed`.
  var replay = false
  var closed: (() -> Void)? = nil
  /// The first page shown; renders of the assistant start further in.
  var startPage: Page = .welcome
  @State private var page: Page = .welcome
  @State private var audienceReturnPage: Page = .mediaLocation
  @State private var devices: SetupDevices = []
  @State private var showsHelp = false
  /// Looking for servers starts at once, so a server at home is offered on the first page.
  @StateObject private var browser = BonjourBrowser()
  @State private var searchTimedOut = false
  @State private var address = ""
  @Environment(\.tarvenReduceMotion) private var reduceMotion
  @Environment(\.tarvenContrast) private var contrast

  var body: some View {
    ScrollView {
      VStack(spacing: 28) {
        Group {
          switch page {
          case .welcome: welcome
          case .howItWorks: howItWorks
          case .mediaLocation: mediaLocation
          case .audience: audience
          case .devices: devicePicker
          }
        }
        .id(page)
        .transition(
          reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
        if page != .welcome && !replay { dots }
      }
      .frame(maxWidth: 620)
      .padding(.horizontal, 40)
      .padding(.vertical, 60)
      .frame(maxWidth: .infinity, minHeight: 560)
    }
    .scrollIndicators(.hidden)
    .background(TarvenBackdrop())
    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: page)
    .accessibilityIdentifier("setup-introduction")
    .onAppear {
      devices = guide.devices
      page = replay ? .howItWorks : startPage
      if !replay { browser.start() }
    }
    .onDisappear { browser.stop() }
    .task {
      guard !replay else { return }
      try? await Task.sleep(for: .seconds(SetupWelcomeState.searchSeconds))
      searchTimedOut = true
    }
  }

  private var welcomeState: SetupWelcomeState {
    SetupWelcomeState.resolve(
      servers: browser.servers, searchedFor: searchTimedOut ? SetupWelcomeState.searchSeconds : 0)
  }

  private var welcome: some View {
    let state = welcomeState
    return VStack(spacing: 26) {
      Image(
        systemName: {
          if case .found = state { return "house.lodge.fill" }
          return "play.rectangle.on.rectangle.fill"
        }()
      )
      .font(.system(size: 58, weight: .medium))
      .symbolRenderingMode(.hierarchical)
      heading(state.headline, state.detail)
      switch state {
      case .found(let servers): foundChoices(servers)
      case .searching, .none: plainChoices(searching: state == .searching)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("setup-welcome")
  }

  /// A server answered in the network: connecting to it comes first.
  private func foundChoices(_ servers: [DiscoveredServer]) -> some View {
    VStack(spacing: 18) {
      VStack(spacing: 10) {
        ForEach(servers) { server in
          serverCard(server, primary: servers.count == 1)
        }
      }
      if servers.count == 1, let server = servers.first {
        primary("Connect") { connect(to: server) }
          .accessibilityIdentifier("setup-connect-found")
      }
      VStack(spacing: 10) {
        Button("Set Up This Mac as a Server") {
          audienceReturnPage = .welcome
          page = .audience
        }
        .buttonStyle(TarvenSecondaryActionButtonStyle())
        .accessibilityIdentifier("setup-host-instead")
        Button("Show Me Around First") { page = .howItWorks }
          .buttonStyle(.link)
          .accessibilityIdentifier("setup-show-me-around")
      }
    }
  }

  /// No server answered (yet): connecting by address and setting up this Mac are equal choices,
  /// and the search keeps running underneath.
  private func plainChoices(searching: Bool) -> some View {
    VStack(spacing: 20) {
      HStack(alignment: .top, spacing: 14) {
        choiceCard("Connect to a Server", symbol: "network") {
          Text("Enter its address, such as tarven.local or 192.168.1.20.")
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          TextField("tarven.local or 192.168.1.20", text: $address)
            .textFieldStyle(.roundedBorder)
            .onSubmit { connect(address: address) }
            .accessibilityIdentifier("setup-server-address")
          Button("Connect") { connect(address: address) }
            .buttonStyle(.bordered)
            .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityIdentifier("setup-connect-address")
        }
        choiceCard("Set Up This Mac", symbol: "macstudio.fill") {
          Text(
            "This Mac becomes your server. Recommended when the movies and shows are on its drives."
          )
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          Button("Set Up This Mac") {
            audienceReturnPage = .welcome
            page = .audience
          }
          .buttonStyle(.bordered)
          .accessibilityIdentifier("setup-host-choice")
        }
      }
      HStack(spacing: 8) {
        ProgressView().controlSize(.small)
        Text(
          searching
            ? "Looking for servers in your network…"
            : "No server found yet. Tarven keeps looking and shows one as soon as it answers."
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("setup-searching")
      Button("Show Me Around First") { page = .howItWorks }
        .buttonStyle(.link)
        .accessibilityIdentifier("setup-show-me-around")
    }
  }

  private func serverCard(_ server: DiscoveredServer, primary: Bool) -> some View {
    Button {
      connect(to: server)
    } label: {
      HStack(spacing: 14) {
        Image(systemName: "server.rack")
          .font(.system(size: 21, weight: .semibold))
          .frame(width: 44, height: 44)
          .background(
            TarvenDesign.raisedSurface,
            in: RoundedRectangle(cornerRadius: TarvenDesign.compactRadius, style: .continuous))
        VStack(alignment: .leading, spacing: 3) {
          Text(server.name).font(.headline)
          Text(server.baseURL.host ?? "In your network")
            .font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 12)
        if !primary {
          Text("Connect").font(.callout.weight(.medium)).foregroundStyle(.secondary)
        }
        Image(systemName: "chevron.right").font(.callout.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        TarvenDesign.surface,
        in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous)
          .stroke(
            TarvenDesign.hairline(for: contrast), lineWidth: TarvenDesign.strokeWidth(for: contrast)
          )
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(TarvenPressableButtonStyle())
    .accessibilityLabel("Connect to \(server.name)")
    .accessibilityIdentifier("setup-found-server-\(server.id)")
  }

  private func choiceCard<Content: View>(
    _ title: String, symbol: String, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: symbol).font(.headline)
      content()
    }
    .padding(18)
    .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
    .background(
      TarvenDesign.surface,
      in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous)
        .stroke(
          TarvenDesign.hairline(for: contrast), lineWidth: TarvenDesign.strokeWidth(for: contrast))
    }
  }

  /// Connecting from the first page: the guided steps follow, starting with the fingerprint.
  private func connect(to server: DiscoveredServer) {
    guide.start()
    model.selectClientMode()
    Task { await model.inspect(discovered: server) }
  }

  private func connect(address: String) {
    let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    guide.start()
    model.selectClientMode()
    Task { await model.inspect(address: trimmed) }
  }

  private var howItWorks: some View {
    VStack(spacing: 26) {
      heading(
        "How Tarven Works", "One computer serves your library. Everything else just watches.")
      HStack(alignment: .top, spacing: 6) {
        station(
          "externaldrive.fill", "Your Files",
          "Movies and shows stay where they are. Tarven never changes them.")
        arrow
        station(
          "server.rack", "Tarven Server",
          "Runs on one computer, sorts everything and finds posters.")
        arrow
        station(
          "tv.and.mediabox", "Every Screen",
          "Apple TV, iPhone, iPad, computers and the browser play from it.")
      }
      primary(replay ? "Done" : "Continue") {
        if replay { closed?() } else { page = .mediaLocation }
      }
      .accessibilityIdentifier("setup-continue")
      if !replay { back(.welcome) }
    }
  }

  private var mediaLocation: some View {
    VStack(spacing: 22) {
      heading("Where Are Your Movies and Shows?", "Tarven runs where your files are.")
      VStack(spacing: 14) {
        choice(
          "On This Mac",
          "This Mac becomes your server. Recommended when the files are on its drives.",
          symbol: "macstudio.fill", primary: true
        ) {
          audienceReturnPage = .mediaLocation
          page = .audience
        }
        .accessibilityIdentifier("setup-media-here")
        choice(
          "On Another Computer", "A Tarven Server already runs there. This Mac connects to it.",
          symbol: "network", primary: false
        ) {
          guide.start()
          model.selectClientMode()
        }
        .accessibilityIdentifier("setup-media-elsewhere")
      }
      VStack(spacing: 8) {
        Button("Not Sure?") { showsHelp.toggle() }.buttonStyle(.link)
        if showsHelp {
          Text(
            "Choose the computer whose drives hold the movies and shows. It should be on when you watch. You can change this later in Settings."
          )
          .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
      }
      back(.howItWorks)
    }
  }

  private var audience: some View {
    VStack(spacing: 22) {
      heading("Who Watches?", "Each person keeps their own progress, favorites and watchlist.")
      VStack(spacing: 14) {
        choice(
          "Just Me", "One profile, protected with your PIN.", symbol: "person.fill",
          primary: guide.audience == .justMe
        ) {
          guide.audience = .justMe
          page = .devices
        }
        .accessibilityIdentifier("setup-just-me")
        choice(
          "Several People",
          "Everyone gets a profile. Children's profiles show only what suits their age.",
          symbol: "person.2.fill", primary: guide.audience == .severalPeople
        ) {
          guide.audience = .severalPeople
          page = .devices
        }
        .accessibilityIdentifier("setup-several-people")
      }
      back(audienceReturnPage)
    }
  }

  private var devicePicker: some View {
    VStack(spacing: 26) {
      heading(
        "Which Other Devices Will You Use?",
        "Pick any. At the end, Tarven shows how to connect each one.")
      HStack(spacing: 10) {
        ForEach(SetupDevices.ordered, id: \.label) { entry in
          let selected = devices.contains(entry.device)
          Button {
            if selected { devices.remove(entry.device) } else { devices.insert(entry.device) }
          } label: {
            Text(entry.label)
              .font(.callout.weight(.medium))
              .padding(.horizontal, 16).padding(.vertical, 9)
              .foregroundStyle(selected ? Color.black : .primary)
              .background(
                selected ? Color.white.opacity(0.94) : TarvenDesign.raisedSurface, in: Capsule()
              )
              .contentShape(Capsule())
          }
          .buttonStyle(TarvenPressableButtonStyle())
          .accessibilityAddTraits(selected ? .isSelected : [])
          .accessibilityIdentifier("setup-device-\(entry.device.rawValue)")
        }
      }
      primary("Set Up This Mac") {
        guide.devices = devices
        guide.start()
        Task { await model.selectHostMode() }
      }
      .accessibilityIdentifier("setup-host")
      back(.audience)
    }
  }

  private var dots: some View {
    HStack(spacing: 8) {
      ForEach([Page.howItWorks, .mediaLocation, .audience, .devices], id: \.self) { each in
        Capsule()
          .fill(each == page ? Color.accentColor : Color.white.opacity(0.28))
          .frame(width: each == page ? 22 : 8, height: 8)
      }
    }
    .accessibilityHidden(true)
  }

  private func heading(_ title: String, _ detail: String) -> some View {
    VStack(spacing: 8) {
      Text(title).font(.system(size: 32, weight: .bold)).multilineTextAlignment(.center)
      Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }
  }

  private func primary(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).frame(minWidth: 170)
    }
    .buttonStyle(TarvenPrimaryActionButtonStyle())
    .keyboardShortcut(.defaultAction)
  }

  private func back(_ target: Page) -> some View {
    Button("Back") { page = target }.buttonStyle(.link)
  }

  private var arrow: some View {
    Image(systemName: "chevron.right")
      .font(.callout.weight(.semibold))
      .foregroundStyle(.tertiary)
      .padding(.top, 26)
      .accessibilityHidden(true)
  }

  private func station(_ symbol: String, _ title: String, _ detail: String) -> some View {
    VStack(spacing: 10) {
      Image(systemName: symbol)
        .font(.system(size: 28, weight: .medium))
        .symbolRenderingMode(.hierarchical)
        .frame(width: 64, height: 64)
        .background(
          TarvenDesign.raisedSurface,
          in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius))
      Text(title).font(.headline)
      Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }

  private func choice(
    _ title: String, _ detail: String, symbol: String, primary: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 16) {
        Image(systemName: symbol)
          .font(.system(size: 23, weight: .semibold))
          .symbolRenderingMode(.hierarchical)
          .frame(width: 44, height: 44)
          .background(
            primary ? Color.white.opacity(0.94) : TarvenDesign.raisedSurface,
            in: RoundedRectangle(cornerRadius: TarvenDesign.compactRadius, style: .continuous)
          )
          .foregroundStyle(primary ? Color.black : Color.primary)
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.headline)
          Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
        }
        Spacer(minLength: 12)
        Image(systemName: "chevron.right").font(.callout.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
      .padding(18)
      .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
      .background(
        primary ? TarvenDesign.raisedSurface : TarvenDesign.surface,
        in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous)
          .stroke(
            primary
              ? TarvenDesign.cardStroke(for: contrast, hovering: true)
              : TarvenDesign.hairline(for: contrast),
            lineWidth: TarvenDesign.strokeWidth(for: contrast))
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(TarvenPressableButtonStyle())
  }
}

/// The guided setup's progress above each setup screen: finished steps (and the reached final step)
/// get a check, the current one is highlighted. "Skip Assistant" keeps the setup screens but drops
/// the guidance and tour, and is omitted on the final completion screen.
struct SetupStepBar: View {
  let steps: [SetupStep]
  let current: SetupStep
  let skip: () -> Void
  @Environment(\.tarvenContrast) private var contrast

  static func isFinalStep(steps: [SetupStep], current: SetupStep) -> Bool {
    guard let last = steps.last else { return false }
    return current == last
  }

  static func showsSkipAssistant(steps: [SetupStep], current: SetupStep) -> Bool {
    !isFinalStep(steps: steps, current: current)
  }

  static func isCompact(stepCount: Int) -> Bool { stepCount > 6 }

  static func isStepDone(position: Int, currentIndex: Int, stepCount: Int) -> Bool {
    position < currentIndex || (position == currentIndex && currentIndex == stepCount - 1)
  }

  var body: some View {
    let index = steps.firstIndex(of: current) ?? 0
    let showsSkip = Self.showsSkipAssistant(steps: steps, current: current)
    HStack(spacing: 10) {
      ForEach(Array(steps.enumerated()), id: \.element) { position, step in
        let done = Self.isStepDone(position: position, currentIndex: index, stepCount: steps.count)
        if position > 0 {
          Rectangle()
            .fill(.white.opacity(contrast == .increased ? 0.5 : 0.25))
            .frame(width: 18, height: 1)
        }
        HStack(spacing: 6) {
          ZStack {
            Circle().fill(
              position <= index
                ? Color.accentColor : Color.white.opacity(contrast == .increased ? 0.34 : 0.2))
            if done {
              Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
            } else {
              Text("\(position + 1)").font(.system(size: 11, weight: .semibold))
            }
          }
          .foregroundStyle(.white)
          .frame(width: 20, height: 20)
          // With many steps only the current one is named, so the bar fits the window.
          if !Self.isCompact(stepCount: steps.count) || position == index {
            Text(step.title)
              .font(.system(size: 12, weight: position == index ? .semibold : .regular))
              .opacity(position == index ? 1 : (contrast == .increased ? 0.9 : 0.7))
          }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
          "\(step.title), step \(position + 1) of \(steps.count)\(done ? ", done" : "")"
        )
      }
      if showsSkip {
        Button("Skip Assistant", action: skip)
          .buttonStyle(.link)
          .font(.system(size: 12))
          .padding(.leading, 8)
          .accessibilityIdentifier("setup-skip-assistant")
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .tarvenGlass(in: Capsule())
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("setup-step-bar")
  }
}

/// The end of the guided setup: profiles for everyone else at home (when several people watch),
/// then "You're All Set" with what was done and how to connect each chosen device.
struct SetupFinishView: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject var guide: SetupGuide
  @Environment(\.tarvenContrast) private var contrast
  @State private var showsPeople: Bool
  @State private var added: [UserSummary] = []
  @State private var name = ""
  @State private var pictureKey: String?
  @State private var photo: Data?
  @State private var pin = ""
  @State private var isChild = false
  @State private var age = 6
  @State private var canManage = false
  @State private var working = false
  @State private var problem: String?

  init(guide: SetupGuide, offersPeople: Bool) {
    self.guide = guide
    _showsPeople = State(initialValue: offersPeople)
  }

  static func offersPeople(model: AppModel, guide: SetupGuide) -> Bool {
    model.isLocalHost && guide.audience == .severalPeople && model.profile?.user?.role == .owner
  }

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(spacing: 24) {
          if showsPeople { people } else { allSet }
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 40)
        .padding(.top, 70)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
      }
      .scrollIndicators(.hidden)
    }
    .background(TarvenBackdrop())
    .overlay(alignment: .top) {
      if guide.isGuiding {
        SetupStepBar(
          steps: guide.steps(hosting: model.isLocalHost), current: showsPeople ? .people : .done
        ) { guide.skip() }
        .padding(.top, 14)
      }
    }
    .accessibilityIdentifier("setup-finish")
  }

  private var serverName: String { model.profile?.name ?? "your server" }

  // MARK: People

  private var people: some View {
    VStack(spacing: 22) {
      Image(systemName: "person.2.fill").font(.system(size: 44)).symbolRenderingMode(.hierarchical)
      VStack(spacing: 8) {
        Text("Who Else Watches?").font(.system(size: 32, weight: .bold))
        Text("Add a profile for everyone at home. They pick it in “Who's watching?” on any device.")
          .foregroundStyle(.secondary).multilineTextAlignment(.center)
      }
      if !added.isEmpty {
        VStack(spacing: 8) {
          ForEach(added, id: \.id) { person in
            HStack(spacing: 12) {
              TarvenProfileAvatar(user: person, size: 34)
              VStack(alignment: .leading, spacing: 2) {
                Text(person.shownName).font(.headline)
                Text(personSummary(person)).font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .padding(12)
            .background(
              TarvenDesign.surface, in: RoundedRectangle(cornerRadius: TarvenDesign.compactRadius)
            )
          }
        }
      }
      VStack(alignment: .leading, spacing: 14) {
        TextField("Name", text: $name).textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("setup-person-name")
        ProfilePicturePicker(id: nil, name: name, key: $pictureKey, photo: $photo)
        SecureField("PIN (optional, 4–8 digits)", text: $pin).textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("setup-person-pin")
        switchRow(
          "Children's Profile",
          model.supportsAgeLimits
            ? "Only what is approved for their age."
            : "Update the server to use children's profiles.", isOn: $isChild
        )
        .disabled(!model.supportsAgeLimits)
        .accessibilityIdentifier("setup-person-child")
        if isChild {
          Picker("Age", selection: $age) {
            ForEach(ProfileAgeSteps.all, id: \.value) { step in
              Text(step.label).tag(step.value)
            }
          }
          .accessibilityIdentifier("setup-person-age")
          Text("Titles above this age and titles without a rating are hidden.")
            .font(.caption).foregroundStyle(.secondary)
        }
        switchRow(
          "Can Manage the Server",
          "Adds storage, edits details and approves devices. Needs a PIN.", isOn: $canManage
        )
        .accessibilityIdentifier("setup-person-admin")
        if let problem {
          ErrorBanner(message: problem, inline: true)
            .accessibilityIdentifier("setup-person-problem")
        }
        Button(working ? "Adding…" : "Add Person") { add() }
          .disabled(working)
          .accessibilityIdentifier("setup-add-person")
      }
      .toggleStyle(.switch)
      .padding(20)
      .background(
        TarvenDesign.surface, in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius)
      )
      .overlay {
        RoundedRectangle(cornerRadius: TarvenDesign.cardRadius)
          .strokeBorder(
            TarvenDesign.hairline(for: contrast),
            lineWidth: TarvenDesign.strokeWidth(for: contrast))
      }
      .onChange(of: isChild) { _, child in if child { canManage = false } }
      .onChange(of: canManage) { _, manage in if manage { isChild = false } }
      VStack(spacing: 10) {
        Button {
          showsPeople = false
        } label: {
          Text("Continue").frame(minWidth: 170)
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle())
        .accessibilityIdentifier("setup-people-continue")
        if added.isEmpty {
          Button("Skip for Now") { showsPeople = false }.buttonStyle(.link)
        }
      }
    }
  }

  /// A label with a detail line on the left and its switch at the right edge.
  private func switchRow(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(detail).font(.caption).foregroundStyle(.secondary)
      }
      Spacer(minLength: 12)
      Toggle(title, isOn: isOn).labelsHidden()
    }
  }

  private func personSummary(_ person: UserSummary) -> String {
    if let summary = ProfileAgeSteps.summary(for: person.ageLimit) { return summary }
    return person.role.canManageLibraries ? "Can manage the server" : "Watches the whole library"
  }

  private func add() {
    let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let code = pin.isEmpty ? nil : pin
    if wanted.isEmpty {
      problem = "Enter the person's name."
      return
    }
    if let code, !ProfilePIN.isValid(code) {
      problem = "Use a PIN with four to eight digits, or leave it empty."
      return
    }
    if canManage && code == nil {
      problem = "Someone who manages the server needs a PIN."
      return
    }
    guard let profile = model.profile else { return }
    let client = APIClient(profile: profile)
    let child = model.supportsAgeLimits && isChild
    let builtin = pictureKey == ProfilePictureCatalog.photoKey ? nil : pictureKey
    let upload = pictureKey == ProfilePictureCatalog.photoKey ? photo : nil
    let request = ProfileCreateRequest(
      username: wanted, role: canManage ? .admin : .user, isEnabled: true,
      pinProtectionEnabled: code != nil, pin: code, accessMode: .entireLibrary, titleIds: [],
      displayName: nil, pictureKey: builtin, ageLimit: child ? age : nil)
    working = true
    problem = nil
    Task {
      defer { working = false }
      do {
        let created = try await createWithUnlock {
          try await client.createProfile(request: request)
        }
        // The person exists from here on: the form clears so Add Person can't create them twice.
        added.append(created)
        name = ""
        pin = ""
        pictureKey = nil
        photo = nil
        isChild = false
        canManage = false
        guard let upload else { return }
        do {
          let updated = try await createWithUnlock {
            try await client.uploadProfilePhoto(id: created.id, image: upload)
          }
          if let index = added.firstIndex(where: { $0.id == updated.id }) {
            added[index] = updated
          }
        } catch is CancellationError {
        } catch {
          problem =
            "\(created.shownName) was added, but the photo couldn't be saved. "
            + "You can add it later in Settings. \(error.localizedDescription)"
        }
      } catch is CancellationError {
      } catch {
        problem = error.localizedDescription
      }
    }
  }

  /// Runs an owner change, asking for Touch ID or the Server Password once when management is locked.
  private func createWithUnlock<T: Sendable>(_ operation: @escaping @MainActor () async throws -> T)
    async throws -> T
  {
    do {
      return try await operation()
    } catch let failure as APIClientError where failure.isManagementLocked {
      guard await model.unlockManagementInteractively() else { throw failure }
      return try await operation()
    }
  }

  // MARK: All set

  private var allSet: some View {
    VStack(spacing: 22) {
      Image(systemName: "checkmark").font(.system(size: 44, weight: .semibold))
        .foregroundStyle(Color.accentColor)
      VStack(spacing: 8) {
        Text("You're All Set").font(.system(size: 32, weight: .bold))
        Text("Here is what Tarven set up with you.").foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 10) {
        check(
          model.isLocalHost
            ? "This Mac runs your server, \(serverName)."
            : "This Mac is connected to \(serverName).")
        if let user = model.profile?.user {
          check("Your profile, \(user.shownName), is protected with your PIN.")
        }
        let titles = model.catalogItems.filter { $0.kind == .movie || $0.kind == .series }.count
        if titles > 0 {
          check(
            titles == 1 ? "One title is in your library." : "\(titles) titles are in your library.")
        } else if model.isLocalHost {
          check(
            "Your media is still being added, or you skipped it. Add drives and folders anytime in Settings › Storage Locations.",
            done: false)
        }
        if !added.isEmpty {
          check(
            added.count == 1
              ? "One more person can watch." : "\(added.count) more people can watch.")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(18)
      .background(
        TarvenDesign.surface, in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius)
      )
      .overlay {
        RoundedRectangle(cornerRadius: TarvenDesign.cardRadius)
          .strokeBorder(
            TarvenDesign.hairline(for: contrast),
            lineWidth: TarvenDesign.strokeWidth(for: contrast))
      }
      if !guide.devices.isEmpty {
        Text("CONNECT YOUR OTHER DEVICES")
          .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
        VStack(spacing: 12) {
          if guide.devices.contains(.appleTV) {
            deviceCard(
              "appletv.fill", "Apple TV", "Open Tarven on the Apple TV.", "Choose \(serverName).",
              letInStep)
          }
          if guide.devices.contains(.phoneOrTablet) {
            deviceCard(
              "iphone", "iPhone or iPad", "Open Tarven on the iPhone or iPad.",
              "Choose \(serverName).", letInStep)
          }
          if guide.devices.contains(.computer) {
            deviceCard(
              "desktopcomputer", "Another Computer",
              "Install Tarven on it and choose Connect to a Server.",
              "Pick \(serverName).", letInStep)
          }
          if guide.devices.contains(.webBrowser) {
            deviceCard(
              "safari.fill", "Web Browser",
              "Open \(browserAddress) in a browser at home.",
              "Accept the security notice once: it is your own server.", letInStep)
          }
        }
      }
      VStack(spacing: 10) {
        Button {
          guide.finish()
        } label: {
          Text("Start Watching").frame(minWidth: 170)
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle())
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("setup-start-watching")
        if !guide.devices.isEmpty {
          Button("Open Profiles and Devices") {
            guide.finish()
            model.openSettings(.profilesAndDevices)
          }
          .accessibilityIdentifier("setup-open-devices")
        }
      }
    }
  }

  /// How a new device gets in: with device requests it asks and this Mac allows it; otherwise
  /// this Mac makes a code that is typed there.
  private var letInStep: String {
    model.libraryCapabilities.contains(ServerFeatureNames.deviceRequests)
      ? "It asks to connect and shows a code. Allow it when the request appears on this Mac, or in Settings › Profiles and Devices."
      : "Click Create Code in Settings › Profiles and Devices › Add a Device here, then type the code there."
  }

  private var browserAddress: String {
    guard let serverURL = model.profile?.baseURL else { return "your server's address" }
    let local = model.isLocalHost ? model.hostSnapshot.serverInfo : nil
    return BrowserAddress.resolve(
      serverURL: serverURL, lanAccessEnabled: local?.lanAccessEnabled,
      lanPort: local?.lanHttpsPort)?.url.absoluteString ?? "your server's address"
  }

  private func check(_ text: String, done: Bool = true) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
        .foregroundStyle(done ? Color.accentColor : .secondary)
      Text(text).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func deviceCard(_ symbol: String, _ title: String, _ steps: String...) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: symbol).font(.headline)
      ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
        HStack(alignment: .top, spacing: 10) {
          Text("\(index + 1)")
            .font(.caption.weight(.semibold))
            .frame(width: 20, height: 20)
            .background(.white.opacity(0.14), in: Circle())
          Text(step).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(TarvenDesign.surface, in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius))
    .overlay {
      RoundedRectangle(cornerRadius: TarvenDesign.cardRadius)
        .strokeBorder(
          TarvenDesign.hairline(for: contrast), lineWidth: TarvenDesign.strokeWidth(for: contrast)
        )
    }
    .accessibilityElement(children: .combine)
  }
}
