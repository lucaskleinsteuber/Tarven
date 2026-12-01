import Foundation

// Server administration requests, the same the Mac app and the browser send. Everything goes
// through `adminData`, which handles one-time approvals for protected changes.

extension TVAPIClient {
  private func admin<Value: Decodable>(
    _ path: String, method: String = "GET", query: [URLQueryItem] = [], longRunning: Bool = false
  ) async throws -> Value {
    try Self.decodeAdmin(
      Value.self,
      data: await adminData(path, method: method, query: query, longRunning: longRunning))
  }
  private func admin<Value: Decodable>(
    _ path: String, method: String, json payload: some Encodable, longRunning: Bool = false
  ) async throws -> Value {
    try Self.decodeAdmin(
      Value.self,
      data: await adminData(
        path, method: method, body: JSONEncoder().encode(payload), longRunning: longRunning))
  }
  private func adminSend(_ path: String, method: String, longRunning: Bool = false) async throws {
    _ = try await adminData(path, method: method, longRunning: longRunning)
  }
  private static func id(_ value: UUID) -> String { value.uuidString.lowercased() }

  // MARK: Management unlock

  /// Unlocks server management for ten minutes; the password is sent once and never stored.
  func unlockManagement(password: String) async throws -> Date {
    guard TVServerPassword.isPlausible(password) else { throw TVCoreError.invalidRequest }
    struct Payload: Encodable { let password: String }
    struct Response: Decodable { let expiresAt: String }
    let response: Response = try await admin(
      "/api/v1/management/unlock", method: "POST", json: Payload(password: password))
    guard let date = TVServerDate.parse(response.expiresAt) else {
      throw TVCoreError.invalidResponse
    }
    return date
  }

  // MARK: Profiles

  func screenTime(user: UUID) async throws -> TVProfileScreenTime {
    try await admin("/api/v1/users/\(Self.id(user))/screen-time")
  }

  // MARK: Unlocking on another device, and subtitle downloads

  /// Asks to unlock management on another device: the TV shows the four-digit code, an iPhone,
  /// iPad or Mac with Face ID or Touch ID confirms it.
  func requestRemoteUnlock() async throws -> TVRemoteUnlockStart {
    try await admin("/api/v1/management/remote-unlock", method: "POST")
  }
  func remoteUnlockStatus(id: UUID) async throws -> TVRemoteUnlockStatus {
    try await admin("/api/v1/management/remote-unlock/\(Self.id(id))")
  }
  func subtitleProvider() async throws -> TVSubtitleProvider {
    try await admin("/api/v1/metadata/subtitles")
  }

  // MARK: Security ("security-v1")

  func acknowledgeDevice(id: UUID) async throws {
    try await adminSend(
      "/api/v1/server/security/devices/\(Self.id(id))/acknowledge", method: "POST")
  }
  func blockDevice(id: UUID) async throws -> TVBlockResult {
    try await admin("/api/v1/server/security/devices/\(Self.id(id))/block", method: "POST")
  }
  /// Waits up to `waitSeconds` for a new device or unlock request after `version`.
  func securityAlerts(version: Int64, waitSeconds: Int) async throws -> TVSecurityAlerts {
    try await admin(
      "/api/v1/server/security/alerts",
      query: [
        URLQueryItem(name: "version", value: String(version)),
        URLQueryItem(name: "waitSeconds", value: String(min(max(waitSeconds, 0), 30))),
      ], longRunning: waitSeconds > 10)
  }
}
