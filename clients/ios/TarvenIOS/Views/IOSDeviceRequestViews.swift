import SwiftUI

/// This iPhone or iPad asked to be let in and waits ("device-requests-v1"): the code to compare
/// large, and a way to type a code made by the owner instead.
struct IOSDeviceRequestView: View {
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.tarvenCorners) private var corners
  @ObservedObject var controller: IOSDeviceRequestController
  @ScaledMetric(relativeTo: .largeTitle) private var codeSize: CGFloat = 46

  var body: some View {
    IOSSetupScrollView {
      VStack(spacing: 22) {
        Spacer()
        TarvenIcon(IOSDesign.isPad ? "ipad.badge.checkmark" : "iphone.badge.checkmark", size: 44)
          .foregroundStyle(.tarvenTextMuted)
          .accessibilityHidden(true)
        content
        if let error = model.error { IOSErrorText(message: error) }
        Spacer()
        VStack(spacing: 10) {
          if controller.phase != .approved {
            Button("Enter a code instead") { model.enterCodeInstead() }
              .buttonStyle(IOSButtonStyle(kind: .secondary, fullWidth: true))
              .accessibilityIdentifier("device-request-enter-code")
          }
          Button("Cancel") { model.cancelPairing() }
            .buttonStyle(IOSButtonStyle(kind: .secondary, fullWidth: true))
        }
      }
    }
    .iosBackCommand { model.cancelPairing() }
    .accessibilityIdentifier("device-request-waiting")
  }

  @ViewBuilder
  private var content: some View {
    let codeShape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    switch controller.phase {
    case .requesting:
      ProgressView("Asking \(model.inspected?.info.name ?? "the server")…")
    case .waiting(let code, _):
      VStack(spacing: 14) {
        Text("Allow this \(IOSDesign.deviceName)").font(IOSType.pageTitle)
          .foregroundStyle(.tarvenText)
          .multilineTextAlignment(.center)
        Text("Allow this \(IOSDesign.deviceName) on tarven.local or in another Tarven app.")
          .font(IOSType.body).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
        Text(IOSDeviceCodeText.grouped(code))
          .font(IOSType.mono(size: min(codeSize, 64), relativeTo: .largeTitle))
          .foregroundStyle(.tarvenText)
          .minimumScaleFactor(0.5).lineLimit(1)
          .textSelection(.enabled)
          .padding(.vertical, 14).frame(maxWidth: .infinity)
          .background(.tarvenField, in: codeShape)
          .overlay { codeShape.strokeBorder(.tarvenLine, lineWidth: 1) }
          .accessibilityLabel("Code \(IOSDeviceCodeText.spoken(code))")
          .accessibilityIdentifier("device-request-code")
        Text(
          "Open tarven.local in a browser, or Tarven on another device signed in as the owner. “\(model.deviceName)” asks to connect there; allow it if it shows this code. A new code follows every five minutes."
        )
        .font(IOSType.caption).foregroundStyle(.tarvenTextMuted).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
          ProgressView()
          Text("Waiting for the owner…").font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        }
        .accessibilityElement(children: .combine)
      }
    case .approved:
      ProgressView("Allowed. Opening your library…")
    case .denied:
      outcome("The owner didn't allow this \(IOSDesign.deviceName).", symbol: "hand.raised.fill")
    case .cancelled:
      outcome("The request was withdrawn.", symbol: "xmark.circle")
    case .failed(let message):
      outcome(message, symbol: "exclamationmark.triangle.fill")
    }
  }

  private func outcome(_ text: String, symbol: String) -> some View {
    VStack(spacing: 14) {
      Label(text, tarvenIcon: symbol)
        .font(IOSType.bodyEmphasis).foregroundStyle(.tarvenWarningText).multilineTextAlignment(
          .center)
      Button("Ask again") { model.retryDeviceRequest() }
        .buttonStyle(IOSButtonStyle(kind: .primary, fullWidth: true))
        .accessibilityIdentifier("device-request-retry")
    }
  }
}

/// The owner's notice that a device waits to be let in, above the library: the code to compare,
/// and Deny or Allow (or Enter code… when the server no longer knows the code).
struct IOSDeviceRequestBanner: View {
  @EnvironmentObject private var model: IOSAppModel
  @ObservedObject var requests: IOSPendingDeviceRequests
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.tarvenCorners) private var corners
  @State private var typingCode: IOSPendingDeviceRequest?
  @State private var containerWidth: CGFloat = 390

  var body: some View {
    Group {
      if let notice = requests.notice {
        card(notice)
          .padding(.horizontal, IOSDesign.margin(for: horizontalSizeClass))
          .padding(.bottom, 12)
      }
    }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: { width in
      if width > 0 { containerWidth = width }
    }
    .sheet(item: $typingCode) { _ in
      IOSDeviceApprovalSheet(
        lookUpCode: { [model] code in
          guard let client = model.client else { throw IOSCoreError.profileRequired }
          return try await client.lookupDevicePairing(code: code)
        },
        decideDevice: { [model, requests] id, approve in
          guard let client = model.client else { throw IOSCoreError.profileRequired }
          _ = try await client.decideDevicePairing(id: id, approve: approve)
          requests.remove(id)
        })
    }
  }

  /// Side by side, or one above the other on narrow screens and at accessibility text sizes.
  private var stacked: Bool { typeSize.isAccessibilitySize || containerWidth < 380 }

  private func card(_ notice: IOSDeviceRequestNotice) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        TarvenIcon(notice.request.symbol, size: 22)
          .foregroundStyle(.tarvenAccentText)
          .frame(width: 32)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(notice.title).font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
          Text(notice.detail).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          if let others = notice.others {
            Text(others).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
          }
          if let problem = requests.problem {
            Text(problem).font(IOSType.caption).foregroundStyle(.tarvenWarningText)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
      }
      let layout = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout())
      layout {
        Button("Later") { requests.dismiss(notice.request.id) }
          .buttonStyle(IOSButtonStyle(kind: .secondary, fullWidth: stacked))
          .accessibilityIdentifier("device-request-later")
        Button("Deny") { decide(notice.request, approve: false) }
          .buttonStyle(IOSButtonStyle(kind: .secondary, fullWidth: stacked))
          .accessibilityIdentifier("device-request-deny")
        if notice.canAllowDirectly {
          Button("Allow") { decide(notice.request, approve: true) }
            .buttonStyle(IOSButtonStyle(kind: .primary, fullWidth: stacked))
            .accessibilityIdentifier("device-request-allow")
        } else {
          Button("Enter code…") { typingCode = notice.request }
            .buttonStyle(IOSButtonStyle(kind: .primary, fullWidth: stacked))
            .accessibilityIdentifier("device-request-enter-code")
        }
      }
      .disabled(requests.working != nil)
    }
    .padding(14)
    .frame(maxWidth: 560, alignment: .leading)
    .background(.tarvenField, in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("device-request-banner")
  }

  private func decide(_ request: IOSPendingDeviceRequest, approve: Bool) {
    guard let client = model.client else { return }
    Task {
      await requests.decide(request, approve: approve) { id, approved in
        _ = try await client.decideDevicePairing(id: id, approve: approved)
      }
    }
  }
}
