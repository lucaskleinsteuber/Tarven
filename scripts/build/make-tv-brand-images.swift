#!/usr/bin/swift  // Draws the Apple TV app icon layers (flat slate back, transparent middle, white Cabin mark front)  // and the Top Shelf images (flat slate with white Cabin mark and "Tarven" in Schibsted Grotesk 500)
// per DESIGN.md. No window opens.
//   swift scripts/build/make-tv-brand-images.swift <brandassets folder>
import AppKit
import CoreText
import Foundation

guard CommandLine.arguments.count == 2 else {
  fputs(
    "Usage: swift scripts/build/make-tv-brand-images.swift <App Icon & Top Shelf Image.brandassets>\n",
    stderr)
  exit(2)
}
let assets = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

// The Cabin mark from DESIGN.md, drawn on a 32-unit grid (even-odd fill rule).
let cabinSource =
  "M16 2.5 L29 12.5 H26 V20.5 H6 V12.5 H3 Z M13.6 11.2 V18.8 L19.7 15 Z "
  + "M6 22.5 H26 V24.1 L19.6 27.7 L17.7 26.6 L15.7 30.5 L6 24.1 Z"

let slateHex: UInt32 = 0x1C262E
let whiteHex: UInt32 = 0xFFFFFF

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
    blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Parses absolute M, L, H, V, Z commands on the 32-unit grid into a CGPath in image pixels.
func cabinPath(center: CGPoint, side: CGFloat) -> CGPath {
  let path = CGMutablePath()
  let scale = side / 32
  let originX = center.x - 16 * scale
  let originY = center.y - 16 * scale
  var tokens = cabinSource.replacingOccurrences(of: ",", with: " ")
    .split(separator: " ").map(String.init)[...]
  var current = CGPoint.zero
  var command = "M"
  func number() -> CGFloat { CGFloat(Double(tokens.popFirst() ?? "0") ?? 0) }
  func map(_ p: CGPoint) -> CGPoint {
    CGPoint(x: originX + p.x * scale, y: originY + p.y * scale)
  }
  while let token = tokens.first {
    if let letter = token.first, letter.isLetter {
      command = String(letter)
      tokens.removeFirst()
      let rest = token.dropFirst()
      if !rest.isEmpty { tokens.insert(String(rest), at: tokens.startIndex) }
      if command == "Z" {
        path.closeSubpath()
        continue
      }
    }
    switch command {
    case "M":
      current = CGPoint(x: number(), y: number())
      path.move(to: map(current))
      command = "L"
    case "L":
      current = CGPoint(x: number(), y: number())
      path.addLine(to: map(current))
    case "H":
      current.x = number()
      path.addLine(to: map(current))
    case "V":
      current.y = number()
      path.addLine(to: map(current))
    default:
      tokens.removeFirst()
    }
  }
  return path
}

/// Registers the bundled Schibsted Grotesk variable font and returns a weight-500 CTFont.
func wordmarkFont(size: CGFloat) -> CTFont {
  let scriptDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
  let repoRoot = scriptDir.deletingLastPathComponent().deletingLastPathComponent()
  let candidates = [
    repoRoot.appendingPathComponent("clients/tvos/TarvenTV/Fonts/SchibstedGrotesk-Variable.ttf"),
    repoRoot.appendingPathComponent("clients/macos/Tarven/Fonts/SchibstedGrotesk-Variable.ttf"),
  ]
  for url in candidates where FileManager.default.fileExists(atPath: url.path) {
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)
      as? [CTFontDescriptor],
      let base = descriptors.first
    {
      let wghtAxis = NSNumber(value: 0x7767_6874)  // 'wght'
      let attrs: [CFString: Any] = [
        kCTFontVariationAttribute: [wghtAxis: NSNumber(value: 500.0)]
      ]
      let weighted = CTFontDescriptorCreateCopyWithAttributes(base, attrs as CFDictionary)
      return CTFontCreateWithFontDescriptor(weighted, size, nil)
    }
  }
  return NSFont.systemFont(ofSize: size, weight: .medium) as CTFont
}

