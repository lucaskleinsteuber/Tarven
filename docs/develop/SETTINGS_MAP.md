# Settings on Every Client

The owner's rule (30.11.2026, simplified to 13 pages on 13.12.2026): settings are the same on the
Mac, Linux, iPhone and iPad and in the browser wherever they make sense. The Apple TV keeps only
what the remote needs (01.12.2026). The Mac app is the reference: its 13 pages, their names, their
order and their one-line summaries. A new setting is added on every client in this table, or the
table says why one leaves it out.

Two rules hold on every client:

- **Nothing hides behind a disclosure.** No "Advanced" section, no folded group; every option of a
  page is visible on it (owner, 30.11.2026).
- **Lists are sorted by dragging a handle** of two lines (`=`), never with up and down arrow
  buttons (owner, 30.11.2026). The keyboard and VoiceOver can still move a row (arrow keys on the
  focused handle in the browser, Alt+Up and Alt+Down on Linux, Move Up and Move Down actions on
  the Mac, the system's reordering on iPhone and iPad).

## Pages

✓ shows the page in the 13-page layout; a note says what differs or follows in its own round.

### This device & me

| Page | Mac | Linux | Browser | iPhone & iPad | Apple TV |
|---|---|---|---|---|---|
| General | ✓ (start screen, appearance, window & system, rest rules) | follows in its own round | follows in its own round | follows in its own round (alerts & stored artwork; Appearance is a page after General with theme, accent color, corners and alternate app icons) | Appearance (theme, accent colour and corners; no app icon) |
| Home & sidebar | ✓ (Home rows & sidebar order) | follows in its own round | follows in its own round | follows in its own round (Home rows; tab bar has no order) | — (follows the profile) |
| Playback | ✓ (playback, cinema, controls, personal audio & subtitles, skipping intros & credits) | follows in its own round | follows in its own round | follows in its own round | ✓ (Playback + Subtitles & intros) |
| Downloads | ✓ | follows in its own round | — (no offline titles) | follows in its own round | — |
| Profile | ✓ (name, picture, PIN, watch history & statistics) | follows in its own round | follows in its own round | follows in its own round | Switch profile + History/Statistics in Profile tab |
| Updates & about | ✓ (Mac updates, version info, tour, legal notes) | follows in its own round | follows in its own round (server version & about) | follows in its own round (About only; built from source) | About |

### Server

| Page | Mac | Linux | Browser | iPhone & iPad | Apple TV |
|---|---|---|---|---|---|
| Needs attention | ✓ (live sidebar badge; new titles, pending review files, unmatched trailers/metadata, duplicates, offline titles, file problems, failed scans/backups) | follows in its own round | follows in its own round | follows in its own round | — |
| Library | ✓ (storage locations, plain-language scans, movie & TV info, automatic checks, scrub previews, file watch, inline duplicates, offline titles, excluded items, file problems & drives) | follows in its own round | follows in its own round | follows in its own round | — |
| Subtitles & AI | ✓ (OpenSubtitles, server intro & credits detection, AI subtitle tasks, where AI runs, speech & translation models, AI Helper) | follows in its own round | follows in its own round (no AI Helper) | follows in its own round (no AI Helper) | — |
| People & security | ✓ (profiles, paired devices, sign-in & streaming limits, security log & Touch ID) | follows in its own round | follows in its own round | follows in its own round | — |
| Server | ✓ (status, health, essentials, live video conversion, server updates, performance, diagnostics, server connection, reset library) | follows in its own round | follows in its own round (no connection switcher) | follows in its own round | Disconnect only |
| Network & power | ✓ (home network access, addresses, hosting mode, sleep & power actions) | follows in its own round | follows in its own round (no Linux network trial yet) | follows in its own round (addresses, certificate & power) | — |
| Backups & moving | ✓ (backup status & Back up now, what is backed up, immediate-save schedule & retention, verify & restore saved backups, numbered encrypted backup & restore cards, move to a new server) | follows in its own round | follows in its own round | follows in its own round | — |

The server's pages show only for those whose requests the server accepts there: **Needs attention**,
**Library** and **People & security** (for managing their own passkey/Touch ID) for administrators,
**Subtitles & AI** for administrators when the server supports AI tasks (`ai-tasks-v1`), **Server**
for every signed-in profile (showing only Connection for non-owners, and status, updates,
performance, diagnostics and Reset library for the owner), and **Network & power** and **Backups &
moving** for the owner.

## Subtitles & AI

| Section | Mac | Linux | Browser | iPhone & iPad |
|---|---|---|---|---|
| Subtitle downloads (OpenSubtitles) | ✓ | ✓ | ✓ | ✓ |
| Intro & credits detection | ✓ | ✓ | ✓ | ✓ |
| Tasks (queue, Pause All, Clear Finished, rules for new titles) | ✓ | ✓ | ✓ | ✓ |
| Where AI Runs | ✓ | ✓ | ✓ | ✓ |
| Speech Recognition, own model file, own service | ✓ | ✓ | ✓ | ✓ |
| Translation, own model file, own service | ✓ | ✓ | ✓ | ✓ |
| This computer as AI Helper | ✓ | ✓ | — | — |

Tasks are started from a title's menu ("Subtitles with AI": Translate Subtitles… or Write Subtitles
from Speech…, for a movie, an episode, a whole series or one season) by owners and administrators on
every client but the Apple TV. On iPhone and iPad the Subtitles & AI page is the owner's, like the
server's other pages there, so an administrator who isn't the owner starts tasks but follows them on
another client.

## Known gaps

These are the places where a client still lacks a setting or layout update that makes sense there;
close them before adding new settings to the others:

- Linux, Browser and iPhone & iPad: still use the earlier 24-page settings layout; reorganizing
  them into the 13-page layout with **Needs attention**, inline **Library** health, plain-language
  scan summaries and redesigned **Backups & moving** follows in separate client rounds.
- Browser and iPhone & iPad: the network trial of a Linux server (name, port, home network access,
  `tarven.local`) under Network & power.
