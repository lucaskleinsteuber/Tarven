# Tarven for iPhone and iPad

`clients/ios` holds the iPhone and iPad client. It plays your library on iPhone and iPad with
touch controls, and is installed from source with Xcode like the Apple TV app; it is not in the
App Store. Version 2.1.0 adds downloads for watching without the server.

## How it is built

The app shares its behavior with the Apple TV app, which plays on a real TV every day. Its
connection, playback and library code is a copy of the Apple TV app's, not a link to it, and
its screens are its own:
`clients/ios` has its own Xcode project with no references into `clients/tvos` or
`clients/macos`, as `AGENTS.md` requires.

- **Connecting** works exactly like on the Apple TV: the first page names a server found with
  Bonjour ("Tarven found … in your network"), or the app takes an address, and shows the
  server's fingerprint to confirm. A server with `device-requests-v1` then lets the device ask
  (`Core/IOSDeviceRequests.swift`): the code shows large, the owner allows it on tarven.local or
  in another Tarven app, and the credential is stored and acknowledged; an expired request is
  replaced by a new one. *Enter a Code Instead*, and older servers, take the 8-digit code from
  *Settings › Profiles and Devices › Add a Device* in another Tarven app or the browser, or
  `tarven pair` on a server without a screen. The server's certificate is pinned to that
  fingerprint. A profile without language choices of its own starts with the household's
  languages (`household-languages-v1`), once.
- **Owners** see a notice over the library when a device waits to be let in (read every six
  seconds while the app is in front): its name, the code to compare, Deny and Allow, or Enter
  Code… when the restarted server no longer knows the code. The waiting devices are also listed
  in Settings › Profiles and Devices. Settings › Server shows what the server runs on, which
  speech and translation models suit it, and *Where AI Runs* (the server or a Mac or Linux PC
  with Tarven, which one, and the server's fallback after a day).
- **A new server** (`setup-code-v1`) is set up right in the app: the setup code from the server
  computer (`sudo tarven setup --browser`), the owner's name, the Server Password and a viewing
  PIN, as in a browser. *Move from Another Server* takes a whole server in instead, with the old
  server's move code and address or its moving file and passphrase, then where the storage
  locations are now (docs/server/SERVER_MOVE.md).
- **Profiles** open with their PIN; Home, Movies, TV Shows, Search, title pages, the Watchlist
  and people pages work like on the Apple TV.
  Forgot PIN? explains who can reset it (the owner on the server computer with the Server
  Password, everyone else through the owner); this screen never resets a PIN itself.
  **Start with this profile** under the PIN (or touch and hold a profile) opens that profile by
  itself on this device, at its PIN with **Choose Another Profile** beneath it; a server with a
  single profile starts with it anyway, and Switch Profile always shows every profile.
- **Reads the app makes by itself** (refreshing after a change elsewhere, polling scans, wishes
  and devices) carry `X-Tarven-Background: 1`, so they don't count as use and a server can still
  rest. Changes and pages the person opens always count.
- **Playback** runs through MobileVLCKit and a small relay on `127.0.0.1` that adds the
  sign-in to each request and streams the bytes through; nothing is stored unless you download
  the title (see below). Progress, sound
  tracks, subtitles (including subtitle files next to the video), scrub previews, Skip Intro,
  Up Next (also when the credits begin, with Watch Credits), Cinema Mode before a film and the
  sleep timer behave as on the Apple TV. A file's **chapters** appear as a menu and as marks on
  the timeline, and **scene notes** are listed, added at the current moment or as a range,
  edited, deleted with a swipe and shown at their moment, private to the profile.
  **Still watching?** waits after two episodes that started by themselves without anyone touching
  the player; the subtitle menu's **Earlier** and **Later** move a title's subtitles by half a
  second, kept on this device for that title. Search offers this profile's last five searches
  while its field is empty.
  Settings › Playback › Audio & Subtitles sets the default audio and subtitle languages (18 to
  choose from, until you choose tracks; a series keeps its own choice) and the subtitles' size (up
  to Extra Large), background, color, edge and position (Raised sits above text in the picture;
  all from the next title). Skip Back and Skip Forward have their own steps, **Show Time Left**
  (or a tap on the time right of the timeline) shows what is left, and **Night Sound at Set
  Hours** plays titles started in those hours with Sleep leveling while the setting stays.
  Settings has the Mac's pages with sentence-case names (General, Appearance, Home, Activity,
  Playback, Subtitles & intros, Downloads, Profile, About and, for the owner, Server, Storage
  locations, Library maintenance, AI subtitles, Backups, Move to a new server, Network & remote
  access, Power, Profiles and devices, Security, Server updates, Performance and Diagnostics).
  **Settings › Appearance** chooses Theme (Dark, Light or Auto), Accent color (six Nordic presets
  or a custom color), Corners (Square, Sharp, Medium or Round) and App icon (Cabin, Lit window or
  Pier via iOS alternate icons). **Settings › General** chooses the start screen, whether rows on
  Home show watched titles and the poster size (iPad); **Settings › Home** shows or hides Home's
  rows, sorts them by dragging their handle and sets after how many months untouched titles leave
  Continue watching; all per profile on this device. The lock screen and Control Center show the
  title with its poster, and play, pause, skip, seek and the next episode work from there.
