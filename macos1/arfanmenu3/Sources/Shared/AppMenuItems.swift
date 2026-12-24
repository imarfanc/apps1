import AppKit

/// The Quit and Restart that App Switcher's and App Palette's menus end with.
@MainActor
extension NSMenuItem {
    /// AppKit has no destructive menu item; a red title and symbol are as close as it gets.
    func styleAsQuit() {
        attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.menuFont(ofSize: 0)])
        setVisibleImage(SymbolRenderer.menuImage(name: "power").map { symbol in
            NSImage(size: symbol.size, flipped: false) { rect in
                symbol.draw(in: rect); NSColor.systemRed.set(); rect.fill(using: .sourceAtop); return true
            }
        })
    }

    func styleAsRestart() { setVisibleImage(SymbolRenderer.menuImage(name: "arrow.clockwise")) }
}
