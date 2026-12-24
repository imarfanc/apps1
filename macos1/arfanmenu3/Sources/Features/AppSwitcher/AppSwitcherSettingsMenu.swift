import AppKit

/// The background menu belongs to the switcher, independently of icon click actions.
@MainActor
final class AppSwitcherSettingsMenu: NSObject {
    /// Keyboard › Window cycling, which this menu also sets: ⌘`'s order, or Off.
    struct Cycling {
        var enabled = true
        var sort: WindowSort = .layout
        /// The center switcher holds Command and takes ⌘` for itself.
        var heldByCenter = false
        /// DockClick and App Switcher use the ⌘` order too, so Sort windows follows it.
        var shared = true
    }

    private var chosen: String?
    func make(configuration c: AppSwitcherConfiguration, hasImage: Bool, cycling: Cycling = Cycling()) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        func entry(_ title: String, _ id: String, checked: Bool = false, enabled: Bool = true) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = id; item.state = checked ? .on : .off; item.isEnabled = enabled
            return item
        }
        func choices(_ title: String, _ key: String, _ current: String, _ options: [(String, String)]) {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let child = NSMenu(); child.autoenablesItems = false
            for (value, label) in options { child.addItem(entry(label, key + ":" + value, checked: current == value)) }
            parent.submenu = child; menu.addItem(parent)
        }
        if cycling.shared {
            // Follows Keyboard › Window cycling; the switcher's own choice waits until that is turned off.
            let parent = NSMenuItem(title: "Sort windows", action: nil, keyEquivalent: "")
            let child = NSMenu(); child.autoenablesItems = false
            let title = WindowSort.cycleOrders.first { $0.sort == cycling.sort }?.title ?? "Left to right"
            child.addItem(entry(title, "", checked: true, enabled: false))
            child.addItem(.separator())
            child.addItem(entry("Same as ⌘` (Cycle Windows with ⌘`)", "", enabled: false))
            parent.submenu = child; menu.addItem(parent)
        } else {
            choices("Sort windows", "windowSort", c.windowSort.rawValue, WindowSort.ownOrders.map { ($0.sort.rawValue, $0.title) })
        }
        choices("Window names", "windowNames", c.windowNames.rawValue, [("full", "Full title"), ("file", "File or page name"), ("folder", "Folder, project or profile")])
        menu.addItem(entry("Cycle Full-Screen Windows", "cycleFullScreen", checked: c.cycleFullScreen))
        let cycle = NSMenuItem(title: "Cycle Windows with ⌘`", action: nil, keyEquivalent: "")
        let orders = NSMenu(); orders.autoenablesItems = false
        for (sort, title) in WindowSort.cycleOrders {
            orders.addItem(entry(title, "windowCycleSort:" + sort.rawValue, checked: cycling.enabled && cycling.sort == sort))
        }
        orders.addItem(.separator())
        orders.addItem(entry("Off", "windowCycleOff", checked: !cycling.enabled))
        orders.addItem(.separator())
        orders.addItem(entry("Also for Dock and App Switcher", "windowCycleShared", checked: cycling.shared))
        if cycling.heldByCenter && cycling.enabled {
            orders.addItem(.separator())
            orders.addItem(entry("The center switcher holds Command and takes ⌘`", "", enabled: false))
        }
        cycle.submenu = orders; menu.addItem(cycle)
        menu.addItem(.separator())
        choices("Visibility", "mode", c.mode.rawValue, [("persistent", "Persistent"), ("autoHide", "Auto-hide"), ("onDemand", "On-demand")])
        choices("Edge", "edge", c.edge.rawValue, [("left", "Left"), ("right", "Right"), ("top", "Top"), ("bottom", "Bottom")])
        choices("Alignment", "alignment", c.alignment.rawValue, [("start", "Start"), ("center", "Center"), ("end", "End")])
        let background = NSMenuItem(title: "Background", action: nil, keyEquivalent: "")
        let materials = NSMenu(); materials.autoenablesItems = false
        for (value, title) in [("hud", "HUD"), ("sidebar", "Sidebar"), ("popover", "Popover")] {
            materials.addItem(entry(title, "material:" + value, checked: c.backgroundMode == .material && c.material.rawValue == value))
        }
        materials.addItem(.separator())
        materials.addItem(entry("Custom image", "backgroundMode:image", checked: c.backgroundMode == .image, enabled: hasImage))
        materials.addItem(entry("Choose image…", "backgroundFile"))
        materials.addItem(entry("Image URL…", "backgroundURL"))
        background.submenu = materials; menu.addItem(background)
        var sizes = [24, 32, 40, 48, 64, 80, 96]
        if !sizes.contains(c.iconSize) { sizes.append(c.iconSize); sizes.sort() }
        choices("Icon size", "iconSize", String(c.iconSize), sizes.map { (String($0), "\($0) pt") })
        menu.addItem(.separator())
        menu.addItem(entry("App count", "showAppCount", checked: c.showAppCount))
        let usage = NSMenuItem(title: "Hover usage", action: nil, keyEquivalent: "")
        let metrics = NSMenu(); metrics.autoenablesItems = false
        for (title, key, enabled) in [("RAM", "hoverRAM", c.hoverRAM), ("CPU", "hoverCPU", c.hoverCPU),
                                      ("Disk activity", "hoverDisk", c.hoverDisk), ("Network activity", "hoverNetwork", c.hoverNetwork)] {
            metrics.addItem(entry(title, key, checked: enabled))
        }
        usage.submenu = metrics; menu.addItem(usage)
        menu.addItem(entry("All settings…", "settings"))
        menu.addItem(.separator())
        let quit = entry("Quit ArfanMenu3", "quit")
        quit.styleAsQuit()
        let restart = entry("Restart ArfanMenu3", "restart")
        restart.styleAsRestart()
        menu.addItem(quit); menu.addItem(restart)
        return menu
    }
    func show(configuration: AppSwitcherConfiguration, hasImage: Bool, cycling: Cycling, over view: NSView) -> String? {
        let menu = make(configuration: configuration, hasImage: hasImage, cycling: cycling)
        let location = view.window.map { view.convert($0.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil) } ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        menu.popUp(positioning: nil, at: location, in: view)
        return chosen
    }
    @objc private func choose(_ sender: NSMenuItem) { chosen = sender.representedObject as? String }

    /// What a "Cycle Windows with ⌘`" choice sets. Choosing an order also turns cycling on.
    static func cycling(_ selection: String) -> (enabled: Bool, sort: WindowSort?)? {
        if selection == "windowCycleOff" { return (false, nil) }
        let prefix = "windowCycleSort:"
        guard selection.hasPrefix(prefix), let sort = WindowSort(rawValue: String(selection.dropFirst(prefix.count))),
              WindowSort.cycleOrders.contains(where: { $0.sort == sort }) else { return nil }
        return (true, sort)
    }

    static func applying(_ selection: String, to current: AppSwitcherConfiguration) -> AppSwitcherConfiguration? {
        var config = current
        let parts = selection.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count == 2 ? parts[1] : ""
        switch parts.first {
        case "windowSort": guard let choice = WindowSort(rawValue: value) else { return nil }; config.windowSort = choice
        case "windowNames": guard let choice = WindowNames(rawValue: value) else { return nil }; config.windowNames = choice
        case "mode": guard let choice = AppSwitcherConfiguration.Mode(rawValue: value) else { return nil }; config.mode = choice
        case "edge": guard let choice = AppSwitcherConfiguration.Edge(rawValue: value) else { return nil }; config.edge = choice
        case "alignment": guard let choice = AppSwitcherConfiguration.Alignment(rawValue: value) else { return nil }; config.alignment = choice
        case "material": guard let choice = AppSwitcherConfiguration.Material(rawValue: value) else { return nil }; config.material = choice; config.backgroundMode = .material
        case "backgroundMode": guard value == "image" else { return nil }; config.backgroundMode = .image
        case "iconSize": guard let size = Int(value), (24...96).contains(size) else { return nil }; config.iconSize = size
        case "showAppCount": config.showAppCount.toggle()
        case "cycleFullScreen": config.cycleFullScreen.toggle()
        case "hoverRAM": config.hoverRAM.toggle()
        case "hoverCPU": config.hoverCPU.toggle()
        case "hoverDisk": config.hoverDisk.toggle()
        case "hoverNetwork": config.hoverNetwork.toggle()
        default: return nil
        }
        return config
    }
}
