import Foundation

private final class LockedISO8601Parser: @unchecked Sendable {
  private let lock = NSLock()
  private let fractional: ISO8601DateFormatter
  private let plain: ISO8601DateFormatter

  init() {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    self.fractional = fractional
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    self.plain = plain
  }

  func parse(_ text: String) -> Date? {
    lock.withLock {
      fractional.date(from: text) ?? plain.date(from: text)
    }
  }
}

private let sharedISO8601Parser = LockedISO8601Parser()

extension ISO8601DateFormatter {
  /// Parses the server's dates with or without fractions of a second.
  static func flexibleDate(_ text: String) -> Date? {
    sharedISO8601Parser.parse(text)
  }
}
