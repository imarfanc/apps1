#if SELFTEST
import AppKit
import WebKit

/// The App Launcher's models, index, bridge requests and App Model actions, then
/// the real `launcher.html` offscreen with the system's own apps and icons. The
/// bridge is a test double: nothing is launched, revealed or saved.
@MainActor
enum LauncherSelfTest {
    static func run() -> [String] {
        _ = NSApplication.shared
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("App Launcher: " + message) }
        }

        // --- models and requests ---------------------------------------------

        let empty = try? JSONDecoder().decode(LauncherConfiguration.self, from: Data("{}".utf8))
        expect(empty == LauncherConfiguration(), "a saved configuration missing every field loads the defaults")
        var tooBig = LauncherConfiguration()
        tooBig.iconSize = 400
        expect(!tooBig.isValid, "an absurd icon size is invalid")
        for (type, payload) in [
            ("settings.set", ["key": "launcher", "value": ["layout": "list", "material": "hud", "appearance": "dark", "iconSize": 44]]),
            ("settings.set", ["key": "launcherHotkey", "value": NSNull()]),
            ("launcher.edit", ["id": "com.apple.Notes", "action": "pin"]),
            ("launcher.movePin", ["id": "com.apple.Notes", "index": 0]),
            ("launcher.categories", ["categories": [["id": "first", "name": "First"]]]),
            ("launcher.pinCategory", ["id": "com.apple.Notes", "categoryID": "first"]),
            ("launcher.pinCategory", ["id": "com.apple.Notes", "categoryID": NSNull()]),
            ("launcher.categories", ["categories": []]),
            ("launcher.layout", ["width": 780, "height": 542, "surfaces": [["x": 90, "y": 0, "width": 600, "height": 58, "radius": 29]]]),
        ] as [(String, [String: Any])] {
            expect((try? BridgeRequest.decode(type: type, payload: payload)) != nil, "bridge decodes \(type) \(payload["key"] ?? payload["action"] ?? "")")
        }
        for (type, payload) in [
            ("settings.set", ["key": "launcher", "value": ["iconSize": 400]]),
            ("launcher.edit", ["id": "com.apple.Notes", "action": "delete"]),
            ("launcher.edit", ["id": "", "action": "pin"]),
            ("launcher.movePin", ["id": "com.apple.Notes", "index": -1]),
            ("launcher.movePin", ["id": "com.apple.Notes", "index": true]),
            ("launcher.categories", ["categories": [["id": "a", "name": "  "]]]),
            ("launcher.categories", ["categories": [["id": "a", "name": "A"], ["id": "a", "name": "B"]]]),
            ("launcher.categories", ["categories": [["id": "a", "name": String(repeating: "x", count: 41)]]]),
            ("launcher.pinCategory", ["id": "com.apple.Notes"]),
            ("launcher.pinCategory", ["id": "com.apple.Notes", "categoryID": 1]),
            ("launcher.launch", ["id": String(repeating: "a", count: 2000)]),
            ("launcher.layout", ["width": 780, "height": 542, "surfaces": [["x": 900, "y": 0, "width": 600, "height": 58, "radius": 29]]]),
            ("launcher.layout", ["width": 99_999, "height": 542, "surfaces": []]),
            ("launcher.layout", ["width": 780, "height": 542, "surfaces": Array(repeating: ["x": 0, "y": 0, "width": 10, "height": 10, "radius": 0], count: 9)]),
        ] as [(String, [String: Any])] {
            expect((try? BridgeRequest.decode(type: type, payload: payload)) == nil, "bridge rejects a bad \(type)")
        }
        expect(AppIconScheme.url(path: "/System/Applications/Photo Booth.app", pixels: 112)?.absoluteString
               == "menu3-icon:///System/Applications/Photo%20Booth.app?size=112", "icon URLs carry the bundle path")

        // --- index -------------------------------------------------------------

        let terminal = LauncherIndex.read(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
        expect(terminal?.bundleID == "com.apple.Terminal" && terminal?.group == .other && terminal?.name == "Terminal",
               "a utility is read with its bundle id, under Other")
        let found = LauncherIndex.scan(roots: [LauncherIndex.Root(path: "/System/Applications", depth: 2)], extras: LauncherIndex.extraApps)
        expect(found.contains { $0.bundleID == "com.apple.Notes" && $0.group == .applications }, "the scan finds Notes under Applications")
        expect(found.contains { $0.bundleID == "com.apple.finder" }, "Finder is found outside the Applications folders")
        expect(Set(found.map { $0.id.lowercased() }).count == found.count, "each app is listed once")
        expect(found.map(\.name) == found.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "apps are in name order")

        // --- App Model ---------------------------------------------------------

        let suite = "ArfanMenu3LauncherSelfTest.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return failures + ["App Launcher: creates isolated defaults"] }
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanMenu3Launcher-\(UUID().uuidString)", isDirectory: true)
        let settings = AppSettings(defaults: defaults)
        expect(settings.launcherHotkey == AppSettings.defaultLauncherHotkey, "a fresh install opens the App Launcher with ⌥Space")
        settings.launcherHotkey = nil
        expect(AppSettings(defaults: defaults).launcherHotkey == nil, "a cleared App Launcher hotkey stays cleared")
        settings.launcherHotkey = AppSettings.defaultLauncherHotkey
        let model = AppModel(settings: settings, shortcutLibrary: ShortcutLibrary(fileURL: folder.appendingPathComponent("library.json"), defaults: defaults))
        expect(model.hotkeyConflict(AppSettings.defaultLauncherHotkey) == "This hotkey opens the App Launcher.", "a script cannot take the App Launcher's hotkey")
        expect(model.panelHotkeyConflict(AppSettings.defaultLauncherHotkey) != nil, "the Quick Panel cannot take the App Launcher's hotkey")
        let rs = "com.rokartur.rscode"
        let fixture = LauncherApp(id: rs, name: "RSCode", path: folder.appendingPathComponent("RSCode.app").path,
                                  bundleID: rs, group: .applications, aliases: [])
        model.launcherIndex.loadForTesting(found + [fixture])
        failures += LauncherControlSelfTest.run(model, defaults: defaults)
        expect(model.editLauncher(id: "com.apple.Notes", action: .pin) == nil && model.editLauncher(id: "com.apple.Terminal", action: .pin) == nil,
               "installed apps can be pinned")
        expect(model.editLauncher(id: "com.apple.Notes", action: .pin) == nil && settings.launcherPins.count == 2, "pinning twice keeps one pin")
        expect(model.editLauncher(id: "test.not-installed", action: .pin) != nil, "an app that is not installed cannot be pinned")
        model.moveLauncherPin(id: "com.apple.Terminal", to: 0)
        expect(settings.launcherPins.map(\.id) == ["com.apple.Terminal", "com.apple.Notes"], "a pin moves to the place it is dropped")
        expect(AppSettings(defaults: defaults).launcherPins.map(\.id) == ["com.apple.Terminal", "com.apple.Notes"], "pins are saved in order")
        model.sortLauncherPins()
        expect(settings.launcherPins.map(\.id) == ["com.apple.Notes", "com.apple.Terminal"], "Sort by name puts the pins in name order")
        model.moveLauncherPin(id: "com.apple.Terminal", to: 0)
        _ = model.editLauncher(id: "com.apple.Chess", action: .hide)
        expect(settings.launcherHidden.map(\.id) == ["com.apple.Chess"], "an app can be hidden")
        // Categories: seeded lowercase, and a pin starts unassigned, as every pin saved before them is.
        expect(settings.launcherCategories.map(\.name) == ["first", "second", "third"], "first, second and third are the starting categories")
        expect((try? JSONDecoder().decode(LauncherSavedApp.self, from: Data(#"{"id":"a","name":"A"}"#.utf8)))?.categoryID == nil, "a pin saved before categories still loads")
        expect(StateSnapshot(model: model).launcher.pins.allSatisfy { $0.categoryID == nil }, "pins start unassigned")
        expect(model.setLauncherPinCategory(id: "com.apple.Notes", categoryID: "second") == nil, "a pin can be assigned")
        expect(model.setLauncherPinCategory(id: "com.apple.Notes", categoryID: "gone") != nil, "a category that does not exist is refused")
        expect(model.setLauncherPinCategory(id: "test.not-pinned", categoryID: "second") != nil, "an app that is not pinned is refused")
        expect(AppSettings(defaults: defaults).launcherPins.first { $0.id == "com.apple.Notes" }?.categoryID == "second", "a pin's category is saved")
        expect(StateSnapshot(model: model).launcher.pins.first { $0.id == "com.apple.Notes" }?.categoryID == "second", "the snapshot names it")
        var renamed = settings.launcherCategories
        renamed[0].name = "Work"
        model.setLauncherCategories(renamed)
        expect(AppSettings(defaults: defaults).launcherCategories[0].name == "Work", "a renamed category is saved and is not seeded again")
        model.setLauncherCategories(renamed.filter { $0.id != "second" })
        expect(settings.launcherPins.first { $0.id == "com.apple.Notes" }?.categoryID == nil, "removing a category leaves its pins unassigned")
        expect(StateSnapshot(model: model).launcher.pins.first { $0.id == "com.apple.Notes" }?.categoryID == nil, "the snapshot shows them unassigned")
        _ = model.setLauncherPinCategory(id: "com.apple.Notes", categoryID: "first")
        expect(model.setLauncherPinCategory(id: "com.apple.Notes", categoryID: nil) == nil && settings.launcherPins.first { $0.id == "com.apple.Notes" }?.categoryID == nil, "a pin can be unassigned again")
        model.setLauncherCategories([])
        expect(AppSettings(defaults: defaults).launcherCategories.isEmpty, "removing every category sticks rather than seeding again")
        model.setLauncherCategories(LauncherCategory.seeded)
        let snapshot = StateSnapshot(model: model)
        expect(snapshot.launcher.pins.first?.name == "Terminal" && snapshot.launcher.pins.allSatisfy(\.installed), "the snapshot names pinned apps")
        expect(snapshot.launcher.hotkeyDisplayName == "⌥Space", "the snapshot names the hotkey")
        model.launcherUsage.record("com.apple.Notes")
        model.launcherUsage.record("com.apple.Notes")
        expect(((LauncherUsageStore(defaults: defaults).payload["com.apple.Notes"] as? [Any])?.first as? Int) == 2, "opening an app is counted and saved")
        let payload = model.launcherAppsPayload
        expect((payload["apps"] as? [[String: Any]])?.contains { $0["id"] as? String == "com.apple.finder" && $0["running"] as? Bool == true } == true,
               "the app list marks running apps")
        try? FileManager.default.removeItem(at: folder)

        failures += web(apps: found)
        return failures
    }

    // --- the page -------------------------------------------------------------

    private static func web(apps: [LauncherApp]) -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("App Launcher web: " + message) }
        }
        let handler = LauncherTestBridge(apps: apps)
        let paths = Set(apps.map(\.path))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(AppIconScheme(allows: { paths.contains($0) }), forURLScheme: AppIconScheme.scheme)
        configuration.userContentController.addScriptMessageHandler(handler, contentWorld: .page, name: "menu3")
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 780, height: 560), configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.appearance = NSAppearance(named: .darkAqua)
        let root = WebSelfTest.webRoot
        view.loadFileURL(root.appendingPathComponent("launcher.html"), allowingReadAccessTo: root)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: "menu3", contentWorld: .page); view.stopLoading() }
        func wait(_ condition: () -> Bool) { WebSelfTest.wait(condition) }
        func evaluate(_ script: String) -> Any? {
            WebSelfTest.evaluate(script, in: view) { failures.append("App Launcher web: " + $0) }
        }
        func key(_ key: String, _ modifiers: String = "") {
            _ = evaluate("document.dispatchEvent(new KeyboardEvent('keydown', {key: '\(key)', bubbles: true, cancelable: true\(modifiers)})); true")
        }
        func search(_ text: String) {
            _ = evaluate("(() => { const field = document.getElementById('search'); field.value = '\(text)'; field.dispatchEvent(new Event('input')); })(); true")
        }
        func selected() -> String? { evaluate("document.querySelector('.launcher-item[aria-selected=\"true\"]')?.dataset.id") as? String }
        func capture(_ name: String) {
            // The materials are native; paint stand-ins so the picture can be read.
            _ = evaluate("document.getElementById('test-surfaces') || document.head.append(Object.assign(document.createElement('style'), {id: 'test-surfaces', textContent: '.launcher-surface{background:rgba(40,40,46,.92)}'})); true")
            WebSelfTest.savePicture(of: view, as: "launcher-\(name)")
        }

        wait { handler.ready }
        guard handler.ready else { return ["App Launcher web: the offscreen page did not request its state"] }
        let visible = apps.filter { $0.id != "com.apple.Chess" }.count
        wait { evaluate("document.querySelectorAll('.launcher-item').length") as? Int == visible }
        expect(evaluate("document.querySelectorAll('.launcher-item').length") as? Int == visible, "draws every app but the hidden one")
        expect(evaluate("document.querySelector('[data-id=\"com.apple.Chess\"]') === null") as? Bool == true, "a hidden app is not drawn")
        expect(evaluate("Array.from(document.querySelectorAll('.launcher-section-title')).map(n => n.textContent).join()") as? String == "Pinned,Applications,Other",
               "groups pinned apps, Applications and Other")
        let titles = "Array.from(document.querySelectorAll('.launcher-section-title')).map(n => n.textContent).join()"
        _ = evaluate("window.menu3.request('state.get').then(s => { s.launcher.pins[0].categoryID = 'second'; window.menu3.dispatch({event: 'state', payload: s}); }); true")
        wait { evaluate(titles) as? String != "Pinned,Applications,Other" }
        expect(evaluate(titles) as? String == "second,Pinned,Applications,Other", "categories with apps sit above the unassigned pins")
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event: 'state', payload: s})); true")
        wait { evaluate(titles) as? String == "Pinned,Applications,Other" }
        expect(selected() == "com.apple.Terminal", "the first pinned app starts selected")

        wait { handler.layouts.last?.count == 2 }
        let layout = handler.layouts.last ?? []
        expect(layout.count == 2, "reports two surfaces for the native materials")
        expect((layout.first?["radius"] as? Double) == 29, "the search surface reports its pill radius")
        expect(handler.layoutRequests.allSatisfy { (try? BridgeRequest.decode(type: "launcher.layout", payload: $0)) != nil }, "every layout report decodes")

        wait { evaluate("document.querySelector('[data-id=\"com.apple.Notes\"] img')?.naturalWidth") as? Int ?? 0 > 0 }
        expect(evaluate("document.querySelector('[data-id=\"com.apple.Notes\"] img')?.naturalWidth") as? Int == 112, "icons load through the icon scheme at twice their size")
        capture("grid")

        // Drag Notes onto Terminal: it takes Terminal's place, and the drop opens nothing.
        _ = evaluate("""
            (() => {
              const centre = id => { const r = document.querySelector(`[data-id="${id}"]`).getBoundingClientRect(); return {clientX: r.left + r.width / 2, clientY: r.top + r.height / 2}; };
              const from = centre('com.apple.Notes'), to = centre('com.apple.Terminal');
              const send = (type, at, target) => target.dispatchEvent(new PointerEvent(type, {...at, pointerId: 7, isPrimary: true, button: 0, bubbles: true}));
              const notes = document.querySelector('[data-id="com.apple.Notes"]');
              send('pointerdown', from, notes);
              send('pointermove', {clientX: from.clientX - 20, clientY: from.clientY}, notes);
              const dragging = notes.classList.contains('sort-dragging');
              send('pointermove', to, notes);
              const outlined = document.querySelector('[data-id="com.apple.Terminal"]').classList.contains('sort-target');
              send('pointerup', to, notes);
              notes.click();
              window.dragResult = dragging && outlined;
            })(); true
            """)
        wait { handler.moves.count == 1 }
        expect(evaluate("window.dragResult") as? Bool == true, "a dragged pin follows the pointer and outlines the pin it would replace")
        expect(handler.moves.last?["id"] as? String == "com.apple.Notes" && handler.moves.last?["index"] as? Int == 0, "dropping a pin on another moves it to that place")
        expect(handler.launches.isEmpty, "the click that ends a drag opens nothing")
        expect(evaluate("document.querySelector('.sort-dragging, .sort-target') === null") as? Bool == true, "the drag leaves no marks behind")

        key("ArrowRight")
        expect(selected() == "com.apple.Notes", "right moves to the next app, in pin order")
        let before = evaluate("document.querySelector('.launcher-item[aria-selected=\"true\"]').getBoundingClientRect().top") as? Double ?? 0
        key("ArrowDown")
        let after = evaluate("document.querySelector('.launcher-item[aria-selected=\"true\"]').getBoundingClientRect().top") as? Double ?? 0
        expect(after > before, "down moves to the next row")
        key("p", ", metaKey: true")
        wait { handler.edits.count == 1 }
        expect(handler.edits.last?["action"] as? String == "pin", "⌘P pins the selected app")

        search("termi")
        expect(evaluate("document.querySelector('.launcher-item')?.dataset.id") as? String == "com.apple.Terminal", "a search puts the best match first")
        expect(evaluate("document.querySelectorAll('.launcher-section-title').length") as? Int == 0, "results have no section titles")
        key("Enter")
        wait { !handler.launches.isEmpty }
        expect(handler.launches.last == "com.apple.Terminal", "Return opens the selected app")
        search("zzzzqq")
        expect((evaluate("document.querySelector('.launcher-empty')?.textContent") as? String)?.contains("No apps match") == true, "says when nothing matches")

        _ = evaluate("window.menu3.dispatch({event: 'launcher.escape', payload: {}}); true")
        expect(evaluate("document.getElementById('search').value") as? String == "", "Escape clears the search first")
        _ = evaluate("window.menu3.dispatch({event: 'launcher.escape', payload: {}}); true")
        wait { handler.closes > 0 }
        expect(handler.closes == 1, "Escape on an empty search closes the App Launcher")

        handler.layoutName = "list"
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event: 'state', payload: s})); true")
        wait { evaluate("document.getElementById('launcher').dataset.layout") as? String == "list" }
        expect(evaluate("document.querySelector('.launcher-item').getBoundingClientRect().width > 600") as? Bool == true, "the list layout gives each app a full row")
        capture("list")
        return failures
    }
}

