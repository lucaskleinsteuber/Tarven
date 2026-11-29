import SwiftUI

/// Where the owner finds the server's fingerprint to compare.
enum FingerprintHint {
  static let text =
    "Compare it with the fingerprint the server shows: on its setup page at tarven.local in a browser, in the install output or with tarven status on a Linux server, or in Settings › Advanced › Server Connection on the Mac that runs it."
}

/// This Mac asked to be let in and waits: the code to compare large, and a way back to typing a
/// code made by the owner.
struct DeviceRequestWaitingView: View {
  @ObservedObject var controller: DeviceRequestController
  let serverName: String
  let retry: () -> Void
  let enterCode: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("2. Allow This Mac")
        .font(.subheadline.weight(.semibold))
      switch controller.phase {
      case .requesting:
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("Asking \(serverName)…").foregroundStyle(.secondary)
        }
      case .waiting(let code, _):
        Text("Allow this Mac on tarven.local or in another Tarven app")
          .font(.headline)
        Text(DeviceCodeText.grouped(code))
          .font(.system(size: 40, weight: .bold, design: .monospaced))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
          .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
          .accessibilityLabel("Code \(code.map(String.init).joined(separator: " "))")
          .accessibilityIdentifier("device-request-code")
        Text(
          "Open tarven.local in a browser, or Tarven on another device signed in as the owner. “\(TarvenDeviceName.current)” asks to connect there; allow it if it shows this code. A new code follows every five minutes."
        )
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("Waiting for the owner…").font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
      case .approved:
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("Allowed. Opening your library…")
        }
      case .denied:
        Label("The owner didn't allow this Mac.", systemImage: "hand.raised.fill")
          .foregroundStyle(.orange)
        Button("Ask Again", action: retry)
      case .cancelled:
        Label("The request was withdrawn.", systemImage: "xmark.circle")
          .foregroundStyle(.secondary)
        Button("Ask Again", action: retry)
      case .failed(let message):
        Label(message, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
        Button("Try Again", action: retry)
      }
      if controller.phase != .approved {
        Button("Enter a Code Instead", action: enterCode)
          .buttonStyle(.link)
          .accessibilityIdentifier("device-request-enter-code")
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("device-request-waiting")
  }
}

/// The owner's notice that a device waits to be let in, above the library: non-modal, with the
/// code to compare and Deny or Allow.
struct DeviceRequestBanner: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject var requests: PendingDeviceRequests
  @Environment(\.tarvenContrast) private var contrast
  @State private var typingCode = false

  var body: some View {
    if let notice = requests.notice {
      HStack(alignment: .center, spacing: 14) {
        Image(systemName: symbol(for: notice.request.platform))
          .font(.system(size: 22, weight: .semibold))
          .symbolRenderingMode(.hierarchical)
          .frame(width: 40, height: 40)
          .background(TarvenDesign.raisedSurface, in: Circle())
        VStack(alignment: .leading, spacing: 3) {
          Text(notice.title).font(.headline)
          Text(notice.detail).font(.callout).foregroundStyle(.secondary)
          if notice.othersWaiting > 0 {
            Text(
              notice.othersWaiting == 1
                ? "One more device waits in Settings › Profiles and Devices."
                : "\(notice.othersWaiting) more devices wait in Settings › Profiles and Devices."
            )
            .font(.caption).foregroundStyle(.secondary)
          }
          if let problem = requests.problem {
            Text(problem).font(.caption).foregroundStyle(.orange)
          }
        }
        Spacer(minLength: 12)
        if requests.working == notice.request.id { ProgressView().controlSize(.small) }
        Button("Deny") { decide(notice.request, approve: false) }
          .disabled(requests.working != nil)
          .accessibilityIdentifier("device-request-deny")
        if notice.canAllowDirectly {
          Button("Allow") { decide(notice.request, approve: true) }
            .buttonStyle(TarvenPrimaryActionButtonStyle())
            .disabled(requests.working != nil)
            .accessibilityIdentifier("device-request-allow")
        } else {
          Button("Enter Code…") { typingCode = true }
            .buttonStyle(TarvenPrimaryActionButtonStyle())
        }
        Button {
          requests.dismiss(notice.request.id)
        } label: {
          Image(systemName: "xmark").font(.caption.weight(.bold))
        }
        .buttonStyle(.borderless)
        .help("Hide this notice. The device stays in Settings › Profiles and Devices.")
        .accessibilityLabel("Hide Notice")
      }
      .padding(14)
      .frame(maxWidth: 640)
      .tarvenGlass(in: RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: TarvenDesign.cardRadius, style: .continuous)
          .strokeBorder(
            TarvenDesign.hairline(for: contrast), lineWidth: TarvenDesign.strokeWidth(for: contrast)
          )
      }
      .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("device-request-banner")
      .sheet(isPresented: $typingCode) {
        DeviceApprovalView().environmentObject(model)
      }
    }
  }

  private func decide(_ request: DeviceAuthorizationPendingRequest, approve: Bool) {
    Task { await model.decidePendingDevice(request, approve: approve) }
  }

  private func symbol(for platform: String?) -> String {
    DevicePlatformSymbol.name(platform)
  }
}

enum DevicePlatformSymbol {
  static func name(_ platform: String?) -> String {
    switch platform {
    case "tvos": "appletv.fill"
    case "ios": "iphone"
    case "web": "safari.fill"
    case "linux": "desktopcomputer"
    default: "laptopcomputer"
    }
  }
}

/// Settings › Profiles and Devices: the devices waiting to be let in, each with its code.
struct PendingDeviceRequestsList: View {
  @EnvironmentObject private var model: AppModel
  @ObservedObject var requests: PendingDeviceRequests
  @State private var typingCode = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Waiting to Connect", systemImage: "hourglass").font(.headline)
      if requests.requests.isEmpty {
        Text(
          "No device is waiting. A new device that asks to connect shows up here and on this Mac's screen, with the code it shows."
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(requests.requests) { request in
        HStack(spacing: 12) {
          Image(systemName: DevicePlatformSymbol.name(request.platform)).frame(width: 24)
          VStack(alignment: .leading, spacing: 2) {
            Text(request.deviceName)
            Text(
              request.code.map { "Shows \(DeviceCodeText.grouped($0))" }
                ?? "Type the code it shows to allow it"
            )
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          }
          Spacer()
          if requests.working == request.id { ProgressView().controlSize(.small) }
          Button("Deny", role: .destructive) {
            Task { await model.decidePendingDevice(request, approve: false) }
          }
          .disabled(requests.working != nil)
          if request.code != nil {
            Button("Allow") { Task { await model.decidePendingDevice(request, approve: true) } }
              .disabled(requests.working != nil)
          } else {
            Button("Enter Code…") { typingCode = true }
          }
        }
      }
      if let problem = requests.problem {
        Text(problem).font(.caption).foregroundStyle(.orange)
      }
      Button("Enter a Device's Code…") { typingCode = true }
        .help("For a device that shows a code but isn't listed here")
    }
    .sheet(isPresented: $typingCode) {
      DeviceApprovalView().environmentObject(model)
    }
  }
}
