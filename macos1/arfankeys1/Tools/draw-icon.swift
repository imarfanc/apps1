// Draws Resources/AppIcon.png: three rows of keycaps on dark slate, one key lit.
// Run: xcrun swift Tools/draw-icon.swift
import AppKit

let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha) }

// Full-bleed square; macOS draws the icon shape.
NSGradient(starting: color(0x2b3140), ending: color(0x12151c))!.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: -90)

// Widths in key units, top row first. The lit key sits where K is: the default shortcut.
let rows: [[CGFloat]] = [[1, 1, 1, 1], [1, 1, 1, 1], [1, 2, 1]]
let lit = (row: 1, key: 2)
let unit: CGFloat = 176, gap: CGFloat = 30, radius: CGFloat = 38
let total = 4 * unit + 3 * gap
let left = (CGFloat(size) - total) / 2
var y = (CGFloat(size) + CGFloat(rows.count) * unit + CGFloat(rows.count - 1) * gap) / 2 - unit
for (rowIndex, row) in rows.enumerated() {
    var x = left
    for (keyIndex, width) in row.enumerated() {
        let rect = NSRect(x: x, y: y, width: width * unit + (width - 1) * gap, height: unit)
        let isLit = rowIndex == lit.row && keyIndex == lit.key
        // A darker lip under each cap gives the keys a little height.
        color(isLit ? 0x1f5fd0 : 0x0b0d12, isLit ? 1 : 0.7).setFill()
        NSBezierPath(roundedRect: rect.offsetBy(dx: 0, dy: -12), xRadius: radius, yRadius: radius).fill()
        let cap = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSGradient(starting: color(isLit ? 0x6fb0ff : 0x596275), ending: color(isLit ? 0x3b82f6 : 0x414959))!.draw(in: cap, angle: -90)
        x += rect.width + gap
    }
    y -= unit + gap
}
NSGraphicsContext.current?.flushGraphics()
try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
