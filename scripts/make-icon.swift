// Draws the app icon set from the website's icon.svg.
// Run from the repository root: swift scripts/make-icon.swift
import AppKit

let output = URL(fileURLWithPath: "Hushly/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
guard let logo = NSImage(contentsOfFile: "website/public/icon.svg") else { fatalError("icon.svg not found") }

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        // macOS icons fill 824 of 1024 points, leaving room around the tile.
        let margin = CGFloat(pixels) * 100 / 1024
        logo.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels).insetBy(dx: margin, dy: margin))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)@\(scale)x.png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appendingPathComponent("Contents.json"))
