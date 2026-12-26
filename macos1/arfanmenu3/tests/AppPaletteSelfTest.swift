import AppKit
import Foundation

/// App Palette's model, presets and geometry, the YAML they are written in,
/// App Switcher's carried-over names, and Import & Export's parts and formats.
/// Nothing here follows a real window or sends a key.
@MainActor
enum AppPaletteSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { failures.append(message) } }

        // --- YAML ------------------------------------------------------------
        let text = """
        # A comment line
        name: Finder   # and a trailing one
        count: 3
        ratio: 0.5
        on: true
        none: null
        quoted: "a: b # not a comment \\u00e9 \\n"
        single: 'it''s'
        list:
          - one
          - 2
        same-indent:
        - x
        nested:
          - title: New
            keys: cmd+n
          - title: Hide
            keys: cmd+h
        flow: [a, "b, c", {k: v}]
        empty: {}
        """
        do {
            let value = try YAML.parse(text) as? [String: Any]
            expect(value?["name"] as? String == "Finder", "YAML reads a plain string and drops a trailing comment")
            expect((value?["count"] as? NSNumber)?.intValue == 3 && (value?["ratio"] as? NSNumber)?.doubleValue == 0.5, "YAML reads numbers")
            expect((value?["on"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } == true, "YAML reads a boolean as a boolean")
            expect(value?["none"] is NSNull, "YAML reads null")
            expect(value?["quoted"] as? String == "a: b # not a comment é \n", "YAML keeps quoted colons and hashes, and reads escapes")
            expect(value?["single"] as? String == "it's", "YAML reads single quotes with '' inside")
            expect((value?["list"] as? [Any])?.count == 2 && (value?["same-indent"] as? [Any])?.first as? String == "x", "YAML reads lists, also at the key's indent")
            let nested = value?["nested"] as? [[String: Any]]
            expect(nested?.count == 2 && nested?[1]["keys"] as? String == "cmd+h", "YAML reads a list of mappings")
            let flow = value?["flow"] as? [Any]
            expect(flow?.count == 3 && flow?[1] as? String == "b, c" && (flow?[2] as? [String: Any])?["k"] as? String == "v", "YAML reads flow collections")
            expect((value?["empty"] as? [String: Any])?.isEmpty == true, "YAML reads {}")
        } catch { failures.append("YAML sample reads: \(error)") }
        for (bad, line) in [("a: 1\n  b: 2", 2), ("a: |\n  text", 1), ("- a\nb: c", 2), ("a: 1\na: 2", 2), ("a: \"open", 1), ("\tb: 1", 1)] {
            do { _ = try YAML.parse(bad); failures.append("YAML refuses \(bad.debugDescription)") }
            catch let error as YAML.ParseError { expect(error.line == line, "YAML names line \(line) for \(bad.debugDescription), not \(error.line)") }
            catch { failures.append("YAML throws ParseError for \(bad.debugDescription)") }
        }
        let tricky: [String: Any] = [
            "plain": "New Window", "colon": "a: b", "hash": "x #y", "number": "42", "bool": "true", "empty": "", "lines": "one\ntwo",
            "unicode": "é ⌘ 😀", "dash": "- not a list", "slash": "a/b", "int": 7, "double": 1.25, "yes": true, "nothing": NSNull(),
            "list": [1, "two", ["k": "v", "deeper": [true, false]], [], [String: Any]()], "map": ["inner": ["a", "b"]],
        ]
        var layout = YAML.Layout()
        layout.order = { path, keys in path.isEmpty ? keys.sorted(by: >) : keys.sorted() }
        layout.comment = { path, key in key == "list" || path == ["list", "-"] ? "about \(key)" : nil }
        let commented = YAML.string(from: tricky, layout: layout)
        let same = (try? JSONSerialization.data(withJSONObject: YAML.parse(commented), options: .sortedKeys)) == (try? JSONSerialization.data(withJSONObject: tricky, options: .sortedKeys))
        expect(same && commented.contains("\n\n# about list\nlist:") && commented.hasPrefix("yes:"),
               "YAML with a layout keeps its order and comments, even inside lists, and reads back the same:\n\(commented)")
        do {
            let written = YAML.string(from: tricky)
            let back = try YAML.parse(written)
            let same = (try? JSONSerialization.data(withJSONObject: back, options: .sortedKeys)) == (try? JSONSerialization.data(withJSONObject: tricky, options: .sortedKeys))
            expect(same, "YAML written by the app reads back the same:\n\(written)")
        } catch { failures.append("YAML round trip: \(error)") }

        // --- Presets ---------------------------------------------------------
        do {
            let presets = try AppPalettePresets.load(directory: AppPalettePresets.directory)
            let names = Set(presets.presets.map(\.name))
            expect(["Finder", "Google Chrome", "ChatGPT", "Claude", "Cursor"].allSatisfy(names.contains), "presets ship for Finder, Chrome, ChatGPT, Claude and Cursor: \(names.sorted())")
            expect(presets.fallback.actions.map(\.title) == ["Hide", "Quit", "New", "New (Shift)"], "the default preset is Hide, Quit, New and New with Shift")
            expect(presets.fallback.actions.map(\.shortcut) == AppPalettePresets.generic.actions.map(\.shortcut), "default.yaml matches the built-in fallback")
            let finder = presets.preset(bundleID: "COM.APPLE.FINDER")
            expect(finder.name == "Finder" && finder.actions.contains { $0.title == "New Folder" && $0.shortcut == KeyShortcut(keyCode: 45, modifiers: [.maskCommand, .maskShift]) },
                   "Finder's preset has New Folder on ⇧⌘N, found by any-case bundle id")
            expect(presets.preset(bundleID: "com.google.Chrome").actions.contains { $0.title == "New Incognito Window" }, "Chrome's preset has New Incognito Window")
            expect(presets.preset(bundleID: "com.example.unknown") == presets.fallback, "an app with no preset gets the default actions")
            expect(presets.presets.allSatisfy { $0.actions.allSatisfy(\.isValid) && Set($0.actions.map(\.id)).count == $0.actions.count }, "every preset action is valid with its own id")
            let added = presets.app(bundleID: "com.apple.finder", name: nil)
            expect(added.name == "Finder" && added.enabled && added.placement == nil && added.display == nil, "a preset app starts on, with the default placement and display")
        } catch { failures.append("bundled presets load: \(error)") }
        expect(AppPaletteKeys.shortcut("shift+cmd+n") == KeyShortcut(keyCode: 45, modifiers: [.maskCommand, .maskShift]), "shift+cmd+n parses")
        expect(AppPaletteKeys.shortcut("cmd+,") == KeyShortcut(keyCode: 43, modifiers: .maskCommand), "cmd+, parses")
        expect(AppPaletteKeys.shortcut("⌥⌘") == nil && AppPaletteKeys.shortcut("n") == nil && AppPaletteKeys.shortcut("cmd+hyper+n") == nil,
               "a chord needs a modifier and one known key")
        expect((try? AppPalettePresets.read("name: X\nbundleIDs: [a]\nactions:\n  - title: T\n    symbol: s\n    keys: q")) == nil, "a preset with a bare key is refused")
        let clicks = try? AppPalettePresets.read("name: X\nbundleIDs: [a]\nactions:\n  - title: T\n    symbol: s\n    keys: cmd+n\n    rightClick: cmd+t\n    middleClick: shift+cmd+t")
        expect(clicks?.0.actions.first?.rightClick == KeyShortcut(keyCode: 17, modifiers: .maskCommand)
               && clicks?.0.actions.first?.middleClick == KeyShortcut(keyCode: 17, modifiers: [.maskCommand, .maskShift]), "a preset can give an action right- and middle-click chords")
        expect((try? AppPalettePresets.read("name: X\nbundleIDs: [a]\nactions:\n  - title: T\n    symbol: s\n    keys: cmd+n\n    rightClick: t")) == nil,
               "a preset's right-click must be a chord")

        // --- Settings --------------------------------------------------------
        let action = AppPaletteAction(id: "hide", title: "Hide", symbol: "eye.slash", shortcut: KeyShortcut(keyCode: 4, modifiers: .maskCommand))
        var settings = AppPaletteSettings(apps: [AppPaletteApp(bundleID: "com.apple.finder", name: "Finder", actions: [action])])
        expect(settings.isValid && settings.enabledBundleIDs == ["com.apple.finder"], "a palette for Finder is valid and on")
        expect(settings.placement.side == .left && settings.display == .icons, "the palette starts on the left, as icons")
        settings.apps[0].enabled = false
        expect(settings.enabledBundleIDs.isEmpty, "a switched-off app is not followed")
        settings.apps[0].enabled = true
        settings.apps.append(AppPaletteApp(bundleID: "COM.apple.FINDER", name: "Finder again", actions: [action]))
        expect(!settings.isValid, "an app can be in the list once")
        settings.apps.removeLast()
        settings.apps[0].actions.append(action)
        expect(!settings.isValid, "two actions cannot share an id")
        settings.apps[0].actions.removeLast()
        settings.apps[0].placement = AppPalettePlacement(side: .top)
        expect(settings.placement(for: settings.apps[0]).side == .top && settings.display(for: settings.apps[0]) == .icons, "an app's own side wins; its display follows the default")
        if let decoded = try? JSONDecoder().decode(AppPaletteSettings.self, from: Data(#"{"apps":[{"bundleID":"a.b","name":"AB","actions":[]}],"placement":{"side":"top"}}"#.utf8)) {
            expect(decoded.placement == AppPalettePlacement(side: .top) && decoded.display == .icons && decoded.apps.first?.enabled == true,
                   "missing fields take their defaults, so later shapes still read")
            expect(decoded.showWindowCount && !decoded.hideWhileDragging && decoded.activeWindowOnly, "the window count and active window only start on, hiding while dragging off")
        } else { failures.append("a partial App Palette settings document decodes") }
        var clicked = action
        expect(clicked.shortcut(for: .left) == action.shortcut && clicked.shortcut(for: .right) == nil && clicked.shortcut(for: .middle) == nil,
               "an action sends its shortcut on a click and nothing of its own on other buttons")
        clicked.rightClick = KeyShortcut(keyCode: 17, modifiers: .maskCommand)
        clicked.middleClick = KeyShortcut(keyCode: 17, modifiers: [])
        expect(clicked.shortcut(for: .right) == KeyShortcut(keyCode: 17, modifiers: .maskCommand) && !clicked.isValid,
               "right- and middle-click shortcuts are kept, and must be chords too")
        clicked.middleClick = nil
        let clickJSON = try? JSONEncoder().encode(clicked)
        expect(clicked.isValid && clickJSON.flatMap { try? JSONDecoder().decode(AppPaletteAction.self, from: $0) } == clicked,
               "a right-click shortcut round-trips, and an action saved without one still reads")
        expect(AppPaletteDisplay(rawValue: "iconsAndText") != nil, "Icons and text is a display")

        let legacy = #"{"id":"hide","title":"Hide","symbol":"eye.slash","shortcut":{"keyCode":4,"modifiers":1048576},"rightClick":{"keyCode":17,"modifiers":1048576}}"#
        func decodeItem(_ text: String) -> AppPaletteAction? {
            try? JSONDecoder().decode(AppPaletteAction.self, from: Data(text.utf8))
        }
        expect(decodeItem(legacy) == clicked, "untagged legacy item preserves ID, title and click bindings")
        for bad in [#"{"id":"x","kind":"spacer","shortcut":{"keyCode":4,"modifiers":1048576}}"#,
                    #"{"id":"x","kind":"divider","middleClick":null}"#, #"{"id":"x","kind":"unknown"}"#,
                    #"{"id":"x","kind":"shortcut"}"#] {
            expect(decodeItem(bad) == nil, "malformed layout item rejected")
        }
        let divider = AppPaletteAction(id: "line", decoration: .divider)
        let spacer = AppPaletteAction(id: "gap", decoration: .spacer)
        settings.apps[0].actions = [divider, spacer]
        expect(settings.isValid && settings.enabledBundleIDs.isEmpty && divider.shortcut(for: .left) == nil,
               "no tracking or action for decoration-only layouts")
        var second = clicked
        second.id = "second"
        for display in AppPaletteDisplay.allCases {
            for vertical in [false, true] {
                var fired: [String] = []
                let events = AppPaletteEvents(action: { item, _ in fired.append(item.id) }, count: { _ in fired.append("count") })
                let view = AppPaletteRenderers.renderer(for: display).view(for: [action, divider, spacer, second],
                    vertical: vertical, footer: "2", events: events)
                view.setFrameSize(view.fittingSize)
                view.layoutSubtreeIfNeeded()
                guard let stack = view as? NSStackView, stack.arrangedSubviews.count == 5 else {
                    failures.append("layout slot count"); continue
                }
                let rows = stack.arrangedSubviews
                let axis = { (view: NSView) in vertical ? view.frame.height : view.frame.width }
                expect(rows[1] is AppPaletteDecoration && rows[2] is AppPaletteDecoration &&
                       axis(rows[1]) == 7 && axis(rows[2]) == AppPaletteMetrics.button,
                       "divider and one-slot spacer sizes for \(display) vertical=\(vertical)")
                for row in rows.compactMap({ $0 as? NSButton }) { row.performClick(nil) }
                expect(fired == ["hide", "second", "count"], "only shortcuts and count are buttons")
                if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    func centerAlpha(_ row: NSView) -> CGFloat {
                        let rect = row.convert(row.bounds, to: view)
                        let x = Int(rect.midX * CGFloat(bitmap.pixelsWide) / view.bounds.width)
                        let y = Int((view.isFlipped ? rect.midY : view.bounds.height - rect.midY) * CGFloat(bitmap.pixelsHigh) / view.bounds.height)
                        return bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0
                    }
                    expect(centerAlpha(rows[1]) > 0 && centerAlpha(rows[2]) == 0,
                           "visible divider and blank spacer for \(display) vertical=\(vertical)")
                } else { failures.append("render mixed palette into a bitmap") }
            }
        }

        // --- The palette's menu ----------------------------------------------
        var menuSettings = AppPaletteSettings(apps: [AppPaletteApp(bundleID: "com.apple.finder", name: "Finder", actions: [action])])
        menuSettings.placement.offset = 12
        let onTop = AppPaletteMenu.applying("side:top", bundleID: "COM.APPLE.FINDER", to: menuSettings)
        expect(onTop?.apps[0].placement?.side == .top && onTop.map { $0.placement(for: $0.apps[0]) } == AppPalettePlacement(side: .top, offset: 12),
               "Side in the menu sets this app's side; the start gap still comes from every app's")
        expect(AppPaletteMenu.applying("side:default", bundleID: "com.apple.finder", to: onTop ?? menuSettings)?.apps[0].placement == nil, "Default puts the app back on the default side")
        expect(AppPaletteMenu.applying("display:iconsAndText", bundleID: "com.apple.finder", to: menuSettings)?.apps[0].display == .iconsAndText, "Show sets this app's look")
        expect(AppPaletteMenu.applying("offset:24", bundleID: "com.apple.finder", to: menuSettings)?.placement.offset == 24, "Start Gap sets every app's gap")
        expect(AppPaletteMenu.applying("showWindowCount", bundleID: "com.apple.finder", to: menuSettings)?.showWindowCount == false
               && AppPaletteMenu.applying("hideWhileDragging", bundleID: "com.apple.finder", to: menuSettings)?.hideWhileDragging == true
               && AppPaletteMenu.applying("activeWindowOnly", bundleID: "com.apple.finder", to: menuSettings)?.activeWindowOnly == false, "the menu's switches toggle")
        expect(AppPaletteMenu.applying("turnOff", bundleID: "com.apple.finder", to: menuSettings)?.enabledBundleIDs.isEmpty == true, "Turn Off switches this app's palette off")
        expect(AppPaletteMenu.applying("settings", bundleID: "com.apple.finder", to: menuSettings) == nil
               && AppPaletteMenu.applying("side:right", bundleID: "com.apple.finder", to: menuSettings) == nil
               && AppPaletteMenu.applying("side:top", bundleID: "com.example.gone", to: menuSettings) == nil, "other choices, unknown values and removed apps change nothing")
        let menu = AppPaletteMenu().make(settings: menuSettings, app: menuSettings.apps[0])
        let titles = menu.items.map(\.title)
        expect(titles.first == "Finder" && titles.contains("Next Window") && titles.contains("Edit Finder Actions…") && titles.last == "Restart ArfanMenu3",
               "the menu names its app, offers Next Window and editing its actions, and ends with Quit and Restart: \(titles)")

        // --- Geometry --------------------------------------------------------
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let window = CGRect(x: 300, y: 200, width: 800, height: 500)
        let column = CGSize(width: 34, height: 120), bar = CGSize(width: 160, height: 34)
        let left = AppPaletteLayout.frame(window: window, size: column, placement: AppPalettePlacement(), screen: screen)
        expect(left.maxX == window.minX - 6 && left.maxY == window.maxY, "left: beside the window, level with its top")
        let gapped = AppPaletteLayout.frame(window: window, size: column, placement: AppPalettePlacement(offset: 20), screen: screen)
        expect(gapped.maxY == window.maxY - 20 && gapped.minX == left.minX, "a start gap moves a left palette down from the window's top")
        let gappedTop = AppPaletteLayout.frame(window: window, size: bar, placement: AppPalettePlacement(side: .top, offset: 20), screen: screen)
        expect(gappedTop.minX == window.minX + 20, "a start gap moves a top palette in from the window's left edge")
        let top = AppPaletteLayout.frame(window: window, size: bar, placement: AppPalettePlacement(side: .top), screen: screen)
        expect(top.minY == window.maxY + 6 && top.minX == window.minX, "top: above the window, from its left edge")
        let atTop = CGRect(x: 300, y: 375, width: 800, height: 500)
        let inside = AppPaletteLayout.frame(window: atTop, size: bar, placement: AppPalettePlacement(side: .top), screen: screen)
        expect(inside.maxY <= screen.maxY && inside.minX >= atTop.minX + AppPaletteLayout.trafficLights.width,
               "with no room above, it sits in the title bar past the traffic lights")
        let atEdge = CGRect(x: 0, y: 200, width: 800, height: 500)
        let inner = AppPaletteLayout.frame(window: atEdge, size: column, placement: AppPalettePlacement(), screen: screen)
        expect(inner.minX >= screen.minX && inner.minX > atEdge.minX && inner.maxY <= atEdge.maxY - AppPaletteLayout.trafficLights.height,
               "with no room to the left, it sits inside the window under the title bar")
        expect(!AppPaletteLayout.fits(window: CGRect(x: 0, y: 0, width: 300, height: 80), size: column, side: .left), "a window shorter than its column gets none")
        expect(AppPaletteWindowTracker.appKitFrame(CGRect(x: 10, y: 25, width: 100, height: 50), mainHeight: 900) == CGRect(x: 10, y: 825, width: 100, height: 50),
               "a top-left Accessibility frame becomes a bottom-left AppKit frame")
        expect(AppPaletteWindowTracker.match(CGRect(x: 10, y: 10, width: 100, height: 100), in: [(1, CGRect(x: 40, y: 10, width: 100, height: 100)), (2, CGRect(x: 11, y: 9, width: 101, height: 100))]) == 2,
               "a window is matched to its on-screen entry within rounding")

        // --- App Switcher's old names ----------------------------------------
        let suite = "ArfanMenu3Rename.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suite) {
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(true, forKey: "appPaletteEnabled")
            defaults.set(try? JSONEncoder().encode([SwitcherSavedApp(bundleID: "com.apple.Notes", name: "Notes")]), forKey: "appPalettePins")
            defaults.set(try? JSONEncoder().encode([SwitcherSavedApp(bundleID: "com.apple.Mail", name: "Mail")]), forKey: "appSwitcherExclusions")
            defaults.set(try? JSONEncoder().encode([SwitcherSavedApp(bundleID: "old.stale", name: "Stale")]), forKey: "appPaletteExclusions")
            let migrated = AppSettings(defaults: defaults)
            expect(migrated.appSwitcherEnabled && migrated.appSwitcherPins.map(\.bundleID) == ["com.apple.Notes"], "App Palette's saved switch and pins become App Switcher's")
            expect(migrated.appSwitcherExclusions.map(\.bundleID) == ["com.apple.Mail"], "a value already under the new name wins")
            expect(AppSettings.renamedKeys.allSatisfy { defaults.object(forKey: $0.old) == nil }, "the old keys are removed")
            expect(migrated.appPalette == AppPaletteSettings(), "the new App Palette starts empty, not from App Switcher's settings")
            defaults.set(try? JSONEncoder().encode(UsageStatistics.Snapshot(counts: ["appPaletteOpens": 4, "appPaletteLaunches": 9, "appSwitcherOpens": 1])),
                         forKey: "localUsageStatistics.v1")
            let counts = UsageStatistics(defaults: defaults, automaticSaves: false).snapshot.counts
            expect(counts["appSwitcherOpens"] == 5 && counts["appSwitcherLaunches"] == 9 && counts["appPaletteOpens"] == nil, "App Palette's old totals count for App Switcher")
        } else { failures.append("rename defaults suite") }
        struct Holder: Decodable { var action: BuiltInAction }
        expect((try? JSONDecoder().decode(Holder.self, from: Data(#"{"action":"appPalette"}"#.utf8)))?.action == .appSwitcher,
               "a gesture or corner saved with App Palette's action shows App Switcher")
        expect((try? JSONDecoder().decode(Holder.self, from: Data(#"{"action":"nothing"}"#.utf8))) == nil, "an unknown built-in action is still refused")
        let folders = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanMenu3Folders-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folders) }
        try? FileManager.default.createDirectory(at: folders.appendingPathComponent("AppPalette"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folders.appendingPathComponent("AppPalette/background.plist").path, contents: Data("x".utf8))
        AppSwitcherBackgroundStore.moveLegacyFolder(to: folders.appendingPathComponent("AppSwitcher"))
        expect(FileManager.default.fileExists(atPath: folders.appendingPathComponent("AppSwitcher/background.plist").path), "the saved background image moves to App Switcher's folder")

        // --- Import & Export -------------------------------------------------
        failures += transfer()
        return failures
    }

    private static func transfer() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { failures.append(message) } }
        let sourceSuite = "ArfanMenu3Transfer.\(UUID().uuidString)", targetSuite = "ArfanMenu3TransferTarget.\(UUID().uuidString)"
        guard let source = UserDefaults(suiteName: sourceSuite), let target = UserDefaults(suiteName: targetSuite) else { return ["transfer defaults suites"] }
        defer { source.removePersistentDomain(forName: sourceSuite); target.removePersistentDomain(forName: targetSuite) }

        expect(Set(SettingsBackup.keys).count == SettingsBackup.keys.count, "no backup key is listed twice")
        let explicit = SettingsBackup.Part.explicitKeys.values.flatMap { $0 }
        expect(Set(explicit).isSubset(of: Set(SettingsBackup.keys)), "every key a part names is backed up: \(Set(explicit).subtracting(SettingsBackup.keys).sorted())")
        expect(Set(explicit).count == explicit.count, "no key is in two parts")

        let settings = AppSettings(defaults: source)
        settings.appPalette = AppPaletteSettings(display: .text, apps: [AppPalettePresets.bundled.app(bundleID: "com.apple.finder", name: "Finder")])
        settings.appPalette.apps[0].actions.insert(.init(id: "line", decoration: .divider), at: 1)
        settings.appPalette.apps[0].actions.append(.init(id: "space", decoration: .spacer))
        settings.theme = .classic
        settings.middleClickEnabled = true
        settings.backupFormat = .yaml
        do {
            for format in SettingsBackup.Format.allCases {
                let data = try SettingsBackup.export(from: source, shortcuts: nil, parts: [.appPalette], format: format, appVersion: "2.0.0")
                expect(SettingsBackup.Format.of(fileExtension: nil, data: data) == format, "a \(format.title) export is recognised by its content")
                target.set("liquid", forKey: "theme")
                target.set(false, forKey: "middleClickEnabled")
                let contents = try SettingsBackup.read(data, format: format)
                expect(contents.parts == [.appPalette] && contents.settings.keys.sorted() == [AppPaletteSettings.defaultsKey], "a \(format.title) App Palette export holds only App Palette")
                SettingsBackup.apply(contents, to: target)
                let restored = AppSettings(defaults: target)
                expect(restored.appPalette == settings.appPalette, "App Palette round-trips through \(format.title)")
                expect(restored.theme == .liquid && !restored.middleClickEnabled, "importing one part leaves the others alone (\(format.title))")
            }
            let everything = try SettingsBackup.export(from: source, shortcuts: nil, format: .yaml, appVersion: "2.0.0")
            let text = String(decoding: everything, as: UTF8.self)
            expect(text.contains("\n\n  # App Palette: ") && text.contains("\n\n# Settings, by part.") && text.contains("\n\n  # Mouse, keyboard and trackpad: "),
                   "a YAML export puts a blank line and a comment above settings and above each part")
            let lines = text.split(separator: "\n").map(String.init)
            expect(lines.firstIndex { $0.hasPrefix("format:") } ?? 99 < lines.firstIndex { $0.hasPrefix("settings:") } ?? 0,
                   "a YAML export says what it is before its settings")
            let all = try SettingsBackup.read(everything)
            expect(all.parts == Set(SettingsBackup.Part.allCases) && all.settings["theme"] as? String == "classic" && all.settings["middleClickEnabled"] as? Bool == true,
                   "a whole YAML export carries every part, booleans as booleans")
        } catch { failures.append("Import & Export round trip: \(error)") }

        // A version 1 file names App Switcher's keys App Palette's, and holds every part.
        let legacy: [String: Any] = ["format": SettingsBackup.format, "version": 1, "settings": [
            "appPaletteEnabled": true, "appPalettePins": ["json": [["bundleID": "com.apple.Notes", "name": "Notes"]]],
        ]]
        if let contents = try? SettingsBackup.read(JSONSerialization.data(withJSONObject: legacy)) {
            expect(contents.settings["appSwitcherEnabled"] as? Bool == true && contents.settings["appSwitcherPins"] is Data, "an older backup's App Palette settings import as App Switcher's")
            expect(contents.parts == SettingsBackup.Part.unlisted, "an older backup replaces every part it held, as it always did")
            let kept = "ArfanMenu3Kept.\(UUID().uuidString)"
            if let defaults = UserDefaults(suiteName: kept) {
                defer { defaults.removePersistentDomain(forName: kept) }
                let totals = UsageStatistics(defaults: defaults, automaticSaves: false)
                totals.record(.middleClicks); totals.flush()
                SettingsBackup.apply(contents, to: defaults)
                expect(UsageStatistics(defaults: defaults, automaticSaves: false).snapshot.counts["middleClicks"] == 1,
                       "importing an older backup, which never held statistics, keeps the totals")
                defaults.set(try? JSONEncoder().encode(UsageStatistics.Snapshot(counts: ["middleClicks": 40])), forKey: UsageStatistics.defaultsKey)
                totals.reload()
                totals.record(.middleClicks); totals.flush()
                expect(UsageStatistics(defaults: defaults, automaticSaves: false).snapshot.counts["middleClicks"] == 41,
                       "after an import the app counts on from the imported totals, not the ones it had")
            } else { failures.append("statistics defaults suite") }
        } else { failures.append("a version 1 backup reads") }

        // A bad value anywhere stops the whole import before anything is written.
        func refused(_ settings: [String: Any], version: Int = 2, parts: [String]? = nil) -> SettingsBackup.BackupError? {
            var document: [String: Any] = ["format": SettingsBackup.format, "version": version, "settings": settings]
            if let parts { document["parts"] = parts }
            do { _ = try SettingsBackup.read(JSONSerialization.data(withJSONObject: document)); return nil }
            catch { return error as? SettingsBackup.BackupError }
        }
        expect(refused(["theme": "classic", AppPaletteSettings.defaultsKey: ["json": ["apps": [["bundleID": "", "name": "x", "actions": []]]]]]) == .badValue(AppPaletteSettings.defaultsKey),
               "an App Palette entry with no bundle id is refused by name")
        expect(refused(["theme": "neon"]) == .badValue("theme"), "an unknown choice is refused")
        expect(refused([UsageStatistics.defaultsKey: ["json": ["counts": ["gestures": -3], "keepAwakeSeconds": 0, "since": 0]]], parts: ["statistics"])
               == .badValue(UsageStatistics.defaultsKey), "negative usage totals are refused")
        expect(refused(["middleClickEnabled": "yes"]) == .badValue("middleClickEnabled"), "a switch must be true or false")
        expect(refused(["theme": "neon"], parts: ["appPalette"]) == nil, "a part the file does not carry is not read")
        expect(refused([:], version: 3) == .newerVersion(3), "a file from a newer version is refused")
        do {
            _ = try SettingsBackup.read(Data("format: ArfanMenu3 settings\nversion: 2\nsettings:\n  theme: [unclosed\n".utf8), format: .yaml)
            failures.append("a broken YAML file is refused")
        } catch let error as SettingsBackup.BackupError {
            expect(error.localizedDescription.contains("Line 4") && error.localizedDescription.hasPrefix("Nothing was imported"), "a broken YAML file names its line: \(error.localizedDescription)")
        } catch { failures.append("a broken YAML file throws a BackupError") }
        let library: [String: Any] = ["format": SettingsBackup.format, "version": 2, "parts": ["shortcuts"], "settings": [:],
                                      "shortcuts": ["version": 9, "shortcuts": []]]
        do {
            _ = try SettingsBackup.read(JSONSerialization.data(withJSONObject: library))
            failures.append("a Shortcut Library from an unknown version is refused")
        } catch let error as SettingsBackup.BackupError {
            if case .badShortcuts = error {} else { failures.append("a bad Shortcut Library is named as such, not \(error)") }
        } catch { failures.append("a bad Shortcut Library throws a BackupError") }

        // --- Bridge ---------------------------------------------------------
        let paletteJSON = try? JSONSerialization.jsonObject(with: StateSnapshot.encoder().encode(settings.appPalette))
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appPalette", "value": paletteJSON as Any])) != nil, "the bridge takes App Palette's settings")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appPalette", "value": ["apps": [["bundleID": "", "name": "x", "actions": []]]]])) == nil,
               "the bridge refuses invalid App Palette settings")
        expect((try? BridgeRequest.decode(type: "settings.export", payload: ["format": "yaml", "parts": ["appPalette", "shortcuts"]]))
               == .settingsExport(parts: [.appPalette, .shortcuts], format: .yaml), "an export names its parts and format")
        expect((try? BridgeRequest.decode(type: "settings.export", payload: ["parts": ["nonsense"]])) == nil
               && (try? BridgeRequest.decode(type: "settings.export", payload: ["parts": []])) == nil
               && (try? BridgeRequest.decode(type: "settings.export", payload: ["format": "xml"])) == nil, "an export with no known part, or another format, is refused")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "backupFormat", "value": "toml"])) == nil, "only JSON and YAML can be chosen")
        return failures
    }
}
