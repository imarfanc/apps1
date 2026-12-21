import AppKit
import WebKit

@MainActor final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var panel: NSWindow?
    private var settings: Interface?
    private var sidebar: Interface!
    private let page = Page()
    private let button = SidebarToggle()
    private let grip = CornerGrip()
    private let empty = NSTextField(labelWithString:"")
    private var libraries = [Library]()
    private var current: Library?
    private var apps = [Entry]()
    private var active: String?
    private var hidden = false
    private var busy = false
    private var status = ""
    private var note = "Removing a library leaves its files and server untouched."
    private var request: Task<Void,Never>?
    private let width: CGFloat = 244
    private var inset: CGFloat { hidden ? 0 : width }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        window = makeWindow("ArfanHtml5",size:NSSize(width:1180,height:780),minimum:NSSize(width:560,height:360))
        let root = window.contentView!
        window.delegate = self
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.font = .systemFont(ofSize:15)
        root.addSubview(empty)
        sidebar = Interface("sidebar",actions:["settings","refresh","switch","finder","open"])
        sidebar.onAction = { [weak self] in self?.handle($0,$1) }
        root.addSubview(sidebar.web)
        button.image = NSImage(systemSymbolName:"sidebar.left",accessibilityDescription:"Toggle sidebar")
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
        grip.isHidden = !hidden
        grip.frame = NSRect(x:button.frame.maxX, y:size.height-CornerGrip.size.height,
                            width:max(0,CornerGrip.size.width-button.frame.maxX), height:CornerGrip.size.height)
        page.resize(inset)
    }
    @objc func toggle() { hidden.toggle(); layout() }
    @objc func showSettings() {
        if let panel { panel.makeKeyAndOrderFront(nil); return }
        let panel = makeWindow("Settings",size:NSSize(width:718,height:460),minimum:NSSize(width:570,height:340))
        let ui = Interface("settings",actions:["add","remove","run"])
        ui.onAction = { [weak self] in self?.handle($0,$1) }
        self.settings = ui; self.panel = panel; panel.contentView = ui.web
        publish(); panel.makeKeyAndOrderFront(nil)
    }
    private func publish() {
        empty.isHidden = active != nil
        empty.stringValue = apps.isEmpty ? status : "Choose an app from the sidebar"
        let list = libraries.map(\.message)
        let rows = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(apps))) ?? []
        sidebar.state = ["apps":rows,"active":active ?? "","library":current?.name ?? "","libraries":list,"status":status]
        settings?.state = ["libraries":list,"busy":busy,"note":note,"version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""]
    }
    @objc func refresh() {
        request?.cancel()
        guard let library = current else { apps = []; status = "Open Settings to add a library"; publish(); return }
        status = "Checking library…"; publish()
        request = Task {
            do {
                let rows = try await library.catalog()
                guard !Task.isCancelled else { return }
                apps = rows; status = "\(rows.count) apps"
            } catch {
                guard !Task.isCancelled else { return }
                apps = []; status = "No catalog on port \(library.port). Check Settings."
            }
            publish()
        }
    }
    private func select(_ library: Library?) {
        if current != library { page.clear(); apps = []; active = nil; current = library }
        refresh()
    }
    private func handle(_ action:String,_ body:[String:Any]) {
        let id = body["id"] as? String
        let chosen = libraries.first { $0.name == id }
        switch action {
        case "settings": showSettings()
        case "refresh": refresh()
        case "finder": if let current { NSWorkspace.shared.open(current.folder) }
        case "switch": if let chosen { select(chosen) }
        case "open":
            guard let current, body["library"] as? String == current.name, let item = apps.first(where:{$0.id == id}) else { return }
            var path = item.url
            if let index = body["link"] as? Int {
                guard item.links.indices.contains(index) else { return }
                path = item.links[index].url
            }
            guard let url = current.resolve(path) else { return }
            page.open(url,library:current,id:item.id,in:window.contentView!,inset:inset)
            active = item.id; publish()
        case "add": add()
        case "remove":
            guard let chosen, !busy else { return }
            do {
                let next = libraries.filter { $0 != chosen }
                try Library.save(next); libraries = next; note = "Removed \(chosen.name) from this list only."
                if current == chosen { select(next.first) }
            } catch { note = error.localizedDescription }
            publish()
        case "run": if let chosen, !busy { run(chosen) }
        default: break
        }
    }
    private func add() {
        guard let panel else { return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true; picker.canChooseFiles = false; picker.prompt = "Add Library"
        picker.beginSheetModal(for:panel) { [weak self] response in
            guard let self, response == .OK, let url = picker.url else { return }
            do {
                let lib = try Library(folder:url)
                guard !libraries.contains(where:lib.conflicts) else { throw Problem("Folder, name or port already registered.") }
                try Library.save(libraries + [lib]); libraries.append(lib); note = "Added \(lib.name)"
                if current == nil { select(lib) }
            } catch { note = error.localizedDescription }
            publish()
        }
    }
    private func run(_ lib: Library) {
        busy = true; note = "Checking \(lib.name)…"; publish()
        Task {
            defer { busy = false; publish() }
            do {
                do {
                    _ = try await lib.catalog(); note = "\(lib.name) is already running."
                } catch let error as URLError where error.code == .cannotConnectToHost {
                    let command = try lib.launcher()
                    let alert = NSAlert(); alert.messageText = "Run \(command) in Rex?"
                    alert.informativeText = lib.folder.path + "\nOnly run trusted libraries. The server stays running after you quit."
                    alert.addButton(withTitle:"Cancel"); alert.addButton(withTitle:"Run")
                    guard alert.runModal() == .alertSecondButtonReturn else { note = "Launch cancelled."; return }
                    guard try lib.launcher() == command else { throw Problem("Launcher changed.") }
                    note = "Starting \(lib.name)…"; publish()
                    if let failure = await Task.detached(operation:{ Rex.run(command,in:lib.folder) }).value { throw Problem(failure) }
                    let deadline = Date().addingTimeInterval(command == "./serve.sh" ? 120 : 30)
                    while (try? await lib.catalog()) == nil {
                        guard Date() < deadline else { throw Problem("Check startup progress in Rex, then refresh.") }
                        try await Task.sleep(for:.milliseconds(400))
                    }
                    note = "\(lib.name) is running."
                }
                if current == lib { refresh() }
            } catch { note = error.localizedDescription }
        }
    }
}