@MainActor
private final class LauncherTestBridge: NSObject, WKScriptMessageHandlerWithReply {
    let apps: [LauncherApp]
    var ready = false
    var layoutName = "grid"
    var layoutRequests: [[String: Any]] = []
    var layouts: [[[String: Any]]] { layoutRequests.map { $0["surfaces"] as? [[String: Any]] ?? [] } }
    var launches: [String] = []
    var edits: [[String: Any]] = []
    var moves: [[String: Any]] = []
    var closes = 0

    init(apps: [LauncherApp]) { self.apps = apps }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any] else { return replyHandler(nil, "Bad test message") }
        let payload = body["payload"] as? [String: Any] ?? [:]
        func ok(_ result: Any? = nil) { replyHandler(["ok": true, "result": result ?? NSNull()], nil) }
        switch body["type"] as? String {
        case "state.get":
            ok(["settings": ["theme": "classic"], "launcher": [
                "categories": [["id": "first", "name": "first"], ["id": "second", "name": "second"], ["id": "third", "name": "third"]],
                "configuration": ["layout": layoutName, "material": "glass", "appearance": "system", "iconSize": 56],
                "hotkey": NSNull(), "hotkeyDisplayName": NSNull(),
                "pins": [["id": "com.apple.Terminal", "name": "Terminal", "bundleID": "com.apple.Terminal", "installed": true],
                         ["id": "com.apple.Notes", "name": "Notes", "bundleID": "com.apple.Notes", "installed": true]],
                "hidden": [["id": "com.apple.Chess", "name": "Chess", "bundleID": "com.apple.Chess", "installed": true]],
            ]])
            ready = true
        case "launcher.apps": ok(["apps": apps.map { $0.payload }, "usage": [:], "scanned": true])
        case "launcher.layout": layoutRequests.append(payload); ok()
        case "launcher.launch": launches.append(payload["id"] as? String ?? ""); ok()
        case "launcher.edit": edits.append(payload); ok()
        case "launcher.movePin": moves.append(payload); ok()
        case "launcher.close": closes += 1; ok()
        case "symbol.image":
            ok(["dataURL": SymbolRenderer.dataURL(name: payload["name"] as? String ?? "magnifyingglass", pointSize: payload["pointSize"] as? Double ?? 20) ?? ""])
        default: ok()
        }
    }
}
#endif
