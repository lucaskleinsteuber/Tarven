import SwiftUI

/// Tarven's own icon set (DESIGN.md › Icons): drawn on a 24 × 24 grid with a 1.75 stroke, round
/// caps and joins, outline only. Play, Pause and the dots of More are the only filled glyphs.
///
/// Each icon is SVG path data (M, L, H, V, C, Z, absolute) plus two shorthands this file adds:
/// `O cx cy r` for a circle and `R x y w h r` for a rounded rectangle. Copied from
/// `clients/macos/Tarven/Views/TarvenIcons.swift`.
enum TarvenIconSet {
  struct Glyph: Sendable {
    /// Drawn with the 1.75 stroke.
    let stroke: String
    /// Filled: dots, Play and Pause.
    var fill: String = ""
  }

  static let glyphs: [String: Glyph] = [
    "play": Glyph(
      stroke: "",
      fill:
        "M8 5.2 C8 4.6 8.6 4.3 9.1 4.6 L19.2 11.4 C19.6 11.7 19.6 12.3 19.2 12.6 L9.1 19.4 C8.6 19.7 8 19.4 8 18.8 Z"
    ),
    "pause": Glyph(stroke: "", fill: "R6.5 5 4 14 1.2 R13.5 5 4 14 1.2"),
    "more": Glyph(stroke: "", fill: "O5.5 12 1.7 O12 12 1.7 O18.5 12 1.7"),
    "moreCircle": Glyph(stroke: "O12 12 9", fill: "O8 12 1.2 O12 12 1.2 O16 12 1.2"),
    "playCircle": Glyph(stroke: "O12 12 9 M10 8.6 L15.4 12 L10 15.4 Z"),
    "pauseCircle": Glyph(stroke: "O12 12 9 M10 9 V15 M14 9 V15"),
    "playRectangle": Glyph(stroke: "R3 5 18 14 2.5 M10 9.2 L15 12 L10 14.8 Z"),
    "skipForward": Glyph(stroke: "M6 6.5 L14.5 12 L6 17.5 Z M18 6 V18"),
    "skipBack": Glyph(stroke: "M18 6.5 L9.5 12 L18 17.5 Z M6 6 V18"),

    "check": Glyph(stroke: "M5 12.5 L10 17.5 L19 7"),
    "checkCircle": Glyph(stroke: "O12 12 9 M8 12.3 L11 15.3 L16.3 9.3"),
    "xmark": Glyph(stroke: "M6.5 6.5 L17.5 17.5 M17.5 6.5 L6.5 17.5"),
    "xCircle": Glyph(stroke: "O12 12 9 M9 9 L15 15 M15 9 L9 15"),
    "plus": Glyph(stroke: "M12 5 V19 M5 12 H19"),
    "minus": Glyph(stroke: "M5 12 H19"),
    "plusCircle": Glyph(stroke: "O12 12 9 M12 8 V16 M8 12 H16"),
    "minusCircle": Glyph(stroke: "O12 12 9 M8 12 H16"),
    "circle": Glyph(stroke: "O12 12 9"),
    "circleFill": Glyph(stroke: "", fill: "O12 12 9.9"),
    "radioOn": Glyph(stroke: "O12 12 9", fill: "O12 12 4.2"),
    "warning": Glyph(
      stroke:
        "M10.3 4.9 C11.1 3.6 12.9 3.6 13.7 4.9 L20.6 17 C21.4 18.3 20.4 19.9 18.9 19.9 H5.1 C3.6 19.9 2.6 18.3 3.4 17 Z M12 9.5 V13.5",
      fill: "O12 16.6 1.05"),
    "info": Glyph(stroke: "O12 12 9 M12 11 V16.5", fill: "O12 7.9 1.05"),
    "question": Glyph(
      stroke:
        "O12 12 9 M9.6 9.6 C9.6 8.2 10.7 7.2 12 7.2 C13.4 7.2 14.4 8.2 14.4 9.4 C14.4 11.1 12 11.4 12 13.5",
      fill: "O12 16.6 1.05"),
    "exclamationCircle": Glyph(stroke: "O12 12 9 M12 7.5 V13", fill: "O12 16.3 1.05"),
    "errorOctagon": Glyph(
      stroke: "M8.5 3.5 H15.5 L20.5 8.5 V15.5 L15.5 20.5 H8.5 L3.5 15.5 V8.5 Z M12 8 V12.5",
      fill: "O12 15.8 1.05"),

    "chevronRight": Glyph(stroke: "M9.5 5.5 L16 12 L9.5 18.5"),
    "chevronLeft": Glyph(stroke: "M14.5 5.5 L8 12 L14.5 18.5"),
    "chevronDown": Glyph(stroke: "M5.5 9.5 L12 16 L18.5 9.5"),
    "chevronUp": Glyph(stroke: "M5.5 14.5 L12 8 L18.5 14.5"),
    "chevronUpDown": Glyph(stroke: "M8 9.5 L12 5.5 L16 9.5 M8 14.5 L12 18.5 L16 14.5"),
    "arrowRight": Glyph(stroke: "M4.5 12 H19.5 M13.5 6 L19.5 12 L13.5 18"),
    "arrowLeft": Glyph(stroke: "M19.5 12 H4.5 M10.5 6 L4.5 12 L10.5 18"),
    "arrowUp": Glyph(stroke: "M12 19.5 V4.5 M6 10.5 L12 4.5 L18 10.5"),
    "arrowDown": Glyph(stroke: "M12 4.5 V19.5 M6 13.5 L12 19.5 L18 13.5"),
    "arrowUpDown": Glyph(
      stroke: "M8 19 V5 M4.5 8.5 L8 5 L11.5 8.5 M16 5 V19 M12.5 15.5 L16 19 L19.5 15.5"),
    "arrowRightCircle": Glyph(stroke: "O12 12 9 M7.5 12 H16 M12.5 8.5 L16 12 L12.5 15.5"),
    "download": Glyph(stroke: "O12 12 9 M12 7.5 V16 M8.5 12.5 L12 16 L15.5 12.5"),
    "share": Glyph(
      stroke:
        "M12 15 V4.5 M8 8.5 L12 4.5 L16 8.5 M5 12.5 V18 C5 19.1 5.9 20 7 20 H17 C18.1 20 19 19.1 19 18 V12.5"
    ),
    "externalLink": Glyph(stroke: "R4.5 6.5 13 13 2 M13 4.5 H19.5 V11 M19.5 4.5 L11 13"),
    "uturnBack": Glyph(
      stroke:
        "M9 5.5 L4.5 10 L9 14.5 M4.5 10 H14.5 C17.3 10 19.5 12.2 19.5 15 C19.5 17.5 17.5 19.5 15 19.5 H11"
    ),
    "uturnForward": Glyph(
      stroke:
        "M15 5.5 L19.5 10 L15 14.5 M19.5 10 H9.5 C6.7 10 4.5 12.2 4.5 15 C4.5 17.5 6.5 19.5 9 19.5 H13"
    ),
    "return": Glyph(stroke: "M19.5 5.5 V11.5 C19.5 12.9 18.4 14 17 14 H5 M9 10 L5 14 L9 18"),
    "refresh": Glyph(
      stroke:
        "M19.5 12 C19.5 16.1 16.1 19.5 12 19.5 C7.9 19.5 4.5 16.1 4.5 12 C4.5 7.9 7.9 4.5 12 4.5 C14.6 4.5 16.9 5.9 18.2 7.9 M19 3.8 V8.4 H14.4"
    ),
    "counterclockwise": Glyph(
      stroke:
        "M4.5 12 C4.5 16.1 7.9 19.5 12 19.5 C16.1 19.5 19.5 16.1 19.5 12 C19.5 7.9 16.1 4.5 12 4.5 C9.4 4.5 7.1 5.9 5.8 7.9 M5 3.8 V8.4 H9.6"
    ),
    "sync": Glyph(
      stroke:
        "M18.8 8.5 C17.5 6.1 14.9 4.5 12 4.5 C7.9 4.5 4.5 7.9 4.5 12 M19.5 4.5 V8.5 H15.5 M5.2 15.5 C6.5 17.9 9.1 19.5 12 19.5 C16.1 19.5 19.5 16.1 19.5 12 M4.5 19.5 V15.5 H8.5"
    ),
    "history": Glyph(
      stroke:
        "M5 9.2 C6.2 6.4 8.9 4.5 12 4.5 C16.1 4.5 19.5 7.9 19.5 12 C19.5 16.1 16.1 19.5 12 19.5 C8.5 19.5 5.6 17.1 4.7 13.9 M4.5 5 V9.5 H9 M12 8.3 V12 L14.6 14.6"
    ),
    "expand": Glyph(
      stroke: "M14 4.5 H19.5 V10 M10 19.5 H4.5 V14 M19.5 4.5 L13.5 10.5 M4.5 19.5 L10.5 13.5"),
    "collapse": Glyph(stroke: "M19.5 10 H14 V4.5 M4.5 14 H10 V19.5 M14 10 L20 4 M10 14 L4 20"),
    "deleteLeft": Glyph(
      stroke:
        "M9.5 6 H19 C19.8 6 20.5 6.7 20.5 7.5 V16.5 C20.5 17.3 19.8 18 19 18 H9.5 L4 12 Z M12.5 9.5 L17 14 M17 9.5 L12.5 14"
    ),

    "house": Glyph(
      stroke:
        "M4.5 10.5 L12 4.5 L19.5 10.5 V18.5 C19.5 19.6 18.6 20.5 17.5 20.5 H6.5 C5.4 20.5 4.5 19.6 4.5 18.5 Z M9.5 20.5 V14.5 H14.5 V20.5"
    ),
    "library": Glyph(stroke: "R3.5 8 17 12 2 M6 5 H18"),
    "collection": Glyph(
      stroke: "M12 4 L20 8 L12 12 L4 8 Z M4 12 L12 16 L20 12 M4 16 L12 20 L20 16"),
    "collectionAdd": Glyph(stroke: "R3.5 8 13 12 2 M6 5 H14 M19.5 9 V15 M16.5 12 H22.5"),
    "bookmark": Glyph(stroke: "M7 4.5 H17 V20 L12 16.5 L7 20 Z"),
    "bookmarkSlash": Glyph(
      stroke: "M7 7.5 V20 L12 16.5 L17 20 V16.5 M8.5 4.5 H17 V12.5 M4.5 4.5 L19.5 19.5"),
    "person": Glyph(stroke: "O12 8.5 3.6 M5 20 C5 16.5 8 14 12 14 C16 14 19 16.5 19 20"),
    "personAdd": Glyph(
      stroke:
        "O9.5 8.5 3.3 M3.5 19.5 C3.5 16.4 6.1 14 9.5 14 C12.9 14 15.5 16.4 15.5 19.5 M18.5 9 V15 M15.5 12 H21.5"
    ),
    "people": Glyph(
      stroke:
        "O9 9 3.3 M3 19.5 C3 16.4 5.6 14 9 14 C12.4 14 15 16.4 15 19.5 M15.5 5.8 C17.3 6.1 18.6 7.4 18.6 9 C18.6 10.6 17.3 11.9 15.5 12.2 M17.3 14.3 C19.6 15 21 16.9 21 19.5"
    ),
    "personCircle": Glyph(
      stroke:
        "O12 12 9 O12 10 3 M6.6 18.2 C7.9 16.4 9.8 15.5 12 15.5 C14.2 15.5 16.1 16.4 17.4 18.2"),
    "sparkles": Glyph(
      stroke:
        "M11 3.5 C11.6 7.6 13.4 9.4 17.5 10 C13.4 10.6 11.6 12.4 11 16.5 C10.4 12.4 8.6 10.6 4.5 10 C8.6 9.4 10.4 7.6 11 3.5 Z M18 14.5 C18.3 16.2 18.8 16.7 20.5 17 C18.8 17.3 18.3 17.8 18 19.5 C17.7 17.8 17.2 17.3 15.5 17 C17.2 16.7 17.7 16.2 18 14.5 Z"
    ),
    "clockAdded": Glyph(stroke: "O12 12 9 M12 7.5 V12 L15 14"),
    "tv": Glyph(stroke: "R3 4.5 18 12.5 2 M8.5 20 H15.5"),
    "film": Glyph(
      stroke:
        "R3.5 4.5 17 15 2 M7.5 4.5 V19.5 M16.5 4.5 V19.5 M3.5 9.5 H7.5 M3.5 14.5 H7.5 M16.5 9.5 H20.5 M16.5 14.5 H20.5"
    ),
    "chart": Glyph(stroke: "M3.5 19.5 H20.5 M7 16.5 V12 M12 16.5 V6 M17 16.5 V9.5"),
    "search": Glyph(stroke: "O10.5 10.5 6.2 M15.2 15.2 L20 20"),
    "filter": Glyph(stroke: "M4 6.5 H20 M7 12 H17 M10 17.5 H14"),
    "hash": Glyph(stroke: "M9.5 4.5 L7.5 19.5 M16.5 4.5 L14.5 19.5 M5 9.5 H19.5 M4.5 14.5 H19"),
    "hand": Glyph(
      stroke:
        "M9 12.5 V6.5 M12 11.5 V4.5 M15 11.5 V6 M18 12.5 V8.5 M18 12.5 C18 16.6 15.5 19.5 12 19.5 C8.5 19.5 6 16.8 6 13.5 V10.5 C6 9.5 7.5 9.5 9 11"
    ),
    "gear": Glyph(
      stroke:
        "M18.59 9.96 L21.08 10.49 L21.08 13.51 L18.59 14.04 L18.10 15.22 L19.49 17.35 L17.35 19.49 L15.22 18.10 L14.04 18.59 L13.51 21.08 L10.49 21.08 L9.96 18.59 L8.78 18.10 L6.65 19.49 L4.51 17.35 L5.90 15.22 L5.41 14.04 L2.92 13.51 L2.92 10.49 L5.41 9.96 L5.90 8.78 L4.51 6.65 L6.65 4.51 L8.78 5.90 L9.96 5.41 L10.49 2.92 L13.51 2.92 L14.04 5.41 L15.22 5.90 L17.35 4.51 L19.49 6.65 L18.10 8.78 Z O12 12 3"
    ),
    "sidebar": Glyph(stroke: "R3.5 4.5 17 15 2.5 M9.5 4.5 V19.5"),
    "palette": Glyph(
      stroke:
        "M12 3.5 C7.3 3.5 3.5 7.3 3.5 12 C3.5 16.7 7.3 20.5 12 20.5 C13.1 20.5 13.7 19.6 13.3 18.6 C12.8 17.4 13.6 16 14.9 16 H16.5 C18.7 16 20.5 14.2 20.5 12 C20.5 7.3 16.7 3.5 12 3.5 Z",
      fill: "O7.8 11.5 1.2 O10.2 7.8 1.2 O14.4 7.8 1.2"),
    "slider": Glyph(
      stroke:
        "M4 7 H7.5 M10.5 7 H20 O9 7 1.6 M4 12 H13.5 M16.5 12 H20 O15 12 1.6 M4 17 H6.5 M9.5 17 H20 O8 17 1.6"
    ),
    "list": Glyph(
      stroke: "M9 7 H19.5 M9 12 H19.5 M9 17 H19.5", fill: "O5 7 1.1 O5 12 1.1 O5 17 1.1"),
    "grid": Glyph(
      stroke: "R4 4 6.5 6.5 1.5 R13.5 4 6.5 6.5 1.5 R4 13.5 6.5 6.5 1.5 R13.5 13.5 6.5 6.5 1.5"),
    "handle": Glyph(stroke: "M5.5 10 H18.5 M5.5 14 H18.5"),
    "calendar": Glyph(stroke: "R4 5.5 16 14.5 2 M4 10 H20 M8.5 3.5 V7 M15.5 3.5 V7"),
    "clock": Glyph(stroke: "O12 12 9 M12 7.5 V12 L15 14"),
    "hourglass": Glyph(
      stroke:
        "M7 4 H17 M7 20 H17 M8 4 C8 8 12 10 12 12 C12 14 8 16 8 20 M16 4 C16 8 12 10 12 12 C12 14 16 16 16 20"
    ),
    "star": Glyph(
      stroke:
        "M12 4 L14.4 9 L19.8 9.6 L15.8 13.3 L16.9 18.7 L12 16 L7.1 18.7 L8.2 13.3 L4.2 9.6 L9.6 9 Z"
    ),
    "heart": Glyph(
      stroke:
        "M12 19.5 C12 19.5 4 15 4 9.5 C4 7 6 5 8.3 5 C9.9 5 11.3 5.9 12 7.2 C12.7 5.9 14.1 5 15.7 5 C18 5 20 7 20 9.5 C20 15 12 19.5 12 19.5 Z"
    ),
    "tag": Glyph(stroke: "M4.5 4.5 H11.5 L19.5 12.5 L12.5 19.5 L4.5 11.5 Z", fill: "O8.5 8.5 1.2"),
    "trophy": Glyph(
      stroke:
        "M8 4.5 H16 V10 C16 12.2 14.2 14 12 14 C9.8 14 8 12.2 8 10 Z M12 14 V17.5 M8.5 20 H15.5 M8 6.5 H5 C5 8.7 6.3 10 8 10.3 M16 6.5 H19 C19 8.7 17.7 10 16 10.3"
    ),
    "gift": Glyph(
      stroke:
        "R4 8.5 16 3.5 1 R5.5 12 13 8 1 M12 8.5 V20 M12 8.5 C10.5 5 7.5 5.5 8.3 7.4 C8.8 8.2 10.4 8.5 12 8.5 C13.6 8.5 15.2 8.2 15.7 7.4 C16.5 5.5 13.5 5 12 8.5"
    ),
    "flame": Glyph(
      stroke:
        "M12 20.5 C8.4 20.5 6 18 6 14.5 C6 10.5 9.5 9 10 4 C13.5 6 18 9.5 18 14.5 C18 18 15.6 20.5 12 20.5 Z"
    ),
    "bolt": Glyph(stroke: "M13 3.5 L5.5 13.5 H11.5 L10.5 20.5 L18.5 10.5 H12.5 Z"),
    "leaf": Glyph(stroke: "M5 19 C5 11 10 5.5 19 5 C19 13.5 13.5 19 5 19 Z M5 19 L12 12"),
    "lightbulb": Glyph(
      stroke:
        "M9.5 20.5 H14.5 M9 14.6 C7.3 13.4 6.5 11.7 6.5 10 C6.5 7 9 4.5 12 4.5 C15 4.5 17.5 7 17.5 10 C17.5 11.7 16.7 13.4 15 14.6 V17.5 H9 Z"
    ),
    "music": Glyph(stroke: "M9 17.5 V5.5 L18.5 3.5 V15.5 O7 17.5 2 O16.5 15.5 2"),
    "photo": Glyph(
      stroke: "R3.5 5 17 14 2 O9 10 1.5 M3.5 16.5 L8.5 12.5 L13.5 16.5 L16 14.5 L20.5 18"),
    "link": Glyph(
      stroke:
        "M10.5 13.5 C9.4 12.4 9.4 10.6 10.5 9.5 L13 7 C14.1 5.9 15.9 5.9 17 7 C18.1 8.1 18.1 9.9 17 11 L15.8 12.2 M13.5 10.5 C14.6 11.6 14.6 13.4 13.5 14.5 L11 17 C9.9 18.1 8.1 18.1 7 17 C5.9 15.9 5.9 14.1 7 13 L8.2 11.8"
    ),
    "code": Glyph(stroke: "M8 7 L3 12 L8 17 M16 7 L21 12 L16 17 M13.5 5 L10.5 19"),

    "waveform": Glyph(stroke: "M4 10 V14 M8 7 V17 M12 4.5 V19.5 M16 8 V16 M20 10.5 V13.5"),
    "captions": Glyph(
      stroke:
        "M6 4.5 H18 C19.4 4.5 20.5 5.6 20.5 7 V14.5 C20.5 15.9 19.4 17 18 17 H11.5 L7.5 20 V17 H6 C4.6 17 3.5 15.9 3.5 14.5 V7 C3.5 5.6 4.6 4.5 6 4.5 Z M7.5 9.5 H16.5 M7.5 12.5 H13"
    ),
    "speaker": Glyph(
      stroke:
        "M4 9.5 H7.5 L12 5.5 V18.5 L7.5 14.5 H4 Z M15.5 9 C16.5 10.2 16.5 13.8 15.5 15 M18 6.5 C20.3 9 20.3 15 18 17.5"
    ),
    "speakerMute": Glyph(
      stroke: "M4 9.5 H7.5 L12 5.5 V18.5 L7.5 14.5 H4 Z M15.5 9.5 L20.5 14.5 M20.5 9.5 L15.5 14.5"),
    "moon": Glyph(
      stroke:
        "M19.5 14.5 C18.5 14.8 17.5 15 16.5 15 C12.4 15 9 11.6 9 7.5 C9 6.3 9.3 5.2 9.8 4.2 C6.7 5.2 4.5 8.1 4.5 11.5 C4.5 15.9 8.1 19.5 12.5 19.5 C15.6 19.5 18.3 17.6 19.5 14.5 Z"
    ),
    "pipEnter": Glyph(stroke: "R3.5 5 17 14 2 R11.5 11.5 6 4.5 1"),
    "pipExit": Glyph(stroke: "R3.5 5 17 14 2 M8 9 L12 13 M8 12.5 V9 H11.5"),
    "aspect": Glyph(stroke: "R3.5 6 17 12 2 M7.5 11 V9.5 H9.5 M16.5 13 V14.5 H14.5"),
    "eye": Glyph(
      stroke:
        "M2.5 12 C4.5 7.8 8 5.5 12 5.5 C16 5.5 19.5 7.8 21.5 12 C19.5 16.2 16 18.5 12 18.5 C8 18.5 4.5 16.2 2.5 12 Z O12 12 3"
    ),
    "eyeSlash": Glyph(
      stroke:
        "M9.9 5.8 C10.6 5.6 11.3 5.5 12 5.5 C16 5.5 19.5 7.8 21.5 12 C20.9 13.3 20.1 14.4 19.2 15.3 M16.4 17.4 C15.1 18.1 13.6 18.5 12 18.5 C8 18.5 4.5 16.2 2.5 12 C3.4 10.1 4.6 8.6 6.1 7.5 M10 10 C9.4 10.5 9 11.2 9 12 C9 13.7 10.3 15 12 15 C12.8 15 13.5 14.6 14 14.1 M4 4 L20 20"
    ),

    "server": Glyph(stroke: "R4 4.5 16 6 1.5 R4 13.5 16 6 1.5", fill: "O7.5 7.5 1 O7.5 16.5 1"),
    "drive": Glyph(stroke: "R3.5 7 17 10 2 M6.5 14 H12", fill: "O17 14 1"),
    "cpu": Glyph(
      stroke:
        "R6.5 6.5 11 11 1.5 R9.5 9.5 5 5 0.5 M9.5 3.5 V6.5 M14.5 3.5 V6.5 M9.5 17.5 V20.5 M14.5 17.5 V20.5 M3.5 9.5 H6.5 M3.5 14.5 H6.5 M17.5 9.5 H20.5 M17.5 14.5 H20.5"
    ),
    "computer": Glyph(stroke: "R3 4.5 18 12 2 M9 20 H15 M12 16.5 V20"),
    "devices": Glyph(
      stroke:
        "M15 15.5 H4.5 C3.7 15.5 3 14.8 3 14 V6.5 C3 5.7 3.7 5 4.5 5 H16 C16.8 5 17.5 5.7 17.5 6.5 V8 M1.5 18.5 H14 R17 9.5 5.5 10 1.2"
    ),
    "phone": Glyph(stroke: "R6.5 3.5 11 17 2", fill: "O12 17.5 0.9"),
    "window": Glyph(stroke: "R3.5 4.5 17 15 2 M3.5 8.5 H20.5"),
    "globe": Glyph(
      stroke:
        "O12 12 9 M3 12 H21 M12 3 C9.5 5.5 8.5 8.7 8.5 12 C8.5 15.3 9.5 18.5 12 21 C14.5 18.5 15.5 15.3 15.5 12 C15.5 8.7 14.5 5.5 12 3 Z"
    ),
    "compass": Glyph(stroke: "O12 12 9 M15.5 8.5 L13.5 13.5 L8.5 15.5 L10.5 10.5 Z"),
    "wifi": Glyph(
      stroke:
        "M3 9.5 C8 5 16 5 21 9.5 M6 12.8 C9.4 9.8 14.6 9.8 18 12.8 M9 16 C10.7 14.6 13.3 14.6 15 16",
      fill: "O12 19 1.1"),
    "wifiSlash": Glyph(
      stroke:
        "M3 9.5 C4.6 8 6.5 7 8.5 6.4 M14 6 C16.6 6.4 19 7.6 21 9.5 M6 12.8 C7.2 11.7 8.7 11 10.2 10.6 M9 16 C10.7 14.6 13.3 14.6 15 16 M4 4 L20 20",
      fill: "O12 19 1.1"),
    "power": Glyph(
      stroke:
        "M12 3.5 V11 M7 6.5 C5.2 7.9 4 10 4 12.5 C4 16.9 7.6 20.5 12 20.5 C16.4 20.5 20 16.9 20 12.5 C20 10 18.8 7.9 17 6.5"
    ),
    "lock": Glyph(
      stroke: "R5.5 10.5 13 9.5 2 M8.5 10.5 V8 C8.5 6 10 4.5 12 4.5 C14 4.5 15.5 6 15.5 8 V10.5"),
    "lockOpen": Glyph(
      stroke: "R5.5 10.5 13 9.5 2 M8.5 10.5 V8 C8.5 6 10 4.5 12 4.5 C13.6 4.5 14.9 5.5 15.3 7"),
    "shield": Glyph(
      stroke: "M12 3.5 L19 6.2 V11.5 C19 15.8 16.1 19 12 20.5 C7.9 19 5 15.8 5 11.5 V6.2 Z"),
    "shieldCheck": Glyph(
      stroke:
        "M12 3.5 L19 6.2 V11.5 C19 15.8 16.1 19 12 20.5 C7.9 19 5 15.8 5 11.5 V6.2 Z M9 12 L11.2 14.2 L15.2 10"
    ),
    "shieldWarning": Glyph(
      stroke:
        "M12 3.5 L19 6.2 V11.5 C19 15.8 16.1 19 12 20.5 C7.9 19 5 15.8 5 11.5 V6.2 Z M12 8.5 V12.3",
      fill: "O12 15.3 1.05"),
    "key": Glyph(stroke: "O8 15.5 3.5 M10.5 13 L19.5 4 M16.5 7 L19 9.5 M14.5 9 L16.5 11"),
    "pencil": Glyph(stroke: "M15.5 4.5 L19.5 8.5 L8.5 19.5 H4.5 V15.5 Z M13 7 L17 11"),
    "trash": Glyph(
      stroke:
        "M4.5 6.5 H19.5 M9.5 6.5 V4.5 H14.5 V6.5 M6.5 6.5 L7.5 19.5 H16.5 L17.5 6.5 M10.5 10 V16 M13.5 10 V16"
    ),
    "copy": Glyph(
      stroke:
        "R8.5 8.5 11 12 2 M15.5 5.5 V5 C15.5 4.2 14.8 3.5 14 3.5 H6 C5.2 3.5 4.5 4.2 4.5 5 V15 C4.5 15.8 5.2 16.5 6 16.5 H6.5"
    ),
    "doc": Glyph(
      stroke:
        "M6.5 3.5 H13.5 L18.5 8.5 V19 C18.5 19.8 17.8 20.5 17 20.5 H6.5 C5.7 20.5 5 19.8 5 19 V5 C5 4.2 5.7 3.5 6.5 3.5 Z M13.5 3.5 V8.5 H18.5"
    ),
    "docText": Glyph(
      stroke:
        "M6.5 3.5 H13.5 L18.5 8.5 V19 C18.5 19.8 17.8 20.5 17 20.5 H6.5 C5.7 20.5 5 19.8 5 19 V5 C5 4.2 5.7 3.5 6.5 3.5 Z M13.5 3.5 V8.5 H18.5 M8.5 12.5 H15 M8.5 16 H15"
    ),
    "folder": Glyph(
      stroke:
        "M3.5 7 C3.5 6.2 4.2 5.5 5 5.5 H9.5 L11.5 7.5 H19 C19.8 7.5 20.5 8.2 20.5 9 V17.5 C20.5 18.3 19.8 19 19 19 H5 C4.2 19 3.5 18.3 3.5 17.5 Z"
    ),
    "folderAdd": Glyph(
      stroke:
        "M3.5 7 C3.5 6.2 4.2 5.5 5 5.5 H9.5 L11.5 7.5 H19 C19.8 7.5 20.5 8.2 20.5 9 V17.5 C20.5 18.3 19.8 19 19 19 H5 C4.2 19 3.5 18.3 3.5 17.5 Z M12 10.5 V16 M9.25 13.25 H14.75"
    ),
    "box": Glyph(
      stroke:
        "M12 3.5 L19.5 7.5 V16.5 L12 20.5 L4.5 16.5 V7.5 Z M4.5 7.5 L12 11.5 L19.5 7.5 M12 11.5 V20.5"
    ),
    "book": Glyph(
      stroke:
        "M6 4.5 H17.5 V19.5 H6 C5.2 19.5 4.5 18.8 4.5 18 V6 C4.5 5.2 5.2 4.5 6 4.5 Z M4.5 16.5 C4.5 15.7 5.2 15 6 15 H17.5"
    ),
    "health": Glyph(stroke: "M3.5 12 H8 L10 7 L14 17 L16 12 H20.5"),
    "gauge": Glyph(
      stroke: "M3.5 17 C3.5 12.3 7.3 8.5 12 8.5 C16.7 8.5 20.5 12.3 20.5 17 M12 17 L15.5 12.5"),
    "wrench": Glyph(
      stroke:
        "M14.5 6.5 C14.5 4.8 15.9 3.5 17.5 3.5 C18 3.5 18.4 3.6 18.8 3.8 L16.5 6 L18 7.5 L20.2 5.2 C20.4 5.6 20.5 6 20.5 6.5 C20.5 8.2 19.2 9.5 17.5 9.5 C17.1 9.5 16.7 9.4 16.4 9.3 L7.7 18 C7 18.7 5.9 18.7 5.2 18 C4.6 17.3 4.6 16.2 5.2 15.6 L14 6.9"
    ),
    "building": Glyph(
      stroke:
        "M5 20.5 V5.5 H13.5 V20.5 M13.5 9.5 H19 V20.5 M3 20.5 H21 M8 9 H10.5 M8 12.5 H10.5 M8 16 H10.5 M16 13 H16.5 M16 16.5 H16.5"
    ),
    "keyboard": Glyph(
      stroke: "R3 6 18 12 2 M7.5 14.5 H16.5", fill: "O7 10 0.9 O10.3 10 0.9 O13.7 10 0.9 O17 10 0.9"
    ),
  ]

