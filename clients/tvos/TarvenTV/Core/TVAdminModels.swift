import Foundation

// Server administration on Apple TV: copies of the server's management contracts
// (src/Tarven.Contracts), written for this app like the Mac's ServerManagementModels.swift.
// States and kinds stay plain strings, so a value from a newer server is shown, never refused.

/// Any JSON value. Settings the app edits keep every field the server sent, also ones this app
/// doesn't know yet, so saving never resets a newer server's setting.
enum TVJSONValue: Codable, Equatable, Sendable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([TVJSONValue])
  case object([String: TVJSONValue])

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([TVJSONValue].self) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: TVJSONValue].self))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .null: try container.encodeNil()
    case .bool(let value): try container.encode(value)
    case .number(let value):
      if value.rounded() == value, abs(value) < 9_007_199_254_740_992 {
        try container.encode(Int64(value))
      } else {
        try container.encode(value)
      }
    case .string(let value): try container.encode(value)
    case .array(let value): try container.encode(value)
    case .object(let value): try container.encode(value)
    }
  }

  var int: Int? {
    if case .number(let value) = self, value.isFinite { return Int(value) }
    return nil
  }
  var bool: Bool? {
    if case .bool(let value) = self { return value }
    return nil
  }
  var string: String? {
    if case .string(let value) = self { return value }
    return nil
  }
  var stringArray: [String]? {
    guard case .array(let values) = self else { return nil }
    return values.compactMap(\.string)
  }
}

/// Who this profile is to the server. Mirrors the server's rules: the owner manages everything,
/// administrators manage the library and metadata, and storage needs the whole library.
struct TVAdminPermissions: Equatable, Sendable {
  let owner: Bool
  let administrator: Bool
  let storage: Bool

  init(role: String?, accessMode: String?) {
    owner = role == "owner"
    administrator = owner || role == "admin"
    storage = administrator && (owner || accessMode != "selectedTitles")
  }

  static let none = TVAdminPermissions(role: nil, accessMode: nil)
}

// MARK: Screen time rules, as the profile editor changes them

struct TVScreenTimeDayRule: Codable, Equatable, Sendable {
  var bedtime: String?
  var wakeTime: String
  var dailyLimitMinutes: Int?
}

struct TVScreenTimeRules: Codable, Equatable, Sendable {
  var enabled: Bool
  var lockScope: String
  var ending: String
  var maxOvertimeMinutes: Int
  var schoolNight: TVScreenTimeDayRule
  var weekend: TVScreenTimeDayRule
  var allowOfflineDownloads: Bool = false

  init(
    enabled: Bool, lockScope: String, ending: String, maxOvertimeMinutes: Int,
    schoolNight: TVScreenTimeDayRule, weekend: TVScreenTimeDayRule,
    allowOfflineDownloads: Bool = false
  ) {
    self.enabled = enabled
    self.lockScope = lockScope
    self.ending = ending
    self.maxOvertimeMinutes = maxOvertimeMinutes
    self.schoolNight = schoolNight
    self.weekend = weekend
    self.allowOfflineDownloads = allowOfflineDownloads
  }

  private enum CodingKeys: String, CodingKey {
    case enabled, lockScope, ending, maxOvertimeMinutes, schoolNight, weekend,
      allowOfflineDownloads
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try container.decode(Bool.self, forKey: .enabled)
    lockScope = try container.decode(String.self, forKey: .lockScope)
    ending = try container.decode(String.self, forKey: .ending)
    maxOvertimeMinutes = try container.decode(Int.self, forKey: .maxOvertimeMinutes)
    schoolNight = try container.decode(TVScreenTimeDayRule.self, forKey: .schoolNight)
    weekend = try container.decode(TVScreenTimeDayRule.self, forKey: .weekend)
    allowOfflineDownloads =
      try container.decodeIfPresent(Bool.self, forKey: .allowOfflineDownloads) ?? false
  }

  static let `default` = TVScreenTimeRules(
    enabled: false, lockScope: "playbackOnly", ending: "finishTitle", maxOvertimeMinutes: 30,
    schoolNight: .init(bedtime: "19:30", wakeTime: "07:00", dailyLimitMinutes: nil),
    weekend: .init(bedtime: "20:30", wakeTime: "08:00", dailyLimitMinutes: nil))
}

struct TVScreenTimeToday: Codable, Equatable, Sendable {
  var extraMinutes: Int
  var bedtimeLifted: Bool
  var oneMoreTitle: Bool
  var oneMoreTitleUsed: Bool
}

struct TVProfileScreenTime: Codable, Equatable, Sendable {
  var rules: TVScreenTimeRules
  var today: TVScreenTimeToday
  var status: TVScreenTimeStatus?
  var revision: Int64
}

// MARK: Devices

// MARK: Libraries

// MARK: Library health

// MARK: Metadata

struct TVSubtitleProvider: Codable, Equatable, Sendable {
  let enabled: Bool
  let hasApiKey: Bool
  let hasAccount: Bool
  let accountName: String?
  let languages: [String]
  let automatic: Bool
  let provider: String
  let attribution: String
  let remainingDownloads: Int?
  let resetsAt: String?
  let lastAutomaticRunAt: String?
  let downloadedCount: Int
}

// MARK: Server
