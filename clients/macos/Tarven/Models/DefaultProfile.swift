import Foundation

/// "Start with This Profile": the profile this Mac opens by itself when Tarven starts, so
/// "Who's watching?" goes straight to its PIN. Kept on this Mac only, one per server (a profile's
/// ID belongs to one server, so the list holds at most one profile of each server). A server with
/// a single profile starts with it without being asked. "Choose Another Profile" and Switch
/// Profile always show every profile.
enum DefaultProfile {
  static let storageKey = "TarvenDefaultProfiles"
  /// Profiles of servers this Mac no longer uses drop out once the list is longer than this.
  static let maximumKept = 16

  /// Whether a profile can be opened right now: it has its PIN and screen time doesn't close it.
  static func canStart(_ profile: WatchingProfile) -> Bool {
    !profile.needsPinSetup && profile.closedUntil == nil
  }

  /// The profile to open when the picker first appears: the chosen one, else the only one.
  static func starting(in profiles: [WatchingProfile], chosen: [UUID]) -> WatchingProfile? {
    if let profile = profiles.first(where: { chosen.contains($0.id) }) {
      return canStart(profile) ? profile : nil
    }
    return profiles.count == 1 && canStart(profiles[0]) ? profiles[0] : nil
  }

  /// Whether the picker shows nothing yet because Tarven is about to open a profile by itself:
  /// before the list arrives when a profile was chosen on this Mac, and while the chosen (or
  /// only) profile is being opened, so the profile choice never flashes (owner, 30.11.2026).
  static func waitsForStart(offered: Bool, profiles: [WatchingProfile], chosen: [UUID]) -> Bool {
    guard !offered else { return false }
    if profiles.isEmpty { return !chosen.isEmpty }
    return starting(in: profiles, chosen: chosen) != nil
  }

  /// The new list after turning "Start with This Profile" on or off for one profile.
  static func choosing(
    _ profile: WatchingProfile, isDefault: Bool, among profiles: [WatchingProfile],
    chosen: [UUID]
  ) -> [UUID] {
    let sameServer = Set(profiles.map(\.id)).union([profile.id])
    var kept = chosen.filter { !sameServer.contains($0) }
    if isDefault { kept.insert(profile.id, at: 0) }
    return Array(kept.prefix(maximumKept))
  }

  static func chosen(_ defaults: UserDefaults = .standard) -> [UUID] {
    (defaults.stringArray(forKey: storageKey) ?? []).compactMap(UUID.init(uuidString:))
  }

  static func isDefault(_ profile: WatchingProfile, _ defaults: UserDefaults = .standard) -> Bool {
    chosen(defaults).contains(profile.id)
  }

  static func set(
    _ profile: WatchingProfile, isDefault: Bool, among profiles: [WatchingProfile],
    _ defaults: UserDefaults = .standard
  ) {
    let ids = choosing(profile, isDefault: isDefault, among: profiles, chosen: chosen(defaults))
    defaults.set(ids.map(\.uuidString), forKey: storageKey)
  }
}
