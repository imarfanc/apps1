import AppKit

/// Shared by all three entry points, rebuilt when opened to reflect recent choices.
enum KeyboardMenus {
    static func addChoices(to menu: NSMenu, layouts: [KeyboardLayout], settings: Settings,
                           currentSize: Int?, target: AnyObject, layoutAction: Selector, sizeAction: Selector) {
        let current = layouts.first { $0.id == settings.layoutID }?.id ?? layouts.first?.id
        func layoutItem(_ layout: KeyboardLayout) -> NSMenuItem {
            let item = NSMenuItem(title: layout.name, action: layoutAction, keyEquivalent: "")
            item.target = target
            item.representedObject = layout.id
            item.state = layout.id == current ? .on : .off
            return item
        }
        var seen = Set<String>()
        let recentLayouts = ([current].compactMap { $0 } + settings.recentLayoutIDs + layouts.map(\.id))
            .compactMap { id in layouts.first { $0.id == id } }
            .filter { seen.insert($0.id).inserted }
        menu.addItem(.sectionHeader(title: "Layout"))
        recentLayouts.prefix(3).forEach { menu.addItem(layoutItem($0)) }
        if !layouts.isEmpty {
            let all = submenu("All", in: menu)
            for group in LayoutCatalog.groups(layouts) {
                let category = submenu(group.name, in: all)
                group.layouts.forEach { category.addItem(layoutItem($0)) }
            }
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Resize"))
        func sizeItem(_ percent: Int) -> NSMenuItem {
            let item = NSMenuItem(title: percent == 100 ? "Reset to 100%" : "\(percent)%", action: sizeAction, keyEquivalent: "")
            item.target = target
            item.representedObject = percent
            item.state = percent == currentSize ? .on : .off
            return item
        }
        var seenSizes = Set<Int>()
        let recent = (settings.recentSizes + [100, 90] + Settings.sizePresets)
            .filter { Settings.sizePresets.contains($0) && seenSizes.insert($0).inserted }
        recent.prefix(2).forEach { menu.addItem(sizeItem($0)) }
        let allSizes = submenu("All", in: menu)
        Settings.sizePresets.sorted().forEach { allSizes.addItem(sizeItem($0)) }
    }

    private static func submenu(_ title: String, in menu: NSMenu) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        item.submenu = submenu
        menu.addItem(item)
        return submenu
    }
}
