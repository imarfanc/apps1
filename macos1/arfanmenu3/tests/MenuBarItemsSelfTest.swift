#if SELFTEST
import AppKit

@MainActor
enum MenuBarItemsSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) {
            if !value() { failures.append("Menu Bar Items: " + message) }
        }
        let shortcutID = UUID()
        let action = MenuBarEntry(id: UUID(), title: "Launch", kind: .action, builtInAction: nil, shortcutID: shortcutID)
        let separator = MenuBarEntry(id: UUID(), title: "", kind: .separator)
        let website = MenuBarEntry(id: UUID(), title: "Website", kind: .website, destination: "https://example.com")
        let file = MenuBarEntry(id: UUID(), title: "Folder", kind: .file, destination: "/tmp")
        let definition = CustomMenuBarItem(id: UUID(), title: "My menu", enabled: false, symbolName: "", entries: [action, separator, website, file])
        expect(CustomMenuBarItem.isValid([definition]), "title-only item, separator and destinations validate")
        var appearance = definition
        expect(appearance.displayedText == "My menu" && appearance.displayedSymbol.isEmpty, "legacy text-only appearance preserved")
        appearance.symbolName = "star"
        expect(appearance.displayedText.isEmpty && appearance.displayedSymbol == "star", "legacy symbol appearance preserved")
        appearance.displayMode = .both; appearance.customText = "Hello"
        expect(appearance.displayedText == "Hello" && appearance.displayedSymbol == "star", "custom text and symbol coexist")
        appearance.displayMode = .blank; appearance.title = ""
        expect(appearance.displayedText.isEmpty && appearance.displayedSymbol.isEmpty && CustomMenuBarItem.isValid([appearance]), "blank appearance and empty name accepted")
        let engine = MenuBarItemsEngine()
        engine.configure([definition], shortcutIDs: [shortcutID])
        let menu = NSMenu()
        engine.populate(menu, definition: definition)
        expect(menu.items.count == 4 && menu.items[1].isSeparatorItem, "dropdown preserves entry order and separators")
        expect(menu.items[0].isEnabled && menu.items[2].isEnabled && menu.items[3].isEnabled, "saved actions and links are enabled")
        engine.configure([definition], shortcutIDs: [])
        engine.populate(menu, definition: definition)
        expect(!menu.items[0].isEnabled, "deleted shortcut is unavailable rather than running another action")
        expect(!engine.isRunning, "configuration and menu tests do not create status items")
        engine.stop(); engine.stop()
        let suite = "MenuBarItemsTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        expect(settings.menuBarItems.isEmpty, "first run creates no extra menu bar items")
        settings.menuBarItems = [definition]
        expect(AppSettings(defaults: defaults).menuBarItems == [definition], "configuration and entry ordering persist")
        do {
            let data = try JSONEncoder().encode([definition])
            let payload = try JSONSerialization.jsonObject(with: data)
            expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "menuBarItems", "value": payload])) != nil, "configuration crosses the bridge")
            var invalid = definition
            invalid.entries.append(action)
            expect(!CustomMenuBarItem.isValid([invalid]), "duplicate entry identities rejected")
            expect(!CustomMenuBarItem.isValid([definition, definition]), "duplicate menu identities rejected")
            invalid = definition; invalid.title = String(repeating: "x", count: 81)
            expect(!CustomMenuBarItem.isValid([invalid]), "overlong name rejected")
            var unsafe = website
            for destination in ["javascript:alert(1)", "file:///tmp", "https://", "not a URL"] {
                unsafe.destination = destination
                expect(!unsafe.isValid, "invalid website destination rejected")
            }
            unsafe = file; unsafe.destination = "relative/path"
            expect(!unsafe.isValid, "file paths must be absolute")
            unsafe = action; unsafe.builtInAction = .quickPanel
            expect(!unsafe.isValid, "ambiguous action rejected")
            let bad = try JSONSerialization.jsonObject(with: JSONEncoder().encode([invalid]))
            expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "menuBarItems", "value": bad])) == nil, "bridge enforces model validation")
        } catch { failures.append("Menu Bar Items: \(error)") }
        defaults.set(Data("broken".utf8), forKey: "menuBarItems")
        expect(AppSettings(defaults: defaults).menuBarItems.isEmpty, "corrupt data safely disables extra items")
        return failures
    }
}
#endif
