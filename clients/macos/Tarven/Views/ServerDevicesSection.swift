import AppKit
import SwiftUI

/// Pairing new devices and the sessions of this server's devices.
struct ServerDevicesSection: View {
  @Environment(\.tarvenCorners) private var corners
  @EnvironmentObject private var model: AppModel
  @State private var sessionToSignOut: DeviceSessionSummary?
  @State private var creatingCode = false

  var body: some View {
    TarvenSettingsSection(
      "Devices",
      symbol: "laptopcomputer.and.iphone",
      description: listsRequests
        ? "Let a new device use this server, and sign out devices you no longer use. A new device asks to connect and shows a code; allow it here when the codes match."
        : "Let a new device use this server, and sign out devices you no longer use. Every new device asks once for an 8-digit code that this Mac shows."
    ) {
      VStack(alignment: .leading, spacing: 18) {
        if listsRequests {
          PendingDeviceRequestsList(requests: model.pendingDeviceRequests)
          Divider()
        }
        macPairing
        Divider()
        browserAccess
        let sessions = model.sessions.filter(\.isActive)
        if securityListsDevices {
          Divider()
          Text(
            "Signed-in devices are listed in Settings › Security, where you can sign them out or block them."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).fixedSize(
            horizontal: false, vertical: true)
        } else if !sessions.isEmpty {
          Divider()
          Text("Signed-In devices").font(.tarven(.headline))
          Text(
            "Devices that can use this server now. Sign Out ends a device’s access; it then needs a new code."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
          ForEach(sessions) { session in
            HStack {
              VStack(alignment: .leading) {
                Text(session.deviceName)
                lastUsed(session).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
              }
              Spacer()
              if !session.isCurrent && session.revokedAt == nil {
                Button("Sign out…", role: .destructive) {
                  sessionToSignOut = session
                }
              }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .confirmationDialog(
      "Sign Out “\(sessionToSignOut?.deviceName ?? "Device")”?",
      isPresented: Binding(
        get: { sessionToSignOut != nil },
        set: { if !$0 { sessionToSignOut = nil } }),
      titleVisibility: .visible
    ) {
      if let target = sessionToSignOut {
        Button("Sign out", role: .destructive) {
          sessionToSignOut = nil
          Task { await model.revokeSession(id: target.id) }
        }
      }
      Button("Cancel", role: .cancel) { sessionToSignOut = nil }
    } message: {
      Text("It needs a new code to use Tarven again.")
    }
  }

  /// Devices waiting to be let in, listed for the owner ("device-requests-v1").
  private var listsRequests: Bool {
    model.libraryCapabilities.contains(ServerFeatureNames.deviceRequests)
      && model.profile?.user?.role == .owner
  }

  /// The owner's Security section lists the same devices with Sign Out and Block, so the page
  /// shows one list instead of two.
  private var securityListsDevices: Bool {
    model.libraryCapabilities.contains("security-v1") && model.profile?.user?.role == .owner
  }

  /// The server serves Tarven for web browsers itself; a browser signs in with a code too.
  private var browserAccess: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label("Web browser", systemImage: "safari").font(.tarven(.headline))
      if !model.libraryCapabilities.contains("web-app-v1") {
        Text("Using Tarven in a web browser requires Tarven Server 1.10.0.")
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
      } else if let address = browserAddress {
        if address.thisMacOnly {
          Text(
            "Open this address in a browser on this Mac. To use Tarven in browsers on other devices, turn on home network access for this server."
          )
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted).fixedSize(
            horizontal: false, vertical: true)
        } else {
          Text(
            "Open this address in a browser on any device at home. The browser asks for a code; create one above."
          )
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted).fixedSize(
            horizontal: false, vertical: true)
        }
        HStack {
          Text(address.url.absoluteString).font(.system(.body, design: .monospaced))
            .textSelection(.enabled)
            .accessibilityIdentifier("browser-address")
          Spacer()
          TarvenCopyButton(value: address.url.absoluteString)
          Button("Open") { NSWorkspace.shared.open(address.url) }
        }
        .padding(12)
        .background(
          .quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: corners.control))
        if !address.thisMacOnly {
          Text(
            "The first time, the browser warns that the connection isn’t private, because the server signs its own certificate. Continue to the page to use Tarven."
          )
          .font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).fixedSize(
            horizontal: false, vertical: true)
        }
      } else {
        Text("Connect to a server to see its browser address.")
          .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
      }
    }
  }

  private var serverName: String { model.profile?.name ?? "this server" }

