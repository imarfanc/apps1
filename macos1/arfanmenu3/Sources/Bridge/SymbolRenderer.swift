import AppKit

/// Rasterizes SF Symbols for the web pages.
///
/// A web view cannot draw SF Symbols, so the page asks for one by name and gets
/// a PNG data URL back. The render is a black silhouette on transparent pixels
/// and the page applies it as a CSS `mask-image` over `currentColor`, which
/// means one cached image serves light mode, dark mode, and every swatch color.
@MainActor
enum SymbolRenderer {
    private static var cache: [String: String] = [:]
    /// Retina: the page lays the image out at `pointSize` CSS pixels.
    private static let scale: CGFloat = 2

    static func dataURL(name: String, pointSize: Double) -> String? {
        let key = "\(name)@\(pointSize)"
        if let cached = cache[key] { return cached }
        guard let image = render(name: name, pointSize: pointSize) else { return nil }
        cache[key] = image
        return image
    }

    /// Unknown names fall back to `terminal`, matching `validSymbol`.
    static func resolvedName(_ name: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? "terminal" : name
    }

    /// The same symbol as an `NSImage` sized for a menu item.
    static func menuImage(name: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: resolvedName(name), accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return nil }
        let box = NSSize(width: 16, height: 16)
        let image = NSImage(size: box, flipped: false) { _ in
            let size = symbol.size
            let scale = min(box.width / size.width, box.height / size.height, 1)
            let drawn = NSSize(width: size.width * scale, height: size.height * scale)
            symbol.draw(in: NSRect(x: (box.width - drawn.width) / 2, y: (box.height - drawn.height) / 2,
                                   width: drawn.width, height: drawn.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func render(name: String, pointSize: Double) -> String? {
        let configuration = NSImage.SymbolConfiguration(pointSize: CGFloat(pointSize), weight: .regular)
        guard let symbol = NSImage(systemSymbolName: resolvedName(name), accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return nil }

        let size = symbol.size
        guard size.width > 0, size.height > 0 else { return nil }
        let pixelsWide = Int((size.width * scale).rounded(.up))
        let pixelsHigh = Int((size.height * scale).rounded(.up))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixelsWide, pixelsHigh: pixelsHigh,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let bounds = NSRect(origin: .zero, size: size)
        symbol.draw(in: bounds)
        // Flatten to one opaque ink so the mask carries only coverage.
        NSColor.black.setFill()
        bounds.fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()

        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64,\(png.base64EncodedString())"
    }
}

extension NSMenuItem {
    /// macOS 27 hides a menu item's image unless the item asks for it to be shown.
    /// An SDK older than 27 lacks the property, so the build sets it by name at runtime.
    func setVisibleImage(_ image: NSImage?) {
        self.image = image
        guard #available(macOS 27.0, *) else { return }
        #if MACOS27_SDK
        preferredImageVisibility = .visible
        #else
        if responds(to: NSSelectorFromString("setPreferredImageVisibility:")) {
            setValue(1, forKey: "preferredImageVisibility") // NSMenuItemImageVisibilityVisible
        }
        #endif
    }

    /// Whether the item asks macOS 27 to show its image, whichever SDK built it.
    var asksToShowImage: Bool {
        guard #available(macOS 27.0, *) else { return true }
        #if MACOS27_SDK
        return preferredImageVisibility == .visible
        #else
        guard responds(to: NSSelectorFromString("preferredImageVisibility")) else { return false }
        return value(forKey: "preferredImageVisibility") as? Int == 1
        #endif
    }
}