  /// SF Symbol names used across the app, mapped to the glyph that replaces them.
  static let aliases: [String: String] = [
    "play.fill": "play", "pause.fill": "pause", "ellipsis": "more", "ellipsis.circle": "moreCircle",
    "play.circle": "playCircle", "play.circle.fill": "playCircle",
    "pause.circle": "pauseCircle", "pause.circle.fill": "pauseCircle",
    "play.rectangle": "playRectangle", "play.rectangle.fill": "playRectangle",
    "play.rectangle.on.rectangle": "playRectangle",
    "play.rectangle.on.rectangle.fill": "playRectangle",
    "forward.end": "skipForward", "forward.end.fill": "skipForward",
    "backward.end.fill": "skipBack",
    "checkmark": "check", "checkmark.circle": "checkCircle", "checkmark.circle.fill": "checkCircle",
    "checkmark.seal": "checkCircle", "checklist": "list",
    "xmark": "xmark", "xmark.circle": "xCircle", "xmark.circle.fill": "xCircle",
    "xmark.octagon.fill": "errorOctagon", "exclamationmark.octagon.fill": "errorOctagon",
    "plus": "plus", "minus": "minus", "plus.circle": "plusCircle", "plus.circle.fill": "plusCircle",
    "minus.circle": "minusCircle", "minus.circle.fill": "minusCircle",
    "circle": "circle", "circle.fill": "circleFill", "circle.dashed": "circle",
    "largecircle.fill.circle": "radioOn",
    "exclamationmark.triangle": "warning", "exclamationmark.triangle.fill": "warning",
    "exclamationmark": "exclamationCircle", "exclamationmark.circle": "exclamationCircle",
    "info.circle": "info", "questionmark.circle": "question", "questionmark.folder": "question",
    "questionmark.document": "question",
    "chevron.right": "chevronRight", "chevron.left": "chevronLeft", "chevron.down": "chevronDown",
    "chevron.up": "chevronUp", "chevron.up.chevron.down": "chevronUpDown",
    "chevron.compact.right": "chevronRight", "chevron.compact.left": "chevronLeft",
    "chevron.right.circle.fill": "arrowRightCircle", "arrow.right.circle.fill": "arrowRightCircle",
    "arrow.right": "arrowRight", "arrow.left": "arrowLeft", "arrow.up": "arrowUp",
    "arrow.down": "arrowDown", "arrow.up.arrow.down": "arrowUpDown",
    "arrow.down.circle": "download", "arrow.down.circle.fill": "download",
    "arrow.down.circle.dotted": "download",
    "square.and.arrow.down": "download", "square.and.arrow.up": "share",
    "arrow.up.right.square": "externalLink",
    "arrow.uturn.backward": "uturnBack", "arrow.uturn.forward": "uturnForward",
    "arrow.uturn.right.circle": "uturnForward", "return": "return",
    "arrow.clockwise": "refresh", "arrow.clockwise.circle": "refresh", "rotate.right": "refresh",
    "goforward": "refresh", "gobackward": "counterclockwise",
    "arrow.counterclockwise": "counterclockwise",
    "arrow.triangle.2.circlepath": "sync", "exclamationmark.arrow.triangle.2.circlepath": "sync",
    "clock.arrow.circlepath": "history",
    "arrow.up.left.and.arrow.down.right": "expand",
    "arrow.down.right.and.arrow.up.left": "collapse",
    "delete.left": "deleteLeft",
    "house": "house", "house.fill": "house", "rectangle.stack": "library",
    "rectangle.stack.fill": "library", "square.stack": "library", "film.stack": "library",
    "square.stack.3d.up": "collection", "square.stack.3d.up.fill": "collection",
    "square.stack.3d.up.slash": "collection", "square.stack.3d.down.right": "collection",
    "rectangle.stack.badge.plus": "collectionAdd", "plus.rectangle.on.rectangle": "collectionAdd",
    "bookmark": "bookmark", "bookmark.fill": "bookmark", "bookmark.slash": "bookmarkSlash",
    "person": "person", "person.fill": "person", "person.badge.key": "person",
    "person.badge.plus": "personAdd",
    "person.2": "people", "person.2.fill": "people", "person.2.circle": "people",
    "figure.and.child.holdinghands": "people",
    "person.crop.circle": "personCircle", "person.crop.circle.fill": "personCircle",
    "person.crop.circle.badge.questionmark": "personCircle",
    "sparkles": "sparkles", "sparkle": "sparkles", "wand.and.stars": "sparkles",
    "sparkles.rectangle.stack": "sparkles", "sparkles.square.filled.on.square": "sparkles",
    "tv": "tv", "tv.fill": "tv", "appletv.fill": "tv", "tv.and.mediabox": "tv",
    "film": "film", "film.fill": "film", "list.and.film": "list",
    "chart.bar.xaxis": "chart", "chart.bar.fill": "chart", "chart.bar": "chart",
    "magnifyingglass": "search", "doc.text.magnifyingglass": "search",
    "rectangle.and.text.magnifyingglass": "search", "text.magnifyingglass": "search",
    "line.3.horizontal.decrease": "filter",
    "line.3.horizontal.decrease.circle": "filter",
    "line.3.horizontal.decrease.circle.fill": "filter",
    "number": "hash",
    "hand.raised.fill": "hand", "hand.point.up.left": "hand",
    "gearshape": "gear", "gearshape.fill": "gear", "sidebar.left": "sidebar",
    "paintpalette": "palette", "slider.horizontal.3": "slider",
    "slider.horizontal.below.rectangle": "slider",
    "list.bullet.rectangle": "list", "text.alignleft": "list", "list.bullet": "list",
    "square.grid.2x2.fill": "grid", "square.grid.2x2": "grid", "equal": "handle",
    "calendar": "calendar", "clock": "clock", "clock.fill": "clock", "hourglass": "hourglass",
    "star": "star", "star.fill": "star", "star.slash": "star", "text.badge.star": "star",
    "heart.fill": "heart", "heart.text.square": "heart", "tag": "tag",
    "trophy.fill": "trophy", "gift": "gift", "flame.fill": "flame", "bolt": "bolt",
    "bolt.fill": "bolt",
    "leaf": "leaf", "lightbulb": "lightbulb", "music.note": "music",
    "photo": "photo", "photo.fill": "photo", "photo.on.rectangle": "photo", "photo.stack": "photo",
    "link": "link", "chevron.left.forwardslash.chevron.right": "code",
    "waveform": "waveform", "waveform.badge.mic": "waveform",
    "captions.bubble": "captions", "captions.bubble.fill": "captions",
    "character.bubble": "captions", "character.bubble.fill": "captions",
    "text.bubble": "captions", "rectangle.3.group.bubble": "captions",
    "speaker.wave.2.fill": "speaker", "speaker.slash.fill": "speakerMute",
    "moon.fill": "moon", "moon.zzz": "moon", "moon.zzz.fill": "moon", "moon.stars.fill": "moon",
    "pip.enter": "pipEnter", "pip.exit": "pipExit", "aspectratio.fill": "aspect",
    "eye": "eye", "eye.slash": "eyeSlash",
    "server.rack": "server", "externaldrive": "drive", "externaldrive.fill": "drive",
    "externaldrive.badge.exclamationmark": "drive", "externaldrive.badge.checkmark": "drive",
    "externaldrive.badge.xmark": "drive",
    "externaldrive.fill.badge.plus": "drive", "externaldrive.connected.to.line.below": "drive",
    "internaldrive": "drive", "cpu": "cpu", "cpu.fill": "cpu",
    "macstudio.fill": "computer", "display": "computer", "desktopcomputer": "computer",
    "macwindow": "window", "macwindow.badge.plus": "window",
    "laptopcomputer.and.iphone": "devices",
    "iphone.badge.checkmark": "phone", "ipad.badge.checkmark": "phone",
    "network": "globe", "network.slash": "wifiSlash", "safari": "compass",
    "safari.fill": "compass", "wifi": "wifi", "wifi.slash": "wifiSlash",
    "wifi.exclamationmark": "wifiSlash", "power": "power",
    "lock.fill": "lock", "lock": "lock", "lock.open": "lockOpen", "lock.shield": "shield",
    "checkmark.shield": "shieldCheck", "exclamationmark.shield": "shieldWarning",
    "key": "key", "key.fill": "key",
    "pencil": "pencil", "trash": "trash",
    "doc.on.doc": "copy", "arrow.right.doc.on.clipboard": "copy",
    "doc": "doc", "doc.text": "docText", "doc.zipper": "doc", "doc.badge.ellipsis": "doc",
    "doc.badge.arrow.up": "doc", "character.cursor.ibeam": "docText",
    "folder": "folder", "folder.fill": "folder", "folder.badge.plus": "folderAdd",
    "folder.badge.questionmark": "folder",
    "shippingbox": "box", "shippingbox.and.arrow.backward": "box", "airplane.departure": "box",
    "character.book.closed": "book", "stethoscope": "health",
    "gauge.with.dots.needle.50percent": "gauge", "gauge.with.needle": "gauge",
    "speedometer": "gauge",
    "wrench.and.screwdriver": "wrench", "hammer.fill": "wrench", "building.2": "building",
    "keyboard.fill": "keyboard", "textformat": "docText", "house.lodge.fill": "house",
  ]

