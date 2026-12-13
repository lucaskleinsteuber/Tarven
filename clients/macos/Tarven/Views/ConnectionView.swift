import SwiftUI

struct ConnectionView: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @Environment(\.tarvenContrast) private var contrast
  @StateObject private var browser = BonjourBrowser()
  @State private var manualAddress = ""
  @State private var fingerprintMatches = false
  @State private var pairingCode = ""
  /// After the fingerprint: this Mac asks to be let in ("device-requests-v1"), or a code is typed.
  @State private var stage: Stage = .verify
  @State private var request: DeviceRequestController?
  @State private var requestTask: Task<Void, Never>?

  private enum Stage { case verify, waiting, code }

  var body: some View {
    ScrollView {
      VStack(spacing: 28) {
        Spacer(minLength: 30)
        Image(systemName: "house.lodge.fill")
          .font(.system(size: 54, weight: .medium))
          .symbolRenderingMode(.hierarchical)
          .foregroundStyle(.white)

        VStack(spacing: 9) {
          Text("Connect to Tarven")
            .font(TarvenDesign.pageTitle)
          Text("Find your server, verify it once, and keep your library private.")
            .foregroundStyle(.tarvenTextMuted)
            .multilineTextAlignment(.center)
        }

        if let inspected = model.inspectedServer {
          verificationCard(inspected)
        } else {
          discoveryCard
        }

        if let error = model.errorMessage {
          Label(error, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
            .font(.tarven(.callout))
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("connection-error")
        }
        Spacer(minLength: 30)
      }
      .frame(maxWidth: 620)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 32)
    }
    .onAppear { browser.start() }
    .onDisappear {
      browser.stop()
      // Once allowed, the server is still told the credential arrived.
      if request?.phase != .approved { stopRequest() }
    }
    .onChange(of: model.inspectedServer?.info.serverId) { _, _ in
      if model.inspectedServer == nil { resetStages() }
    }
    .background(TarvenBackdrop())
  }

  private func resetStages() {
    stopRequest()
    stage = .verify
    fingerprintMatches = false
    pairingCode = ""
  }

  private func stopRequest() {
    requestTask?.cancel()
    requestTask = nil
    if let request {
      Task { await request.cancel() }
    }
    request = nil
  }

  private func supportsDeviceRequests(_ inspected: InspectedServer) -> Bool {
    inspected.info.capabilities?.contains(ServerFeatureNames.deviceRequests) == true
  }

  /// Asks the verified server to let this Mac in, and waits for the owner.
  private func startRequest(_ inspected: InspectedServer) {
    stopRequest()
    let controller = DeviceRequestController(
      transport: PinnedDeviceRequestTransport(inspected: inspected),
      deviceName: TarvenDeviceName.current)
    request = controller
    stage = .waiting
    requestTask = Task { @MainActor in
      await controller.run { authentication in
        try model.adoptDeviceRequest(authentication, inspected: inspected)
      }
      guard controller.phase == .approved else { return }
      // Not a child of this screen's task: the library loads after the screen is gone.
      Task { @MainActor in await model.finishDeviceRequest(inspected: inspected) }
    }
  }

  private var discoveryCard: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Servers nearby")
        .font(.tarven(.headline))

      if browser.servers.isEmpty {
        HStack(spacing: 12) {
          ProgressView()
            .controlSize(.small)
          Text("Looking on your local network…")
            .foregroundStyle(.tarvenTextMuted)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
      } else {
        ForEach(browser.servers) { server in
          Button {
            Task { await model.inspect(discovered: server) }
          } label: {
            HStack(spacing: 14) {
              Image(systemName: "externaldrive.connected.to.line.below")
                .font(.tarven(.title3))
                .frame(width: 28)
              VStack(alignment: .leading, spacing: 3) {
                Text(server.name)
                  .font(.tarven(.headline))
                Text(server.baseURL.host ?? "Local network")
                  .font(.tarven(.caption))
                  .foregroundStyle(.tarvenTextMuted)
              }
              Spacer()
              Image(systemName: "chevron.right")
                .foregroundStyle(.tarvenTextMuted)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(TarvenPressableButtonStyle())
          .disabled(model.isWorking)
          .accessibilityIdentifier("discovered-server-\(server.id)")
        }
      }

      Divider()

      Button {
        Task { await model.selectHostMode() }
      } label: {
        HStack(spacing: 12) {
          Image(systemName: "macstudio.fill")
            .font(.tarven(.title3))
            .frame(width: 28)
          VStack(alignment: .leading, spacing: 2) {
            Text("Set up a server on this Mac")
              .font(.tarven(.headline))
            Text("Tarven will start it automatically whenever the app opens.")
              .font(.tarven(.caption))
              .foregroundStyle(.tarvenTextMuted)
          }
          Spacer()
          Image(systemName: "chevron.right")
            .foregroundStyle(.tarvenTextMuted)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(TarvenPressableButtonStyle())
      .disabled(model.isWorking)
      .frame(minHeight: TarvenDesign.minimumControlSize)
      .accessibilityIdentifier("connection-set-up-this-mac")

      Divider()

      VStack(alignment: .leading, spacing: 8) {
        Text("Connect by address").font(.tarven(.subheadline, emphasized: true))
        HStack(spacing: 10) {
          TextField("192.168.1.20 or tarven.local", text: $manualAddress)
            .textFieldStyle(.roundedBorder)
            .onSubmit { connectManually() }
            .accessibilityIdentifier("manual-server-address")
          Button("Connect") { connectManually() }
            .buttonStyle(TarvenPrimaryActionButtonStyle())
            .disabled(
              manualAddress.trimmingCharacters(in: .whitespaces).isEmpty
                || model.isWorking
            )
            .accessibilityIdentifier("connect-manually")
        }
      }
    }
    .padding(22)
    .background(
      TarvenDesign.surface,
      in: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
        .stroke(
          TarvenDesign.cardStroke(for: contrast),
          lineWidth: TarvenDesign.strokeWidth(for: contrast))
    }
  }

  private func verificationCard(_ inspected: InspectedServer) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Button {
          resetStages()
          model.cancelInspection()
        } label: {
          Label("Back", systemImage: "chevron.left")
        }
        .buttonStyle(TarvenPressableButtonStyle())
        Spacer()
        Label("Encrypted", systemImage: "lock.fill")
          .font(.tarven(.caption, emphasized: true))
          .foregroundStyle(.green)
      }

      VStack(alignment: .leading, spacing: 5) {
        Text(inspected.info.name)
          .font(.tarven(.title2, emphasized: true))
        Text(inspected.baseURL.absoluteString)
          .font(TarvenType.mono)
          .foregroundStyle(.tarvenTextMuted)
      }

      VStack(alignment: .leading, spacing: 8) {
        Text("1. Check the verification fingerprint")
          .font(.tarven(.subheadline, emphasized: true))
        Text(inspected.displayFingerprint)
          .font(.system(.title2, design: .monospaced, weight: .semibold))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 10)
          .padding(.horizontal, 14)
          .background(
            .white.opacity(0.06),
            in: RoundedRectangle(cornerRadius: corners.control, style: .continuous)
          )
          .accessibilityIdentifier("server-fingerprint")
        Text(FingerprintHint.text)
          .font(.tarven(.caption))
          .foregroundStyle(.tarvenTextMuted)
          .fixedSize(horizontal: false, vertical: true)
        Toggle("The fingerprints match", isOn: $fingerprintMatches)
          .accessibilityIdentifier("fingerprint-matches")
          .disabled(stage == .waiting)
      }

      if supportsDeviceRequests(inspected) && stage != .code {
        if stage == .waiting, let request {
          DeviceRequestWaitingView(
            controller: request, serverName: inspected.info.name,
            retry: { startRequest(inspected) },
            enterCode: {
              stopRequest()
              stage = .code
            })
        } else {
          Button {
            startRequest(inspected)
          } label: {
            Text("Continue").frame(maxWidth: .infinity)
          }
          .buttonStyle(TarvenPrimaryActionButtonStyle())
          .keyboardShortcut(.defaultAction)
          .disabled(!fingerprintMatches)
          .accessibilityIdentifier("device-request-continue")
          Button("Enter a code instead") { stage = .code }
            .buttonStyle(.link)
            .accessibilityIdentifier("device-request-enter-code")
        }
      } else {
        codeEntry(inspected)
      }
    }
    .padding(22)
    .background(
      TarvenDesign.surface,
      in: RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: corners.artwork, style: .continuous)
        .stroke(
          TarvenDesign.cardStroke(for: contrast),
          lineWidth: TarvenDesign.strokeWidth(for: contrast))
    }
  }

  /// Today's way in: the owner makes a code and it is typed here.
  @ViewBuilder
  private func codeEntry(_ inspected: InspectedServer) -> some View {

    VStack(alignment: .leading, spacing: 8) {
      Text("2. Enter a pairing code")
        .font(.tarven(.subheadline, emphasized: true))
      TextField("8-digit pairing code", text: $pairingCode)
        .textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("pairing-code")
      Text(
        "The server shows it, you type it here. On the Mac that runs the server, open Settings › Profiles and Devices › Add a Device and click Create Code; on a Linux server, run tarven pair."
      )
      .font(.tarven(.caption))
      .foregroundStyle(.tarvenTextMuted)
    }

    Button {
      Task { _ = await model.pair(code: pairingCode) }
    } label: {
      if model.isWorking {
        ProgressView()
          .controlSize(.small)
      } else {
        Text("Pair this Mac")
          .frame(maxWidth: .infinity)
      }
    }
    .buttonStyle(TarvenPrimaryActionButtonStyle())
    .disabled(
      !fingerprintMatches || pairingCode.filter(\.isNumber).count != 8
        || model.isWorking
    )
    .accessibilityIdentifier("pair-this-mac")
    if supportsDeviceRequests(inspected) {
      Button("Ask the owner instead") {
        stage = .verify
      }
      .buttonStyle(.link)
    }
  }

  private func connectManually() {
    Task { await model.inspect(address: manualAddress) }
  }
}
