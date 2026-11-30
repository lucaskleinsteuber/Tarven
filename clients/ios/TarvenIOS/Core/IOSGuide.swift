import Foundation

/// One page of the tour: a picture, a title and a few sentences.
struct IOSGuidePage: Identifiable, Equatable, Sendable {
  let id: String
  let symbol: String
  let title: String
  let text: String
}

/// The tour (owner, 30.11.2026): what Tarven does, in short pages, from Settings › About.
enum IOSGuide {
  static func pages(owner: Bool, downloads: Bool = true) -> [IOSGuidePage] {
    var pages = [
      IOSGuidePage(
        id: "home", symbol: "house.fill", title: "Home and Continue Watching",
        text:
          "Home shows what you were watching, what is new and what Tarven suggests. Continue Watching picks up where you stopped, on every device."
      ),
      IOSGuidePage(
        id: "library", symbol: "square.grid.2x2.fill", title: "Library, Collections and Wishes",
        text:
          "Browse movies and shows, filter and sort them. Collections keep series of films together, and Wishes let everyone ask for what is missing."
      ),
      IOSGuidePage(
        id: "playback", symbol: "play.rectangle.fill", title: "Playing",
        text:
          "Skip Intro jumps past openings. Subtitles and sound are in the player's menu, Night Sound keeps voices clear at night, and after two episodes nobody touched Tarven asks “Still watching?”."
      ),
      IOSGuidePage(
        id: "profiles", symbol: "person.2.fill", title: "Profiles, PINs and Screen Time",
        text:
          "Everyone gets a profile with their own progress, favorites and watchlist. A PIN keeps a profile private, and children's profiles can have a bedtime and a daily limit."
      ),
    ]
    if downloads {
      pages.append(
        IOSGuidePage(
          id: "downloads", symbol: "arrow.down.circle.fill", title: "Downloads",
          text:
            "Download a title to watch it without the server, on a train or a plane. Downloads stay on this device until you remove them."
        ))
    }
    pages.append(
      IOSGuidePage(
        id: "settings", symbol: "gearshape.fill", title: "Settings",
        text: "Every page in Settings says in one line what it is for."))
    if owner {
      pages.append(
        IOSGuidePage(
          id: "server", symbol: "server.rack", title: "Your Server",
          text:
            "As the owner you choose the Storage Locations Tarven reads, how it writes subtitles and finds intros, its Backups, and when it sleeps to save power."
        ))
    }
    return pages
  }
}
