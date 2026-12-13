# Tarven Design Specification

This document defines how Tarven looks and behaves on every client: the Mac app, the Linux app, the
browser app, iPhone and iPad, Apple TV, and the website. Read it before any work on interface,
icons, artwork, copy or branding. Where it disagrees with an older habit in the code, this document
wins; where it is silent, ask the owner instead of inventing a style.

Status: agreed with the owner on 12.12.2026. The clients still show the previous design until each
one is moved over (see [Moving the clients over](#moving-the-clients-over)).

## Character

Tarven is a film and series library that lives at home. Its look comes from a fishing village on a
northern Norwegian fjord: slate rock, fjord water, snow, a lit cabin window in the polar night.

Four principles decide every case this document does not cover:

1. **Artwork carries the colour; the interface stays quiet.** Posters and stills are the only
   strong colour on screen. Surfaces are calm slate, text is plain, and a single accent marks what
   can be acted on or what is selected.
2. **One accent, used sparingly.** The Play button, the selected row, switches that are on and
   playback progress. Nothing else is coloured. Never two accent colours on one screen.
3. **Every decision is a real choice, not a template default.** No tracked capital labels, no
   gradients for decoration, no identical rounded cards for everything, no glow. If a detail does
   not carry information, remove it.
4. **The same design on every platform.** The same tokens, type, icons and words everywhere; only
   what the platform's own chrome draws (window controls, tab bars, system menus) stays native.

## Logo and app icon

### The mark

The mark is a *rorbu*, a fishing cabin on the shore, whose window is a play button, standing above
its broken reflection in the fjord water. It is drawn on a 32 × 32 grid and is always one solid
colour: never a gradient, shadow, outline, glow or accent fill on the mark itself.

```svg
<!-- Cabin (default) -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="currentColor">
  <path fill-rule="evenodd" d="M16 2.5 29 12.5h-3V20.5H6V12.5H3Z M13.6 11.2v7.6l6.1-3.8Z"/>
  <path d="M6 22.5h20v1.6l-6.4 3.6-1.9-1.1-2 3.9L6 24.1Z"/>
</svg>
```

Two alternative marks exist only as a choice in **Settings › Appearance › App icon** (see
[Appearance settings](#appearance-settings)). They follow the same rules:

```svg
<!-- Lit window -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="currentColor">
  <path fill-rule="evenodd" d="M16 2.5 29 12.5h-3V20.5H6V12.5H3Z M12.6 11.4h3v3h-3Z M16.4 11.4h3v3h-3Z M12.6 15.2h3v3h-3Z M16.4 15.2h3v3h-3Z"/>
  <path d="M6 22.5h20v1.6l-6.4 3.6-1.9-1.1-2 3.9L6 24.1Z"/>
</svg>

<!-- Pier -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" fill="currentColor">
  <path d="M3 8.8 16 5.2l13 3.6v3.6H3Z M13.4 12.4h5.2v8.6h-5.2Z M13.4 22.6h5.2v1.6h-5.2Z M13.8 25.9h4.4l-.5 1.5h-3.4Z M14.6 28.9h2.8l-.4 1.2h-2Z"/>
</svg>
```

Colour of the mark:

| Where | Mark colour |
|---|---|
| On the app icon tile | `#FFFFFF` |
| Inside the app, dark theme | `text` (`#E6EDF2`) |
| Inside the app, light theme | `text` (`#1E2A33`) |
| Print or one-colour use | `#000000` or `#FFFFFF` |

Minimum size is 16 px. Below 24 px use the mark alone, never with the word. The wordmark is the
mark followed by "Tarven" in Schibsted Grotesk 500, the mark as tall as the cap height plus
descender (about 1.2 × the cap height), with a gap of 0.35 × the mark's width.

### The app icon

- A rounded square in slate `#1C262E` with the white mark centred. The mark's width is 57 % of the
  tile (96 px on a 168 px tile); centre it on the cabin's body, not on the bounding box, so the
  reflection hangs slightly below the middle.
- Flat: no gradient, no inner glow, no coloured edge. A platform that adds its own lighting or glass
  to every icon (macOS and iOS 26) may do so; we never draw it ourselves.
- The tile is slate on every platform. The accent never fills the app icon.
- Per platform:
  - **Mac:** `clients/macos/Tarven/TarvenAppIcon.icon` (Icon Composer): one slate background layer,
    one white mark layer.
  - **iPhone and iPad:** the same two layers in the asset catalog, plus the two alternative marks as
    alternate icons.
  - **Apple TV:** layered icon: back layer slate, front layer the white mark (the parallax moves the
    mark over the slate).
  - **Linux:** SVG and PNG in the hicolor sizes (16 to 512), tile corner radius 22 % of its width.
  - **Browser:** `icon-180.png`, `icon-192.png`, `icon-512.png` and `icon.svg`; the 512 icon also as
    maskable with the mark inside the central 80 %.
  - **Website and README:** `website/tarven-icon.svg` and `docs/assets/tarven-icon.svg`, always the
    default mark.

## Colour

### Tokens

Dark is the default theme; light is equally complete. Every colour on screen comes from these
tokens. A new colour needs the owner's agreement and a row in this table.

| Token | Dark (default) | Light | Use |
|---|---|---|---|
| `text` | `#E6EDF2` | `#1E2A33` | Titles, body text, primary icons |
| `text-muted` | `#A3B3BF` | `#51616D` | Explanations, metadata, counts, inactive icons, placeholders |
| `window` | `#1C262E` | `#FBFCFD` | Page background, panels, sheets, popovers, menus we draw |
| `sidebar` | `#151E25` | `#DCE5EB` | Sidebars (the colour under the blur, and the opaque fallback) |
| `field` | `#26333D` | `#EEF2F5` | Text fields, search fields, segmented tracks, secondary buttons, tab bars |
| `line` | `#FFFFFF` at 12 % | `#1E2A33` at 15 % | 1 px dividers, outlines of fields, panels and artwork |
| `hover` | `#FFFFFF` at 6 % | `#1E2A33` at 6 % | Pointer hover on rows and plain buttons |
| `control-off` | `#7E8E9A` | `#7E8E9A` | Track of a switch that is off |
| `accent` | `#1F6F8B` | `#1F6F8B` | Fills: Play, the selected row, switches that are on, slider fill |
| `on-accent` | `#FFFFFF` | `#FFFFFF` | Text and icons on `accent` |
| `accent-text` | `#79A9B9` | `#1F6F8B` | The accent as text, links, progress bars on artwork, focus rings |
| `danger` | `#B5352C` | `#B5352C` | Fill of a button that deletes something for good |
| `danger-text` | `#E07A70` | `#B5352C` | Error text and error icons |
| `warning-text` | `#D9A441` | `#775A24` | Warning text and warning icons |
| `scrim` | `#070F18` | `#070F18` | Darkening under text on artwork (theme-independent, see Artwork) |

There is no `success` colour: a finished or healthy state uses a check icon in `text-muted` or
`accent-text` and says so in words.

### Contrast

Every text token keeps at least **5:1** against the surfaces it is used on (WCAG 2.2 AA asks for
4.5:1). Measured values:

| Pair | Dark | Light |
|---|---|---|
| `text` on `window` / `sidebar` / `field` | 13.0 / 14.3 / 10.9 | 14.3 / 11.5 / 13.0 |
| `text-muted` on `window` / `sidebar` / `field` | 7.1 / 7.8 / 6.0 | 6.2 / 5.0 / 5.7 |
| `accent-text` on `window` (Fjord blue) | 6.0 | 5.5 |
| `on-accent` on `accent` (Fjord blue) | 5.7 | 5.7 |
| `danger-text` on `window` | 5.3 | 5.8 |
| `warning-text` on `window` | 6.8 | 6.3 |

Raw `accent` is never used as text on dark surfaces (Fjord blue on `window` is 2.7:1).

### Accent presets

The accent is a setting. Presets, in this order:

| Preset | `accent` | `accent-text` dark | `accent-text` light | `on-accent` |
|---|---|---|---|---|
| **Fjord blue** (default) | `#1F6F8B` | `#79A9B9` | `#1F6F8B` | white (5.7:1) |
| Cloudberry | `#AF5D0E` | `#CF9E6E` | `#A6580D` | white (4.8:1) |
| Moss | `#4F7A3A` | `#95AF89` | `#4B7437` | white (5.0:1) |
| Heather | `#7A4F9E` | `#AF95C5` | `#7A4F9E` | white (6.1:1) |
| Cabin red | `#B5352C` | `#D38680` | `#B5352C` | white (6.0:1) |
| Slate | `#566673` | `#9AA3AB` | `#566673` | white (5.9:1) |

A custom colour is allowed too. Derive its companions the same way the presets were derived, in
code, never by hand:

- `accent-text` dark: mix the accent with white, starting at 40 %, in 5 % steps until it reaches
  5:1 on the dark `window`.
- `accent-text` light: start from the accent itself and mix with black in 5 % steps until it
  reaches 5:1 on the light `window`.
- `on-accent`: white or black, whichever has the higher contrast on the accent.

## Typography

- **Interface:** Schibsted Grotesk (SIL Open Font License 1.1) on every client. Exactly two weights:
  **400** for text and controls, **500** for titles and emphasis. No bold, no semibold, no italics
  in the interface.
- **Technical text:** JetBrains Mono (SIL OFL 1.1) only for logs, server output, paths, codes the
  person types (pairing codes, setup codes) and diagnostics. Never for small labels or metadata.
- Numbers that change in place (playback time, counters, sizes in progress) use tabular figures.
- Both fonts ship inside each app and the browser app; nothing is loaded from the internet. Their
  licences go into `docs/licenses/` and `THIRD_PARTY_NOTICES.md`.

### Scale

Mac, Linux and browser (logical pixels):

| Role | Size / line height | Weight |
|---|---|---|
| Hero title (title pages, Home feature) | 48 / 52, tracking −1 % | 500 |
| Page title (Settings pages, Library, sheets) | 24 / 32 | 500 |
| Section title (rows on Home, Season 1) | 20 / 28 | 500 |
| Body, list rows, buttons, tile titles | 15 / 22 | 400 (titles of tiles and rows 500) |
| Explanations, metadata, counts | 13 / 18 | 400 |

iPhone and iPad use the same roles one step larger and scale them with Dynamic Type (custom font
relative to the matching text style): hero 34 / 38, page title 28 / 34, section 22 / 28, body 17 /
24, explanation 15 / 20.

Apple TV: hero 76 / 80, section 38 / 46, body and tile titles 29 / 36, metadata and explanations 25
/ 32. Nothing on the TV is smaller than 23 pt.

Rules:

- Nothing in the interface is smaller than 13 px on the desktop and iPhone, or 23 pt on Apple TV.
- **Sentence case everywhere:** buttons, menus, page names, section titles, settings, tabs. Only
  proper names and titles of films keep their capitals. "Continue watching", "Recently added", "TV
  shows", "Subtitles & intros".
- **No capital-letter labels.** No tracked caps, no small caps, no "eyebrow" label above a title
  (today's `CONTINUE WATCHING`, `EPISODE 1`, `TV SHOW · 2024` all go).
- Line length for running text at most about 75 characters.

## Layout and spacing

The layout of today's clients stays: sidebar on the Mac, Linux and in the browser, tab bar on
iPhone, iPad and Apple TV, full-width artwork at the top of Home and title pages, horizontal rows of
titles below.

- Spacing scale: **4, 8, 12, 16, 24, 32, 48** px. The fixed metrics in this document (tile gaps,
  sidebar width, component sizes) are named exceptions; anything new uses the scale.
- Page padding 32 px on the desktop (20 px on iPhone, 80 px on Apple TV); 28 px between rows on Home;
  20 px between tiles in a row (14 px on iPhone, 40 px on Apple TV).
- Sidebar width 236 px by default (210 to 300 when resized).
- Content is left-aligned. Centred text only for a single empty-state or setup message.
- Settings content at most 820 px wide; explanations at most 620 px.
- Minimum hit target 44 × 44 px on touch and on the TV; rows on the desktop at least 34 px high.

### Corners

Corner radius depends on what a shape is, never one radius for everything. It is a setting; Medium
is the default.

| Element | Square | Sharp | Medium (default) | Round |
|---|---|---|---|---|
| Windows, sheets, panels, popovers | 0 | 4 | 12 | 20 |
| Artwork (posters, stills, episode pictures) | 0 | 3 | 10 | 17 |
| Buttons, fields, rows, segmented controls, small pictures | 0 | 2 | 6 | 10 |

Always round: switches (pill), circular icon buttons over artwork, avatars, the slider knob,
progress bars (pill ends). Window corners drawn by the system stay as the system draws them.

## Surfaces and depth

- Surfaces are flat colour with a 1 px `line` where two surfaces meet. No drop shadows on cards,
  tiles or rows.
- The only shadow allowed is the one the platform draws for a window, menu or popover.
- **Sidebar (Mac, browser):** `sidebar` at 66 % over a background blur (28 px, saturation 1.2), so
  the artwork of Home and title pages passes softly beneath it. With Reduce Transparency (system
  setting, `prefers-reduced-transparency` in the browser) it is opaque `sidebar`. Linux draws it
  opaque. There is never a grey or black strip above the content; artwork runs full height under
  the window chrome.
- **Tab bars (iPhone, iPad):** the system's floating tab bar, tinted with `accent-text`.
- **Apple TV tab bar:** the system's top tab bar, unchanged.

## Artwork

Artwork is the colour of Tarven; it gets room and is never decorated.

- Shapes: posters 2 : 3, stills and episodes 16 : 9, the hero full width. Artwork corners follow the
  Artwork radius. A 1 px inner line of white at 6 % keeps dark artwork from melting into the page.
- **Titles sit under the artwork**, not on it: title in 15 / 22 weight 500 (one line, ellipsis),
  below it one line of 13 / 18 `text-muted` ("Episode 4, 31 min left", "2019"). No text on top of
  tiles, so tiles need no darkening.
- **The hero** is the only place where text sits on artwork. It gets a functional scrim, never a
  decorative gradient: `scrim` from the leading edge (82 % opacity at the edge, 50 % at 38 % of the
  width, 0 at 70 %) and a 96 px fade at the bottom into `window`. Hero text is always light
  (`#E6EDF2`, metadata `#C7D3DC`), in both themes.
- **Progress** of a started title: a 4 px pill inside the artwork, 10 px from its left, right and
  bottom edge; track white at 28 %, fill `accent-text` (white in the light theme).
- **Watched:** a 24 px `accent` circle with a white check in the top right corner, and the picture
  darkened by `scrim` at 35 %. No coloured border.
- **Favourite:** a 26 px circle of `scrim` at 60 % with a white star outline in the top right.
- **Missing artwork:** `field` with the title's first letter in `text-muted`, 500, centred. Never a
  generated pattern or gradient.
- **Showcase and screenshots** (`scripts/tools/make-showcase.swift`): invented fjord scenes in four
  lights (polar night with aurora, night, dusk, day) — mountains, red and ochre cabins, a boat,
  water reflections — instead of planets. Titles and names stay invented.

## Icons

- One icon set for the whole product, drawn for Tarven: 24 × 24 grid, **1.75 px stroke**, round caps
  and joins, outline only. The only filled glyphs are Play, Pause and the small dots of "More".
- Icons are monochrome: `text` or `text-muted` on surfaces, `on-accent` on accent, white on artwork.
  Never colour an icon to show what it is (today's blue sidebar icons go).
- The set lives as SVG paths and is copied, not linked, into each client: Linux in
  `TarvenIcons.axaml` (replacing today's filled shapes), the browser as inline SVG symbols, the
  Apple clients as the same path strings drawn by a small shape (`TarvenIcons.swift` on the Mac:
  `TarvenIcon("name")` and `Label(_:tarvenIcon:)`, which take an SF Symbol name and fall back to
  the symbol when no glyph is drawn yet). `TarvenIcons.swift` is the source the others copy from.
- SF Symbols are used only where the system draws the control itself (Mac menu bar menus,
  context menus, share sheets) and in the iPhone, iPad and Apple TV tab bars if a custom image
  would not render as a template there.
- Sizes: 20 px in sidebars and rows, 18 px in buttons, 16 px in fields and small badges, 22 px in
  tab bars, 26 px on Apple TV buttons.

## Components

### Buttons

| Kind | Look | Use |
|---|---|---|
| Primary | `accent` fill, `on-accent` label 500, Button radius | The one main action of a view: Play, Resume, Save in a sheet, Connect |
| Secondary | `field` fill, 1 px `line`, `text` label 500 | Every other action beside a primary one |
| On artwork | white at 14 % over the scrim, `#E6EDF2` label | Secondary actions in the hero (Favourite, Download season) |
| Circle | 38 px circle, `scrim` at 55 %, 1 px white at 12 %, white icon | Back, Edit, More over artwork |
| Plain | text or icon only, `hover` on pointer | Toolbars, rows, "Reset" (in `accent-text`) |
| Destructive | `danger` fill, white label | Only inside the confirmation of a permanent removal |

- Heights: 32 px in rows and sheets, 38 px in the hero, 46 px full-width on iPhone, 64 px on Apple
  TV.
- **At most one primary button per view.**
- The label says what happens: "Play episode 3", "Resume episode 5", "Download season", "Remove
  server". No "OK", "Submit" or "Continue" where a verb exists, no arrow appended to the label.
- Pressed: opacity 85 % for 120 ms. No scaling or bouncing.
- Disabled: 45 % opacity, no pointer change, and the reason is visible nearby.

### Selection, focus and states

- **Selected row** (sidebar, settings list): filled `accent`, label and icon `on-accent`.
- **Hover:** `hover` fill on rows and plain buttons; nothing on artwork tiles except the pointer.
- **Keyboard focus** (Mac, Linux, browser): 2 px `accent-text` outline, 2 px away from the shape,
  following its radius. Always visible when focus came from the keyboard.
- **Apple TV focus:** the focused tile lifts to 107 % with the system's focus motion and gets a 4 px
  `text` outline 6 px away; its title moves down with it so nothing overlaps. Focused buttons get
  the same outline. No glow, no colour change alone.
- State is never shown by colour alone: switches move their knob, selected rows are filled, watched
  titles get a check, errors get an icon and words.

### Controls

- **Switch:** 40 × 24 px pill; off `control-off`, on `accent`; white 18 px knob that moves 16 px.
- **Segmented control:** `field` track with 1 px `line`, the selected segment filled `accent` with
  `on-accent` text; segments are text, not icons.
- **Slider:** 4 px track in `field` with `line`, fill `accent`, white 18 px knob with a `line`
  outline.
- **Text field / search:** `field` fill, 1 px `line`, Button radius, 32 px high, placeholder in
  `text-muted`, leading search icon in fields that search.
- **Accent swatches:** 22 px circles; the chosen one has a 2 px `text` ring 2 px away.
- **Drag handle** for sortable lists: two horizontal lines (`=`) in `text-muted`, never arrow
  buttons.
- **Loading:** the platform's spinner in `text-muted`. No skeletons, no shimmer, no progress that is
  not real progress.

### Sidebar

- Search field at the top, then rows of icon + name. Group names (Library, Collections, Server) in
  13 / 18 `text-muted`, sentence case, 16 px above their first row.
- The person's avatar and name at the bottom above a `line`, with the server's name in `text-muted`.
- The selected row is filled `accent`; other icons `text-muted`, names `text`.

### Rows of titles

- Section title in 20 / 28 weight 500 with the count in 13 px `text-muted` after it ("Movies 214").
- Tiles scroll horizontally; the row starts at the page padding and runs off the trailing edge.

### Title pages

- Hero with metadata line, title, description (at most four lines), cast line in 13 px, then the
  actions: one primary, then secondary actions on artwork.
- **Metadata** is plain words separated by 16 px of space: `Series   2022   Drama, thriller   16+`.
  No dots, pipes or slashes between them. In running text use commas and "and".
- Seasons: title "Season 1" with a chooser icon, the summary on the trailing side in 13 px
  `text-muted` ("8 episodes, 6 h 40 min").
- Episode tiles: picture, then "Episode 4" in 13 px `text-muted`, the title in 500, a two-line
  description in 13 px `text-muted`. On iPhone episodes are rows (picture 132 px wide, number,
  title, remaining time), separated by `line`.

### Settings

The pattern for every settings page on every client:

- Page title 24 / 32. Rows separated by 1 px `line` (and one above the first row). **Never boxed
  cards or grouped rounded panels.**
- Each row: name in 15 / 22, under it a one-sentence explanation in 13 / 18 `text-muted` (mandatory),
  the control on the trailing side, vertically centred.
- When a setting differs from its default, a "Reset" link in `accent-text` appears after its name.
- Changes apply immediately; there is no Save button on settings pages.
- Groups inside a page get a 15 px weight 500 `text-muted` heading 28 px above them.
- The existing rules still hold: nothing behind a disclosure, lists sorted by drag handle, the same
  pages on every client (`docs/develop/SETTINGS_MAP.md`).

### Sheets, dialogs and menus

- Sheets and dialogs: `window` surface, 1 px `line`, Panel radius, title 20 / 28 weight 500, buttons at
  the bottom trailing edge, secondary before primary.
- A confirmation that removes something names it and says whether it can be undone: "Remove the
  server "Living room"? Its library, settings and accounts are deleted and cannot be restored."
  The button repeats the verb: "Remove server".
- Menus and popovers we draw: `window`, `line`, Panel radius, rows 32 px with a leading icon; hover
  fills the row `accent` with `on-accent` text. The Mac's own menus and context menus stay native.

### Empty states and errors

- Say what is going on and what to do next, in one or two sentences, with at most one button: "No
  films yet. Add a folder with films in Settings › Storage locations." [Add folder]
- Errors state what happened and the next step; no codes without an explanation, no apology, no
  exclamation mark. Technical detail, if useful, goes underneath in JetBrains Mono, 13 px,
  `text-muted`.

### Player

- The player is always dark, whatever the theme: black picture area, controls in `#E6EDF2` over a
  `scrim` fade at the bottom (and the top while the title shows).
- Progress bar: 4 px pill, track white at 28 %, played part `accent-text` (dark value), buffered
  part white at 45 %, knob white 14 px shown on hover or focus.
- Times in tabular figures, 13 px; title in 15 px weight 500.
- Buttons are Circle buttons; Play and Pause filled glyphs, 48 px on the desktop.
- Controls stay restrained, keyboard-operable and hide after inactivity only when nothing is being
  interacted with (unchanged rule from `AGENTS.md`).

### Statistics, Activity and Wrapped

- Charts use the accent and its tints (100 %, 70 %, 45 %, 25 %) on `window`, axes and labels in
  `text-muted`, gridlines in `line`. No rainbow palettes, no gradients in bars.
- Big numbers in 48 / 52 weight 500 with their label in 13 px `text-muted` below, not above.

## Motion

- Durations 120 to 180 ms, ease-out (`cubic-bezier(0.2, 0.8, 0.2, 1)`). Pages and full-window layers
  at most 240 ms.
- Only opacity and position, at most 8 px of movement. No springs that overshoot, no bouncing, no
  scaling on press, no zoom transitions. The exceptions are the Apple TV focus lift and the system's
  own transitions.
- Motion answers an action (opening, closing, changing what is shown). Nothing moves on its own: no
  animated gradients, no parallax on scroll, no fade-in of every row.
- With Reduce Motion (system setting, `prefers-reduced-motion`) every transition becomes a 100 ms
  cross-fade or none.

## Copy

- English, as everywhere in Tarven.
- Short, active, plain verbs: "Skip intros automatically", not "Enable automatic intro skipping
  functionality".
- Sentence case (see Typography). No exclamation marks, no emoji, no "Oops".
- Name things as the person knows them (films, series, episodes, subtitles), not as the server
  stores them (items, entities, tracks).
- The same action keeps the same word in every place: the button "Download season" leads to
  "Downloading season 1" and "Season 1 downloaded".
- Placeholder and showcase content is invented but specific: real-sounding titles and names, exact
  numbers ("214", "6 h 40 min"), never "Lorem ipsum", "John Doe" or round numbers.

## Appearance settings

A new page **Appearance**, directly after General, on the Mac, Linux, in the browser and on iPhone
and iPad. The Apple TV has no Appearance page (owner, 01.12.2026: the TV keeps only Playback,
Subtitles & intros, profiles and disconnecting); it follows the system's light or dark setting with
the default accent, corners and mark.

The choices are stored on this device, like the other display preferences.

| Setting | Choices | Explanation shown under it |
|---|---|---|
| Theme | Dark (default), Light, Auto | Auto follows this device's light or dark setting. |
| Accent colour | Fjord blue (default), Cloudberry, Moss, Heather, Cabin red, Slate, Custom… | Used for the Play button, selected rows, switches and progress. |
| Corners | Square, Sharp, Medium (default), Round | How round windows, artwork and buttons are. Square has no rounding at all. |
| App icon | Cabin (default), Lit window, Pier | The picture for Tarven on this device. |

What the App icon setting changes, per platform (the explanation under it names it for that
client):

- **iPhone and iPad:** the home screen icon, through the system's alternate icons (the system shows
  its own short confirmation).
- **Mac:** the Dock icon while Tarven is open and the mark inside the app. Finder and Launchpad keep
  the Cabin, because changing the signed app bundle is not allowed.
- **Linux:** the window and taskbar icon and the mark inside the app. The launcher keeps the Cabin,
  which the package installs.
- **Browser:** the tab icon and the mark inside the app. An installed web app keeps the Cabin.
- Everything outside the apps (website, README, release pages, packages) always shows the Cabin.

A new setting goes into `docs/develop/SETTINGS_MAP.md` for every client in the same change.

## Platform notes

- **Mac:** native window controls and fullscreen (never drawn), native menus, `NSVisualEffectView`
  for the sidebar blur. Honour Increase Contrast by raising `line` to 24 % and dropping the blur.
- **Linux (Avalonia):** tokens in `TarvenTokens.axaml`, styles in `TarvenStyles.axaml`, the fonts as
  embedded resources. The sidebar is opaque. Follow the desktop's light or dark preference for Auto.
- **Browser:** tokens as CSS custom properties in `app.css`, the fonts as WOFF2 files beside it, Auto
  through `prefers-color-scheme`; still no framework, build step or anything from the internet.
- **iPhone and iPad:** system tab bar and navigation, Dynamic Type for every text role, the custom
  font registered in `Info.plist`.
- **Apple TV:** system top tab bar, the focus behaviour above, type from the TV scale, no
  Appearance page.
- **Website:** the same tokens, type and mark; the hero may use one large fjord scene. No glow, no
  coloured light behind the mark.

## Never

- Gradients, glows, neon, coloured shadows or blurred colour blobs as decoration.
- Violet, indigo or purple-to-blue as brand colours; system blue as the accent.
- Tracked capitals, eyebrow labels, dots between metadata, Title Case.
- One radius for everything; boxed cards for settings or lists.
- Coloured or emoji icons; mixing icon styles.
- More than one accent colour on screen; colour as the only sign of a state.
- Fake window controls, custom window frames, a strip above the content.
- Bouncing, overshooting or self-playing animation.
- Text below 13 px; weights other than 400 and 500.
- Anything loaded from the internet to draw the interface.

## Moving the clients over

Where each part lives today, so every client moves to the same values:

| Client | Tokens and styles | Icons | App icon |
|---|---|---|---|
| Mac | `clients/macos/Tarven/Views/TarvenTheme.swift`, `TarvenDesign.swift` | `Views/TarvenIcons.swift` | `TarvenAppIcon.icon` |
| iPhone and iPad | `clients/ios/TarvenIOS/Views/IOSTheme.swift`, `IOSDesign.swift` | `Views/IOSIcons.swift` | `TarvenAppIcon.icon`, `TarvenAppIconLitWindow.icon`, `TarvenAppIconPier.icon` |
| Apple TV | `clients/tvos/TarvenTV/Views/TVTheme.swift`, `TVFocusStyles.swift` | `Views/TVIcons.swift` | `App Icon & Top Shelf Image.brandassets` via `scripts/build/make-tv-brand-images.swift` |
| Linux | `clients/linux/Tarven.Linux/Design/TarvenTokens.axaml`, `TarvenStyles.axaml` | `TarvenIcons.axaml` | packaging icons |
| Browser | `src/Tarven.Server/WebApp/app.css` | inline SVG | `WebApp/icon.svg`, `icons/` |
| Website | `website/site.css` | inline SVG | `website/tarven-icon.svg` |
| README | `docs/assets/screenshots/` via `capture-showcase.sh` | — | `docs/assets/tarven-icon.svg` |

Which clients move in which round, and when a new version is made, is the owner's decision
(`AGENTS.md`, hard rule 2).
