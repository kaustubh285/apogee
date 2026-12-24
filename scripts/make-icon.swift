#!/usr/bin/env swift
// Draws the app icon (an orbit with a bright point at its highest spot, "apogee") and writes
// Resources/AppIcon.icns. Run once: swift scripts/make-icon.swift
import AppKit

func draw(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let ctx = NSGraphicsContext.current!.cgContext
    let s = size / 1024

    // The tile: macOS leaves a margin around the 1024 canvas.
    let tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 186 * s, cornerHeight: 186 * s, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * s), blur: 28 * s, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(tilePath); ctx.setFillColor(NSColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1).cgColor); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let colors = [NSColor(srgbRed: 0.16, green: 0.16, blue: 0.2, alpha: 1).cgColor, NSColor(srgbRed: 0.04, green: 0.04, blue: 0.06, alpha: 1).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512 * s, y: 924 * s), end: CGPoint(x: 512 * s, y: 100 * s), options: [])

    // The notch: a black pill hanging from the top edge, as in the app.
    let pill = CGRect(x: 392 * s, y: 924 * s - 70 * s, width: 240 * s, height: 70 * s)
    ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 35 * s, cornerHeight: 35 * s, transform: nil))
    ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()

    // The orbit: a tilted ellipse.
    ctx.translateBy(x: 512 * s, y: 470 * s)
    ctx.rotate(by: 24 * .pi / 180)
    let rx = 300 * s, ry = 150 * s
    let orbit = CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.88).cgColor)
    ctx.setLineWidth(26 * s)
    ctx.strokeEllipse(in: orbit)

    // A planet at the middle, and a bright point at the far end of the orbit.
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    ctx.fillEllipse(in: CGRect(x: -86 * s, y: -86 * s, width: 172 * s, height: 172 * s))
    let apex = CGPoint(x: rx, y: 0)
    ctx.setShadow(offset: .zero, blur: 46 * s, color: NSColor(srgbRed: 0.37, green: 0.88, blue: 0.71, alpha: 0.95).cgColor)
    ctx.setFillColor(NSColor(srgbRed: 0.37, green: 0.88, blue: 0.71, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: apex.x - 46 * s, y: apex.y - 46 * s, width: 92 * s, height: 92 * s))
    ctx.restoreGState()

    image.unlockFocus()
    return image
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Apogee.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(size: CGFloat(px)).draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try p.run(); p.waitUntilExit()
print("Wrote \(out.path)")
