import Foundation

// MARK: The household's languages ("household-languages-v1")

/// The audio and subtitles a new app starts with before it has a choice of its own.
struct TVHouseholdLanguages: Codable, Equatable, Sendable {
  /// Two letters such as "de"; nil keeps each title's original sound.
  let audio: String?
  /// Two letters, "off", or nil for automatic.
  let subtitles: String?

  /// Settings › Playback's defaults: this app has no "automatic" subtitles, so anything but a
  /// language it offers is "off", and a language it doesn't offer keeps the original sound.
  var playbackDefaults: (audio: String, subtitles: String) {
    let audio = audio.map { $0.lowercased() }.flatMap {
      TVPlaybackLanguage.choices.contains($0) ? $0 : nil
    }
    let subtitles = subtitles.map { $0.lowercased() }.flatMap {
      TVPlaybackLanguage.choices.contains($0) ? $0 : nil
    }
    return (audio ?? TVPlaybackLanguage.original, subtitles ?? TVPlaybackLanguage.off)
  }

  /// A profile on this device that never chose languages or tracks, and never took the
  /// household's languages, takes them; any choice of its own stays.
  static func shouldAdopt(_ preferences: TVPlaybackPreferences, alreadyAdopted: Bool) -> Bool {
    !alreadyAdopted && preferences.defaultAudioLanguage == TVPlaybackLanguage.original
      && preferences.defaultSubtitleLanguage == TVPlaybackLanguage.off
      && preferences.preferredAudioTrack == nil && preferences.preferredSubtitleTrack == nil
      && !preferences.subtitleTrackChosen
  }
}

extension TVPlaybackPreferencesStore {
  /// Whether this profile on this device still starts with the household's languages.
  func takesHouseholdLanguages(serverID: UUID, profileID: UUID) -> Bool {
    TVHouseholdLanguages.shouldAdopt(
      preferences(serverID: serverID, profileID: profileID),
      alreadyAdopted: householdLanguagesAdopted(serverID: serverID, profileID: profileID))
  }

  /// The household's languages as this profile's defaults, once; false when it keeps its own.
  @discardableResult
  func adoptHouseholdLanguages(
    _ languages: TVHouseholdLanguages, serverID: UUID, profileID: UUID
  ) -> Bool {
    guard takesHouseholdLanguages(serverID: serverID, profileID: profileID) else { return false }
    var value = preferences(serverID: serverID, profileID: profileID)
    let chosen = languages.playbackDefaults
    value.defaultAudioLanguage = chosen.audio
    value.defaultSubtitleLanguage = chosen.subtitles
    guard save(value, serverID: serverID, profileID: profileID) else { return false }
    markHouseholdLanguagesAdopted(serverID: serverID, profileID: profileID)
    return true
  }
}
