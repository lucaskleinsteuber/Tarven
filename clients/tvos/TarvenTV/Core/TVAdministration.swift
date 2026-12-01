import CryptoKit
import Foundation

// The rules behind Settings › Server Administration, kept free of UIKit so the logic tests run
// them on macOS. They follow the browser's logic.js and the Mac app.

/// A protected change: the server answers `approval_required`, the app asks for a one-time
/// approval of exactly this method, address and body, and sends the request again once. A
/// missing approval is refused before anything changes, so the single retry is safe.
enum TVApprovalExecutor {
  static func execute(
    send: (_ approval: String?) async throws -> Data,
    approve: () async throws -> String
  ) async throws -> Data {
    do {
      return try await send(nil)
    } catch let failure as TVCoreError where failure.isApprovalRequired {
      try Task.checkCancellation()
      let proof = try await approve()
      try Task.checkCancellation()
      return try await send(proof)
    }
  }

  /// The action the server checks: the method and the target exactly as sent, query included.
  static func action(method: String, url: URL) throws -> String {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      !components.percentEncodedPath.isEmpty
    else { throw TVCoreError.invalidRequest }
    let query = components.percentEncodedQuery.map { "?" + $0 } ?? ""
    return method + " " + components.percentEncodedPath + query
  }

  /// SHA-256 of the body as lowercase hex; an empty body hashes the empty string.
  static func payloadHash(_ body: Data?) -> String {
    SHA256.hash(data: body ?? Data()).map { String(format: "%02x", $0) }.joined()
  }
}

extension TVCoreError {
  /// Server management is locked: the Server Password unlocks it for ten minutes.
  var isManagementLocked: Bool { code == "management_locked" }
  var isApprovalRequired: Bool { statusCode == 403 && code == "approval_required" }
}

/// A Server Password typed on this device: never stored, only sent once to unlock management.
enum TVServerPassword {
  static func isPlausible(_ password: String) -> Bool {
    !password.isEmpty && password.count <= 1024
  }
}
