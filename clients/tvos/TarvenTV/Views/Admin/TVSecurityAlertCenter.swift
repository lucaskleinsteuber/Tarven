import SwiftUI

/// While the app is open on Home, the owner hears about a device that just signed in, as on the
/// Mac and the iPhone. It waits on the server's alerts and never shows during playback.
@MainActor
final class TVSecurityAlertCenter: ObservableObject {
  @Published private(set) var device: TVSecurityDevice?
  private var version: Int64 = 0
  private var task: Task<Void, Never>?
  private var dismissed = Set<UUID>()

  func start(client: @escaping @MainActor () -> TVAPIClient?) {
    guard task == nil else { return }
    task = Task { [weak self] in
      while !Task.isCancelled {
        guard let self, let api = client() else { return }
        do {
          let alerts = try await api.securityAlerts(version: self.version, waitSeconds: 25)
          self.version = alerts.version
          if let fresh = alerts.newDevices.first(where: {
            $0.isNew && !self.dismissed.contains($0.id)
          }) {
            self.device = fresh
          }
        } catch is CancellationError {
          return
        } catch {
          do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
      }
    }
  }

  func stop() {
    task?.cancel()
    task = nil
  }

  func handled(_ id: UUID) {
    dismissed.insert(id)
    if device?.id == id { device = nil }
  }
}
