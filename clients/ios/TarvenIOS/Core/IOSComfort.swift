import Foundation

/// "Still watching?", as in every Tarven app: after this many titles that started by themselves
/// while nobody touched the player, the next one waits for an answer. A viewer who fell asleep keeps
/// their place, and the server can rest.
enum IOSStillWatching {
  static let after = 2
  static func due(unattendedTitles: Int) -> Bool { unattendedTitles >= after }
}

/// Subtitles › Earlier or Later: half a second per step, at most 30 seconds either way, kept on
/// this device for each title (the newest 200).
enum IOSSubtitleTiming {
  static let step = 0.5
  static let limit = 30.0
  static let storageKey = "TarvenSubtitleTimings"

  static func moved(_ current: Double, by step: Double) -> Double {
    let value = ((current + step) * 10).rounded() / 10
    return min(limit, max(-limit, value))
  }

  /// "Subtitles 1.5 s later", "Subtitles 0.5 s earlier" or "Subtitles on time".
  static func label(_ seconds: Double) -> String {
    guard seconds != 0 else { return "Subtitles on time" }
    let amount = String(format: "%.1f", abs(seconds))
    return "Subtitles \(amount) s \(seconds > 0 ? "later" : "earlier")"
  }

  static func stored(for mediaID: UUID, _ defaults: UserDefaults = .standard) -> Double {
    (defaults.dictionary(forKey: storageKey)?[mediaID.uuidString] as? Double) ?? 0
  }

  static func store(_ seconds: Double, for mediaID: UUID, _ defaults: UserDefaults = .standard) {
    var order = (defaults.array(forKey: storageKey + ".order") as? [String]) ?? []
    var values = (defaults.dictionary(forKey: storageKey) as? [String: Double]) ?? [:]
    order.removeAll { $0 == mediaID.uuidString }
    values[mediaID.uuidString] = nil
    if seconds != 0 {
      order.append(mediaID.uuidString)
      values[mediaID.uuidString] = seconds
    }
    while order.count > 200 { values[order.removeFirst()] = nil }
    defaults.set(order, forKey: storageKey + ".order")
    defaults.set(values, forKey: storageKey)
  }
}

/// Settings › Playback › Remove Watched Downloads (off unless turned on): a download watched to
/// the end leaves this device when the player closes, once its progress has reached the server.
enum IOSRemoveWatchedDownloads {
  static let key = "TarvenRemoveWatchedDownloads"
  static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}

/// Recent searches: a profile's last five on this device, each once whatever its case, at least
/// two characters long. They are shown while the search field is empty.
enum IOSRecentSearches {
  static let limit = 5

  static func remembering(_ query: String, in searches: [String]) -> [String] {
    let text = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(256))
    guard text.count >= 2 else { return Array(searches.prefix(limit)) }
    let others = searches.filter { $0.compare(text, options: .caseInsensitive) != .orderedSame }
    return Array(([text] + others).prefix(limit))
  }

  static func key(userID: UUID?) -> String {
    "TarvenRecentSearches.\(userID?.uuidString ?? "profile")"
  }

  static func stored(userID: UUID?, _ defaults: UserDefaults = .standard) -> [String] {
    defaults.stringArray(forKey: key(userID: userID)) ?? []
  }

  static func remember(_ query: String, userID: UUID?, _ defaults: UserDefaults = .standard) {
    defaults.set(
      remembering(query, in: stored(userID: userID, defaults)), forKey: key(userID: userID))
  }

  static func clear(userID: UUID?, _ defaults: UserDefaults = .standard) {
    defaults.removeObject(forKey: key(userID: userID))
  }
}
