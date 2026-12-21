import AppKit

@MainActor func makeWindow(_ title: String, size: NSSize, minimum: NSSize) -> NSWindow {
    let window = NSWindow(contentRect:NSRect(origin:.zero,size:size),
        styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView], backing:.buffered, defer:false)
    window.title = title
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.minSize = minimum
    window.isReleasedWhenClosed = false
    window.center()
    return window
}

// The exposed corner is shared by the page mask and native mouse handling.
final class CornerGrip: NSView {
    static let size = NSSize(width:146, height:36)
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        window.performDrag(with:event)
    }
}

final class SidebarToggle: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let start = window.convertPoint(toScreen:event.locationInWindow)
        let origin = window.frame.origin
        var moved = false
        while let e = window.nextEvent(matching:[.leftMouseDragged,.leftMouseUp]) {
            let p = window.convertPoint(toScreen:e.locationInWindow)
            let dx = p.x-start.x, dy = p.y-start.y
            moved = moved || hypot(dx,dy) >= 4
            if e.type == .leftMouseUp {
                if !moved { performClick(nil) }
                break
            }
            if moved && !window.styleMask.contains(.fullScreen) {
                window.setFrameOrigin(NSPoint(x:origin.x+dx,y:origin.y+dy))
            }
        }
    }
}

extension Application {
    func installMenu() {
        let bar = NSMenu()
        func menu(_ name:String) -> NSMenu {
            let item = NSMenuItem(); bar.addItem(item)
            let menu = NSMenu(title:name); item.submenu = menu; return menu
        }
        let app = menu("ArfanHtml5")
        app.addItem(withTitle:"Settings…",action:#selector(showSettings),keyEquivalent:",").target = self
        app.addItem(.separator())
        app.addItem(withTitle:"Hide ArfanHtml5",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"Quit ArfanHtml5",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        menu("File").addItem(withTitle:"Close Window",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = menu("Edit")
        for (name,key,action) in [("Undo","z","undo:"),("Cut","x","cut:"),("Copy","c","copy:"),("Paste","v","paste:"),("Select All","a","selectAll:")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        let view = menu("View")
        view.addItem(withTitle:"Toggle Sidebar",action:#selector(toggle),keyEquivalent:"b").target = self
        view.addItem(withTitle:"Refresh Catalog",action:#selector(refresh),keyEquivalent:"r").target = self
        NSApp.mainMenu = bar
    }
}