  /// The glyph for an SF Symbol name or a glyph name, or nil to fall back to the SF Symbol.
  static func glyph(for name: String) -> Glyph? {
    glyphs[aliases[name] ?? name]
  }
}

/// A Tarven icon that takes the size of the text around it, like an SF Symbol: set it with
/// `.font(…)`, or give `size` for a fixed square. Names without a drawn glyph fall back to the
/// SF Symbol, so a missing icon never leaves a gap.
struct TarvenIcon: View {
  let name: String
  var size: CGFloat? = nil

  nonisolated init(_ name: String, size: CGFloat? = nil) {
    self.name = name
    self.size = size
  }

  var body: some View {
    if let glyph = TarvenIconSet.glyph(for: name) {
      if let size {
        TarvenGlyphView(glyph: glyph).frame(width: size, height: size)
      } else {
        TarvenFontSquare {
          Text(verbatim: "X").hidden().accessibilityHidden(true)
          TarvenGlyphView(glyph: glyph)
        }
      }
    } else {
      Image(systemName: name)
    }
  }
}

/// Sizes its second view to a square as tall as one line of the first (hidden) text, so an icon
/// follows `.font` like a symbol does.
private struct TarvenFontSquare: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let side = subviews.first?.sizeThatFits(.unspecified).height ?? 18
    return CGSize(width: side, height: side)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let side = min(bounds.width, bounds.height)
    for (index, subview) in subviews.enumerated() {
      subview.place(
        at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
        proposal: index == 0 ? .unspecified : ProposedViewSize(width: side, height: side))
    }
  }
}