- **Picture in Picture and AirPlay**: VLC can't hand its picture to either, so tapping one moves
  the title to Apple's player at the same position, over the server's live conversion
  (`adaptive-streaming-v1`), and back to VLC when it ends. That stream has the title's default
  sound and no subtitles. For AirPlay a second relay listens on the device's Wi-Fi address while
  it lasts, with its own secret, and answers only that ticket's HLS files; the original file and
  its subtitles never leave the device.
- **Collections**: Add to Collection… in a title's menu chooses your own collections or starts a
  new one; a collection's page edits it (cover, backdrop, description, order, seasons and single
  episodes) or deletes it. **Smart Lists** are made there too: movies or shows, genres, a decade
  or years, a minimum rating, when added, watched, favorites, the watchlist and words in the title,
  matching all rules or any.
- **Name and Picture** crops a chosen photo to a circle (drag and pinch) before it is uploaded.
- **Screens** are built for iPhone and iPad rather than taken from the TV: a tab bar with Home,
  Movies, TV shows, Search and Settings (People opens from Search, so the tab bar keeps five
  tabs on iPhone), iOS Dynamic Type roles in Schibsted Grotesk and JetBrains Mono, the PIN entered
  in a Mac-style field using the system number pad (or typed on an iPad keyboard, Return opens and
  Escape goes back), seasons as a menu with the episodes listed below, and settings as an iOS form.
  The player works by touch and stays dark in both themes; a hardware keyboard adds the arrow keys,
  Space and Escape. These keys are keyboard shortcuts (`IOSKeyCommand`), not `onKeyPress`, which
  only hears a key while something has the focus and on iPad nothing does on most screens.
  The app icon is the Nordic Cabin mark on flat slate (`TarvenAppIcon.icon`), with Lit window and
  Pier available as alternate icons in Settings › Appearance.
