# Tarven for Apple TV

A native tvOS 26 client for a Tarven server on your local network, designed
like the Tarven Mac app. Version 2.0.0 includes (installation for everyone: [docs/apps/APPLE_TV.md](../../docs/apps/APPLE_TV.md)):

- Home with a hero, Continue Watching that resumes directly, genre shelves,
  Favorites, Collections and Recently Added
- Movies, TV Shows and Search with filters and sorting
- Details with a season bar, episodes, trailers, extras, cast and crew and full
  information, plus favorite, watched and Start Over actions
- Fullscreen playback with saved progress, audio and subtitle selection,
  playback speed, a sleep timer that also lets a server in sleep mode go to sleep,
  automatic next episodes and left/right skipping while the controls are hidden
- Audio and subtitle choices remembered for each series, Dialogue Boost and Volume
  Leveling for clearer dialogue and calmer loud scenes, and the time the title ends
- Scrubbing on the timeline with preview frames, prepared in memory only while
  a title plays; resuming starts directly at the saved position, and an Up Next
  card counts down to the next episode
- Profiles in the Mac style with photos or colored avatars, and a Mac-style
  PIN field using the system tvOS number input that never hints at how long a
  PIN is
- Pairing with the 8-digit code that the Mac or Linux app creates (Create Code)
  or `tarven pair` on a Linux server
- Settings › About with the license texts of Tarven and TVVLCKit and the privacy
  policy
- A clear "The Server Is Off" screen when the saved server does not answer: turn
  it on or open Tarven on a Mac, and the Apple TV connects again by itself. The
  Apple TV also tries to wake the server with a Wake-on-LAN packet sent straight
  to its last address
- Artwork kept on the Apple TV for each profile, so posters appear at once
  after the app restarts

Open `TarvenTV.xcodeproj` and select the **TarvenTV** scheme. The TV client has
its own project, bundle identifier and version; it does not share an application
library with the Mac client. Owners and administrators can manage the server from the Apple TV
too; protected changes are confirmed on another device or with the Server Password.

From the repository root:

```sh
scripts/build/prepare-tvvlckit.sh
scripts/build/build-tvos.sh --unsigned
scripts/test/test-tvos-logic.sh
scripts/test/test-tvos-ui.sh
```

For a device-signed build, omit `--unsigned`. If Xcode needs to fetch a matching
development profile, add `--allow-provisioning-updates`; an existing configured
Apple development account and the device's pairing are required. To select an
already paired Apple TV, add `--device <identifier>`. Together with provisioning
updates, this allows Xcode to register that selected device for development.
The build script builds for **Apple TV devices**, never a simulator, and does not install
or launch the application. `TARVEN_TV_BUILD_ROOT` can select an external output
directory. Generated files otherwise use `scripts/tools/workspace-paths.sh` defaults.

The TV Home Screen icon and top shelf use the Nordic Cabin mark on flat slate
in a native TV asset catalog (`scripts/build/make-tv-brand-images.swift`), and
the app follows the TV's light or dark appearance while keeping the player dark.
No Mac source files are linked into the app.

TVVLCKit 3.7.3 comes from the [official VideoLAN production archive](https://download.videolan.org/cocoapods/prod/TVVLCKit-3.7.3-319ed2c0-79128878.tar.xz)
and is verified against the SHA-256 pinned in the preparation script. The cache
stays external; ignored `Dependencies` symlinks make the project portable.
`TVVLCKIT_ROOT` can override that dependency directory. The vendor license is
included in the app's resources.

The **TarvenTVLogicTests** scheme runs platform-neutral TV logic directly
on the Mac without an app host or TVVLCKit. The **TarvenTVUITests** scheme uses
`XCUIRemote` in a dedicated tvOS 26.0 Apple TV simulator for real focus and
navigation checks, geometry assertions and attached screenshots. Install that
runtime in Xcode Components before running `scripts/test/test-tvos-ui.sh`; the script
creates and removes only its own simulator and leaves results outside Git.

UI tests use the same app views and playback controller, with Debug-only
synthetic profiles, catalog responses and a simulated engine/relay. They never
read personal credentials, contact a real server, or start the video engine.
The fixture entry point is absent from Release builds. Actual remote navigation
and video playback still receive separate user acceptance on a physical Apple
TV; no automated codec, stream or playback gate runs.

The separate **TarvenTVDeviceCheck** scheme and `scripts/test/test-tvos-device.sh`
exist only for the explicitly approved, five-minute check of one episode on a
paired Apple TV. It requires opt-in environment variables, never runs with the
simulator tests and removes its test runner afterwards.
