# Tarven for Mac

The Mac app watches, manages the library and, if you like, hosts the server on the Mac itself.
It needs macOS 26 or later.

## Which download?

Each release has one disk image per processor. Open the Apple menu › **About This Mac**:

| It says | Download |
| --- | --- |
| *Chip: Apple M1, M2, M3, M4 …* | `Tarven-<version>-macOS-arm64.dmg` (Apple silicon) |
| *Processor: … Intel …* | `Tarven-<version>-macOS-x64.dmg` (Intel) |

Each image carries only the server for its processor, so it is about half the size of one image
for both. The release also lists `…-macOS-universal.dmg`; that is the Apple silicon image under the
name that version 1.34 of the app asks for when it updates itself, not a separate build.

## Installing

Tarven is free and doesn't use Apple's paid developer program, so Apple hasn't checked it
(notarized it) and macOS asks once before the first start:

1. Open the disk image and drag **Tarven** onto **Applications**.
2. Open Tarven from Applications. macOS says it can't check the app; choose **Done**.
3. Open **System Settings › Privacy & Security**, scroll down to the message about Tarven, choose
   **Open Anyway** and confirm with your password or Touch ID. Tarven opens; from now on it starts
   normally, and updates install from the app without asking again.
4. Choose **Set Up This Mac** to keep the library on this Mac, or **Connect to an Existing Server**
   to watch from a server elsewhere at home. [Getting started](../GETTING_STARTED.md) walks through
   both.

[Distribution and updates](../release/FREE_DISTRIBUTION.md) explains how the download is signed.

## Building it yourself

To build the app from source with your own free Apple ID instead: [Build Tarven for Mac yourself](BUILD_MAC_APP.md) explains every step for people
who have never built an app. In short, with Xcode 26 and an Apple Development certificate:

```sh
git clone https://github.com/lucaskleinsteuber/Tarven.git
cd Tarven
zsh scripts/build/build-mac-app-yourself.sh
```

The developer's own builds use `TARVEN_MAC_ARCH=arm64 zsh scripts/build/build-macos-release.sh` (or
`x64`), signed for everyone (`TARVEN_DISTRIBUTION=free`, the default); [Building and verification](../develop/TRANSPORT_TESTING.md) lists every check.

## Who's watching?

Tick **Start with this profile** under a profile's PIN (or right-click a profile) and Tarven opens
it by itself on this Mac: it starts at that profile's PIN, with **Choose Another Profile** beneath
it. A server with a single profile starts with it anyway. After **Switch Profile** every profile is
shown. The choice is kept on this Mac only, one profile per server.

## Hosting on the Mac

With **Set Up This Mac** the server runs in a separate helper, *Tarven Server Host*, so the
Apple TV and other devices can keep watching while the Tarven window is closed. *Quit When the
Window Closes* (Settings › General) decides only whether the app itself quits. *Let the Server Rest
When Unused* stops the server after a while without anyone watching; opening any Tarven app starts
it again.

*Settings › Server* holds network access (*Allow HTTPS access from LAN / private VPN*), Bonjour,
devices and backups, scrub previews, Server Health (with *Performance*: response times per
endpoint and slow database queries, measured by the server) and the server's own updates.

*Settings › Power › Right Now* (owner) turns the server off at once: Sleep, Turn Off or Stop Now,
without waiting for the unused minutes.

