# Tarven documentation

Start with [Getting started](GETTING_STARTED.md) if Tarven is new to you. Every guide below is
written to be followed step by step; the technical pages at the end are for people who build
Tarven from source or write their own client.

## Using Tarven

| Guide | What it answers |
| --- | --- |
| [Tarven used to be Aurelia](release/RENAMED.md) | What changes on each device after the rename, and what stays |
| [Getting started](GETTING_STARTED.md) | Which computer keeps the library, setting it up, adding media, connecting every device |
| [Organizing your media](MEDIA_LIBRARY.md) | How to name folders and files, extras and trailers, subtitles, TMDB and OpenSubtitles keys, collections |
| [Watching away from home](server/REMOTE_ACCESS.md) | Using Tarven outside the home network with Tailscale or a WireGuard VPN (FRITZ!Box and others) |
| [Family Wishes](server/WISHES.md) | Requesting movies and series not yet in the library, "Me Too" support and admin fulfillment |
| [Troubleshooting](TROUBLESHOOTING.md) | Common problems and questions, from "the app finds no server" to stuttering playback |
| [Privacy policy](PRIVACY.md) | What Tarven stores, where, and what it never sends anywhere |

## The apps

| Guide | What it answers |
| --- | --- |
| [Tarven for Mac](apps/MAC_APP.md) | Which download (Apple silicon or Intel), installing, hosting on the Mac, downloads and the offline mode, updates |
| [Build Tarven for Mac yourself](apps/BUILD_MAC_APP.md) | Step by step with a free Apple ID, for Macs the published download doesn't start on |
| [Tarven for Linux](apps/LINUX_APP.md) | The desktop app: deb, rpm, Arch and Flatpak packages for x64 and arm64, hosting on a PC, updates |
| [Tarven for Apple TV](apps/APPLE_TV.md) | Building and installing the tvOS app with Xcode, pairing, using the remote |
| [Tarven for iPhone and iPad](apps/IOS_APP.md) | Building and installing the iOS app with Xcode, what it does |
| [Tarven in a web browser](apps/WEB_APP.md) | Signing in at the server's address, what plays in a browser and its limits |

## Running the server

| Guide | What it answers |
| --- | --- |
| [Tarven Server on Linux](server/LINUX_SERVER.md) | One-line install on Ubuntu or Debian, the `tarven` command, updates, power saving, media drives |
| [Tarven Server with Docker](server/DOCKER.md) | Running the server on a NAS or any Docker host |
| [Moving to a new server](server/SERVER_MOVE.md) | Moving accounts, library, settings and paired devices to another computer without copying media |
| [Backups and recovery](server/DATABASE_RECOVERY.md) | The daily database backup and how to restore it |
| [Security model](server/SECURITY_MODEL.md) | Profiles, roles, PINs, pairing and what administrators can and cannot see |
| [Screen time](server/SCREEN_TIME.md) | Bedtime, a daily limit and "one more episode" for children's profiles |
| [Audio processing](develop/AUDIO_PROCESSING.md) | Dialogue Boost and Volume Leveling: what they do and their limits |

## Building and contributing

| Guide | What it answers |
| --- | --- |
| [Building and verification](develop/TRANSPORT_TESTING.md) | Building from source and running the checks |
| [Distribution and updates](release/FREE_DISTRIBUTION.md) | Signing without the paid Apple program, Gatekeeper, how updates keep data |
| [Update signing](release/LINUX_UPDATE_SIGNING.md) | Why Mac, Linux Desktop and Linux Server updates carry the owner's minisign signature |
| [Client protocol](develop/CLIENT_PROTOCOL.md) and [compatibility](develop/CLIENT_COMPATIBILITY.md) | How the apps talk to the server, capabilities and versions |
| [Linux app parity](apps/LINUX_APP_PARITY.md) | Which Mac features the Linux app has and how each is verified |
| [System callbacks](develop/SYSTEM_CALLBACKS.md) | Threading rules for Apple framework callbacks in the Mac app |
| [Update test](release/UPDATE_TEST.md) | How the real update path of the Mac and Linux apps was tested |
| [Website](develop/WEBSITE.md) | The download page: what it may contain and how it is hosted |
| [Contributing](../CONTRIBUTING.md) | How to report bugs, suggest features and send changes |

A plain list of every page with a one-line summary, meant for AI assistants and search tools,
is in [`llms.txt`](../llms.txt).
