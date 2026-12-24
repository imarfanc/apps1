import AppKit
import WebKit

@MainActor final class Application: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var pages: [Page] = []
    private var count = 0
    private var corner = NSPoint.zero
    #if LIVE_TESTS
    let pasteboard = NSPasteboard.withUniqueName() // Tests must not touch the real clipboard or preferences.
    var previewFirst = false
    #else
    let pasteboard = NSPasteboard.general
    var previewFirst: Bool {
        get { UserDefaults.standard.bool(forKey:"previewFirst") }
        set { UserDefaults.standard.set(newValue, forKey:"previewFirst") }
    }
    #endif
    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Attached, the inspector would take space from the page and change its layout.
        UserDefaults.standard.register(defaults:["__WebInspectorPageGroupLevel1__.WebKit2InspectorStartsAttached":false])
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
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        if pages.isEmpty { askForPage(); return false }
        return true
    }

    // MARK: Windows

    @discardableResult func open(_ request: URLRequest, focus: Bool, size: NSSize? = nil) -> Page {
        let page = add(Page.configuration(), focus:focus, size:size)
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
    private var front: Page? {
        let key = NSApp.keyWindow
        return pages.first { $0.window === key || $0.preview?.window === key } ?? pages.first { $0.window === NSApp.mainWindow }
    }

    // MARK: Menu

    @objc func askForPage() {
        let alert = NSAlert()
        alert.messageText = "Open a page"
        alert.informativeText = "A URL, a port such as localhost:8000, or the path of an HTML file."
        let input = NSTextField(frame:NSRect(x:0,y:0,width:320,height:24))
        input.placeholderString = "localhost:8000"
        alert.accessoryView = input
        alert.addButton(withTitle:"Open"); alert.addButton(withTitle:"Choose File…"); alert.addButton(withTitle:"Cancel")
        alert.window.initialFirstResponder = input
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            do { open(URLRequest(url:try PageURL.parse(input.stringValue)), focus:true) } catch { NSAlert(error:error).runModal() }
        case .alertSecondButtonReturn: chooseFile()
        default: break
        }
    }
    @objc func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html, .svg]
        if panel.runModal() == .OK, let url = panel.url { open(URLRequest(url:url), focus:true) }
    }
    @objc func pickElement() { front?.startPick() }
    @objc func togglePreview() { previewFirst.toggle() }
    @objc func reloadPage() { front?.reload() }
    @objc func inspectPage() { do { try front?.inspect() } catch { NSAlert(error:error).runModal() } }
    @objc func closePage() {
        guard let front else { NSApp.keyWindow?.performClose(nil); return }
        if let preview = front.preview { preview.cancelPick() } else { front.window.close() }
    }
    @objc func minimizePage() { front?.window.miniaturize(nil) }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(togglePreview) { item.state = previewFirst ? .on : .off }
        let needsPage = [#selector(pickElement), #selector(reloadPage), #selector(inspectPage), #selector(minimizePage)]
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
        add(page, "Web Inspector", #selector(inspectPage), "i", shift:true)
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
