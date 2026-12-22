import AppKit
import WebKit

/// The selected local server owns discovery and page addresses. The Mac owns the window and Rex confirmation.
@MainActor final class AppDelegate: NSObject, NSMenuItemValidation {
    var window: NSWindow!
    let split = NSSplitViewController()
    var sidebarItem: NSSplitViewItem!
    let sidebar = Sidebar()
    let viewer = Viewer()
    let host = NSView()
    private var collapsed: NSKeyValueObservation?
    private var settingsWindow: NSWindow?
    private var drawerOpen = false
    private var listWidth = Config.sidebarWidth
    private var source: PreviewServer = .python
    private var apps: [HtmlApp] { catalog?.rows ?? [] }
    private var catalog: Catalog? { didSet { viewer.catalog = catalog } }
    private var busy = false
    private var serverReady: Bool?
    private var serverCheck: Task<Void, Never>?
    private var problem: String?
    /// The id of the open app, kept in preferences as `openApp`, so it opens again next time.
    private var openId: String? { didSet { UserDefaults.standard.set(openId, forKey: source.openKey) } }
    private var started = false

    func attach(_ parent: NSView) {
        window = parent.window!
        window.minSize = NSSize(width: 560, height: 360)
        host.frame = NSRect(x: 0, y: parent.isFlipped ? 38 : 0, width: parent.bounds.width, height: parent.bounds.height - 38)
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.zPosition = 10
        parent.addSubview(host, positioned: .above, relativeTo: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidBecomeKey), name: NSWindow.didBecomeKeyNotification, object: window)
        let saved = UserDefaults.standard.string(forKey: "library")
        source = PreviewServer(rawValue: saved ?? "") ?? .python
        if saved == "htmls1" { UserDefaults.standard.set(source.rawValue, forKey: "library") }
        openId = UserDefaults.standard.string(forKey: source.openKey)
        sidebar.onDrawer = { [weak self] open in
            guard let self, self.drawerOpen != open else { return }
            self.drawerOpen = open
            self.layoutTitlebar()
        }
        sidebar.onLibrary = { [weak self] in self?.switchLibrary($0) }
        sidebar.onCopy = { [weak self] in self?.copyPageURL() ?? false }
        viewer.onAddressChange = { [weak self] in self?.refreshSidebar() }
        sidebar.onFolder = { [weak self] in self?.openFolder() }
        buildMenu()
        sidebar.onOpen = { [weak self] in self?.open($0, page: $1) }
        sidebar.onServer = { [weak self] action in
            switch action {
            case "openBrowser": self?.openInBrowser()
            case "openLibrary": self?.openLibrary()
            default: self?.startServer()
            }
        }
        viewer.onShow = { [weak self] in self?.showed($0) }
        makeWindow()
        started = true
        refresh()
    }
    func checkWindow() async {
        for _ in 0..<60 {
            if !apps.isEmpty, (try? await sidebar.renderedApps()) == true { break }
            try? await Task.sleep(for: .milliseconds(150))
        }
        guard !apps.isEmpty, (try? await sidebar.renderedApps()) == true,
              viewer.view.bounds.width > 0 else { print("Library did not render"); exit(1) }
        toggleSidebar()
        try? await Task.sleep(for: .milliseconds(650))
        let hidden = sidebarItem.isCollapsed
        toggleSidebar()
        try? await Task.sleep(for: .milliseconds(650))
        guard hidden, !sidebarItem.isCollapsed, (try? await sidebar.renderedApps()) == true else {
            print("Sidebar toggle failed"); exit(1)
        }
        print("✓ \(source.libraryName): \(apps.count) catalog entries, sidebar rendered, collapsed and restored")
        exit(0)
    }

    private func makeWindow() {
        sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = Config.sidebarNarrowest
        sidebarItem.maximumThickness = Config.sidebarWidest
        sidebarItem.canCollapse = true
        let right = NSSplitViewItem(viewController: viewer)
        right.minimumThickness = 320
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(right)

        split.splitView.isVertical = true
        split.view.frame = host.bounds
        split.view.autoresizingMask = [.width, .height]
        host.addSubview(split.view)
        host.layoutSubtreeIfNeeded()
        window.setFrameAutosaveName("Main")
        split.splitView.setPosition(Config.sidebarWidth, ofDividerAt: 0)
        split.splitView.autosaveName = "Sidebar"  // and from here on, the width you left it at
        if sidebar.rail { configureSidebar() }
        collapsed = sidebarItem.observe(\.isCollapsed) { [weak self] _, _ in DispatchQueue.main.async { self?.layoutTitlebar() } }
        layoutTitlebar()
    }
    private func layoutTitlebar() {
        sidebar.place(in: host, expanded: drawerOpen, hidden: sidebarItem.isCollapsed)
    }
    private func configureSidebar() {
        if sidebar.rail {
            let width = sidebar.view.bounds.width
            if width >= Config.sidebarNarrowest { listWidth = width }
            split.splitView.autosaveName = nil
            sidebarItem.minimumThickness = 64
            sidebarItem.maximumThickness = 64
        } else {
            sidebarItem.maximumThickness = Config.sidebarWidest
            sidebarItem.minimumThickness = Config.sidebarNarrowest
            split.splitView.autosaveName = "Sidebar"
        }
        if !sidebarItem.isCollapsed { split.splitView.setPosition(sidebar.rail ? 64 : listWidth, ofDividerAt: 0) }
        layoutTitlebar()
    }

    @objc func showSettings() {
        if let settingsWindow { settingsWindow.makeKeyAndOrderFront(nil); return }
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 92),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Settings"
        panel.isReleasedWhenClosed = false
        let label = NSTextField(labelWithString: "Sidebar appearance")
        let choice = NSPopUpButton(frame: .zero, pullsDown: false)
        choice.addItems(withTitles: ["List", "Icon rail"])
        choice.selectItem(at: sidebar.rail ? 1 : 0)
        choice.setAccessibilityLabel(label.stringValue)
        choice.target = self
        choice.action = #selector(changeAppearance(_:))
        label.sizeToFit()
        label.setFrameOrigin(NSPoint(x: 22, y: (92 - label.frame.height) / 2))
        choice.frame = NSRect(x: 180, y: 31, width: 140, height: 30)
        panel.contentView?.addSubview(label)
        panel.contentView?.addSubview(choice)
        panel.initialFirstResponder = choice
        settingsWindow = panel
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc func changeAppearance(_ sender: NSPopUpButton) {
        let rail = sender.indexOfSelectedItem == 1
        guard rail != sidebar.rail else { return }
        sidebar.rail = rail
        UserDefaults.standard.set(rail, forKey: "sidebarRail")
        drawerOpen = false
        configureSidebar()
        refreshSidebar()
    }

    @objc func togglePanel() {
        if sidebar.rail {
            if sidebarItem.isCollapsed { sidebarItem.isCollapsed = false }
            sidebar.toggleDrawer()
            return
        }
        if sidebarItem.isCollapsed {
            sidebarItem.isCollapsed = false
            sidebar.panelVisible = true
        } else {
            sidebar.panelVisible.toggle()
        }
        layoutTitlebar()
    }

    @objc func toggleSidebar() { split.toggleSidebar(nil) }

    // MARK: Apps

    @objc func windowDidBecomeKey(_ notification: Notification) { if started && !busy { refresh() } }

    private func switchLibrary(_ next: PreviewServer) {
        guard !busy, next != source else { refreshSidebar(); return }
        serverCheck?.cancel()
        source = next
        UserDefaults.standard.set(source.rawValue, forKey: "library")
        openId = UserDefaults.standard.string(forKey: source.openKey)
        catalog = nil
        serverReady = nil
        problem = nil
        viewer.showMessage("Loading \(source.libraryName)", detail: "Checking the local server…")
        refresh()
    }

    private func refresh(reload: Bool = false) {
        guard !busy else { return }
        serverCheck?.cancel()
        refreshSidebar()
        serverCheck = Task { @MainActor in
            do {
                let result = try await source.catalog()
                guard !Task.isCancelled else { return }
                apply(result, reload: reload)
            } catch {
                guard !Task.isCancelled else { return }
                unavailable(error)
            }
        }
    }

    private func apply(_ result: Catalog, reload: Bool = false) {
        catalog = result
        problem = nil
        serverReady = true
        if let selected = apps.first(where: { $0.id == openId }) {
            if viewer.current == nil || viewer.app?.id != selected.id || viewer.app?.url != selected.url {
                open(selected.id)
            } else if reload { viewer.web.reload() }
        } else {
            openId = nil
            viewer.showMessage(apps.isEmpty ? "No HTML apps here" : "Pick an app",
                               detail: apps.isEmpty ? "The selected catalog is empty. Press ⌘R to check again." : "Click one in the sidebar to open it here.")
        }
        refreshSidebar()
    }

    private func unavailable(_ error: Error) {
        catalog = nil
        serverReady = false
        problem = error.localizedDescription
        // Keep an already loaded page and its unsaved edits during a temporary outage.
        if viewer.current == nil { viewer.showMessage("Can’t load \(source.libraryName)", detail: error.localizedDescription) }
        refreshSidebar()
    }

    private func refreshSidebar() {
        let page = viewer.current.flatMap { viewer.app?.link(at: $0)?.path }
        sidebar.show(source: source, open: openId, problem: problem, catalog: catalog, page: page, address: viewer.current, busy: busy, serverReady: serverReady)
    }

    private func open(_ id: String, page: String? = nil) {
        guard let app = apps.first(where: { $0.id == id }), let address = app.destination(page) else { return }
        openId = id
        let shown = viewer.current?.absoluteString.split(separator: "#").first.map(String.init)
        if viewer.app?.id != id || shown != address.absoluteString {
            viewer.open(app, at: address)
        }
        refreshSidebar()
        window.makeFirstResponder(viewer.web)
    }

    /// A page opened, maybe through Back or Forward, so the sidebar follows it.
    private func showed(_ app: HtmlApp) {
        guard app.id != openId else { refreshSidebar(); return }
        openId = app.id
        refreshSidebar()
    }

    private func step(_ by: Int) {
        guard !apps.isEmpty else { return }
        let now = apps.firstIndex { $0.id == openId }
        open(apps[now.map { ($0 + by + apps.count) % apps.count } ?? (by > 0 ? 0 : apps.count - 1)].id)
    }
    @objc func nextApp() { step(1) }
    @objc func previousApp() { step(-1) }

    @objc func openFolder() { NSWorkspace.shared.open(source.root) }
    @objc func reload() { refresh(reload: true) }
    @objc func goBack() { viewer.go(true) }
    @objc func goForward() { viewer.go(false) }

    @objc func showInFinder() {
        if let file = viewer.app?.finderFile(in: source.root) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }

    // Only the active WebKit view supplies clipboard content, never the sidebar message.
    func copyPageURL(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let address = viewer.current, source.isPage(address) else { return false }
        return Self.copy(address, to: pasteboard)
    }

    static func copy(_ address: URL, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(address.absoluteString, forType: .string)
    }

    @objc func startServer() { useServer(nil) }
    @objc func openLibrary() { useServer(source.base) }
    @objc func openInBrowser() { if let url = viewer.current { useServer(url) } }

    private func useServer(_ destination: URL?) {
        guard !busy else { return }
        serverCheck?.cancel()
        busy = true
        refreshSidebar()
        Task { @MainActor in
            defer { busy = false; refreshSidebar() }
            do {
                let result: Catalog
                do { result = try await source.catalog() }
                catch PreviewServer.Failure.offline {
                    let alert = NSAlert()
                    alert.messageText = "Start the library server in Rex?"
                    alert.informativeText = "Run \(source.serverCommand) in \(source.folder). The server stays in its Rex tab after you quit."
                    if source == .rust {
                        alert.informativeText += " On first use, the launcher installs the terminal interface’s dependencies with npm."
                    }
                    alert.addButton(withTitle: "Start in Rex")
                    alert.addButton(withTitle: "Cancel")
                    guard alert.runModal() == .alertFirstButtonReturn else { unavailable(PreviewServer.Failure.offline); return }
                    result = try await source.launch()
                }
                apply(result)
                if let destination { NSWorkspace.shared.open(destination) }
            } catch {
                unavailable(error)
                let alert = NSAlert()
                alert.messageText = "Can’t open \(source.libraryName)"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(showInFinder): return viewer.app != nil
        case #selector(openInBrowser): return viewer.current != nil && !busy
        case #selector(startServer): return !busy && serverReady == false
        case #selector(openLibrary): return !busy
        case #selector(nextApp), #selector(previousApp): return !apps.isEmpty
        case #selector(goBack): return viewer.canGoBack
        case #selector(goForward): return viewer.canGoForward
        default: return true
        }
    }

    // MARK: Menu

    private func buildMenu() {
        let main = NSMenu()
        @discardableResult func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let item = NSMenuItem(); let sub = NSMenu(title: title)
            items.forEach(sub.addItem); item.submenu = sub; main.addItem(item); return sub
        }
        func item(_ title: String, _ action: Selector?, _ key: String, _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.keyEquivalentModifierMask = mods; i.target = target; return i
        }
        menu("ArfanHtml2", [
            item("About ArfanHtml2", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item("Settings…", #selector(showSettings), ",", target: self),
            .separator(),
            item("Hide ArfanHtml2", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            item("Quit ArfanHtml2", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("File", [
            item("Open Library Folder", #selector(openFolder), "o", target: self),
            .separator(),
            item("Show App in Finder", #selector(showInFinder), "r", [.command, .shift], target: self),
            item("Start Server in Rex…", #selector(startServer), "", target: self),
            item("Open Library in Browser", #selector(openLibrary), "", target: self),
            item("Open App in Browser", #selector(openInBrowser), "", target: self),
            .separator(),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ])
        menu("Edit", [
            item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        menu("View", [
            item("Show or Hide Library Controls", #selector(togglePanel), "f", [.command, .shift], target: self),
            item("Show or Hide Sidebar", #selector(toggleSidebar), "b", target: self),
            item("Reload", #selector(reload), "r", target: self),
            .separator(),
            item("Previous App", #selector(previousApp), "\u{F700}", [.command, .option], target: self),
            item("Next App", #selector(nextApp), "\u{F701}", [.command, .option], target: self),
            .separator(),
            item("Back", #selector(goBack), "[", target: self), item("Forward", #selector(goForward), "]", target: self),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        // Naming it the Window menu lets macOS add its own items: Fill, Center, Move & Resize and the window list.
        NSApp.windowsMenu = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), ""),
        ])
        // The Help menu gets macOS's search box, which finds any menu item by name.
        NSApp.helpMenu = menu("Help", [])
        NSApp.mainMenu = main
    }
}

@MainActor private var controller: AppDelegate?
@MainActor @_cdecl("watch_window") public func watchWindow() {
    // Rune may publish its key window before the content view is installed.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        guard controller == nil else { return }
        guard let window = NSApp?.windows.first(where: { $0.isVisible && $0.frame.width >= 500 && $0.canBecomeKey }),
              let parent = window.contentView else { watchWindow(); return }
        controller = AppDelegate()
        controller?.attach(parent)
        if ProcessInfo.processInfo.environment["ARFAN_WINDOW_TEST"] == "1" {
            Task { await controller?.checkWindow() }
        }
    }
}
@MainActor @_cdecl("toggle_sidebar") public func toggleSidebar() {
    controller?.toggleSidebar()
}
@MainActor @_cdecl("web_tests") public func webTests() -> Int32 {
    _ = NSApplication.shared
    return SelfTests.run()
}
