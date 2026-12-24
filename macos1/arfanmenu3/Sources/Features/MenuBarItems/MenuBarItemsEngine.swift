import AppKit

/// Each enabled definition owns a native status item and a configurable dropdown.
@MainActor
final class MenuBarItemsEngine: NSObject, @preconcurrency FeatureEngine, NSMenuDelegate {
    private(set) var isRunning = false
    var diagnostic: String? { nil }
    var runActionHandler: ((AssignedAction) -> Void)?
    private var definitions: [CustomMenuBarItem] = []
    private var shortcutIDs: Set<UUID> = []
    private var statusItems: [UUID: NSStatusItem] = [:]

    func configure(_ definitions: [CustomMenuBarItem], shortcutIDs: Set<UUID>) {
        guard self.definitions != definitions || self.shortcutIDs != shortcutIDs else { return }
        self.definitions = definitions
        self.shortcutIDs = shortcutIDs
        if isRunning { refresh() }
    }
    func start() {
        guard !isRunning else { return }
        isRunning = true
        refresh()
    }
    func stop() {
        guard isRunning else { return }
        isRunning = false
        for item in statusItems.values { NSStatusBar.system.removeStatusItem(item) }
        statusItems.removeAll()
    }
    private func refresh() {
        let enabled = definitions.filter(\.enabled)
        let desired = Set(enabled.map(\.id))
        for id in Array(statusItems.keys) where !desired.contains(id) {
            if let item = statusItems.removeValue(forKey: id) { NSStatusBar.system.removeStatusItem(item) }
        }
        for definition in enabled {
            let item: NSStatusItem
            if let existing = statusItems[definition.id] { item = existing }
            else {
                item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "customMenuBarItem.\(definition.id.uuidString)"
                let menu = NSMenu()
                menu.identifier = NSUserInterfaceItemIdentifier(definition.id.uuidString)
                menu.delegate = self
                menu.autoenablesItems = false
                item.menu = menu
                statusItems[definition.id] = item
            }
            let image = definition.resolvedDisplayMode == .verticalLine ? Self.verticalLineImage()
                : definition.displayedSymbol.isEmpty ? nil
                : NSImage(systemSymbolName: definition.displayedSymbol, accessibilityDescription: definition.title)
                    ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: definition.title)
            image?.isTemplate = true
            image?.size = NSSize(width: 18, height: 18)
            item.button?.image = image
            item.button?.title = definition.displayedText
            item.button?.imagePosition = definition.displayedText.isEmpty ? .imageOnly : .imageLeading
            // Keep a blank item clickable instead of collapsing its status-bar slot.
            item.length = image == nil && definition.displayedText.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
            item.button?.toolTip = definition.title
            item.button?.setAccessibilityLabel(definition.title.isEmpty ? "Menu Bar Items" : definition.title)
        }
    }
    /// A centered one-point rule, independent of font metrics and SF Symbol availability.
    private static func verticalLineImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 8.5, y: 2, width: 1, height: 14), xRadius: 0.5, yRadius: 0.5).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let id = menu.identifier.flatMap({ UUID(uuidString: $0.rawValue) }),
              let definition = definitions.first(where: { $0.id == id }) else { return }
        populate(menu, definition: definition)
    }
    /// Also exercised without creating any status items by the self-test.
    func populate(_ menu: NSMenu, definition: CustomMenuBarItem) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        for entry in definition.entries {
            if entry.kind == .separator { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: entry.title, action: #selector(runEntry(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = [definition.id.uuidString, entry.id.uuidString]
            item.isEnabled = runnable(entry) != nil
            if entry.shortcutID != nil && !item.isEnabled { item.title += " (shortcut unavailable)" }
            menu.addItem(item)
        }
        if definition.entries.isEmpty {
            let empty = NSMenuItem(title: "Add entries in Menu Bar Items settings", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
    }
    /// A deleted shortcut leaves its entry with nothing to run.
    private func runnable(_ entry: MenuBarEntry) -> AssignedAction? {
        if case .script(let id)? = entry.action, !shortcutIDs.contains(id) { return nil }
        return entry.action
    }
    @objc private func runEntry(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? [String], ids.count == 2,
              let definition = definitions.first(where: { $0.enabled && $0.id.uuidString == ids[0] }),
              let entry = definition.entries.first(where: { $0.id.uuidString == ids[1] }), entry.kind != .separator else { return }
        // Let the dropdown finish closing before an action opens another surface.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRunning else { return }
            if let action = self.runnable(entry) { self.runActionHandler?(action) }
        }
    }
}
