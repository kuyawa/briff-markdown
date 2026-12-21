#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Draws the Markdown app icon at every size macOS asks for, writes a 256px
// brand mark for the top bar, and exports a 1024px preview.
//
// Run from the project root:
//
//     swift scripts/make_icon.swift
//
// The idea: a heavy black M becomes two broad block legs. A bold EE0000 red
// arrow is a separate shape inside it: a 12-unit white clearance runs around
// the trunk top, both sides, the shoulders and the head. The trunk and each M
// leg are the same width, and the arrowhead is exactly as wide as the M, so
// its lateral tips share the outer x coordinates of the M feet.

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let buildDirectory = root.appendingPathComponent(".build", isDirectory: true)
let iconset = buildDirectory.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let icnsOutput = root.appendingPathComponent("BriffMarkdown/Resources/AppIcon.icns")
let brandOutput = root.appendingPathComponent("BriffMarkdown/Resources/BrandMark.png")
let previewOutput = root.appendingPathComponent("Screenshots/AppIcon.png")

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: previewOutput.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)

func colour(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// A closed polygon with softly rounded corners (quadratic corner curves).
/// Radii are in the 1024-unit design space and are clamped to half each edge.
func roundedPolygon(_ points: [(CGFloat, CGFloat)], radius: CGFloat) -> CGPath {
    let pts = points.map { CGPoint(x: $0.0, y: $0.1) }
    let path = CGMutablePath()

    func unit(_ from: CGPoint, _ to: CGPoint) -> CGPoint {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = max(0.0001, hypot(dx, dy))
        return CGPoint(x: dx / length, y: dy / length)
    }

    for index in 0..<pts.count {
        let previous = pts[(index + pts.count - 1) % pts.count]
        let current = pts[index]
        let next = pts[(index + 1) % pts.count]
        let directionIn = unit(current, previous)
        let directionOut = unit(current, next)
        let previousLength = hypot(previous.x - current.x, previous.y - current.y)
        let nextLength = hypot(next.x - current.x, next.y - current.y)
        let offset = min(radius, previousLength / 2, nextLength / 2)
        let start = CGPoint(x: current.x + directionIn.x * offset,
                            y: current.y + directionIn.y * offset)
        let end = CGPoint(x: current.x + directionOut.x * offset,
                          y: current.y + directionOut.y * offset)

        if index == 0 {
            path.move(to: start)
        } else {
            path.addLine(to: start)
        }
        path.addQuadCurve(to: end, control: current)
    }
    path.closeSubpath()
    return path
}

// The M has two blocky peaks with a deep V between them. Its feet reach
// x=270..754 at y=668. The red arrow is drawn over this solid block, then a
// 12-unit white outline cuts back the M around the complete arrow silhouette.
let markPath = roundedPolygon([
    (270, 668),   // outer foot of the left column
    (270, 228),   // top-left outer corner
    (418, 228),   // top-left plateau
    (512, 380),   // the V valley
    (606, 228),   // top-right plateau
    (754, 228),   // top-right outer corner
    (754, 668),   // outer foot of the right column
], radius: 5)

// Hold the M's 484-unit outer width and the 12-unit clearance fixed, and make
// the two M legs and the red trunk the same width:
//   leg + 12 + trunk + 12 + leg = 484, with leg = trunk
//   -> leg = trunk = 153.333 units, trunkHalf = 76.667 units.
let arrowClearance: CGFloat = 12
let equalLegAndTrunkWidth: CGFloat = (484 - 2 * arrowClearance) / 3
let trunkHalf = equalLegAndTrunkWidth / 2

// The arrowhead's base spans x=270..754 — exactly the M's width. Both shapes
// use the same 5-unit corner rounding, so their lateral extents coincide.
// The arrow is translated 12 units down; its white clearance opens between
// the M feet (y=668) and the arrowhead shoulders (y=680).
let arrowPath = roundedPolygon([
    (512 - trunkHalf, 460),   // trunk, top-left  (equal-width, dropped 12)
    (512 + trunkHalf, 460),   // trunk, top-right
    (512 + trunkHalf, 680),   // trunk meets right wing
    (754, 680),   // arrowhead lateral — shares the M's outer axis
    (512, 870),   // point
    (270, 680),   // arrowhead lateral — shares the M's outer axis
    (512 - trunkHalf, 680),   // trunk meets left wing
], radius: 5)

let ink = colour(0x090A0C)
let arrowRed = colour(0xEE0000)
let paperWhite = colour(0xFFFFFF)
let rgb = CGColorSpaceCreateDeviceRGB()
let paperGradient = CGGradient(
    colorsSpace: rgb,
    colors: [colour(0xFFFFFF), colour(0xFFFFFF), colour(0xFBFBFB)] as CFArray,
    locations: [0, 0.72, 1]
)!

/// The white tile's very subtle paper gradient.
func fillPaper(_ context: CGContext) {
    context.drawLinearGradient(
        paperGradient,
        start: CGPoint(x: 512, y: 62),
        end: CGPoint(x: 512, y: 962),
        options: []
    )
}

func drawIcon(size: CGFloat, in context: CGContext) {
    context.saveGState()

    // Work in a 1024-unit top-left design space.
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: size / 1024, y: -size / 1024)
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high

    let body = CGRect(x: 62, y: 62, width: 900, height: 900)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 202, cornerHeight: 202, transform: nil)

    // White tile, lifted from the page with a soft, neutral shadow.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 16), blur: 28,
                      color: colour(0x000000, 0.16))
    context.addPath(bodyPath)
    context.setFillColor(paperWhite)
    context.fillPath()
    context.restoreGState()

    // A barely-there white-to-paper gradient, clipped to the rounded tile.
    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    fillPaper(context)
    context.restoreGState()

    // Hairline rim so the white tile remains a tile on white surfaces.
    context.addPath(bodyPath)
    context.setStrokeColor(colour(0xDBDBDE, 0.95))
    context.setLineWidth(2.5)
    context.strokePath()

    // The bold black M, now two columns with an opening at the centre.
    context.addPath(markPath)
    context.setFillColor(ink)
    context.fillPath()

    // Cut a continuous 12-unit clearance around the full arrow silhouette, then
    // draw the arrow on top. The M legs and the trunk are both 153.33 wide.
    context.saveGState()
    context.addPath(arrowPath)
    context.setStrokeColor(paperWhite)
    context.setLineWidth(arrowClearance * 2)
    context.setLineJoin(.round)
    context.setLineCap(.round)
    context.strokePath()
    context.restoreGState()

    // The bold EE0000 arrow, now completely separated from the M.
    context.addPath(arrowPath)
    context.setFillColor(arrowRed)
    context.fillPath()

    context.restoreGState()
}

func makeImage(size: Int) -> CGImage? {
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    drawIcon(size: CGFloat(size), in: context)
    return context.makeImage()
}

func savePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        throw NSError(domain: "MarkdownIcon", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Couldn’t create \(url.lastPathComponent)."])
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "MarkdownIcon", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "Couldn’t write \(url.lastPathComponent)."])
    }
}

let variants: [(pixels: Int, name: String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for variant in variants {
    guard let image = makeImage(size: variant.pixels) else {
        fputs("Could not render \(variant.name)\n", stderr)
        exit(1)
    }
    try savePNG(image, to: iconset.appendingPathComponent(variant.name))
}

if let brand = makeImage(size: 256) {
    try savePNG(brand, to: brandOutput)
}
if let preview = makeImage(size: 1024) {
    try savePNG(preview, to: previewOutput)
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icnsOutput.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fputs("iconutil failed\n", stderr)
    exit(1)
}

print("Wrote \(icnsOutput.path)")
print("Wrote \(brandOutput.path)")
print("Wrote \(previewOutput.path)")