private struct TarvenGlyphView: View {
  let glyph: TarvenIconSet.Glyph

  var body: some View {
    GeometryReader { geometry in
      let side = min(geometry.size.width, geometry.size.height)
      ZStack {
        if !glyph.stroke.isEmpty {
          TarvenIconPath(data: glyph.stroke)
            .stroke(
              style: StrokeStyle(lineWidth: 1.75 * side / 24, lineCap: .round, lineJoin: .round))
        }
        if !glyph.fill.isEmpty {
          TarvenIconPath(data: glyph.fill).fill()
        }
      }
      .frame(width: side, height: side)
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
    .accessibilityHidden(true)
  }
}

/// Reads the icon path data on the 24 grid and scales it to the rect.
struct TarvenIconPath: Shape {
  let data: String

  func path(in rect: CGRect) -> Path {
    let scale = min(rect.width, rect.height) / 24
    let origin = CGPoint(
      x: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
    func point(_ x: Double, _ y: Double) -> CGPoint {
      CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }
    var path = Path()
    let tokens = Self.tokens(data)
    var index = 0
    var command: Character = "M"
    var current = CGPoint.zero
    func number() -> Double {
      defer { index += 1 }
      return index < tokens.count ? Double(tokens[index]) ?? 0 : 0
    }
    while index < tokens.count {
      if let first = tokens[index].first, first.isLetter {
        command = first
        index += 1
      }
      switch command {
      case "M":
        let (x, y) = (number(), number())
        path.move(to: point(x, y))
        current = CGPoint(x: x, y: y)
        command = "L"
      case "L":
        let (x, y) = (number(), number())
        path.addLine(to: point(x, y))
        current = CGPoint(x: x, y: y)
      case "H":
        let x = number()
        path.addLine(to: point(x, current.y))
        current.x = x
      case "V":
        let y = number()
        path.addLine(to: point(current.x, y))
        current.y = y
      case "C":
        let (x1, y1, x2, y2, x, y) = (number(), number(), number(), number(), number(), number())
        path.addCurve(to: point(x, y), control1: point(x1, y1), control2: point(x2, y2))
        current = CGPoint(x: x, y: y)
      case "Z":
        path.closeSubpath()
      case "O":
        let (cx, cy, r) = (number(), number(), number())
        path.addEllipse(
          in: CGRect(
            x: origin.x + (cx - r) * scale, y: origin.y + (cy - r) * scale,
            width: 2 * r * scale, height: 2 * r * scale))
      case "R":
        let (x, y, w, h, r) = (number(), number(), number(), number(), number())
        path.addRoundedRect(
          in: CGRect(
            x: origin.x + x * scale, y: origin.y + y * scale, width: w * scale,
            height: h * scale),
          cornerSize: CGSize(width: r * scale, height: r * scale), style: .continuous)
      default:
        index += 1
      }
    }
    return path
  }

  /// Splits "M8 5.2 C8 4.6" into ["M", "8", "5.2", "C", "8", "4.6"].
  static func tokens(_ data: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    for character in data {
      if character.isLetter {
        if !current.isEmpty { tokens.append(current) }
        tokens.append(String(character))
        current = ""
      } else if character == " " || character == "," {
        if !current.isEmpty { tokens.append(current) }
        current = ""
      } else {
        current.append(character)
      }
    }
    if !current.isEmpty { tokens.append(current) }
    return tokens
  }
}

extension Label where Title == Text, Icon == TarvenIcon {
  /// A label with a Tarven icon. Menus, context menus and tab bars keep `systemImage:`, because
  /// the system draws those and shows only symbol images.
  nonisolated init(_ titleKey: LocalizedStringKey, tarvenIcon name: String) {
    self.init {
      Text(titleKey)
    } icon: {
      TarvenIcon(name)
    }
  }

  @_disfavoredOverload
  nonisolated init<S: StringProtocol>(_ title: S, tarvenIcon name: String) {
    self.init {
      Text(title)
    } icon: {
      TarvenIcon(name)
    }
  }
}
