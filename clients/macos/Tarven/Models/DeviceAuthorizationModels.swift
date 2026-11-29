import Foundation

enum DeviceAuthorizationState: String, Decodable, Sendable {
  case pending, approved, denied, cancelled, expired, unknown

  init(from decoder: Decoder) throws {
    self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
  }
}

struct DeviceAuthorizationStartResponse: Decodable, Sendable {
  let id: UUID
  let code: String
  let secret: String
  let expiresAt: String
  let pollIntervalSeconds: Int
}

struct DeviceAuthorizationPreview: Decodable, Sendable {
  let id: UUID
  let deviceName: String
  let serverId: UUID
  let serverName: String
  let state: DeviceAuthorizationState
  let expiresAt: String
}

struct DeviceAuthorizationStatusResponse: Decodable, Sendable {
  let state: DeviceAuthorizationState
  let expiresAt: String
  let pollIntervalSeconds: Int
  let authentication: AuthenticationResponse?
  let acknowledged: Bool
}

/// A device waiting to be let in, for the owner ("device-requests-v1"). `code` is the code the
/// device shows, to compare; nil after the server restarted, when the code has to be typed.
struct DeviceAuthorizationPendingRequest: Codable, Equatable, Sendable, Identifiable {
  let id: UUID
  let deviceName: String
  let code: String?
  let platform: String?
  let createdAt: String
  let expiresAt: String
}

/// Device codes are shown in two groups of four, "1234 5678", like on the device itself.
enum DeviceCodeText {
  static func grouped(_ code: String) -> String {
    let digits = code.filter(\.isNumber)
    guard digits.count == 8 else { return code }
    return "\(digits.prefix(4)) \(digits.suffix(4))"
  }
}
