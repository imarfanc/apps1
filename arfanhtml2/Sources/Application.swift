import AppKit
import WebKit

@MainActor final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var panel: NSWindow?
    private var settings: Interface?
    private var serverStates = [String:String]()
    private var monitor: Task<Void,Never>?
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
    private var hidden = false
    private var picking = false
    private var launches = [String:Task<Void,Never>]()
    private var status: String {
        guard let current else { return "Open Settings to add a library" }
        if checking.contains(current.name) { return "Checking library…" }
        guard let rows = catalogs[current.name] else { return "No catalog on port \(current.port). Check Settings." }
        return "\(rows.count) apps"
    }
    private var note = "Removing a library leaves its files and server untouched."
    private var request: Task<Void,Never>?
    private let width: CGFloat = 244
    private var inset: CGFloat { hidden ? 0 : width }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        window = makeWindow("ArfanHtml2",size:NSSize(width:1180,height:780),minimum:NSSize(width:560,height:360))
        let root = window.contentView!
        window.delegate = self
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.font = .systemFont(ofSize:15)
        root.addSubview(empty)
        sidebar = Interface("sidebar",actions:["settings","refresh","switch","finder","open","search"])
        sidebar.onAction = { [weak self] in self?.handle($0,$1) }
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
        sidebar.web.isHidden = hidden
        empty.frame = NSRect(x:inset,y:size.height/2-12,width:size.width-inset,height:24)
        var center = NSPoint(x:92,y:size.height-18)
        if !window.styleMask.contains(.fullScreen), let zoom = window.standardWindowButton(.zoomButton) {
            let lights = zoom.convert(zoom.bounds,to:root)
            center = NSPoint(x:lights.maxX+23,y:lights.midY)
        }
        button.frame = NSRect(x:center.x-15,y:center.y-13,width:30,height:26)
        let fullScreen = window.styleMask.contains(.fullScreen)
        grip.isHidden = !hidden || fullScreen
        button.wantsLayer = true
        button.layer?.zPosition = 11
        grip.frame = NSRect(x:button.frame.maxX, y:size.height-CornerGrip.size.height,
                            width:max(0,CornerGrip.size.width-button.frame.maxX), height:CornerGrip.size.height)
        page.resize(inset)
    }
    @objc func toggle() { hidden.toggle(); layout() }
    @objc func showSettings() {
        if let panel { panel.makeKeyAndOrderFront(nil); monitorServers(); return }
        let panel = makeWindow("Settings",size:NSSize(width:718,height:460),minimum:NSSize(width:570,height:340))
        let ui = Interface("settings",actions:["add","remove","run","cancelRun"])
        ui.onAction = { [weak self] in self?.handle($0,$1) }
        self.settings = ui; self.panel = panel; panel.contentView = ui.web
        panel.delegate = self
        panel.makeKeyAndOrderFront(nil)
        monitorServers()
    }
    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === panel else { return }
        monitor?.cancel()
        serverStates.removeAll()
    }
    private func monitorServers() {
        monitor?.cancel()
        guard panel?.isVisible == true else { return }
        serverStates = serverStates.filter { name,_ in libraries.contains { $0.name == name } }
        publishSettings()
        monitor = Task {
            while !Task.isCancelled {
                await withTaskGroup(of:(String,String).self) { group in
                    for library in libraries {
                        group.addTask { (library.name, await library.serverStatus()) }
                    }
                    for await (name, state) in group {
                        guard !Task.isCancelled else { return }
                        if serverStates[name] != state {
                            serverStates[name] = state
                            publishSettings()
                        }
                    }
                }
                try? await Task.sleep(for:.seconds(5))
            }
        }
    }
    private func publishSettings() {
        let list = libraries.map { lib in
            var item = lib.message
            item["launching"] = launches[lib.name] != nil
            item["serverStatus"] = serverStates[lib.name] ?? "Checking…"
            return item
        }
        settings?.state = ["libraries":list,"busy":picking,"note":note,"version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""]
    }
    private func publish() {
        empty.isHidden = active != nil
        empty.stringValue = apps.isEmpty ? status : "Choose an app from the sidebar"
        let list = libraries.map(\.message)
        let rows = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(catalogs))) ?? [:]
        sidebar.state = ["catalogs":rows,"active":active ?? "","activeLink":activeLink ?? -1,"library":current?.name ?? "",
                         "libraries":list,"status":status,"searching":searching,"loading":!checking.isEmpty]
        publishSettings()
    }
    @objc func refresh() {
        request?.cancel()
        let targets = searching ? libraries : [current].compactMap { $0 }
        checking = Set(targets.map(\.name))
        catalogs = catalogs.filter { checking.contains($0.key) }
        publish()
        request = Task {
            await withTaskGroup(of:(String,[Entry]?).self) { group in
                for library in targets {
                    group.addTask { (library.name, try? await library.catalog()) }
                }
                // Show each validated catalog without waiting for slower servers.
                for await (name, rows) in group {
                    guard !Task.isCancelled else { return }
                    checking.remove(name)
                    catalogs[name] = rows
                    publish()
                }
            }
        }
    }
    private func select(_ library: Library?) {
        if current != library { page.clear(); active = nil; activeLink = nil; current = library }
        refresh()
    }
    private func endSearch() {
        searching = false
        request?.cancel()
        checking.removeAll()
        catalogs = catalogs.filter { $0.key == current?.name }
    }
    private func handle(_ action:String,_ body:[String:Any]) {
        let id = body["id"] as? String
        let chosen = libraries.first { $0.name == id }
        switch action {
        case "settings": showSettings()
        case "refresh": refresh()
        case "search":
            if body["enabled"] as? Bool == true {
                searching = true; refresh()
            } else {
                let pending = current.map { checking.contains($0.name) } ?? false
                endSearch()
                if pending { refresh() } else { publish() }
            }
        case "finder": if let current { NSWorkspace.shared.open(current.folder) }
        case "switch": if let chosen { select(chosen) }
        case "open":
            guard let source = libraries.first(where:{ $0.name == body["library"] as? String }),
                  searching || source == current,
                  let item = catalogs[source.name]?.first(where:{$0.id == id}) else { return }
            var path = item.url
            if let index = body["link"] as? Int {
                guard item.links.indices.contains(index) else { return }
                path = item.links[index].url
            }
            guard let url = source.resolve(path) else { return }
            current = source
            if searching { endSearch() }
            page.open(url,library:source,id:item.id,in:window.contentView!,inset:inset)
            active = item.id; activeLink = body["link"] as? Int; publish()
        case "add": add()
        case "remove":
            guard let chosen, canEdit(chosen) else { return }
            do {
                let next = libraries.filter { $0 != chosen }
                try Library.save(next); libraries = next; note = "Removed \(chosen.name) from this list only."
                monitorServers()
                if current == chosen { select(next.first) } else if searching { refresh() }
            } catch { note = error.localizedDescription }
            publish()
        case "run": if let chosen, canEdit(chosen) { run(chosen) }
        case "cancelRun": if let chosen { launches[chosen.name]?.cancel() }
        default: break
        }
    }
    private func canEdit(_ library: Library) -> Bool {
        !picking && panel?.attachedSheet == nil && launches[library.name] == nil
    }
    private func add() {
        guard let panel, !picking, panel.attachedSheet == nil, launches.isEmpty else { return }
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
                guard !libraries.contains(where:lib.conflicts) else { throw Problem("Folder, name or port already registered.") }
                try Library.save(libraries + [lib]); libraries.append(lib); note = "Added \(lib.name)"
                monitorServers()
                if current == nil { select(lib) } else if searching { refresh() }
            } catch { note = error.localizedDescription }
        }
    }
    private func run(_ lib: Library) {
        note = "Checking \(lib.name)…"
        launches[lib.name] = Task {
            defer { launches[lib.name] = nil; monitorServers(); publishSettings() }
            do {
                do {
                    _ = try await lib.catalog(); note = "\(lib.name) is already running."
                } catch let error as URLError where error.code == .cannotConnectToHost {
                    try Task.checkCancellation()
                    let command = try lib.launcher()
                    let alert = NSAlert(); alert.messageText = "Run \(command) in Rex?"
                    alert.informativeText = lib.folder.path + "\nOnly run trusted libraries. The server stays running after you quit."
                    alert.addButton(withTitle:"Cancel"); alert.addButton(withTitle:"Run")
                    guard alert.runModal() == .alertSecondButtonReturn else { note = "Launch cancelled."; return }
                    guard try lib.launcher() == command else { throw Problem("Launcher changed.") }
                    note = "Starting \(lib.name)…"; publish()
                    if let failure = await Task.detached(operation:{ Rex.run(command,in:lib.folder) }).value { throw Problem(failure) }
                    let deadline = ContinuousClock.now + .seconds(command == "./serve.sh" ? 120 : 30)
                    while true {
                        try Task.checkCancellation()
                        do { _ = try await lib.catalog(); break }
                        catch let error as URLError where error.code == .cannotConnectToHost {
                            guard ContinuousClock.now < deadline else { throw Problem("Check startup progress in Rex, then refresh.") }
                            try await Task.sleep(for:.milliseconds(400))
                        }
                    }
                    note = "\(lib.name) is running."
                }
                if searching || current == lib { refresh() }
            } catch {
                note = Task.isCancelled ? "Stopped waiting for \(lib.name). This does not stop Rex." : "\(lib.name): \(error.localizedDescription)"
            }
        }
        publishSettings()
    }
}
