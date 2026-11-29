import Foundation

/// How a new Mac asks a server to be let in ("device-requests-v1"); tests use a fake.
protocol DeviceRequestTransport: Sendable {
  func start(deviceName: String) async throws -> DeviceAuthorizationStartResponse
  func status(id: UUID, secret: String) async throws -> DeviceAuthorizationStatusResponse
  func acknowledge(id: UUID, secret: String) async throws
  func cancel(id: UUID, secret: String) async throws
}

/// The verified server's pinned connection: the request carries no credential, only its secret.
struct PinnedDeviceRequestTransport: DeviceRequestTransport {
  let inspected: InspectedServer

  func start(deviceName: String) async throws -> DeviceAuthorizationStartResponse {
    try await APIClient.startDeviceRequest(inspected: inspected, deviceName: deviceName)
  }

  func status(id: UUID, secret: String) async throws -> DeviceAuthorizationStatusResponse {
    try await APIClient.deviceRequestStatus(inspected: inspected, id: id, secret: secret)
  }

  func acknowledge(id: UUID, secret: String) async throws {
    try await APIClient.acknowledgeDeviceRequest(inspected: inspected, id: id, secret: secret)
  }

  func cancel(id: UUID, secret: String) async throws {
    try await APIClient.cancelDeviceRequest(inspected: inspected, id: id, secret: secret)
  }
}

/// What the waiting screen does after each answer from the server.
enum DeviceRequestStep: Equatable, Sendable {
  /// Still waiting: ask again after this many seconds.
  case wait(seconds: Int)
  /// Allowed: store the credential, then acknowledge it.
  case adopt
  /// The request ran out (five minutes): ask with a new code.
  case restart
  /// The owner said no, or it was cancelled: stop.
  case stop(DeviceAuthorizationState)

  /// The next step for a status answer, or for the request's own expiry time.
  static func next(
    for status: DeviceAuthorizationStatusResponse, expiresAt: Date?, now: Date
  ) -> DeviceRequestStep {
    switch status.state {
    case .pending:
      if let expiresAt, now >= expiresAt { return .restart }
      return .wait(seconds: min(max(status.pollIntervalSeconds, 2), 30))
    case .approved:
      // Without the credential (already taken), only a new request lets this Mac in.
      return status.authentication == nil ? .restart : .adopt
    case .expired, .unknown: return .restart
    case .denied: return .stop(.denied)
    case .cancelled: return .stop(.cancelled)
    }
  }
}

/// The waiting screen's state: asking, the code to allow, and how it ended.
@MainActor
final class DeviceRequestController: ObservableObject {
  enum Phase: Equatable {
    case requesting
    case waiting(code: String, expiresAt: Date?)
    case approved
    case denied
    case cancelled
    case failed(String)
  }

  @Published private(set) var phase: Phase = .requesting
  /// How many requests this screen made; a new one follows each expired code.
  @Published private(set) var requests = 0

  private let transport: any DeviceRequestTransport
  private let deviceName: String
  private let sleep: @Sendable (Duration) async throws -> Void
  private let now: () -> Date
  private var current: DeviceAuthorizationStartResponse?
  /// Failed polls in a row; the screen gives up after this many.
  static let failureLimit = 5

  init(
    transport: any DeviceRequestTransport, deviceName: String,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    now: @escaping () -> Date = Date.init
  ) {
    self.transport = transport
    self.deviceName = deviceName
    self.sleep = sleep
    self.now = now
  }

  /// Asks until the owner allows or denies this Mac. `adopt` stores the credential like after a
  /// pairing code; the request is acknowledged right after, so the server forgets it.
  func run(adopt: @MainActor (AuthenticationResponse) async throws -> Void) async {
    var failures = 0
    while !Task.isCancelled {
      do {
        let started = try await transport.start(deviceName: deviceName)
        guard !Task.isCancelled else { return }
        current = started
        requests += 1
        failures = 0
        phase = .waiting(
          code: started.code, expiresAt: ISO8601DateFormatter.flexibleDate(started.expiresAt))
        if try await waitForDecision(started, adopt: adopt, failures: &failures) { return }
      } catch is CancellationError {
        return
      } catch {
        failures += 1
        guard failures < Self.failureLimit else {
          phase = .failed(error.localizedDescription)
          return
        }
        do { try await sleep(.seconds(5)) } catch { return }
      }
    }
  }