- **Settings** (rebuilt in 2.12.0) is one list of pages, each with a line that says what it is
  for; on an iPad the list is a sidebar like the Mac's, and the chosen page opens beside it with
  its own back navigation. For the owner and administrators *Server* comes first, then *You*
  (Name and Picture, Playback, Profile PIN, Watch History, Statistics with Wrapped, Family Wishes,
  Downloads), *This iPhone* (notifications and stored artwork, About) and *Connection* (the
  server's name and version, Wake-on-LAN and Disconnect). Every page starts with what it does,
  every option explains itself, and actions report progress, "Done" or the problem in their own
  row.
- **Server Administration** (from 2.9.0, rebuilt in 2.12.0) gives the owner and administrators
  what the Mac, the Linux app and the browser manage. *Library*: storage locations with Scan,
  Watch for Changes, Review Import and Remove on each row (swipe or touch and hold); adding one or
  more folders through a browser of the server's drives and folders (up, typed paths, "Use This
  Folder"), with Review Before Importing on by default, after which the review opens or the first
  scan starts; scans with what they found and their problems; Import Preview with selecting
  several items, Analyze Again and corrections; folders to sort; files to check, assigned to a
  movie or left out; left-out items; watching storage for changes and the scan schedule; Library
  Health (duplicates, titles whose drive is away for 7, 30 or 90 days, and titles without
  information matched on TMDB); and Reset Library, followed until it finishes. *Metadata*: TMDB,
  finding or refreshing information, Review Matches, OpenSubtitles, unused artwork and search.
  *Profiles and Devices*: profiles with name, picture, role, PIN, children's age limit, screen
  time and content access, Allow New Devices, codes for new devices or the code a device shows,
  and one page of signed-in devices with That Was Me, Sign Out and Block. *Security* (from
  2.11.0): Face ID or Touch ID instead of the Server Password, with the key in the Secure Enclave,
  and for the owner the security log, the block list and whether Face ID is required for
  administrators; requests from Linux or a browser to confirm an unlock appear at the top of the
  screen. *Server*: status, health in one line with details, restart, Performance, what the server
  does by itself (scrub previews, intros and credits, speech recognition, video conversion),
  maintenance (backups with check, encrypted backup through the share sheet and restore from a
  file; background jobs; diagnostics) and network and limits. *Power* adds *Right Now* for the
  owner: Sleep, Turn Off or Stop Now without waiting for the unused minutes. *Power* and
  *Server Updates* say why when this server can't use them. The network is shown but changed on the server computer,
  because a change can cut the iPhone off. Visibility follows the server: the owner sees
  everything, administrators the library and metadata, and storage needs the whole library.
  Changes that the server protects ask once for the Server Password (or Face ID), which unlocks
  management for ten minutes and is never stored; the app then asks the server for a one-time
  approval of exactly that change. *Edit…* on a title's page changes one title: its metadata, cast
  and crew, a poster and backdrop chosen from Photos and cropped, another video file of its
  storage location, its subtitles (downloaded, from OpenSubtitles, or written by the server from
  speech or synced to it, or translated into another language by the server) and its intro and
  credits times over a strip of pictures. A title's menu, the More menu on its page and the season
  picker have **Subtitles with AI** (Translate Subtitles… or Write Subtitles from Speech…) for
  owners and administrators, for a movie, an episode, a season or a whole series, as on the Mac;
  each title then waits its turn in Settings › AI Subtitles › **Tasks** with its progress, Pause
  All, Clear Finished and the owner's rules for new titles. Settings › AI Subtitles › Speech Recognition and
  **Translation** let the owner download the server's models, use an own model file, or use an
  own OpenAI-compatible service in the home network (such as Ollama or LM Studio on a Mac); the
  models always run on the server, never on the iPhone or iPad. The owner
  also finds *Move to a New Server* and, on a storage location, *Location Moved…*.
- **Wake Server**: when the saved server doesn't answer, *Wake Server* sends a Wake-on-LAN packet
  now and every ten seconds for two minutes and connects as soon as it answers. Settings › Server
  shows whether waking can work (how many network cards the server reported) and sends one packet
  on request. A server found with Bonjour is looked up to its IPv4 address so waking reaches it.

## Streaming quality

**Settings › Playback › Streaming Quality** (shown when the server offers adaptive streaming)
plays the server's live conversion instead of the original file: Automatic picks the best
quality the connection carries, "Up to 720p" and the like cap it. That helps on mobile data over
a VPN. The original stays the default; the stream goes through the same local relay.

## Downloads and watching offline

For a train ride or a holiday, keep titles on the iPhone or iPad and watch them without the
server and without a VPN.

1. At home, open a movie and choose **⋯ › Download**, or press and hold an episode and choose
   **Download**. On a series, **⋯ › Download Season N** loads every episode of that season.
2. The download keeps going while Tarven is in the background or the screen is locked. Titles
   load one after another, so a season never takes all of a profile's streams and the TV keeps
   playing meanwhile. **Settings › Downloads** shows the progress, the space used and the space
   left; a stopped download continues with **Try Again**.
3. Away from home, open Tarven. When the server doesn't answer, **Watch Downloads** opens the
   downloads in a small library: Continue Watching, movies, and series with their episodes.
   Each profile sees only its own downloads and opens with its PIN, which the device checks
   against a salted value it saved when the profile last opened at home.
4. Back at home, the progress watched offline goes to the server by itself when the profile
   opens. If the title was watched on another device meanwhile, the later position wins.

Good to know:

- A download is the original file, or, with Tarven Server 2.20 or newer, a smaller copy: set
  **Settings › Playback › Download Quality** (Ask Every Time, Original, 1080p, 720p, 480p).
  The server converts the smaller copy while it downloads, with stereo sound; it keeps going
  for a while in the background with the system's progress, and **Try Again** continues where
  it stopped. Either way it comes with the subtitle files next to it, its poster and its
  description. It plays with the normal player: sound tracks, subtitles, speed, Dialogue Boost,
  scrub previews, the sleep timer and Up Next for the next downloaded episode.
- Downloads live in Tarven's own storage on the device, are left out of iCloud backups and
  are never written next to your media or on the server. Swipe a download in Settings ›
  Downloads to remove it; deleting the app removes all of them. **Settings › Playback › Remove
  Watched Downloads** (off unless turned on) removes a download watched to the end when the
  player closes, once its progress has reached the server.
- One copy per title and device: a title another profile downloaded on the same device shows
  as already downloaded.
- Tarven keeps 1 GB free and refuses a download that would leave less.
- Disconnecting the device from its server removes that server's downloads too.

## Building and testing

```bash
zsh scripts/test/test-ios-logic.sh
```

Runs the logic tests on the Mac without a simulator. Like the build below, it first checks the
Swift formatting (`bash scripts/tools/check-swift-format.sh`, `--fix` formats).

```bash
zsh scripts/test/test-ios-layout.sh
```

Renders the main iPhone and iPad screens with synthetic fixtures in a headless iOS Simulator session
across compact iPhones, Landscape, 320 pt iPad Slide Over, iPad Pro and accessibility text sizes to
verify that nothing overflows or clips.

```bash
zsh scripts/build/build-ios.sh
```

Builds the app for the iOS Simulator in Release, with warnings as errors.

To look at the app without a server, build the Debug configuration and launch it with the
argument `--tarven-ui-testing` and the environment variable
`TARVEN_IOS_UI_SCENARIO=library`: it shows an invented library and a simulated player.

```bash
zsh scripts/tools/capture-showcase.sh --ios-only
```

Makes the README screenshots of iPhone and iPad from the invented showcase library in
simulators; `TARVEN_IOS_SHOWCASE_PAGE` (`movies`, `shows` or `detail`) chooses the page.

## Installing on your own iPhone

```bash
zsh scripts/build/build-ios.sh --device <identifier>
```

Builds the app signed for development and installs it on a paired iPhone or iPad, over the
cable or over Wi-Fi; `xcrun devicectl list devices` shows the identifier. The device needs
Developer Mode (Settings › Privacy & Security) and must have been paired with this Mac in Xcode
once. Reinstalling replaces only the app, so its server connection and settings stay. A free
development profile expires after seven days; install a new build before then.

The player works by touch: tap the picture to show or hide the controls, and drag along the
timeline (or tap a place on it) to jump there. The buttons at the top choose the speed, the
sound and subtitles (with Dialogue Boost and Volume Leveling) and the sleep timer in a short sheet. A hardware keyboard
adds the arrow keys, Space and Escape. Ending a timed or end-of-episode sleep timer closes the player (instead of only pausing), releases `isIdleTimerDisabled`, and optionally shows the 5-minute Good-Night screen when **Settings › Playback › Show Good Night When the Sleep Timer Ends** is enabled.

## Family Wishes

When the server supports `wishes-v1`, iPhone and iPad offer **Family Wishes** from Home and Settings (with a badge showing open wishes for administrators or newly fulfilled wishes for members), including server-proxied TMDB search, manual fallback, `"Me Too"` voting, `"Your wish is here"` / `"New wish"` local notifications (opt-in in Settings), and bounded poster caching. See [Family Wishes](../server/WISHES.md).

## Known limits

- Automated tests never play a real title; playback is checked by hand on real devices.
- Waking a sleeping server sends the packet straight to the server's last IPv4 addresses and to
  their /24 broadcast address; iOS may block the broadcast for apps without Apple's multicast
  permission, which needs a paid developer account. The direct packet reaches the server while the
  router still knows its address; otherwise wake it another way, such as from a Mac or the router.
- New-device notes and unlock requests appear only while the app is open; there are no push
  notifications. Face ID itself is checked on a real device; tests sign with a software key.
- Server administration is checked by logic tests, against an isolated test server and with
  simulator screenshots of invented data (the debug "admin" scenario); there are no iOS UI tests.
- The app is not published as a download; build it from source as above. Away from home it works
  through a VPN, see [Watching away from home](../server/REMOTE_ACCESS.md).
