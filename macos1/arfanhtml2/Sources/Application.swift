import AppKit
import WebKit

@MainActor final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var panel: NSWindow?
    private var settings: Interface?
    private var servers = [String:LibraryServer]()
    private var errors = [String:String]()
    private var sidebar: Interface!
    private let page = Page()
    private let button = SidebarToggle()
    private let grip = CornerGrip()
    private let empty = NSTextField(labelWithString:"")
    private var libraries = [Library]()
    private var current: Library?
    private var catalogs = [String:[Entry]]()
    private var searching = false
    private var checking = Set<String>()
    private var apps: [Entry] { current.flatMap { catalogs[$0.name] } ?? [] }
    private var active: String?
    private var activeLink: Int?
    private var collapsed = false
    private var contentOnly = false
    private var sidebarHidden: Bool { collapsed || contentOnly }
    private var picking = false
    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
    #if LIVE_TESTS
    private(set) var devMode = false // UI tests must not change the installed app’s preferences.
    #else
    private(set) var devMode = UserDefaults.standard.bool(forKey:"devMode") {
        didSet { UserDefaults.standard.set(devMode,forKey:"devMode") }
    }
    #endif
    private var status: String {
        guard let current else { return "Open Settings to add a library" }
        if let error = errors[current.name] { return error }
        if checking.contains(current.name) || servers[current.name]?.ready != true { return "Checking library…" }
        guard let rows = catalogs[current.name] else { return "Could not read this folder. Refresh to try again." }
        return "\(rows.count) apps"
    }
    private var note = "ArfanHtml2 serves these folders on this Mac while it’s open."
    private var request: Task<Void,Never>?
    private let width: CGFloat = 244
    private var inset: CGFloat { sidebarHidden ? 0 : width }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the inspector separate by default, especially for the narrow sidebar.
        UserDefaults.standard.register(defaults:["__WebInspectorPageGroupLevel1__.WebKit2InspectorStartsAttached":false])
        installMenu()
        window = makeWindow("ArfanHtml2",size:NSSize(width:1180,height:780),minimum:NSSize(width:560,height:360))
        let root = window.contentView!
        window.delegate = self
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.font = .systemFont(ofSize:15)
        root.addSubview(empty)
        sidebar = Interface("sidebar",actions:["settings","refresh","switch","finder","open","search"])
        if devMode { sidebar.web.setDevMode(true) }
        sidebar.onAction = { [weak self] in self?.handle($0,$1) }
        page.onAppLink = { [weak self] library, path in
            guard let self, self.current == library,
                  let app = self.catalogs[library.name]?.first(where:{ $0.url == path }) else { return }
            self.handle("open",["library":library.name,"id":app.id])
        }
        root.addSubview(sidebar.web)
        if let file = Bundle.main.url(forResource:"sidebar",withExtension:"svg",subdirectory:"Web/sidebar/svgs"),
           let image = NSImage(contentsOf:file) {
            image.size = NSSize(width:18,height:16)
            image.isTemplate = true
            button.image = image
        } else {
            button.image = NSImage(systemSymbolName:"sidebar.left",accessibilityDescription:"Toggle sidebar")
        }
        button.setAccessibilityLabel("Toggle sidebar")
        button.isBordered = false; button.bezelStyle = .inline
        button.toolTip = "Toggle sidebar (⌘B) or drag to move the window"
        button.target = self; button.action = #selector(toggle)
        root.addSubview(grip)
        root.addSubview(button)
        do { libraries = try Library.load() } catch { note = error.localizedDescription }
        current = libraries.first
        window.makeKeyAndOrderFront(nil)
        layout(); refresh()
        NSApp.activate(ignoringOtherApps:true)
        #if LIVE_TESTS
        testInterface(sidebar.web) { self.settings?.web }
        #endif
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    @objc func showMainWindow() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }
    @objc func reloadPage() { page.reload() }
    func windowDidResize(_ notification: Notification) { layout() }
    func windowDidEnterFullScreen(_ notification: Notification) { layout() }
    func windowDidExitFullScreen(_ notification: Notification) { layout() }
    private func layout() {
        guard let root = window?.contentView, let sidebar else { return }
        let size = root.bounds.size
        sidebar.web.frame = NSRect(x:0,y:0,width:width,height:size.height)
        sidebar.web.isHidden = sidebarHidden
        button.isHidden = contentOnly
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = contentOnly
        }
        empty.frame = NSRect(x:inset,y:size.height/2-12,width:size.width-inset,height:24)
        var center = NSPoint(x:92,y:size.height-18)
        if !window.styleMask.contains(.fullScreen), let zoom = window.standardWindowButton(.zoomButton) {
            let lights = zoom.convert(zoom.bounds,to:root)
            center = NSPoint(x:lights.maxX+23,y:lights.midY)
        }
        button.frame = NSRect(x:center.x-15,y:center.y-13,width:30,height:26)
        let fullScreen = window.styleMask.contains(.fullScreen)
        grip.isHidden = !collapsed || contentOnly || fullScreen
        button.wantsLayer = true
        button.layer?.zPosition = 11
        grip.frame = NSRect(x:button.frame.maxX, y:size.height-CornerGrip.size.height,
                            width:max(0,CornerGrip.size.width-button.frame.maxX), height:CornerGrip.size.height)
        page.resize(inset)
    }
    @objc func toggle() {
        collapsed = !sidebarHidden
        contentOnly = false
        layout()
    }
    @objc func toggleContentOnly() {
        contentOnly.toggle()
        layout()
    }
    @objc func showAbout() {
        showSettings()
        settings?.state?["showAbout"] = true
    }
    @objc func showSettings() {
        if let panel { panel.makeKeyAndOrderFront(nil); publishSettings(); return }
        let panel = makeWindow("Settings",size:NSSize(width:718,height:460),minimum:NSSize(width:570,height:340))
        let ui = Interface("settings",actions:["add","remove","devMode"])
        if devMode { ui.web.setDevMode(true) }
        ui.onAction = { [weak self] in self?.handle($0,$1) }
        self.settings = ui; self.panel = panel; panel.contentView = ui.web
        panel.delegate = self
        panel.makeKeyAndOrderFront(nil)
        publishSettings()
    }
    func applicationWillTerminate(_ notification: Notification) {
        for server in servers.values { server.stop() }
    }
    private func start(_ library: Library) {
        let name = library.name
        do {
            servers[name] = try LibraryServer(library) { [weak self] failure in
                guard let self else { return }
                if let failure {
                    self.errors[name] = failure
                    self.servers[name] = nil
                    if self.current == library { self.clearPage() }
                }
                self.publish()
            }
        } catch { errors[name] = error.localizedDescription }
    }
    private func clearPage() {
        page.clear(); active = nil; activeLink = nil
    }
    private func publishSettings() {
        let list = libraries.map { lib in
            var item = lib.message
            let ready = servers[lib.name]?.ready == true
            item["serverStatus"] = errors[lib.name] != nil ? "Unavailable" : ready ? "Running" : "Starting…"
            item["error"] = errors[lib.name]
            return item
        }
        settings?.state = ["libraries":list,"busy":picking,"note":note,"version":version,"devMode":devMode]
    }
    private func publish() {
        empty.isHidden = active != nil
        empty.stringValue = apps.isEmpty || errors[current?.name ?? ""] != nil ? status : "Choose an app from the sidebar"
        let list = libraries.map(\.message)
        let available = catalogs.filter { servers[$0.key]?.ready == true && errors[$0.key] == nil }
        let rows = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(available))) ?? [:]
        sidebar.state = ["catalogs":rows,"active":active ?? "","activeLink":activeLink ?? -1,"library":current?.name ?? "",
                         "libraries":list,"status":status,"searching":searching,"loading":!checking.isEmpty]
        publishSettings()
    }
    @objc func refresh() {
        request?.cancel()
        checking = Set(libraries.map(\.name))
        errors.removeAll()
        for library in libraries where servers[library.name] == nil { start(library) }
        publish()
        request = Task {
            await withTaskGroup(of:(String,Result<[Entry],Error>).self) { group in
                for library in libraries {
                    group.addTask { (library.name, Result { try library.catalog() }) }
                }
                for await (name, result) in group {
                    guard !Task.isCancelled else { return }
                    checking.remove(name)
                    if case .failure(let error) = result { errors[name] = error.localizedDescription }
                    catalogs[name] = try? result.get()
                    let ids = Set(catalogs[name]?.map(\.id) ?? [])
                    servers[name]?.appIDs = ids
                    if name == current?.name, let active, !ids.contains(active) { clearPage() }
                    publish()
                }
            }
        }
    }
    private func select(_ library: Library?) {
        if current != library { clearPage(); current = library }
        publish()
    }
    private func handle(_ action:String,_ body:[String:Any]) {
        let id = body["id"] as? String
        let chosen = libraries.first { $0.name == id }
        switch action {
        case "settings": showSettings()
        case "devMode":
            guard let enabled = body["enabled"] as? Bool, enabled != devMode else { return }
            devMode = enabled
            installMenu()
            sidebar.web.setDevMode(enabled)
            settings?.web.setDevMode(enabled)
            page.web?.setDevMode(enabled)
            publishSettings()
        case "refresh": refresh()
        case "search":
            searching = body["enabled"] as? Bool == true
            if searching { refresh() } else { publish() }
        case "finder": if let current { NSWorkspace.shared.open(current.folder) }
        case "switch": if let chosen { select(chosen) }
        case "open":
            guard let source = libraries.first(where:{ $0.name == body["library"] as? String }),
                  searching || source == current, servers[source.name]?.ready == true,
                  let item = catalogs[source.name]?.first(where:{$0.id == id}) else { return }
            var path = item.url
            if let index = body["link"] as? Int {
                guard item.links.indices.contains(index) else { return }
                path = item.links[index].url
            }
            guard let url = source.resolve(path) else { return }
            current = source
            searching = false
            page.open(url,library:source,id:item.id,in:window.contentView!,inset:inset)
            if devMode { page.web?.setDevMode(true) }
            active = item.id; activeLink = body["link"] as? Int; publish()
        case "add": add()
        case "remove":
            guard let chosen, !picking, panel?.attachedSheet == nil else { return }
            do {
                let next = libraries.filter { $0 != chosen }
                try Library.save(next); libraries = next; note = "Removed \(chosen.name) from this list only."
                if current == chosen { select(next.first) }
                servers.removeValue(forKey:chosen.name)?.stop()
                catalogs[chosen.name] = nil
                refresh()
            } catch { note = error.localizedDescription }
            publish()
        default: break
        }
    }
    private func add() {
        guard let panel, !picking, panel.attachedSheet == nil else { return }
        picking = true
        publishSettings()
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true; picker.canChooseFiles = false; picker.prompt = "Add Library"
        picker.beginSheetModal(for:panel) { [weak self] response in
            guard let self else { return }
            picking = false
            defer { publish() }
            guard response == .OK, let url = picker.url else { return }
            do {
                let lib = try Library(folder:url)
                guard !libraries.contains(where:lib.conflicts) else { throw Problem("Folder or name already registered.") }
                try Library.save(libraries + [lib]); libraries.append(lib); note = "Added \(lib.name)"
                if current == nil { select(lib) }
                refresh()
            } catch { note = error.localizedDescription }
        }
    }
}

extension Application: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(inspectCurrentApp) || page.web != nil
    }

    @objc func inspectCurrentApp() {
        guard devMode, let web = page.web else { return }
        showMainWindow()
        inspect(web)
    }

    @objc func inspectSidebar() {
        guard devMode else { return }
        showMainWindow()
        if sidebarHidden { toggle() }
        inspect(sidebar.web)
    }

    private func inspect(_ web: WKWebView) {
        let show = NSSelectorFromString("show")
        guard let inspector = web.localInspector, inspector.responds(to:show) else {
            web.isInspectable = true
            let alert = NSAlert()
            alert.messageText = "Open Web Inspector in Safari"
            alert.informativeText = "Choose Develop → This Mac → ArfanHtml2 in Safari to inspect this view."
            alert.beginSheetModal(for:window)
            return
        }
        inspector.perform(show)
    }

    @objc func openRex() {
        guard devMode else { return }
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier:"com.superlogical.rex"),
              workspace.open(url) else {
            NSApp.presentError(Problem("Couldn’t open Rex. Make sure Rex is installed on this Mac."))
            return
        }
    }
}
