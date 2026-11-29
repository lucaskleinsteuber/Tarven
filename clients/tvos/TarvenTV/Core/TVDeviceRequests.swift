import Combine
import Foundation

// A new Apple TV asks a server to be let in ("device-requests-v1"): it shows a code large, and the
// owner allows it on tarven.local or in another Tarven app, so nobody types with the remote.

/// Device codes are shown in two groups of four, "1234 5678", like on every other device.
enum TVDeviceCodeText {
  static func grouped(_ code: String) -> String {
    let digits = code.filter(\.isNumber)
    guard digits.count == 8 else { return code }
    return "\(digits.prefix(4)) \(digits.suffix(4))"
  }

  /// "1 2 3 4 5 6 7 8", so VoiceOver reads the digits one by one.
  static func spoken(_ code: String) -> String {
    code.filter(\.isNumber).map(String.init).joined(separator: " ")
  }
}

/// How a new device asks a server to be let in; tests use a scripted fake.
protocol TVDeviceRequestTransport: Sendable {
  func start(deviceName: String) async throws -> TVPairingStart
  func status(id: UUID, secret: String) async throws -> TVPairingStatus
  func acknowledge(id: UUID, secret: String) async throws
  func cancel(id: UUID, secret: String) async throws
}

/// The verified server's pinned connection: the request carries no credential, only its secret.
struct TVPinnedDeviceRequests: TVDeviceRequestTransport {
  let client: TVAPIClient

  func start(deviceName: String) async throws -> TVPairingStart {
    try await client.startPairing(deviceName: deviceName)
  }
  func status(id: UUID, secret: String) async throws -> TVPairingStatus {
    try await client.pairingStatus(id: id, secret: secret)
  }
  func acknowledge(id: UUID, secret: String) async throws {
    _ = try await client.acknowledgePairing(id: id, secret: secret)
  }
  func cancel(id: UUID, secret: String) async throws {
    _ = try await client.cancelPairing(id: id, secret: secret)
  }
}

/// What the waiting screen does after each answer from the server.
enum TVDeviceRequestStep: Equatable, Sendable {
  /// Still waiting: ask again after this many seconds.
  case wait(seconds: Int)
  /// Allowed: store the credential, then acknowledge it.
  case adopt
  /// The request ran out (five minutes): ask again with a new code.
  case restart
  /// The owner said no, or the request was withdrawn: stop.
  case stop(TVPairingState)

  static func next(for status: TVPairingStatus, expiresAt: Date?, now: Date) -> Self {
    switch status.state {
    case .pending:
      if let expiresAt, now >= expiresAt { return .restart }
      return .wait(seconds: min(max(status.pollIntervalSeconds, 2), 30))
    case .approved:
      // Without the credential (already taken), only a new request lets this device in.
      return status.authentication == nil ? .restart : .adopt
    case .expired, .unknown: return .restart
    case .denied: return .stop(.denied)
    case .cancelled: return .stop(.cancelled)
    }
  }
}

/// The waiting screen's state: asking, the code to allow, and how it ended.
@MainActor
final class TVDeviceRequestController: ObservableObject {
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

  /// Failed answers in a row; the screen gives up after this many.
  static let failureLimit = 5

  private let transport: any TVDeviceRequestTransport
  private let deviceName: String
  private let sleep: @Sendable (Duration) async throws -> Void
  private let now: () -> Date
  private var current: TVPairingStart?

  init(
    transport: any TVDeviceRequestTransport, deviceName: String,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    now: @escaping () -> Date = Date.init
  ) {
    self.transport = transport
    self.deviceName = deviceName
    self.sleep = sleep
    self.now = now
  }

  /// The code this device shows now, if it waits.
  var code: String? {
    if case .waiting(let code, _) = phase { return code }
    return nil
  }

  /// Asks until the owner allows or denies this device. `adopt` stores the credential as after a
  /// pairing code; the request is acknowledged right after, so the server forgets it.
  func run(adopt: @MainActor (TVAuthentication) async throws -> Void) async {
    phase = .requesting
    var failures = 0
    while !Task.isCancelled {
      do {
        let started = try await transport.start(deviceName: deviceName)
        guard !Task.isCancelled else { return }
        current = started
        requests += 1
        failures = 0
        phase = .waiting(code: started.code, expiresAt: TVServerDate.parse(started.expiresAt))
        if try await waitForDecision(started, adopt: adopt, failures: &failures) { return }
      } catch is CancellationError {
        return
      } catch {
        failures += 1
        guard failures < Self.failureLimit else {
          phase = .failed(Self.message(error))
          return
        }
        do { try await sleep(.seconds(5)) } catch { return }
      }
    }
  }

  /// True when it ended (allowed, denied, withdrawn or failed); false to ask again.
  private func waitForDecision(
    _ request: TVPairingStart, adopt: @MainActor (TVAuthentication) async throws -> Void,
    failures: inout Int
  ) async throws -> Bool {
    let expiresAt = TVServerDate.parse(request.expiresAt)
    var interval = min(max(request.pollIntervalSeconds, 2), 30)
    while true {
      try await sleep(.seconds(interval))
      try Task.checkCancellation()
      let status: TVPairingStatus
      do {
        status = try await transport.status(id: request.id, secret: request.secret)
        failures = 0
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        failures += 1
        if failures >= Self.failureLimit {
          phase = .failed(Self.message(error))
          return true
        }
        if let expiresAt, now() >= expiresAt { return false }
        continue
      }
      try Task.checkCancellation()
      switch TVDeviceRequestStep.next(for: status, expiresAt: expiresAt, now: now()) {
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
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          phase = .failed(Self.message(error))
          return true
        }
        current = nil
        phase = .approved
        // Stored: the server may forget the credential. A lost acknowledgement only means the
        // request runs out on its own.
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

  private static func message(_ error: Error) -> String {
    if let failure = error as? LocalizedError, let text = failure.errorDescription { return text }
    if error is URLError { return "The server isn’t answering. Check that it’s on and try again." }
    return "Something went wrong. Try again."
  }
}

// MARK: The first page

/// What the setup assistant's first page says about Tarven servers found on this network.
enum TVFoundServers: Equatable, Sendable {
  case none
  case one(TVDiscoveredServer)
  case several([TVDiscoveredServer])

  init(_ servers: [TVDiscoveredServer]) {
    switch servers.count {
    case 0: self = .none
    case 1: self = .one(servers[0])
    default: self = .several(servers)
    }
  }

  var servers: [TVDiscoveredServer] {
    switch self {
    case .none: []
    case .one(let server): [server]
    case .several(let servers): servers
    }
  }

  /// "Tarven found “Living Room” in your network", or nil while none is found.
  var headline: String? {
    switch self {
    case .none: nil
    case .one(let server): "Tarven found “\(server.name)” in your network"
    case .several(let servers): "Tarven found \(servers.count) servers in your network"
    }
  }

  /// The button that leads to the connection screen with the address field.
  var otherServerTitle: String {
    self == .none ? "Connect to My Server" : "Connect to Another Server"
  }
}
