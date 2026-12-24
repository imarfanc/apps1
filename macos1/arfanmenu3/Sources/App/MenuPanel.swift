import AppKit

/// Builds the native `NSMenu` shown on right-click of the Menu Bar Icon.
/// Rebuilt on every open, so check marks and the pinned list are always current.
@MainActor
final class MenuPanel: NSObject {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    func build() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        add(to: menu, title: "Settings…", action: #selector(openSettings), key: ",")
        menu.addItem(.separator())

        add(to: menu, title: "MiddleClick", action: #selector(toggleMiddleClick), state: model.settings.middleClickEnabled)
        add(to: menu, title: "SuperKey", action: #selector(toggleSuperKey), state: model.settings.superKeyEnabled)
        add(to: menu, title: "DockClick", action: #selector(toggleDockClick), state: model.settings.dockClickEnabled)
        menu.addItem(.separator())

        for shortcut in model.shortcutLibrary.pinned {
            let item = add(to: menu, title: shortcut.name, action: #selector(runShortcut(_:)))
            item.representedObject = shortcut.id
            item.setVisibleImage(symbol(shortcut.validSymbol))
        }

        let shortcutsItem = NSMenuItem(title: "Custom Shortcuts", action: nil, keyEquivalent: "")
        shortcutsItem.setVisibleImage(symbol("command"))
        let shortcutsMenu = NSMenu()
        for category in model.shortcutLibrary.categories {
            let categoryItem = NSMenuItem(title: category, action: nil, keyEquivalent: "")
            let categoryMenu = NSMenu()
            for shortcut in model.shortcutLibrary.ordered where shortcut.category == category {
                let item = add(to: categoryMenu, title: shortcut.name, action: #selector(runShortcut(_:)))
                item.representedObject = shortcut.id
                item.setVisibleImage(symbol(shortcut.validSymbol))
            }
            categoryItem.submenu = categoryMenu
            shortcutsMenu.addItem(categoryItem)
        }
        shortcutsItem.submenu = shortcutsMenu
        shortcutsItem.isEnabled = !model.shortcutLibrary.categories.isEmpty
        menu.addItem(shortcutsItem)

        add(to: menu, title: "Custom Shortcuts…", action: #selector(openShortcuts))
        add(to: menu, title: "Preset Shortcuts…", action: #selector(openPresets))
        add(to: menu, title: "Open Quick Panel…", action: #selector(openQuickPanel))
        add(to: menu, title: "Open App Launcher…", action: #selector(openLauncher))
        add(to: menu, title: model.appSwitcherPanel.isVisible ? "Hide App Switcher" : "Show App Switcher", action: #selector(toggleAppSwitcher))
        menu.addItem(.separator())

        add(to: menu, title: "Launch at Login", action: #selector(toggleLaunchAtLogin), state: model.launchAtLogin)
        let dockIconItem = NSMenuItem(title: "Dock Icon", action: nil, keyEquivalent: "")
        let dockIconMenu = NSMenu(title: "Dock Icon")
        for mode in [DockIconMode.always, .whileWindowOpen, .never] {
            let item = add(to: dockIconMenu, title: mode.title, action: #selector(chooseDockIconMode(_:)), state: model.settings.dockIconMode == mode)
            item.representedObject = mode.rawValue
        }
        dockIconItem.submenu = dockIconMenu
        menu.addItem(dockIconItem)
        menu.addItem(.separator())

        add(to: menu, title: "Feedback…", action: #selector(openFeedback))
        add(to: menu, title: "Restart ArfanMenu3", action: #selector(restart))
        add(to: menu, title: "Quit ArfanMenu3", action: #selector(quit), key: "q")
        return menu
    }

    @discardableResult
    private func add(to menu: NSMenu, title: String, action: Selector, key: String = "", state: Bool? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = true
        if let state { item.state = state ? .on : .off }
        menu.addItem(item)
        return item
    }

    /// A template image in the 16pt icon box, so every symbol sits on one
    /// centre line. Assign it with `setVisibleImage`, or macOS 27 hides it.
    private func symbol(_ name: String) -> NSImage? { SymbolRenderer.menuImage(name: name) }

    // MARK: Actions

    @objc private func openSettings() { WindowManager.shared.showSettings() }
    @objc private func openShortcuts() { WindowManager.shared.show(route: "shortcuts") }
    @objc private func openPresets() { WindowManager.shared.show(route: "presets") }
    @objc private func toggleAppSwitcher() { model.toggleAppSwitcher() }
    @objc private func openQuickPanel() { model.showQuickPanel() }
    @objc private func openLauncher() { model.showLauncher() }
    @objc private func toggleMiddleClick() { model.settings.middleClickEnabled.toggle() }
    @objc private func toggleSuperKey() { model.settings.superKeyEnabled.toggle() }
    @objc private func toggleDockClick() { model.settings.dockClickEnabled.toggle() }
    @objc private func toggleLaunchAtLogin() { model.setLaunchAtLogin(!model.launchAtLogin) }
    @objc private func chooseDockIconMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = DockIconMode(rawValue: raw) else { return }
        model.settings.dockIconMode = mode
    }
    @objc private func openFeedback() { FeedbackWindow.shared.show() }
    @objc private func restart() { AppRestart.run() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func runShortcut(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        model.runShortcut(id)
    }
}
