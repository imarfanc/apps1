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
        let start = event.locationInWindow
        while let next = window.nextEvent(matching:[.leftMouseDragged,.leftMouseUp]) {
            if next.type == .leftMouseUp { performClick(nil); return }
            let point = next.locationInWindow
            if hypot(point.x-start.x, point.y-start.y) >= 4 {
                if !window.styleMask.contains(.fullScreen) { window.performDrag(with:event) }
                return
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
        let app = menu("ArfanHtml2")
        app.addItem(withTitle:"Settings…",action:#selector(showSettings),keyEquivalent:",").target = self
        app.addItem(.separator())
        app.addItem(withTitle:"Hide ArfanHtml2",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"Quit ArfanHtml2",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        menu("File").addItem(withTitle:"Close Window",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = menu("Edit")
        for (name,key,action) in [("Undo","z","undo:"),("Redo","z","redo:"),("Cut","x","cut:"),("Copy","c","copy:"),("Paste","v","paste:"),("Select All","a","selectAll:")] {
            let item = edit.addItem(withTitle:name,action:NSSelectorFromString(action),keyEquivalent:key)
            if action == "redo:" { item.keyEquivalentModifierMask = [.command,.shift] }
        }
        let view = menu("View")
        view.addItem(withTitle:"Toggle Sidebar",action:#selector(toggle),keyEquivalent:"b").target = self
        view.addItem(withTitle:"Toggle Content Only",action:#selector(toggleContentOnly),keyEquivalent:"s").target = self
        view.addItem(withTitle:"Refresh Catalog",action:#selector(refresh),keyEquivalent:"r").target = self
        let reload = view.addItem(withTitle:"Reload Page",action:#selector(reloadPage),keyEquivalent:"r")
        reload.target = self; reload.keyEquivalentModifierMask = [.command,.shift]
        if devMode {
            let dev = menu("Dev")
            let inspect = dev.addItem(withTitle:"Inspect Current App",action:#selector(inspectCurrentApp),keyEquivalent:"i")
            inspect.target = self; inspect.keyEquivalentModifierMask = [.command,.option]
            let sidebar = dev.addItem(withTitle:"Inspect Sidebar",action:#selector(inspectSidebar),keyEquivalent:"i")
            sidebar.target = self; sidebar.keyEquivalentModifierMask = [.command,.option,.shift]
            dev.addItem(.separator())
            dev.addItem(withTitle:"Open Rex",action:#selector(openRex),keyEquivalent:"").target = self
        }
        let windows = menu("Window")
        windows.addItem(withTitle:"Show Main Window",action:#selector(showMainWindow),keyEquivalent:"1").target = self
        windows.addItem(withTitle:"Minimize",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        let fullScreen = windows.addItem(withTitle:"Toggle Full Screen",action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f")
        fullScreen.keyEquivalentModifierMask = [.command,.control]
        NSApp.windowsMenu = windows
        let help = menu("Help")
        help.addItem(withTitle:"ArfanHtml2 \(version)",action:#selector(showAbout),keyEquivalent:"").target = self
        NSApp.helpMenu = help
        NSApp.mainMenu = bar
    }
}
