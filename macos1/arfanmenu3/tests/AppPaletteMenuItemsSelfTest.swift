#if SELFTEST
import AppKit
import ApplicationServices

/// App Palette's menu item buttons: how they are saved, how a path finds its
/// item in made-up menus, and a live read and press of the menu of a second,
/// invisible copy of this test app. No other app's menu is read or pressed.
@MainActor
enum AppPaletteMenuItemsSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { failures.append("Menu items: " + message) } }

        // --- Saving ----------------------------------------------------------
        func decode(_ text: String) -> AppPaletteAction? { try? JSONDecoder().decode(AppPaletteAction.self, from: Data(text.utf8)) }
        let old = #"{"apps":[{"bundleID":"a.b","name":"AB","actions":[{"id":"one","title":"One","symbol":"star","shortcut":{"keyCode":4,"modifiers":1048576}},{"id":"line","kind":"divider"},{"id":"two","kind":"shortcut","title":"Two","symbol":"star","shortcut":{"keyCode":5,"modifiers":1048576},"rightClick":{"keyCode":6,"modifiers":1048576}}]}]}"#
        let loaded = try? JSONDecoder().decode(AppPaletteSettings.self, from: Data(old.utf8))
        expect(loaded?.isValid == true && loaded?.apps[0].actions.map(\.id) == ["one", "line", "two"]
               && loaded?.apps[0].actions.map(\.kind) == [.shortcut, .divider, .shortcut]
               && loaded?.apps[0].actions[2].rightClick == KeyShortcut(keyCode: 6, modifiers: .maskCommand)
               && loaded?.apps[0].actions.allSatisfy { $0.menuPath == nil } == true, "settings from before load unchanged, with the same ids")

        let chord = KeyShortcut(keyCode: 17, modifiers: .maskCommand)
        let zen = AppPaletteAction(id: "zen", title: "Zen", symbol: "star", menuPath: ["View", "Appearance", "Zen Mode"], rightClick: chord)
        let encoded = try? JSONEncoder().encode(zen)
        expect(zen.isValid && encoded.flatMap { try? JSONDecoder().decode(AppPaletteAction.self, from: $0) } == zen, "a menu item round-trips")
        expect(zen.shortcut(for: .left) == nil && zen.shortcut(for: .right) == chord && zen.shortcut(for: .middle) == nil, "only its right-click sends a shortcut")
        var settings = AppPaletteSettings(apps: [AppPaletteApp(bundleID: "a.b", name: "AB", actions: [zen])])
        expect(settings.isValid && settings.enabledBundleIDs == ["a.b"], "a palette with only a menu item is shown")
        expect(decode(#"{"id":"x","kind":"menuItem","title":"X","symbol":"star"}"#) == nil, "a menu item needs a path")
        expect(decode(#"{"id":"x","kind":"menuItem","title":"X","symbol":"star","menuPath":["A","B"],"shortcut":{"keyCode":4,"modifiers":1048576}}"#) == nil,
               "a menu item cannot have a click shortcut too")
        for path in [[], ["File"], ["File", ""], ["File", "  "], ["File", String(repeating: "x", count: 257)], Array(repeating: "x", count: 9)] {
            settings.apps[0].actions = [AppPaletteAction(id: "bad", title: "Bad", symbol: "star", menuPath: path)]
            let payload = (try? JSONEncoder().encode(settings)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
            expect(!settings.isValid && (try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appPalette", "value": payload as Any])) == nil,
                   "the bridge refuses the path \(path.map { $0.prefix(4) })")
        }
        settings.apps[0].actions = [zen]
        let suite = "ArfanMenu3MenuItems.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suite), let target = UserDefaults(suiteName: suite + ".target") {
            defer { defaults.removePersistentDomain(forName: suite); target.removePersistentDomain(forName: suite + ".target") }
            AppSettings(defaults: defaults).appPalette = settings
            expect(AppSettings(defaults: defaults).appPalette == settings, "a menu item is saved and loaded")
            for format in SettingsBackup.Format.allCases {
                do {
                    let data = try SettingsBackup.export(from: defaults, shortcuts: nil, parts: [.appPalette], format: format, appVersion: "1.6")
                    SettingsBackup.apply(try SettingsBackup.read(data, format: format), to: target)
                    expect(AppSettings(defaults: target).appPalette == settings, "a menu item comes back from a \(format.title) backup")
                } catch { failures.append("Menu items: \(format.title) backup: \(error)") }
            }
        } else { failures.append("Menu items: defaults suite") }

        // --- The button ------------------------------------------------------
        for display in AppPaletteDisplay.allCases {
            var clicks: [AppPaletteClick] = []
            let view = AppPaletteRenderers.renderer(for: display).view(for: [zen], vertical: true, footer: nil,
                                                                       events: AppPaletteEvents(action: { _, click in clicks.append(click) }, count: { _ in }))
            let button = (view as? NSStackView)?.arrangedSubviews.first as? AppPaletteButton
            button?.performClick(nil)
            expect(clicks == [.left] && button?.toolTip == "Zen  View > Appearance > Zen Mode  Right-click: ⌘T", "a menu item is a button that names its path (\(display))")
        }

        // --- Finding ---------------------------------------------------------
        var pressed: [String] = []
        func item(_ title: String, _ enabled: Bool = true, result: AXError = .success) -> AppMenuNode {
            AppMenuNode(title: title, enabled: enabled, press: { pressed.append(title); return result })
        }
        func menu(_ title: String, enabled: Bool = true, complete: Bool = true, _ nodes: [AppMenuNode]) -> AppMenuNode {
            AppMenuNode(title: title, enabled: enabled, submenu: { AppMenuLevel(nodes: nodes, complete: complete) })
        }
        let bar = AppMenuLevel(nodes: [
            menu("Apple", [item("Sleep"), item("Shut Down…")]),
            menu("Editor", [item("About"), menu("Services", [item("Send to Notes")]), item("Quit")]),
            menu("File", [item("Close"), item("Eject"), item("Eject", false), item("Save", false), menu("Open Recent", []), item(" ")]),
            menu("View", [item("Hide Sidebar"), menu("Appearance", [item("Zen Mode"), item("Zen Mode 2")]), menu("Panels", enabled: false, [item("Output")]),
                          item("Theme"), menu("Theme", [item("Dark")])]),
            menu("Twin", [item("Left")]), menu("Twin", [item("Left"), item("Right")]),
            menu("Slow", complete: false, [item("Seen")]),
        ])
        let menus = AppMenuReader.ownMenus(bar)
        func problem(_ path: String...) -> AppMenuProblem? {
            if case .failure(let reason) = AppMenuReader.find(path, in: menus) { return reason } else { return nil }
        }
        expect(problem("View", "Appearance", "Zen Mode") == nil, "an exact path is found")
        expect(problem("View", "Zen Mode") == .missing && problem("view", "Appearance", "zen mode") == .missing
               && problem("View", "Appearance", "Zen") == .missing, "a shorter, differently cased or partial path is not")
        expect(problem("View", "Show Sidebar") == .missing, "an item that now has another name is missing")
        expect(problem("File", "Save") == .disabled && problem("View", "Panels", "Output") == .disabled, "an item that is off, or in a menu that is off, is disabled")
        expect(problem("File", "Eject") == .ambiguous && problem("Twin", "Left") == .ambiguous && problem("Twin", "Right") == nil,
               "two items with one path are ambiguous, even with one of them off")
        expect(problem("View", "Theme") == nil && problem("View", "Appearance") == .missing, "a submenu is not an item")
        expect(problem("Slow", "Seen") == .unreadable, "a menu not read to its end is not trusted")
        expect(problem("Apple", "Sleep") == .missing && problem("Editor", "Services", "Send to Notes") == .missing, "the Apple and Services menus are out of reach")

        for path in [["View", "Show Sidebar"], ["File", "Save"], ["File", "Eject"], ["Slow", "Seen"]] {
            expect(AppMenuReader.press(path, attempts: 2) { menus } != nil, "\(path) reports a problem")
        }
        expect(pressed.isEmpty, "nothing is pressed when the item is missing, off, doubled or unread")
        expect(AppMenuReader.press(["File", "Close"]) { menus } == nil && pressed == ["Close"], "the item is pressed once")
        pressed = []
        let slow = AppMenuLevel(nodes: [menu("File", [item("Open…", result: .cannotComplete), item("Odd", result: .actionUnsupported)])])
        expect(AppMenuReader.press(["File", "Open…"]) { slow } == nil && pressed == ["Open…"], "an item that holds its answer is not pressed again")
        expect(AppMenuReader.press(["File", "Odd"]) { slow } == .refused, "an item that takes no press says so")
        pressed = []
        var reads = 0
        expect(AppMenuReader.press(["File", "Save"]) { reads += 1; return AppMenuLevel(nodes: [menu("File", [item("Save", reads > 1)])]) } == nil
               && pressed == ["Save"], "an item that turns on as its app comes forward is run")
        expect(AppMenuProblem.missing.message(path: ["View", "Zen Mode"], app: "Editor").contains("“View > Zen Mode” is not in Editor’s menus"), "a problem names the item and the app")

        // --- Listing ---------------------------------------------------------
        let listing = AppMenuReader.list(menus)
        func states(_ path: String...) -> [AppMenuListing.State] { listing.items.filter { $0.path == path }.map { $0.state } }
        expect(!listing.complete, "a list cut short says so")
        expect(states("File", "Close") == [.ready] && states("File", "Save") == [.off] && states("File", "Eject") == [.duplicate, .duplicate]
               && states("Twin", "Left") == [.duplicate, .duplicate] && states("File", "Open Recent") == [.empty], "each item is listed with its state")
        expect(!listing.items.contains { $0.path.contains("Apple") || $0.path.contains("Services") || $0.path.last == " " }, "Apple, Services and blank items are left out")
        for entry in listing.items where entry.state == .ready && entry.path[0] != "Slow" { expect(problemFor(entry.path) == nil, "\(entry.path) can be found as listed") }
        func problemFor(_ path: [String]) -> AppMenuProblem? {
            if case .failure(let reason) = AppMenuReader.find(path, in: menus) { return reason } else { return nil }
        }
        let long = AppMenuReader.list(AppMenuLevel(nodes: [menu("History", [item(String(repeating: "é", count: 200))])]))
        expect(long.items.first?.name.count == 64 && long.items.first?.path[1].count == 200, "a long title is cut for the button, never in the path")
        for symbol in AppMenuSymbols.table.map(\.symbol) + [AppMenuSymbols.fallback] {
            expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol) is an SF Symbol")
        }
        expect(AppMenuSymbols.symbol(for: "Find in Files…") == "magnifyingglass" && AppMenuSymbols.symbol(for: "Rezoned") == AppMenuSymbols.fallback, "symbols go by whole words")
        expect(AppMenuReader.shortcut(character: "n", modifiers: 1, virtualKey: nil) == "⇧⌘N"
               && AppMenuReader.shortcut(character: "\u{8}", modifiers: 2, virtualKey: 51) == "⌥⌘Delete"
               && AppMenuReader.shortcut(character: nil, modifiers: 8, virtualKey: 122) == "F1"
               && AppMenuReader.shortcut(character: "🎤", modifiers: 8, virtualKey: 128) == nil
               && AppMenuReader.shortcut(character: nil, modifiers: 0, virtualKey: nil) == nil, "shortcuts are shown as text")

        failures += live()
        return failures
    }

    // MARK: Live

    static let fixtureArgument = "--menu-fixture"

    private final class Target: NSObject, NSMenuItemValidation {
        @objc func run(_ sender: NSMenuItem) { FileHandle.standardOutput.write(Data("\(sender.title)\n".utf8)) }
        func validateMenuItem(_ item: NSMenuItem) -> Bool { item.title != "Off" }
    }

    /// The second copy: an app with no window or Dock icon, only a menu bar,
    /// that prints each item it runs. It quits by itself after 20 seconds.
    static func runFixture() -> Never {
        let app = NSApplication.shared, target = Target(), main = NSMenu()
        app.setActivationPolicy(.accessory)
        func add(_ title: String, to menu: NSMenu, _ titles: [String]) -> NSMenu {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: ""), child = NSMenu(title: title)
            for title in titles {
                let item = title == "-" ? NSMenuItem.separator() : NSMenuItem(title: title, action: #selector(Target.run(_:)), keyEquivalent: title == "Zen Mode" ? "z" : "")
                item.target = target; child.addItem(item)
            }
            parent.submenu = child; menu.addItem(parent)
            return child
        }
        _ = add("Fixture", to: main, ["About Fixture"])
        let view = add("View", to: main, ["Plain", "-", "Off", "Twice", "Twice"])
        _ = add("Deep", to: view, ["Zen Mode"])
        app.mainMenu = main
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) }
        app.run()
        exit(0)
    }

    private static func live() -> [String] {
        guard AXIsProcessTrusted() else {
            print("Menu items: live test skipped, no Accessibility permission")
            return []
        }
        let fixture = Process(), output = Pipe()
        fixture.executableURL = Bundle.main.executableURL
        fixture.arguments = [fixtureArgument]
        fixture.standardOutput = output
        do { try fixture.run() } catch { return ["Menu items: the fixture did not start: \(error)"] }
        let pid = fixture.processIdentifier
        var listing = AppMenuListing()
        let start = Date()
        repeat {
            Thread.sleep(forTimeInterval: 0.1)
            listing = AppMenuReader.list(pid: pid)
        } while (listing.items.isEmpty || !listing.complete) && Date().timeIntervalSince(start) < 10
        let states = Dictionary(listing.items.map { ($0.path, $0.state) }, uniquingKeysWith: { first, _ in first })
        let zen = ["View", "Deep", "Zen Mode"]
        let listed = listing.complete && states[zen] == .ready && listing.items.first { $0.path == zen }?.shortcut == "⌘Z"
            && states[["View", "Off"]] == .off && states[["View", "Twice"]] == .duplicate && !states.keys.contains { $0[0] == "Apple" }
        let ran = AppMenuReader.press(zen, pid: pid)
        let problems = [["View", "Off"], ["View", "Twice"], ["View", "Gone"]].map { AppMenuReader.press($0, pid: pid) }
        let last = AppMenuReader.press(["View", "Plain"], pid: pid)
        // Let the last press be printed before the fixture goes.
        Thread.sleep(forTimeInterval: 0.3)
        fixture.terminate(); fixture.waitUntilExit()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let gone = AppMenuReader.press(zen, pid: pid)
        var failures: [String] = []
        if !listed { failures.append("Menu items: live list: complete=\(listing.complete) \(states)") }
        if ran != nil || last != nil || printed != "Zen Mode\nPlain\n" { failures.append("Menu items: live presses ran \(printed.debugDescription), \(String(describing: ran)), \(String(describing: last))") }
        if problems != [.disabled, .ambiguous, .missing] { failures.append("Menu items: live problems \(problems)") }
        if gone != .unreadable { failures.append("Menu items: an app that quit gives \(String(describing: gone))") }
        if failures.isEmpty { print("Menu items: read and pressed the test app's own menu") }
        return failures
    }
}
#endif
