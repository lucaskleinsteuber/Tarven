import Foundation

/// "Start with This Profile", as on the Mac: the profile this iPhone or iPad opens by itself when
/// Tarven starts, so "Who's watching?" goes straight to its PIN. Kept on this device only, one per
/// server (a profile's ID belongs to one server). A server with a single profile starts with it
/// without being asked. "Profiles" and Switch Profile always show every profile.
enum IOSDefaultProfile {
  static let storageKey = "TarvenDefaultProfiles"
  /// Profiles of servers this device no longer uses drop out once the list is longer than this.
  static let maximumKept = 16

  static func canStart(_ profile: IOSWatchingProfile) -> Bool {
    !profile.needsPinSetup && profile.closedUntil == nil
  }

  /// The profile to open when the picker first appears: the chosen one, else the only one.
  static func starting(in profiles: [IOSWatchingProfile], chosen: [UUID]) -> IOSWatchingProfile? {
    if let profile = profiles.first(where: { chosen.contains($0.id) }) {
      return canStart(profile) ? profile : nil
    }
    return profiles.count == 1 && canStart(profiles[0]) ? profiles[0] : nil
  }

  /// The new list after turning "Start with This Profile" on or off for one profile.
  static func choosing(
    _ profile: IOSWatchingProfile, isDefault: Bool, among profiles: [IOSWatchingProfile],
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

  static func set(
    _ profile: IOSWatchingProfile, isDefault: Bool, among profiles: [IOSWatchingProfile],
    _ defaults: UserDefaults = .standard
  ) {
    let ids = choosing(profile, isDefault: isDefault, among: profiles, chosen: chosen(defaults))
    defaults.set(ids.map(\.uuidString), forKey: storageKey)
  }
}
