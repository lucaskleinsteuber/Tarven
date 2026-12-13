import Foundation
import Network

enum ServerConnectionStatus: Equatable {
  case connecting
  case waking(since: Date)
  case loading

  var isWaking: Bool {
    if case .waking = self { return true }
    return false
  }
}

enum ServerWakeResult: Equatable {
  /// The server answered at its saved address.
  case reached
  /// The saved address stayed silent, but the same server (verified by id and public key
  /// fingerprint) answered at a Bonjour-discovered address on the local network.
  case relocated(InspectedServer)
  /// The server stayed silent until the limit or cancellation.
  case unreachable

  var answered: Bool {
    switch self {
    case .reached, .relocated: true
    case .unreachable: false
    }
  }
}

/// Opening Tarven while its server sleeps: instead of failing a request after a long timeout and
/// showing an error, Tarven checks quickly whether the server answers, wakes it with Wake-on-LAN
/// and waits until it is up, so the first screen is the library or the profiles. When the saved
/// address no longer resolves or moved to a new IP on the home network, Bonjour discovery checks
/// for the same server (verified by server ID and public key) instead of waiting two minutes.
@MainActor
struct ServerWakeUp {
  typealias Probe = @MainActor (URL) async -> Bool
  typealias Inspector = @MainActor (URL) async throws -> InspectedServer
  typealias Waker = @MainActor (UUID, URL) -> Void
  typealias Delay = @MainActor (TimeInterval) async throws -> Void
  typealias DiscoveryFactory = @MainActor () -> any ServerDiscovery

  /// True when something answers at the address, even with an error: only silence means asleep.
  /// A server that power saving stopped drops the first connection while it starts again.
  var probe: Probe = { address in
    do {
      _ = try await APIClient.inspect(
        baseURL: address, timeout: ServerWakeUp.probeTimeout(for: address))
      return true
    } catch let error as URLError where error.code == .secureConnectionFailed {
      return false
    } catch {
      return !ServerReconnectPolicy.isConnectivityFailure(error)
    }
  }
  /// Used for Bonjour-discovered candidate addresses so their server ID and pinned public key
  /// are verified before relocating away from the saved address.
  var inspectCandidate: Inspector = { address in
    try await APIClient.inspect(
      baseURL: address, timeout: ServerWakeUp.probeTimeout(for: address))
  }
  /// Started only when the first check at the saved address fails.
  var makeDiscovery: DiscoveryFactory? = { BonjourBrowser() }

  /// How long the quick check waits. An address is answered at once; a name such as tarven.local
  /// is looked up first, and a Mac waits seconds for an IPv6 answer an older server never sends,
  /// so 3 seconds took an awake server for asleep (08.12.2026).
  nonisolated static func probeTimeout(for address: URL) -> TimeInterval {
    guard let host = address.host(percentEncoded: false) else { return 3 }
    let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    return IPv4Address(bare) != nil || IPv6Address(bare) != nil ? 3 : 8
  }

  var canWake: @MainActor (UUID) -> Bool = { !WakeOnLan.addresses(for: $0).isEmpty }
  var wake: Waker = { WakeOnLan.wake(serverId: $0, lastKnown: $1) }
  var delay: Delay = { try await Task.sleep(for: .seconds($0)) }
  var now: @MainActor () -> Date = { Date() }
  /// A PC resuming from standby answers within seconds; a cold start can take a minute or two.
  var limit: TimeInterval = 120
  /// A server that only stopped Tarven starts it again by itself within seconds.
  var startLimit: TimeInterval = 20
  var pollInterval: TimeInterval = 2
  var wakeInterval: TimeInterval = 10

  /// Returns whether the server answers at the given address. `onWaking` runs once when it has to
  /// be woken.
  func run(serverId: UUID, address: URL, onWaking: @MainActor () -> Void) async -> Bool {
    await execute(serverId: serverId, address: address, stored: nil, onWaking: onWaking).answered
  }

  /// Checks whether the saved server answers, waking it if asleep and checking verified Bonjour
  /// addresses for the same server identity when the saved address does not answer.
  func run(profile: StoredServerProfile, onWaking: @MainActor () -> Void) async -> ServerWakeResult
  {
    await execute(
      serverId: profile.serverId, address: profile.baseURL, stored: profile, onWaking: onWaking)
  }

  private func execute(
    serverId: UUID,
    address: URL,
    stored: StoredServerProfile?,
    onWaking: @MainActor () -> Void
  ) async -> ServerWakeResult {
    // Stop Waiting cancels the wait; a probe cut short says nothing about the server.
    if await probe(address) { return Task.isCancelled ? .unreachable : .reached }
    if Task.isCancelled { return .unreachable }
    let browser = stored != nil ? makeDiscovery?() : nil
    browser?.start()
    defer { browser?.stop() }
    let wakes = canWake(serverId)
    if wakes { onWaking() }
    let started = now()
    var lastWake: Date?
    while now().timeIntervalSince(started) < (wakes ? limit : startLimit) {
      if wakes, lastWake.map({ now().timeIntervalSince($0) >= wakeInterval }) ?? true {
        wake(serverId, address)
        lastWake = now()
      }
      do { try await delay(pollInterval) } catch { return .unreachable }
      if await probe(address) { return Task.isCancelled ? .unreachable : .reached }
      if Task.isCancelled { return .unreachable }
      if let stored, let relocated = await probeDiscovered(for: stored, from: browser) {
        return Task.isCancelled ? .unreachable : .relocated(relocated)
      }
      if Task.isCancelled { return .unreachable }
    }
    return .unreachable
  }

  private func probeDiscovered(
    for stored: StoredServerProfile,
    from browser: (any ServerDiscovery)?
  ) async -> InspectedServer? {
    guard let browser else { return nil }
    var seen: Set<URL> = [stored.baseURL]
    let candidates = Array(
      browser.servers
        .filter { $0.serverId == stored.serverId }
        .flatMap(\.addresses)
        .filter { seen.insert($0).inserted }
        .prefix(16))
    for candidate in candidates {
      if Task.isCancelled { return nil }
      do {
        let inspected = try await inspectCandidate(candidate)
        if Task.isCancelled { return nil }
        try ServerReconnectPolicy.validate(inspected, for: stored)
        // A moved server needs ServerReconnectCoordinator to follow its move target.
        if inspected.info.moved != nil { continue }
        return inspected
      } catch {
        continue
      }
    }
    return nil
  }
}