  private var browserAddress: BrowserAddress? {
    guard let serverURL = model.profile?.baseURL else { return nil }
    let local = model.isLocalHost ? model.hostSnapshot.serverInfo : nil
    return BrowserAddress.resolve(
      serverURL: serverURL, lanAccessEnabled: local?.lanAccessEnabled, lanPort: local?.lanHttpsPort)
  }

  /// Every new device asks for a code when it connects, so this Mac makes one: another Mac, a
  /// Linux computer, an iPhone, iPad, Apple TV or a browser.
  private var macPairing: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Add a device", systemImage: "plus.circle").font(.tarven(.headline))
      PairingDirection(
        from: ("laptopcomputer", "This Mac shows the code"),
        to: ("appletv", "You type it on the new device"))
      if listsRequests {
        Text(
          "For a device that can't ask by itself, such as an older Tarven app, make a code instead:"
        )
        .font(.tarven(.callout)).foregroundStyle(.tarvenTextMuted)
      }
      PairingSteps(steps: [
        "Click Create Code below.",
        "Open Tarven on the new device (Mac, Linux computer, iPhone, iPad, Apple TV or browser) and choose \(serverName).",
        "Type the code there. A code works once and for five minutes.",
      ])
      if let code = model.pairingCode {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          pairingCode(code, now: context.date)
        }
      }
      if model.profile?.user?.role == .owner {
        Button(
          creatingCode
            ? "Creating code…"
            : (model.pairingCode == nil ? "Create code" : "Create a new code")
        ) {
          guard !creatingCode else { return }
          creatingCode = true
          Task {
            defer { creatingCode = false }
            await model.generatePairingCode()
          }
        }
        .buttonStyle(TarvenPrimaryActionButtonStyle())
        .disabled(creatingCode)
        .accessibilityIdentifier("pair-mac")
      } else {
        Text("Only the owner can add a device.").font(.tarven(.caption)).foregroundStyle(
          .tarvenTextMuted)
      }
    }
  }

  private func pairingCode(_ code: PairingCodeResponse, now: Date) -> some View {
    let expiry = code.expiryDate
    let remaining = expiry.map { max(0, Int($0.timeIntervalSince(now).rounded(.up))) } ?? 0
    let expired = expiry == nil || remaining == 0
    return HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(code.code).font(.system(.title2, design: .monospaced, weight: .bold))
          .strikethrough(expired).foregroundStyle(expired ? .secondary : .primary)
          .textSelection(.enabled)
        Group {
          if expired {
            Text("This code has expired. Create a new one.")
          } else if let expiry {
            Text(
              "Valid for \(String(format: "%d:%02d", remaining / 60, remaining % 60)), until \(expiry.formatted(date: .omitted, time: .shortened))"
            )
            .monospacedDigit()
          }
        }
        .font(.tarven(.caption)).foregroundStyle(expired ? .orange : .secondary)
        .accessibilityIdentifier("pairing-code-expiry")
      }
      Spacer()
      TarvenCopyButton(value: code.code)
        .disabled(expired)
    }
    .padding(12)
    .background(
      .quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: corners.control))
  }

  private func lastUsed(_ session: DeviceSessionSummary) -> Text {
    if session.isCurrent { return Text("This device") }
    guard let date = session.lastSeenDate else { return Text("Last used \(session.lastSeenAt)") }
    return Text("Last used \(date, format: .relative(presentation: .named))")
  }
}

/// Which side shows the pairing code and which side it is typed on, so nobody has to guess.
private struct PairingDirection: View {
  @Environment(\.tarvenCorners) private var corners
  let from: (symbol: String, text: String)
  let to: (symbol: String, text: String)

  var body: some View {
    HStack(spacing: 10) {
      side(from)
      Image(systemName: "arrow.right").font(.tarven(.caption, emphasized: true)).foregroundStyle(
        .tarvenTextMuted)
      side(to)
    }
    .padding(.vertical, 6)
    .padding(.horizontal, 10)
    .background(
      .quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: corners.control)
    )
    .accessibilityElement(children: .combine)
  }

  private func side(_ entry: (symbol: String, text: String)) -> some View {
    Label(entry.text, systemImage: entry.symbol).font(.tarven(.callout, emphasized: true))
  }
}

/// Numbered steps for pairing one kind of device.
private struct PairingSteps: View {
  let steps: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text("\(index + 1).").monospacedDigit().foregroundStyle(.tarvenTextMuted)
          Text(step).fixedSize(horizontal: false, vertical: true)
        }
        .font(.tarven(.callout))
      }
    }
  }
}
