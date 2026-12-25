// Draws an image into the macOS app-icon shape and writes it as an .iconset folder.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let source = NSImage(contentsOfFile: arguments[1]), source.size.width > 0, source.size.height > 0 else {
    fputs("usage: make-icon.swift <image> <iconset folder>\n", stderr); exit(1)
}
try FileManager.default.createDirectory(atPath: arguments[2], withIntermediateDirectories: true)
// A non-square image is cropped to its centre.
let side = min(source.size.width, source.size.height)
let crop = NSRect(x: (source.size.width - side) / 2, y: (source.size.height - side) / 2, width: side, height: side)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale, unit = CGFloat(pixels) / 1024
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        // Apple's icon grid: an 824-point rounded square centred on a 1024-point canvas, with a soft shadow below.
        let plate = NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
        let shape = NSBezierPath(roundedRect: plate, xRadius: 185.4 * unit, yRadius: 185.4 * unit)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3); shadow.shadowOffset = NSSize(width: 0, height: -10 * unit); shadow.shadowBlurRadius = 10 * unit
        shadow.set(); NSColor.black.setFill(); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        shape.addClip()
        source.draw(in: plate, from: crop, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(arguments[2])/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