  /// True when it ended (allowed, denied, cancelled or failed); false to ask again.
  private func waitForDecision(
    _ request: DeviceAuthorizationStartResponse,
    adopt: @MainActor (AuthenticationResponse) async throws -> Void, failures: inout Int
  ) async throws -> Bool {
    let expiresAt = ISO8601DateFormatter.flexibleDate(request.expiresAt)
    var interval = min(max(request.pollIntervalSeconds, 2), 30)
    while true {
      try await sleep(.seconds(interval))
      try Task.checkCancellation()
      let status: DeviceAuthorizationStatusResponse
      do {
        status = try await transport.status(id: request.id, secret: request.secret)
        failures = 0
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        failures += 1
        if failures >= Self.failureLimit {
          phase = .failed(error.localizedDescription)
          return true
        }
        if let expiresAt, now() >= expiresAt { return false }
        continue
      }
      try Task.checkCancellation()
      switch DeviceRequestStep.next(for: status, expiresAt: expiresAt, now: now()) {
      case .wait(let seconds):
        interval = seconds
      case .restart:
        current = nil
        return false
      case .stop(let state):
        current = nil
        phase = state == .denied ? .denied : .cancelled
        return true
      case .adopt:
        guard let authentication = status.authentication else { return false }
        do {
          try await adopt(authentication)
        } catch {
          phase = .failed(error.localizedDescription)
          return true
        }
        current = nil
        phase = .approved
        // Stored: the server may forget the credential. A lost acknowledgement only means it
        // expires on its own.
        try? await transport.acknowledge(id: request.id, secret: request.secret)
        return true
      }
    }
  }

  /// "Enter a Code Instead" or Back: the open request is withdrawn.
  func cancel() async {
    guard let request = current else { return }
    current = nil
    try? await transport.cancel(id: request.id, secret: request.secret)
  }
}

/// The owner's notice for a device waiting to be let in.
struct DeviceRequestNotice: Equatable, Sendable {
  let request: DeviceAuthorizationPendingRequest
  /// More devices wait behind this one.
  let othersWaiting: Int

  /// "Lucas's iPhone wants to connect".
  var title: String { "\(request.deviceName) wants to connect" }

  /// What to compare before allowing; without a code (after a server restart) it must be typed.
  var detail: String {
    if let code = request.code {
      return "Allow it only if it shows \(DeviceCodeText.grouped(code))."
    }
    return "Type the code it shows to allow it."
  }

  var canAllowDirectly: Bool { request.code != nil }

  /// The first request not dismissed, newest last as the server lists them.
  static func current(
    in requests: [DeviceAuthorizationPendingRequest], dismissed: Set<UUID>, now: Date = Date()
  ) -> DeviceRequestNotice? {
    let open = requests.filter { request in
      !dismissed.contains(request.id)
        && (ISO8601DateFormatter.flexibleDate(request.expiresAt).map { $0 > now } ?? true)
    }
    guard let first = open.first else { return nil }
    return DeviceRequestNotice(request: first, othersWaiting: open.count - 1)
  }

  /// Whether this Mac asks the server for waiting devices: an owner's profile on a server that
  /// lists them, while Tarven is in front.
  static func shouldPoll(capabilities: Set<String>, role: UserRole?, appActive: Bool) -> Bool {
    appActive && role == .owner && capabilities.contains(ServerFeatureNames.deviceRequests)
  }
}

/// The devices waiting to be let in, read every few seconds for the owner while Tarven is in front.
@MainActor
final class PendingDeviceRequests: ObservableObject {
  @Published private(set) var requests: [DeviceAuthorizationPendingRequest] = []
  /// Notices closed with ×; the device stays in Settings' list.
  @Published private(set) var dismissed: Set<UUID> = []
  @Published private(set) var working: UUID?
  @Published var problem: String?

  static let interval: Duration = .seconds(6)

  var notice: DeviceRequestNotice? {
    DeviceRequestNotice.current(in: requests, dismissed: dismissed)
  }

  func dismiss(_ id: UUID) { dismissed.insert(id) }

  func clear() {
    requests = []
    problem = nil
  }

  /// One read; a refusal (not the owner any more, an older server) empties the list.
  func reload(_ load: () async throws -> [DeviceAuthorizationPendingRequest]) async {
    do {
      let loaded = try await load()
      guard !Task.isCancelled else { return }
      requests = loaded
      dismissed.formIntersection(loaded.map(\.id))
    } catch is CancellationError {
    } catch let failure as APIClientError where failure.httpStatus != nil {
      if failure.httpStatus == 403 || failure.httpStatus == 404 { requests = [] }
    } catch {
      // Unreachable for a moment: the list stays until the next read.
    }
  }

  /// Allow or Deny; the request leaves the list either way.
  func decide(
    _ request: DeviceAuthorizationPendingRequest, approve: Bool,
    using decide: (UUID, Bool) async throws -> Void
  ) async {
    guard working == nil else { return }
    working = request.id
    defer { working = nil }
    do {
      try await decide(request.id, approve)
      requests.removeAll { $0.id == request.id }
      problem = nil
    } catch is CancellationError {
    } catch {
      problem = error.localizedDescription
    }
  }
}