*Settings › Profiles and devices › Security* sets up Touch ID for server management (the key
stays in the Mac's Secure Enclave) and shows the owner the security log, signed-in devices with
That Was Me and Block, the block list and the Face ID requirement for administrators. While
Tarven runs, a banner and a notification report a new device and requests from Linux or a
browser to confirm an unlock with Touch ID.

## Settings at a glance

| Section | What it holds |
| --- | --- |
| General | Start screen, poster size, watched titles in rows, Reduce Motion, **Customize Home** (which rows Home shows and in which order, and after how many months untouched titles leave Continue Watching), window and rest behavior |
| Appearance | Theme (Dark, Light or Auto, which follows the Mac), accent colour (six colours or your own), corners (Square, Sharp, Medium, Round) and the app icon in the Dock (Cabin, Lit window, Pier); kept on this Mac |
| Sidebar | Which pages appear in the sidebar and in which order |
| Activity | Your watch history and statistics, and Wrapped: the year, or last month from the 2nd, as slides over the whole window (← → Space Esc) |
| Playback | Audio and subtitles (18 default languages; subtitle size up to Extra Large, background, White or Yellow text, Outline, Drop Shadow or no edge, and Raised above text in the picture), separate Skip Back and Skip Forward steps, Show Time Left (clicking the time right of the timeline switches it too), Open Player in Full Screen, Night Sound at Set Hours (a title started in those hours plays with Sleep leveling; the setting stays), Automatic Resume, Streaming Quality, Download Quality, Intros (with Land Before the Intro Ends, Skip Automatically After and Soft Skip in Subtitles & Intros), Next Episode at Credits, Cinema Mode, Dialogue Boost, Volume Leveling, a good-night screen when the sleep timer ends |
| Storage locations | One page: the folders with Scan and a menu (Watch for Changes, Files Moved… with the server's folder browser, Remove…), Add Folder…, the scans and, only when needed, Needs a Look; Library Health with File Problems and Drives is in Library Maintenance (see [Organizing your media](../MEDIA_LIBRARY.md#keeping-an-eye-on-files-and-drives)) |
| AI subtitles | The task list (title by title with progress, who works on it and what was left out), rules for new titles, Where AI Runs, the speech and translation models and This Computer |
| Metadata | TMDB token, Review Matches, OpenSubtitles key (subtitles from speech are in Edit Metadata) |
| Profiles and devices | Profiles, PINs, age limits, [Screen Time](../server/SCREEN_TIME.md) for children's profiles (Edit Profile), devices, the security log, **Create Code** for a new device, the browser address |
| Server | Network, backups, scrub previews, Video Conversion, File Watch, Performance, [Move to a New Server](../server/SERVER_MOVE.md), Server Health (only on the host) |
| Power | For the owner: when a server on a Mac runs (with the app open or in the background, keeping the Mac awake), what the server does when nobody uses Tarven (see below), the Wake-on-LAN Check and Right Now (Sleep, Turn Off or Stop Now) |
| Updates | App and server updates, Beta updates |
| About | Version, what changed, source code, license texts, privacy policy |

**Power** depends on where the server runs. A Linux server installed from the package can keep
running, stop only Tarven Server, put its computer to sleep or shut it down after the unused
minutes, also right after a player's sleep timer, outside optional awake hours, and wake when a
device connects to it. A server that Tarven hosts on a Mac or Linux PC can only keep running or
stop after the unused minutes: a desktop or laptop is woken by its owner, not over the network.
It then stays stopped until Tarven is opened on that computer again, and the Mac may sleep; Apple
TV, iPhone, iPad, the browser and other computers show "Start Tarven on Your Mac" instead of
trying Wake-on-LAN.

**Streaming Quality** (with a server that offers it) chooses between the original file and the
server's live conversion: Automatic picks the best quality the connection carries, "Up to 720p"
and the like cap it. That helps away from home over a VPN; the original stays the default. The
converted stream is played through the same local relay and is never stored.

**Still watching?** After two episodes that started by themselves without anyone touching the
player, the next one waits: **Continue Watching** goes on, **Stop** closes the player, so someone
who fell asleep keeps their place and the server can rest. In the subtitle menu, **Earlier** and
**Later** move a title's subtitles by half a second (up to 30 seconds), kept on this Mac for that
title; **Reset Timing** puts them back.

The search field sits at the top of the sidebar (⌘F) and searches the whole library: titles the Mac
already knows appear with the first key press, then the server's results with episodes, one page at
a time. It shows this profile's last five searches on this Mac while its field is empty and
selected. Wishes and People keep their own search.

## Downloads and the offline mode

On a movie or episode, choose **Download** to keep a copy on this Mac. It is the original file,
streamed through the usual secure connection and kept in the app's own data folder; its size is
shown and **Remove Download** deletes it. Downloads belong to the profile that made them.
**Download Season** in a series' season menu loads all its episodes, one after another; the
Downloads page shows the ones still waiting. **Settings › Playback › Remove Watched Downloads**
(off unless you turn it on) removes a download you watched to the end when the player closes;
what you watched offline reaches the server first.

With Tarven Server 2.20 or newer a download can be a smaller copy instead (1080p, 720p or 480p,
with its size and how long the server needs): **Settings › Playback › Download Quality** asks
every time or always uses one. The server converts the copy while it downloads and stores
nothing; its conversion waits while someone watches.

When the server is out of reach, for example on a train, Tarven offers **Watch Downloads Offline**.
It shows your downloads with Continue Watching, movies and series. Your profile opens with its PIN,
and the progress you make is sent to the server the next time it answers.

## Subtitles from speech

For a title without fitting subtitles, Tarven can write them from what is said. With a server
from 2.11.0 that has whisper.cpp and a speech model (Settings › AI Subtitles › **Speech Recognition**,
where the owner downloads Base, Small or Medium once), the **server** listens in the background:
Create Subtitles from Speech and Sync to Speech then start a job on the server, the editor shows
its progress and Stop, and the Mac can be closed meanwhile. Without it, the Mac listens itself
as described below.

1. Open the movie or episode, choose **Edit Metadata** and scroll to **Subtitles**.
2. Choose **Create Subtitles from Speech…**, pick the sound track and the language spoken in it
   (Tarven suggests both), then **Create Subtitles**.
3. The Mac listens to the track and shows how far it got. A two-hour film usually takes a few
   minutes, mostly for reading the sound from the server. You can close the editor meanwhile.
4. The finished subtitles are saved on the server as "German · From Speech" (or the language you
   chose) and appear in the subtitle menu on every device. Doing it again replaces them;
   **Remove** deletes them.

### Syncing subtitles that are off

Subtitles that appear too early or too late, from OpenSubtitles, beside the video or inside it,
can be moved to fit the speech. In the same place, choose **Create or Sync Subtitles from
Speech…**, pick the subtitles under **Subtitles** and choose **Sync to Speech**. The Mac listens to
the sound track and compares when people speak with when the subtitles show:

- It finds an offset of up to ten minutes, earlier or later, to a few hundredths of a second.
- It also corrects subtitles made for another frame rate (23.976, 24 or 25 frames per second),
  which drift further off as the film goes on.
- For subtitles made for another cut of the film, for example with a scene more or less, it
  moves each part on its own.
- It saves the result as a copy, such as "German · Synced", and keeps the original. It says
  what it changed, for example "Moved 2.4 s later. Fits 88 % of the speech (was 31 %)".
- Subtitles that already fit stay as they are, and subtitles that fit at no offset (another
  film, or the wrong spoken language chosen) are refused without saving anything.

The sound track is listened to once per title while Tarven is open, so syncing a second set of
subtitles is quick.

The recognition is macOS's own speech recognition and runs on this Mac only: the sound goes from
your server to your Mac and nowhere else, and is never stored. The first time for a language,
macOS loads its speech model from Apple once. It needs macOS 26 on a Mac that supports it, a
server 2.1.0 or newer (2.2.0 for syncing), and an administrator profile. Clear dialogue works best; songs, heavy
accents and people talking over each other come out less well.


### Translated subtitles

A server that can translate (Settings › AI Subtitles › **Translation**) turns a title's subtitles into
another language: in **Edit Metadata › Subtitles**, under **Translate Subtitles**, pick the
subtitles and the language, then **Translate**. The server works in the background with a small
Qwen model and llama.cpp, the same on the Mac, on Linux and in Docker, pauses while anyone
watches, and saves the result as "German · Translated" beside the original, with the original's
times. The owner downloads the model once (Qwen 3.5 Small, Standard or Large) and can remove it
any time.

**Own models and services.** Instead of Tarven's models the owner can give the address of their
own model file (a GGUF for translation, a whisper.cpp model for speech), or use their own
OpenAI-compatible service such as Ollama or LM Studio on a Mac, with its address, model name and
an optional key. Own services must be in the home network (this computer, another one at home,
or one reached through Tailscale); the server refuses any other address, and the key stays on
the server. Speech Recognition also offers **Large Turbo**, nearly as accurate as the largest
whisper model at the speed of Small.
## AI subtitles for a season or a series

With a server that has `ai-tasks-v1`, right-click a movie, a season or a series and choose
**Subtitles with AI › Translate Subtitles…** or **Write Subtitles from Speech…**. Choose the
languages (for a translation the title's own subtitles in that language are used, full ones first,
English when you choose Any Language) and whether titles that have subtitles in the language
already are done again. Each title then waits its turn in **Settings › AI Subtitles**: a progress
bar for the one being worked on, who does the work (this server or a Mac with This Computer on),
Stop, and why a title was left out. **Pause All** holds every task until **Resume**, the list
survives a restart of the server, and translations can be **Fast** or **Accurate** (fewer subtitles
at a time with the ones before them as context, about half as fast). **For New Titles** holds up to ten rules, such as "translate
English subtitles into German for new episodes", which the server applies to every title that
arrives after the rule.

## People

With a server that has `people-v1`, People in the sidebar lists the people the library's title
pages show (each title's first 50 actors and its key crew), those in the most titles first; ⌘F searches them. A person's page, from People or from
Cast & Crew, shows their titles in the library at once and adds, when TMDB is on, their life
dates, biography and a Known For row of titles the library doesn't have, each with Wish or Me Too.

## Motion

Motion follows one set of curves (`TarvenMotion` in `Views/TarvenDesign.swift`): `press` for
buttons and cards, `quick` for hover, `standard` for content that changes in place, `page` for
pages and full-window layers. Reduce Motion turns each into a short fade.

## Skip Intro and credits

With a server from 2.8.0, the player offers **Skip Intro** while an episode's intro plays
(Return or S skips too). Settings › Playback › **Intros** chooses Don't Offer, Show Skip Intro or
Skip Automatically (once per episode, and not when you move into the intro yourself). When the
credits begin, Up Next appears with its countdown; **Play Now** (or Return) starts the next
episode at once, **Watch Credits** plays them to the end, and
then the next episode starts as usual. **Offer Next Episode When Credits Begin** turned off keeps
Up Next to the last seconds. The server settings show how far detection is, with a progress bar,
the episode it is on and each series' results. The server finds the times
([Organizing your media](../MEDIA_LIBRARY.md#intros-and-credits)); without a time no button
appears. Edit Metadata › Intro and Credits corrects an episode's times: **Edit Intro…** and
**Edit Credits…** open the episode's picture over a film strip; drag the yellow handles to where
the part begins (and, for the intro, ends), check it with **Play Selection** (Space; Mute plays
it silently) and save. **No Intro** or **No Credits** records that an episode has none. Times
can also be typed. A correction is never replaced by detection.

## Cinema mode

Settings › Playback › **Cinema Mode** turns a film into a night at the cinema. When a film starts
from the beginning, the Mac first shows one of Tarven's made-up ads (nothing is for sale), then
trailers of films in your library you haven't watched yet (never one of the film itself), and then
the curtain: the film starts behind it, and the curtain opens once its picture moves, waiting at
most ten seconds.
**Ads** and the number of **Trailers** (none to three) can be chosen there. **Skip** (→) jumps
to the next part, **Start Film** (Return) straight to the film, and Esc closes the player.

A film picked up in the middle, an episode and a download start without a
pre-show. It needs server 2.3.0 or newer; the trailers come from the trailer files in your film
folders (see [Organizing your media](../MEDIA_LIBRARY.md)).

## Updates

The app checks GitHub releases at launch and once a day while running (*Settings › Updates*).
Automatic updates require Tarven to be installed at `/Applications/Tarven.app` (not run from a
disk image, Downloads, or another folder). It downloads the disk image for its own processor, checks
it against the release's signed checksums and Apple's code signature, replaces only the app and
starts it again; the library, profiles and settings stay. If this Mac hosts your server, the server
stops briefly while the update installs.

**Beta updates** (off by default) also offers test versions a few days before everyone else gets
them. A Mac that used Tarven before 30.11.2026, when every Mac version was a beta, keeps it on.

## Removing Tarven

If this Mac hosts your library, first open *Settings › Power* in Tarven and switch background
hosting to **Only while Tarven is running** so the background server stops and its login item is
removed. Then quit Tarven and move it from Applications to the Trash. Your media is never touched.

The server database and settings stay in `~/Library/Application Support/Tarven Server`, server
logs in `~/Library/Logs/Tarven Server`, and app preferences in your Library container folders
(`~/Library/Containers/org.tarven.mac` and the host App Group folder under
`~/Library/Group Containers/`), so a reinstall picks up where you left off. Delete those folders as
well if you want a completely clean removal.