/// Draws into a canvas whose y axis points down, like SVG, and saves a PNG.
func render(width: Int, height: Int, opaque: Bool = false, to url: URL, _ draw: (CGContext) -> Void)
{
  let alphaInfo: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
  let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: alphaInfo.rawValue)!
  context.translateBy(x: 0, y: CGFloat(height))
  context.scaleBy(x: 1, y: -1)
  draw(context)
  let image = context.makeImage()!
  let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, image, nil)
  guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(url.path)") }
}

func fillCabin(_ context: CGContext, center: CGPoint, side: CGFloat) {
  context.saveGState()
  context.addPath(cabinPath(center: center, side: side))
  context.setFillColor(color(whiteHex))
  context.fillPath(using: .evenOdd)
  context.restoreGState()
}

// App icon layers: solid slate Back, transparent Middle, white Cabin Front.
for (stack, base) in [("App Icon - Large", (1280, 768)), ("App Icon - Small", (400, 240))] {
  for (suffix, factor) in stack.hasSuffix("Large") ? [("", 1)] : [("", 1), ("@2x", 2)] {
    let width = base.0 * factor
    let height = base.1 * factor
    let side = CGFloat(height) * 0.58
    let center = CGPoint(x: CGFloat(width) / 2, y: CGFloat(height) / 2)

    let backURL = assets.appendingPathComponent(
      "\(stack).imagestack/Back.imagestacklayer/Content.imageset/Tarven\(suffix).png")
    render(width: width, height: height, opaque: true, to: backURL) { context in
      context.setFillColor(color(slateHex))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    let middleURL = assets.appendingPathComponent(
      "\(stack).imagestack/Middle.imagestacklayer/Content.imageset/Tarven\(suffix).png")
    render(width: width, height: height, to: middleURL) { _ in }

    let frontURL = assets.appendingPathComponent(
      "\(stack).imagestack/Front.imagestacklayer/Content.imageset/Tarven\(suffix).png")
    render(width: width, height: height, to: frontURL) { context in
      fillCabin(context, center: center, side: side)
    }
  }
}

// Top Shelf: flat slate canvas with the white Cabin mark and "Tarven" in Schibsted Grotesk 500.
for (set, base) in [("Top Shelf Image", (1920, 720)), ("Top Shelf Image Wide", (2320, 720))] {
  for (suffix, factor) in [("", 1), ("@2x", 2)] {
    let width = CGFloat(base.0 * factor)
    let height = CGFloat(base.1 * factor)
    let unit = height / 720
    let font = wordmarkFont(size: 148 * unit)
    let name = NSAttributedString(
      string: "Tarven",
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(whiteHex),
      ])
    let line = CTLineCreateWithAttributedString(name)
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    let nameWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
    let capHeight = CTFontGetCapHeight(font)
    let markSide = 216 * unit
    let markVisualWidth = markSide * (26.0 / 32.0)
    let gap = 52 * unit
    let totalWidth = markVisualWidth + gap + nameWidth
    let startX = (width - totalWidth) / 2
    let markCenter = CGPoint(x: startX + markVisualWidth / 2, y: height / 2)
    let url = assets.appendingPathComponent("\(set).imageset/Tarven\(suffix).png")
    render(width: Int(width), height: Int(height), opaque: true, to: url) { context in
      context.setFillColor(color(slateHex))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      fillCabin(context, center: markCenter, side: markSide)
      // Text draws with y up: flip back for the name, optically centered on cap height.
      context.saveGState()
      context.textMatrix = .identity
      context.translateBy(x: startX + markVisualWidth + gap, y: height / 2 + capHeight / 2)
      context.scaleBy(x: 1, y: -1)
      CTLineDraw(line, context)
      context.restoreGState()
    }
  }
}
print("Drew the Apple TV icon layers and Top Shelf images.")
