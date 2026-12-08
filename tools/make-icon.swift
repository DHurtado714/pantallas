#!/usr/bin/env swift
// Draws the app icon (a screen with a play mark on a violet tile) at every size macOS asks for.
// Usage: swift tools/make-icon.swift
import AppKit

let folder = "Pantallas/Resources/Assets.xcassets/AppIcon.appiconset"

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func png(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels) / 1024)
    scale.concat()

    // Tile on Apple's 1024 grid: 824 pt square, 100 pt margin.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: color(0x3A3897), ending: color(0x6E6CE8))!.draw(in: tile, angle: 90)

    color(0xFFFFFF).setFill()
    NSBezierPath(roundedRect: NSRect(x: 222, y: 358, width: 580, height: 380), xRadius: 44, yRadius: 44).fill()
    NSBezierPath(roundedRect: NSRect(x: 382, y: 270, width: 260, height: 38), xRadius: 19, yRadius: 19).fill()

    color(0x4B49C0).setFill()
    let play = NSBezierPath()
    play.move(to: NSPoint(x: 452, y: 458))
    play.line(to: NSPoint(x: 452, y: 638))
    play.line(to: NSPoint(x: 606, y: 548))
    play.close()
    play.fill()

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)@\(scale)x.png"
        try png(pixels: size * scale).write(to: URL(fileURLWithPath: "\(folder)/\(name)"))
        images.append(["idiom": "mac", "scale": "\(scale)x", "size": "\(size)x\(size)", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: URL(fileURLWithPath: "\(folder)/Contents.json"))
