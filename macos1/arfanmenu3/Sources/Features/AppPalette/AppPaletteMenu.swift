import AppKit

/// The native menu a right-click on a palette opens: on its background or
/// window count, or on an action with no right-click shortcut of its own. Built
/// from the saved settings for the app whose palette it is, like App Switcher's
/// background menu. A choice comes back as an id; `applying` turns one that
/// changes settings into new settings, and the App Model runs the rest.
@MainActor
final class AppPaletteMenu: NSObject {
    /// The start gaps the menu offers; Settings takes any other.
    static let gaps = [0, 8, 16, 24, 32, 48]
    private var chosen: String?

    func make(settings: AppPaletteSettings, app: AppPaletteApp) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        func entry(_ title: String, _ id: String, checked: Bool = false) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = id; item.state = checked ? .on : .off
            return item
        }
        func choices(_ title: String, _ key: String, _ current: String, _ options: [(String, String)]) {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let child = NSMenu(); child.autoenablesItems = false
            for (value, label) in options { child.addItem(entry(label, key + ":" + value, checked: current == value)) }
            parent.submenu = child; menu.addItem(parent)
        }
        let heading = NSMenuItem(title: app.name, action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(heading)
        menu.addItem(entry("Next Window", "nextWindow"))
        menu.addItem(.separator())
        let sides: [(String, String)] = [("left", "Left"), ("top", "Top")]
        let looks: [(String, String)] = [("icons", "Icons"), ("text", "Text"), ("iconsAndText", "Icons and Text")]
        func fallback(_ options: [(String, String)], _ value: String) -> String { "Default (\(options.first { $0.0 == value }?.1 ?? value))" }
        choices("Side", "side", app.placement?.side.rawValue ?? "default",
                [("default", fallback(sides, settings.placement.side.rawValue))] + sides)
        choices("Show", "display", app.display?.rawValue ?? "default",
                [("default", fallback(looks, settings.display.rawValue))] + looks)
        var gaps = Self.gaps
        if !gaps.contains(settings.placement.offset) { gaps.append(settings.placement.offset); gaps.sort() }
        choices("Start Gap", "offset", String(settings.placement.offset), gaps.map { (String($0), $0 == 0 ? "None" : "\($0) pt") })
        menu.addItem(.separator())
        menu.addItem(entry("Window Count", "showWindowCount", checked: settings.showWindowCount))
        menu.addItem(entry("Hide While Dragging", "hideWhileDragging", checked: settings.hideWhileDragging))
        menu.addItem(entry("Active Window Only", "activeWindowOnly", checked: settings.activeWindowOnly))
        menu.addItem(.separator())
        menu.addItem(entry("Edit \(app.name) Actions…", "actions"))
        menu.addItem(entry("Turn Off for \(app.name)", "turnOff"))
        menu.addItem(entry("All Settings…", "settings"))
        menu.addItem(.separator())
        let quit = entry("Quit ArfanMenu3", "quit")
        quit.styleAsQuit()
        let restart = entry("Restart ArfanMenu3", "restart")
        restart.styleAsRestart()
        menu.addItem(quit); menu.addItem(restart)
        return menu
    }

    /// Shows the menu at the pointer and waits for it to close.
    func show(settings: AppPaletteSettings, app: AppPaletteApp, over view: NSView) -> String? {
        let menu = make(settings: settings, app: app)
        let location = view.window.map { view.convert($0.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil) }
            ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        menu.popUp(positioning: nil, at: location, in: view)
        return chosen
    }
    @objc private func choose(_ sender: NSMenuItem) { chosen = sender.representedObject as? String }

    /// New settings for a choice that changes them; nil for any other choice.
    /// Side and Show are this app's; the rest are every app's.
    static func applying(_ selection: String, bundleID: String, to current: AppPaletteSettings) -> AppPaletteSettings? {
        var settings = current
        guard let index = settings.apps.firstIndex(where: { $0.bundleID.lowercased() == bundleID.lowercased() }) else { return nil }
        let parts = selection.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count == 2 ? parts[1] : ""
        switch parts.first {
        case "side":
            if value == "default" { settings.apps[index].placement = nil }
            else if let side = AppPaletteSide(rawValue: value) { settings.apps[index].placement = AppPalettePlacement(side: side) }
            else { return nil }
        case "display":
            if value == "default" { settings.apps[index].display = nil }
            else if let display = AppPaletteDisplay(rawValue: value) { settings.apps[index].display = display }
            else { return nil }
        case "offset":
            guard let gap = Int(value), AppPalettePlacement.offsets.contains(gap) else { return nil }
            settings.placement.offset = gap
        case "showWindowCount": settings.showWindowCount.toggle()
        case "hideWhileDragging": settings.hideWhileDragging.toggle()
        case "activeWindowOnly": settings.activeWindowOnly.toggle()
        case "turnOff": settings.apps[index].enabled = false
        default: return nil
        }
        return settings
    }
}
