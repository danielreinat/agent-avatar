import AppKit
import Foundation

let arguments = CommandLine.arguments

guard arguments.count == 3 || arguments.count == 4 else {
  fputs("Usage: render-app-icon.swift INPUT.svg OUTPUT.png [OUTPUT.icns]\n", stderr)
  exit(64)
}

let input = arguments[1]
let output = arguments[2]
let icnsOutput = arguments.count == 4 ? arguments[3] : nil

guard let source = NSImage(contentsOfFile: input) else {
  fputs("Could not load \(input)\n", stderr)
  exit(65)
}

func renderPNG(pixels: Int) -> Data? {
  let canvas = NSRect(x: 0, y: 0, width: pixels, height: pixels)

  guard
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: pixels,
      pixelsHigh: pixels,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bitmapFormat: [],
      bytesPerRow: 0,
      bitsPerPixel: 0
    ),
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
  else {
    return nil
  }

  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context
  context.imageInterpolation = .high
  NSColor.clear.setFill()
  canvas.fill(using: .copy)
  source.draw(in: canvas, from: .zero, operation: .sourceOver, fraction: 1)
  context.flushGraphics()
  NSGraphicsContext.restoreGraphicsState()
  return bitmap.representation(using: .png, properties: [:])
}

func appendUInt32(_ value: UInt32, to data: inout Data) {
  var bigEndian = value.bigEndian
  withUnsafeBytes(of: &bigEndian) { data.append(contentsOf: $0) }
}

func makeICNS() -> Data? {
  let variants: [(type: String, pixels: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
  ]
  var body = Data()

  for variant in variants {
    guard let png = renderPNG(pixels: variant.pixels) else { return nil }
    body.append(contentsOf: variant.type.utf8)
    appendUInt32(UInt32(png.count + 8), to: &body)
    body.append(png)
  }

  var result = Data("icns".utf8)
  appendUInt32(UInt32(body.count + 8), to: &result)
  result.append(body)
  return result
}

guard let png = renderPNG(pixels: 1024) else {
  fputs("Could not render the icon as PNG\n", stderr)
  exit(70)
}

do {
  try png.write(to: URL(fileURLWithPath: output), options: .atomic)
} catch {
  fputs("Could not write \(output): \(error)\n", stderr)
  exit(74)
}

if let icnsOutput {
  guard let icns = makeICNS() else {
    fputs("Could not render the icon as ICNS\n", stderr)
    exit(70)
  }

  do {
    try icns.write(to: URL(fileURLWithPath: icnsOutput), options: .atomic)
  } catch {
    fputs("Could not write \(icnsOutput): \(error)\n", stderr)
    exit(74)
  }
}
