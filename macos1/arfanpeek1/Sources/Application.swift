import AppKit
import WebKit

@MainActor final class Application: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    private(set) var pages: [Page] = []
    let recents = Recents()
    private(set) lazy var opener = OpenWindow(recents, choose:{ [weak self] in self?.chooseFile() }) { [weak self] in
        self?.open(URLRequest(url:$0), focus:true)
    }
    let layoutSession = UUID()
    private var count = 0
    private var corner = NSPoint.zero
    #if LIVE_TESTS
    let clipboard = Clipboard(.withUniqueName()) // Tests must not touch the real clipboard or preferences.
    var previewFirst = false
    #else
    let clipboard = Clipboard(.general)
    var previewFirst: Bool {
        get { UserDefaults.standard.bool(forKey:"previewFirst") }
        set { UserDefaults.standard.set(newValue, forKey:"previewFirst") }
    }
    #endif
    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Attached, the inspector would take space from the page and change its layout.
        UserDefaults.standard.register(defaults:["__WebInspectorPageGroupLevel1__.WebKit2InspectorStartsAttached":false])
        do { try PresetFiles.prepare() } catch { NSLog("ArfanPeek1: the presets could not be copied: \(error.localizedDescription)") }
        installMenu()
        if !ControlSocket.serve({ [weak self] in await self?.answer($0) ?? Data() }) {
            NSLog("ArfanPeek1: the arfanpeek command can't reach this copy; another one is running or \(ControlSocket.path) can't be made")
        }
        #if LIVE_TESTS
        Task { await selfTest(self) }
        #else
        // The CLI opens its own page. Started by hand with nothing to show, ask for one.
        if !CommandLine.arguments.contains("--background") {
            NSApp.activate()
            DispatchQueue.main.async { if self.pages.isEmpty { self.askForPage() } }
        }
        #endif
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { open(URLRequest(url:url), focus:true) }
    }
    func applicationWillTerminate(_ notification: Notification) { clipboard.finish() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        if pages.isEmpty { askForPage(); return false }
        return true
    }

    // MARK: Windows

    @discardableResult func open(_ request: URLRequest, focus: Bool, size: NSSize? = nil, remember: Bool = true) -> Page {
        let page = add(Page.configuration(), focus:focus, size:size)
        if remember { page.remember = request.url }
        page.load(request)
        return page
    }
    func add(_ configuration: WKWebViewConfiguration, focus: Bool, size: NSSize? = nil) -> Page {
        count += 1
        let page = Page(id:"w\(count)", app:self, configuration:configuration, size:size ?? NSSize(width:1100,height:760))
        if pages.isEmpty { page.window.center(); corner = .zero }
        corner = page.window.cascadeTopLeft(from:corner)
        pages.append(page)
        NSApp.addWindowsItem(page.window, title:page.id, filename:false)
        if focus { show(page) } else { page.window.orderFrontRegardless() }
        return page
    }
    func show(_ page: Page) {
        if page.window.isMiniaturized { page.window.deminiaturize(nil) }
        page.window.makeKeyAndOrderFront(nil)
        page.window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps:true)
    }
    func closed(_ page: Page) {
        NSApp.removeWindowsItem(page.window)
        pages.removeAll { $0 === page }
    }
    func renamed(_ page: Page) { NSApp.changeWindowsItem(page.window, title:page.window.title, filename:false) }
    /// The page an action is for: the window that got the shortcut, or the one in front when the menu was used.
    private func page(for sender: Any?) -> Page? { pages.first { $0.window === sender as AnyObject? } ?? front }
    private var front: Page? {
        let key = NSApp.keyWindow
        return pages.first { $0.window === key || $0.preview?.window === key } ?? pages.first { $0.window === NSApp.mainWindow }
    }

    // MARK: Menu

    @objc func askForPage() {
        opener.show()
        NSApp.activate()
    }
    @objc func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html, .svg]
        if panel.runModal() == .OK, let url = panel.url { open(URLRequest(url:url), focus:true) }
    }
    @objc func pickElement(_ sender: Any?) { page(for:sender)?.startPick() }
    @objc func togglePreview() { previewFirst.toggle() }
    @objc func reloadPage(_ sender: Any?) { page(for:sender)?.reload() }
    @objc func hardReloadPage(_ sender: Any?) { page(for:sender)?.reload(hard:true) }
    @objc func inspectPage(_ sender: Any?) { do { try page(for:sender)?.inspect() } catch { NSAlert(error:error).runModal() } }
    @objc func closePage(_ sender: Any?) {
        guard let front = page(for:sender) else { NSApp.keyWindow?.performClose(nil); return }
        if let preview = front.preview { preview.cancelPick() } else { front.window.close() }
    }
    @objc func minimizePage(_ sender: Any?) { page(for:sender)?.window.miniaturize(nil) }
    // The Presets menu is made again from the files every time it opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for section in PresetFiles.load() {
            for preset in section.presets {
                let item = menu.addItem(withTitle:preset.name, action:#selector(choosePreset(_:)), keyEquivalent:"")
                item.target = self; item.representedObject = preset
            }
            for problem in section.problems { menu.addItem(withTitle:"⚠︎ " + problem, action:nil, keyEquivalent:"") }
            menu.addItem(.separator())
        }
        let next = menu.addItem(withTitle:"Next Preset", action:#selector(nextPreset), keyEquivalent:PageWindow.nextPresetKey)
        next.keyEquivalentModifierMask = [.command,.option]
        next.target = self
        menu.addItem(withTitle:"Edit Presets…", action:#selector(editPresets), keyEquivalent:"").target = self
    }
    @objc func choosePreset(_ item: NSMenuItem) {
        if let preset = item.representedObject as? Preset, let front { apply(preset, to:front) }
    }
    @objc func nextPreset(_ sender: Any?) {
        guard let page = page(for:sender) else { return }
        let presets = PresetFiles.load().flatMap(\.presets)
        if let preset = followingPreset(for:page, in:presets) { apply(preset, to:page) }
    }
    func followingPreset(for page: Page, in presets: [Preset]) -> Preset? {
        guard !presets.isEmpty else { return nil }
        let previous = presets.firstIndex { $0.id == page.lastPreset } ?? -1
        return presets[(previous + 1) % presets.count]
    }
    @objc func editPresets() {
        do { try PresetFiles.prepare() } catch { NSAlert(error:error).runModal(); return }
        NSWorkspace.shared.open(PresetFiles.folder)
    }
    func apply(_ preset: Preset, to page: Page) {
        guard let frame = presetFrame(preset, for:page) else { NSSound.beep(); return }
        apply(preset, frame:frame, to:page)
    }
    func presetArea(for page: Page) -> NSRect? {
        guard !page.window.styleMask.contains(.fullScreen) else { return nil }
        return (page.window.screen ?? NSScreen.main)?.visibleFrame
    }
    func presetFrame(_ preset: Preset, for page: Page) -> NSRect? {
        presetArea(for:page).map { preset.frame(in:$0, minimum:page.window.minSize) }
    }
    func apply(_ preset: Preset, frame: NSRect, to page: Page) {
        page.window.setFrame(frame, display:true, animate:false)
        page.lastPreset = preset.id
        page.preview?.place()
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(togglePreview) { item.state = previewFirst ? .on : .off }
        if item.action == #selector(nextPreset) {
            return front != nil && PresetFiles.load().contains { !$0.presets.isEmpty }
        }
        let needsPage = [#selector(pickElement), #selector(reloadPage), #selector(hardReloadPage), #selector(inspectPage), #selector(minimizePage), #selector(choosePreset(_:))]
        return !needsPage.contains { $0 == item.action } || front != nil
    }
    private func installMenu() {
        let bar = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = NSMenuItem(); bar.addItem(item)
            let menu = NSMenu(title:name); item.submenu = menu; return menu
        }
        func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String, shift: Bool = false, own: Bool = true) {
            let item = menu.addItem(withTitle:title, action:action, keyEquivalent:key)
            if shift { item.keyEquivalentModifierMask = [.command,.shift] }
            if own { item.target = self }
        }
        let app = menu("ArfanPeek1")
        add(app, "About ArfanPeek1", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", own:false)
        add(app, "Hide ArfanPeek1", #selector(NSApplication.hide(_:)), "h", own:false)
        add(app, "Quit ArfanPeek1", #selector(NSApplication.terminate(_:)), "q", own:false)
        let file = menu("File")
        add(file, "New Window…", #selector(askForPage), "n")
        add(file, "Open File…", #selector(chooseFile), "o")
        add(file, "Close Window", #selector(closePage), "w")
        let edit = menu("Edit")
        for (name, key, action) in [("Undo","z","undo:"),("Redo","z","redo:"),("Cut","x","cut:"),("Copy","c","copy:"),("Paste","v","paste:"),("Select All","a","selectAll:")] {
            add(edit, name, NSSelectorFromString(action), key, shift:name == "Redo", own:false)
        }
        let page = menu("Page")
        add(page, "Pick Element", #selector(pickElement), "c", shift:true)
        add(page, "Show Preview Before Copying", #selector(togglePreview), "p", shift:true)
        page.addItem(.separator())
        add(page, "Reload", #selector(reloadPage), "r")
        add(page, "Hard Reload", #selector(hardReloadPage), "r", shift:true)
        add(page, "Web Inspector", #selector(inspectPage), "i", shift:true)
        let presets = menu("Presets")
        presets.delegate = self
        menuNeedsUpdate(presets)
        let windows = menu("Window")
        add(windows, "Minimize", #selector(minimizePage), "m")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }
}

@main struct Startup {
    @MainActor static func main() {
        let app = NSApplication.shared, delegate = Application()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
