# Settings on Every Client

The owner's rule (30.11.2026): settings are the same on the Mac, Linux, iPhone and iPad and in the
browser wherever they make sense. The Apple TV keeps only what the remote needs (01.12.2026). The
Mac app is the reference: its pages, their names, their order and their one-line summaries. A new
setting is added on every client in this table, or the table says why one leaves it out.

Two rules hold on every client:

- **Nothing hides behind a disclosure.** No "Advanced" section, no folded group; every option of a
  page is visible on it (owner, 30.11.2026).
- **Lists are sorted by dragging a handle** of two lines (`=`), never with up and down arrow
  buttons (owner, 30.11.2026). The keyboard and VoiceOver can still move a row (arrow keys on the
  focused handle in the browser, Alt+Up and Alt+Down on Linux, Move Up and Move Down actions on
  the Mac, the system's reordering on iPhone and iPad).

## Pages

✓ shows the page; a note says what differs.

| Page | Mac | Linux | Browser | iPhone & iPad | Apple TV |
|---|---|---|---|---|---|
| General | ✓ | ✓ | ✓ | ✓ (with alerts and stored artwork) | — |
| Appearance | ✓ (theme, accent colour, corners, app icon; DESIGN.md) | follows with its Nordic redesign | follows with its Nordic redesign | follows with its Nordic redesign | — (always dark) |
| Home | ✓ | ✓ | ✓ | ✓ | — (follows the profile) |
| Sidebar | ✓ | ✓ | ✓ | — (the tab bar has no order) | — |
| Activity | ✓ | ✓ | ✓ | ✓ | Watch History and Statistics in the Profile tab |
| Playback | ✓ | ✓ | ✓ | ✓ | ✓ |
| Subtitles & Intros | ✓ | ✓ | ✓ | ✓ | ✓ |
| Downloads | ✓ | ✓ | — (no offline titles) | ✓ | — |
| Profile | ✓ | ✓ | ✓ | ✓ | Switch Profile only |
| Updates | ✓ | ✓ | ✓ (the server's version) | — (built from source) | — |
| About | ✓ | ✓ | ✓ | ✓ | ✓ |
| Server | ✓ | ✓ | ✓ | ✓ | — |
| Storage Locations | ✓ | ✓ | ✓ | ✓ | — |
| Library Maintenance | ✓ | ✓ | ✓ | ✓ | — |
| AI Subtitles | ✓ | ✓ | ✓ | ✓ | — |
| Backups | ✓ | ✓ | ✓ | ✓ | — |
| Move to a New Server | ✓ | ✓ | ✓ | ✓ | — |
| Network & Remote Access | ✓ | ✓ | ✓ (no Linux network trial yet) | ✓ (addresses and certificate) | — |
| Power | ✓ | ✓ | ✓ | ✓ | — |
| Profiles and Devices | ✓ | ✓ | ✓ | ✓ | — |
| Security | ✓ | ✓ | ✓ | ✓ | — |
| Server Updates | ✓ | ✓ | ✓ (and a notice in the sidebar) | ✓ | — |
| Performance | ✓ | ✓ | ✓ | ✓ | — |
| Diagnostics | ✓ | ✓ | ✓ | ✓ | — |
| Connection | in Server | in Server | — (the browser is the server's page) | ✓ | Disconnect |

The server's pages show only for those whose requests the server accepts there: Storage Locations,
Library Maintenance and Profiles and Devices for administrators (and Security on iPhone & iPad for
administrators to manage their own Face ID or Touch ID key), the others for the owner. AI
Subtitles shows when the server can do AI work (`ai-tasks-v1`, `server-speech-v1` or
`subtitle-translation-v1`).

## AI Subtitles

| Section | Mac | Linux | Browser | iPhone & iPad |
|---|---|---|---|---|
| Tasks (queue, Pause All, Clear Finished, rules for new titles) | ✓ | ✓ | ✓ | ✓ |
| Where AI Runs | ✓ | ✓ | ✓ | ✓ |
| Speech Recognition, own model file, own service | ✓ | ✓ | ✓ | ✓ |
| Translation, own model file, own service | ✓ | ✓ | ✓ | ✓ |
| This computer as AI Helper | ✓ | ✓ | — | — |

Tasks are started from a title's menu ("Subtitles with AI": Translate Subtitles… or Write Subtitles
from Speech…, for a movie, an episode, a whole series or one season) by owners and administrators on
every client but the Apple TV. On iPhone and iPad the AI Subtitles page is the owner's, like the
server's other pages there, so an administrator who isn't the owner starts tasks but follows them on
another client.

## Known gaps

These are the places where a client still lacks a setting that makes sense there; close them
before adding new settings to the others:

- Browser and iPhone & iPad: the network trial of a Linux server (name, port, home network access,
  `tarven.local`) under Network & Remote Access.
