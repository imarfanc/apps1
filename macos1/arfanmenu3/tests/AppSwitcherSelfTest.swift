#if SELFTEST
import AppKit
import WebKit

@MainActor
enum AppSwitcherSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("App Switcher: " + message) }
        }
        let permissionEngine = AppSwitcherEngine()
        var permissionSteps: [String] = []
        permissionEngine.accessibilityRequired = { permissionSteps.append("request and open settings") }
        permissionEngine.reportWindowError(AppWindowError.accessibilityRequired("Cycling windows needs Accessibility permission.")) { message in
            expect(message == "Cycling windows needs Accessibility permission.", "permission warning preserves its explanation")
            permissionSteps.append("warning presented")
        }
        expect(permissionSteps == ["warning presented", "request and open settings"], "permission recovery is queued after the warning is presented")
        permissionSteps = []
        permissionEngine.reportWindowError(AppWindowError.message("This app has no accessible windows to cycle.")) { _ in permissionSteps.append("warning") }
        expect(permissionSteps == ["warning"], "ordinary window errors do not open permission settings")
        let dropView = AppSwitcherDropWebView(frame: CGRect(x: 0, y: 0, width: 120, height: 80), configuration: WKWebViewConfiguration())
        dropView.dropTargets = [SwitcherHover(bundleID: "test.app", x: 8, y: 8, width: 40, height: 40)]
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let urls = [URL(fileURLWithPath: "/tmp/a folder", isDirectory: true), URL(fileURLWithPath: "/tmp/file's #1.txt")]
        pasteboard.writeObjects(urls as [NSURL])
        var dropped: [URL] = []
        var droppedTarget: String?
        var target: String?
        var dragActive = false
        dropView.dragChanged = { active, id in dragActive = active; target = id }
        dropView.filesDropped = { id, files in droppedTarget = id; dropped = files }
        expect(dropView.updateFileDrag(pasteboard: pasteboard, point: CGPoint(x: 20, y: 20), allowsCopy: true) == .copy,
               "native file drag accepts an app icon")
        expect(dragActive && target == "test.app", "native drag highlights its app and holds visibility")
        expect(dropView.updateFileDrag(pasteboard: pasteboard, point: CGPoint(x: 70, y: 20), allowsCopy: true).isEmpty,
               "native file drag rejects empty space")
        expect(dragActive && target == nil, "moving off the icon clears its highlight while keeping drag active")
        expect(!dropView.dropFiles(pasteboard: pasteboard, point: CGPoint(x: 70, y: 20), allowsCopy: true) && dropped.isEmpty,
               "dropping on empty space never opens files")
        expect(dropView.dropFiles(pasteboard: pasteboard, point: CGPoint(x: 20, y: 20), allowsCopy: true) && dropped == urls && droppedTarget == "test.app",
               "native drop forwards every folder and file URL unchanged")
        expect(!dragActive && target == nil, "completed drop clears drag state")
        expect(!dropView.dropFiles(pasteboard: pasteboard, point: CGPoint(x: 20, y: 20), allowsCopy: false), "move-only drags are not treated as file opening")
        dropped = []
        pasteboard.clearContents(); pasteboard.writeObjects([NSURL(string: "https://example.com")!])
        expect(dropView.updateFileDrag(pasteboard: pasteboard, point: CGPoint(x: 20, y: 20), allowsCopy: true).isEmpty,
               "web URLs are not file drops")
        expect(!dropView.dropFiles(pasteboard: pasteboard, point: CGPoint(x: 20, y: 20), allowsCopy: true) && dropped.isEmpty,
               "non-file drop never invokes an app")
        pasteboard.clearContents(); pasteboard.writeObjects(urls as [NSURL])
        _ = dropView.updateFileDrag(pasteboard: pasteboard, point: CGPoint(x: 20, y: 20), allowsCopy: true)
        dropView.endFileDrag()
        expect(!dragActive && target == nil, "cancelled drag clears state")
        dropView.setFrameSize(CGSize(width: 80, height: 120))
        expect(dropView.target(at: CGPoint(x: 20, y: 20)) == nil, "resizing invalidates old icon rectangles")
        for entry: [String: Any] in [[:], ["bundleID": "test.app", "rect": ["x": 0, "y": 0, "width": 0, "height": 40]],
                                    ["bundleID": "test.app", "rect": ["x": 0, "y": 0, "width": true, "height": 40]]] {
            expect((try? BridgeRequest.decode(type: "appSwitcher.dropTargets", payload: ["targets": [entry]])) == nil,
                   "invalid drop rectangles are rejected by the bridge")
        }
        var hidden = false
        var hideFallbackCount = 0
        var hideError: String?
        AppSwitcherHiding.run(isHidden: { hidden }, request: {}, fallback: {
            hideFallbackCount += 1; hidden = true; return true
        }, schedule: { $0() }, completion: { hideError = $0 })
        expect(hidden && hideFallbackCount == 1 && hideError == nil, "rejected direct hide falls back and confirms hidden state")
        AppSwitcherHiding.run(isHidden: { true }, request: { failures.append("already hidden app received hide") },
            fallback: { false }, schedule: { $0() }, completion: { hideError = $0 })
        expect(hideError == nil, "already hidden app succeeds")
        AppSwitcherHiding.run(isHidden: { false }, request: {}, fallback: { false },
            schedule: { $0() }, completion: { hideError = $0 })
        expect(hideError != nil, "failed hide remains an actionable failure")
        let pins = [SwitcherSavedApp(bundleID: "test.b", name: "Beta"), SwitcherSavedApp(bundleID: "test.missing", name: "Missing")]
        let running = [SwitcherApp(bundleID: "test.a", name: "Alpha", pid: 1),
                       SwitcherApp(bundleID: "test.b", name: "Beta", pid: 2),
                       SwitcherApp(bundleID: "TEST.A", name: "Duplicate", pid: 3)]
        func missing(_ pin: SwitcherSavedApp) -> SwitcherApp {
            SwitcherApp(bundleID: pin.bundleID, name: pin.name, pid: nil, installed: false)
        }
        let items = AppSwitcherLayout.items(running: running, pins: pins, exclusions: [], installed: missing)
        expect(items.map(\.bundleID) == ["test.b", "test.missing", "test.a"], "pins precede sorted running apps without duplicates")
        expect(items[0].pid == 2 && items[0].pinned && items[1].pinned && !items[1].installed, "running pins merge and missing pins survive")
        let excluded = AppSwitcherLayout.items(running: running, pins: pins, exclusions: [pins[0]], installed: missing)
        expect(excluded.map(\.bundleID) == ["test.missing", "test.a"], "exclusions override running and pinned apps")
        expect(AppSwitcherLayout.items(running: [], pins: pins, exclusions: [], installed: missing).count == 2, "pins remain after apps quit")
        expect(AppSwitcherEngine.targetIsCurrent(item: items[0], bundleID: "TEST.B", pid: 2), "current process accepts case-insensitive identity")
        expect(!AppSwitcherEngine.targetIsCurrent(item: items[0], bundleID: "test.b", pid: 20), "restarted processes reject stale actions")
        expect(!AppSwitcherEngine.targetIsCurrent(item: nil, bundleID: "test.b", pid: 2), "removed apps reject actions")
        expect(!AppSwitcherEngine.targetIsCurrent(item: items[0], bundleID: "test.b", pid: nil), "a formerly closed pin cannot target a different process")

        var sortedApps = running.prefix(2).map { $0 }
        sortedApps[0].lastActivated = 10; sortedApps[1].lastActivated = 20
        sortedApps[0].launchedAt = 20; sortedApps[1].launchedAt = 10
        expect(AppSwitcherLayout.items(running: sortedApps, pins: [], exclusions: [], sort: .recent, installed: missing).first?.bundleID == "test.b", "recent sorts most recently activated first")
        expect(AppSwitcherLayout.items(running: sortedApps, pins: [], exclusions: [], sort: .launch, installed: missing).first?.bundleID == "test.b", "launch sorts oldest first")
        expect(AppSwitcherLayout.items(running: sortedApps, pins: [pins[0]], exclusions: [], sort: .recent, reverse: true, installed: missing).first?.bundleID == "test.b", "reverse sorting preserves pinned order")
        expect(AppSwitcherLayout.items(running: sortedApps, pins: [], exclusions: [], reverse: true, installed: missing).first?.bundleID == "test.b", "reverse alphabetical order")

        var active = false
        var fallbackCount = 0
        var completed = false
        var activationError: String?
        AppSwitcherActivation.run(request: { false }, isActive: { active }, open: { done in
            fallbackCount += 1; active = true; done(nil)
        }, schedule: { $0() }, completion: { activationError = $0; completed = true })
        expect(completed && activationError == nil && fallbackCount == 1, "inactive caller rejection uses Launch Services rather than reporting immediate failure")
        active = false; completed = false; fallbackCount = 0
        AppSwitcherActivation.run(request: { true }, isActive: { active }, open: { _ in fallbackCount += 1 },
            schedule: { work in active = true; work() }, completion: { activationError = $0; completed = true })
        expect(completed && activationError == nil && fallbackCount == 0, "asynchronous activation waits without reopening")
        active = false; completed = false
        AppSwitcherActivation.run(request: { false }, isActive: { active }, open: { $0("Cannot open") },
            schedule: { $0() }, completion: { activationError = $0; completed = true })
        expect(completed && activationError == "Cannot open", "real Launch Services failures are reported")
        completed = false
        AppSwitcherActivation.run(request: { false }, isActive: { false }, open: { $0(nil) },
            schedule: { $0() }, completion: { activationError = $0; completed = true })
        expect(completed && activationError != nil, "successful open without activation does not falsely report success")
        active = true; completed = false; fallbackCount = 0
        var requested = false
        AppSwitcherActivation.run(reopen: true, request: { requested = true; return true }, isActive: { active },
            open: { done in fallbackCount += 1; done(nil) }, schedule: { $0() }, completion: { activationError = $0; completed = true })
        expect(completed && activationError == nil && fallbackCount == 1 && !requested,
               "an app with no window reopens through Launch Services, like a Dock click, even when already active")
        for action in [SwitcherAction.activate, .activateOrCycle, .showAll, .showAllOrCycle] {
            expect(AppSwitcherEngine.shouldReopen(action: action, hasVisibleWindow: false), "\(action) reopens an app showing no window")
            expect(!AppSwitcherEngine.shouldReopen(action: action, hasVisibleWindow: true), "\(action) leaves an app with a window to activate or cycle")
            expect(!AppSwitcherEngine.shouldReopen(action: action, hasVisibleWindow: nil), "\(action) does not reopen when windows cannot be read")
        }
        for action in [SwitcherAction.newWindow, .hide, .quit, .toggleFullScreen, .reveal] {
            expect(!AppSwitcherEngine.shouldReopen(action: action, hasVisibleWindow: false), "\(action) never reopens")
        }

        let screen = CGRect(x: -1440, y: 100, width: 1440, height: 900)
        var config = AppSwitcherConfiguration()
        let normal = AppSwitcherLayout.frame(configuration: config, available: screen, count: 4)
        expect(normal.maxX == screen.maxX - 8 && normal.maxY == screen.maxY - 8, "right start-aligned geometry on a negative-origin display")
        expect(normal.width == 56 && normal.height == 200, "native geometry matches tile and padding dimensions")
        config.margin = 13
        config.alignmentMargin = 27
        for edge in [AppSwitcherConfiguration.Edge.left, .right, .top, .bottom] {
            config.edge = edge
            for alignment in [AppSwitcherConfiguration.Alignment.start, .center, .end] {
                config.alignment = alignment
                let placed = AppSwitcherLayout.frame(configuration: config, available: screen, count: 4)
                let left = placed.minX - screen.minX, right = screen.maxX - placed.maxX
                let top = screen.maxY - placed.maxY, bottom = placed.minY - screen.minY
                let gap = config.vertical ? (edge == .left ? left : right) : (edge == .top ? top : bottom)
                let (start, end) = config.vertical ? (top, bottom) : (left, right)
                expect(gap == 13, "placement distance for \(edge) \(alignment)")
                switch alignment {
                case .start: expect(start == 27, "start distance for \(edge)")
                case .end: expect(end == 27, "end distance for \(edge)")
                case .center: expect(start == end, "centered on \(edge)")
                }
                let frame = AppSwitcherLayout.frame(configuration: config, available: screen, count: 100)
                expect((config.vertical ? frame.height : frame.width) == (config.vertical ? screen.height : screen.width) - 54, "overflow respects both end gaps")
                expect(screen.contains(frame), "overflow is constrained for \(edge) \(alignment)")
                let trigger = AppSwitcherLayout.trigger(frame: frame, screen: screen, edge: edge)
                expect(screen.intersects(trigger), "edge trigger lies on its display")
                expect(config.vertical ? trigger.width == 2 : trigger.height == 2, "reveal target is two points thick")
            }
        }
        expect(AppSwitcherPanelManager.selectedDisplayIndex(ids: ["a", "b"], preferred: "b", main: 0) == 1, "selected display wins")
        expect(AppSwitcherPanelManager.selectedDisplayIndex(ids: ["a"], preferred: "b", main: 0) == 0, "disconnected display falls back")
        expect(AppSwitcherPanelManager.selectedDisplayIndex(ids: ["a", "b"], preferred: "b", main: 0) == 1, "reconnected display restores without changing preference")
        expect(AppSwitcherPanelManager.selectedDisplayIndex(ids: [], preferred: "b", main: 0) == nil, "no displays is safe")

        var visibility = SwitcherVisibility()
        visibility.reset(mode: .persistent)
        expect(visibility.visible, "persistent starts visible")
        visibility.toggle(); expect(!visibility.visible, "toggle hides persistent")
        visibility.toggle(); expect(visibility.visible, "toggle reveals persistent")
        visibility.reset(mode: .onDemand); expect(!visibility.visible, "on-demand starts hidden")
        visibility.toggle(); visibility.dismiss(); expect(!visibility.visible, "on-demand dismisses")
        visibility.reset(mode: .autoHide)
        visibility.update(now: 0, atEdge: true, inRunway: true, busy: false, hideDelay: 0.4, showDelay: 0.15)
        visibility.update(now: 0.1, atEdge: false, inRunway: false, busy: false, hideDelay: 0.4, showDelay: 0.15)
        visibility.update(now: 0.2, atEdge: true, inRunway: true, busy: false, hideDelay: 0.4, showDelay: 0.15)
        expect(!visibility.visible, "leaving cancels an unfinished reveal")
        visibility.update(now: 0.36, atEdge: true, inRunway: true, busy: false, hideDelay: 0.4, showDelay: 0.15)
        expect(visibility.visible, "reveals after 150 ms")
        visibility.update(now: 1, atEdge: false, inRunway: false, busy: false, hideDelay: 0.4, showDelay: 0.15)
        visibility.update(now: 1.5, atEdge: false, inRunway: false, busy: true, hideDelay: 0.4, showDelay: 0.15)
        expect(visibility.visible, "context menus and pending actions cancel hiding")
        visibility.update(now: 2, atEdge: false, inRunway: false, busy: false, hideDelay: 0.4, showDelay: 0.15)
        visibility.update(now: 2.39, atEdge: false, inRunway: false, busy: false, hideDelay: 0.4, showDelay: 0.15)
        expect(visibility.visible, "waits the full hide delay")
        visibility.update(now: 2.41, atEdge: false, inRunway: false, busy: false, hideDelay: 0.4, showDelay: 0.15)
        expect(!visibility.visible, "hides after 400 ms")
        visibility.toggle(); visibility.dismiss()
        visibility.update(now: 3, atEdge: true, inRunway: true, busy: false, hideDelay: 0.4, showDelay: 0.15)
        visibility.update(now: 4, atEdge: true, inRunway: true, busy: false, hideDelay: 0.4, showDelay: 0.15)
        expect(!visibility.visible, "dismiss does not immediately retrigger under the pointer")

        visibility.reset(mode: .autoHide)
        visibility.toggle()
        visibility.update(now: 5, atEdge: false, inRunway: false, busy: false)
        expect(!visibility.visible, "default zero delay hides on the first pointer update")
        let topTrigger = AppSwitcherLayout.trigger(frame: CGRect(x: 100, y: 700, width: 200, height: 56), screen: CGRect(x: 0, y: 0, width: 1000, height: 800), edge: .top)
        expect(AppSwitcherLayout.isAtEdge(CGPoint(x: 150, y: 800), trigger: topTrigger), "topmost cursor position triggers reveal")
        expect(!AppSwitcherLayout.isAtEdge(CGPoint(x: 99, y: 800), trigger: topTrigger), "outside switcher width does not reveal")

        visibility.reset(mode: .autoHide)
        visibility.update(now: 6, atEdge: true, inRunway: true, busy: false)
        expect(visibility.visible, "default zero show delay reveals on the first pointer update")

        let suite = "AppSwitcherSelfTest.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suite) {
            defer { defaults.removePersistentDomain(forName: suite) }
            let settings = AppSettings(defaults: defaults)
            expect(!settings.appSwitcherEnabled && settings.appSwitcher == AppSwitcherConfiguration(), "safe first-run defaults")
            expect(settings.appSwitcherHotkey == nil && settings.appSwitcherPins == [SwitcherSavedApp(bundleID: "com.apple.finder", name: "Finder")] && settings.appSwitcherExclusions.isEmpty, "Finder starts pinned with no hotkey or exclusions")
            expect(settings.windowCycleEnabled && settings.dockMiddleClickNewWindowEnabled, "keyboard cycling and Dock middle-click default on")
            settings.windowCycleEnabled = false
            settings.dockMiddleClickNewWindowEnabled = false
            settings.appSwitcherPins = []
            let cleared = AppSettings(defaults: defaults)
            expect(!cleared.windowCycleEnabled && !cleared.dockMiddleClickNewWindowEnabled && cleared.appSwitcherPins.isEmpty, "saved off switches and unpinned Finder remain unchanged")
            settings.appSwitcher.mode = .autoHide
            settings.appSwitcher.alignmentMargin = 35
            settings.appSwitcher.autoHideDelay = 750
            settings.appSwitcher.autoShowDelay = 250
            settings.appSwitcher.displayID = UUID().uuidString
            settings.appSwitcherPins = pins
            settings.appSwitcherExclusions = [pins[0]]
            let key = KeyShortcut(keyCode: 20, modifiers: [.maskCommand, .maskAlternate])
            settings.appSwitcherHotkey = key
            let restored = AppSettings(defaults: defaults)
            expect(restored.appSwitcher == settings.appSwitcher && restored.appSwitcherPins == pins && restored.appSwitcherExclusions == [pins[0]], "configuration and lists persist")
            expect(restored.appSwitcherHotkey == key, "hotkey persists")
            settings.appSwitcherHotkey = nil
            expect(AppSettings(defaults: defaults).appSwitcherHotkey == nil, "cleared hotkey stays clear")
            defaults.set(Data("broken".utf8), forKey: "appSwitcherConfiguration")
            expect(AppSettings(defaults: defaults).appSwitcher == AppSwitcherConfiguration(), "corrupt configuration falls back safely")
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            defer { try? FileManager.default.removeItem(at: root) }
            let model = AppModel(settings: settings, shortcutLibrary: ShortcutLibrary(fileURL: root.appendingPathComponent("library.json"), defaults: defaults))
            settings.appSwitcherHotkey = key
            expect(model.panelHotkeyConflict(key) != nil && model.hotkeyConflict(key) != nil, "Quick Panel and custom shortcuts reserve the switcher chord")
            expect(model.hotkeyConflict(settings.shortcutPanelHotkey, includeSwitcher: false) != nil, "switcher reserves the Quick Panel chord")
            expect(model.hotkeyConflict(key, includeSwitcher: false) == nil, "switcher can retain its own chord")
            settings.appSwitcher.clickExceptions = AppSwitcherConfiguration.defaultClickExceptions
            expect(model.addSwitcherClickExceptions([SwitcherSavedApp(bundleID: "COM.OPENAI.SKY.DIVE", name: "Skydive"),
                                                     SwitcherSavedApp(bundleID: "com.apple.finder", name: "Finder")]) == nil
                   && settings.appSwitcher.clickExceptions.map(\.bundleID) == ["com.openai.sky.dive", "com.apple.finder"]
                   && settings.appSwitcher.clickExceptions[1] == ClickException(bundleID: "com.apple.finder", name: "Finder"),
                   "adding an app starts it on Use default and skips one already listed")
            expect(AppSettings(defaults: defaults).appSwitcher.clickExceptions == settings.appSwitcher.clickExceptions, "exceptions persist across a relaunch")
            expect(model.addSwitcherClickExceptions([SwitcherSavedApp(bundleID: "test.blank", name: " "),
                                                     SwitcherSavedApp(bundleID: "test.long", name: String(repeating: "x", count: 300))]) == nil
                   && settings.appSwitcher.clickExceptions.suffix(2).map(\.name) == ["test.blank", String(repeating: "x", count: 256)]
                   && settings.appSwitcher.isValid,
                   "a blank name shows the bundle id and a long one is shortened, so the configuration stays valid")
            expect(model.addSwitcherClickExceptions([SwitcherSavedApp(bundleID: String(repeating: "y", count: 600), name: "Y")]) != nil
                   && settings.appSwitcher.isValid, "an identifier too long to save is refused")
        }

        let configuration: [String: Any] = ["mode": "autoHide", "edge": "right", "alignment": "center", "displayID": "main", "iconSize": 40, "spacing": 8, "margin": 19]
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appSwitcher", "value": configuration])) != nil, "valid configuration decodes")
        let legacyData = try! JSONSerialization.data(withJSONObject: configuration)
        let migrated = try! JSONDecoder().decode(AppSwitcherConfiguration.self, from: legacyData)
        expect(migrated.margin == 19 && migrated.alignmentMargin == 19, "legacy distance applies to both axes")
        expect(!migrated.hasHoverUsage && !AppSwitcherConfiguration().hasHoverUsage, "hover usage defaults off for new and existing configurations")
        expect(migrated.backgroundMode == .material, "old switchers keep their translucent background")
        expect(migrated.middleClickAction == .quit && migrated.rightClickAction == .menu, "legacy configurations receive click defaults")
        expect(migrated.autoShowDelay == 0 && migrated.autoHideDelay == 0 && migrated.padding == 8 && migrated.mode == .autoHide && migrated.iconSize == 40 && migrated.appearance == .system && migrated.showActiveIndicator && migrated.showRunningIndicator && migrated.showPinnedSeparator && !migrated.showAppCount && migrated.cycleFullScreen && migrated.windowNames == .full, "migration preserves old configuration and defaults only added options")
        var customized = migrated
        expect(migrated.singleClickAction == .activateOrCycle && migrated.doubleClickAction == .none && migrated.alignment == .center, "missing click actions use current defaults while saved alignment survives")
        expect(migrated.windowSort == .layout && AppSwitcherConfiguration().windowSort == .layout && AppSwitcherConfiguration().doubleClickAction == .none, "new defaults use layout window order and no double-click action")
        expect(AppSwitcherConfiguration().singleClickAction == .activateOrCycle && AppSwitcherConfiguration().middleClickAction == .quit && AppSwitcherConfiguration().alignment == .start, "new switchers activate one window, quit on middle-click, and align to start")
        var missingAlignment = configuration
        missingAlignment.removeValue(forKey: "alignment")
        let missingAlignmentData = try! JSONSerialization.data(withJSONObject: missingAlignment)
        expect(try! JSONDecoder().decode(AppSwitcherConfiguration.self, from: missingAlignmentData).alignment == .start, "missing alignment defaults to start")
        let names = ["Zebra", "Window 10", "Window 2"]
        expect(WindowOrderManager.ordered(names, sort: .appOrder, title: { $0 }) == names, "app window order is preserved")
        expect(WindowOrderManager.ordered(names, sort: .name, title: { $0 }) == ["Window 2", "Window 10", "Zebra"], "window name order uses natural sorting")
        let points = [1: CGPoint(x: 100, y: 0), 2: CGPoint(x: 0, y: 100), 3: CGPoint(x: 0, y: 0), 4: CGPoint(x: 0, y: 0)]
        let layoutOrder = WindowOrderManager.layoutOrdered([1, 2, 3, 4, 5], previous: [], position: { points[$0] }, same: ==)
        expect(layoutOrder == [3, 4, 2, 1, 5], "layout order sorts x then y, keeps ties stable, and places missing geometry last")
        expect(WindowOrderManager.layoutOrdered([5, 1, 4, 3, 2], previous: layoutOrder, position: { _ in .zero }, same: ==) == layoutOrder, "layout order survives focus and geometry changes")
        expect(WindowOrderManager.layoutOrdered([6, 1, 3], previous: layoutOrder, position: { _ in .zero }, same: ==) == [3, 1, 6], "layout order removes closed windows and appends new windows")
        let chrome = "expo/exact: Write an app - Google Chrome - Arfan", cursor = "notes.md — cf4", vscode = "● app.ts — pr2 — Visual Studio Code"
        expect(WindowTitle.display(chrome, appName: "Google Chrome", names: .full) == chrome, "full window names keep the title")
        expect(WindowTitle.display(chrome, appName: "Google Chrome", names: .file) == "expo/exact: Write an app", "page names drop the browser and profile")
        expect(WindowTitle.display(chrome, appName: "Google Chrome", names: .folder) == "Arfan", "a browser's folder choice is its profile")
        expect(WindowTitle.display("Docs - Google Chrome", appName: "Google Chrome", names: .folder) == "Docs"
               && WindowTitle.display("New Tab - Google Chrome (Incognito)", appName: "Google Chrome", names: .folder) == "Incognito",
               "without a profile the page name shows; Incognito counts as one")
        expect(WindowTitle.display(cursor, appName: "Cursor", names: .file) == "notes.md" && WindowTitle.display(cursor, appName: "Cursor", names: .folder) == "cf4", "editor titles split into file and folder")
        expect(WindowTitle.display(vscode, appName: "Visual Studio Code", names: .folder) == "pr2", "an editor's app name is dropped before the folder")
        expect(WindowTitle.display("Inbox", appName: "Mail", names: .file) == "Inbox" && WindowTitle.display(" — ", appName: nil, names: .file) == " — ", "plain titles stay whole")
        let token = OtherSpaceWindowFinder.token(pid: 0x0102_0304, id: 0x0A0B) as Data
        expect(token.count == 20 && Array(token[0..<4]) == [4, 3, 2, 1] && Array(token[8..<12]) == Array("ococ".utf8) && token[12] == 0x0B,
               "other-Space window tokens carry the process, the coco marker and the element id")
        customized.windowSort = .layout; customized.cycleFullScreen = false; customized.windowNames = .file
        customized.singleClickAction = .showAllOrCycle; customized.doubleClickAction = .quit
        customized.middleClickAction = .newWindow; customized.rightClickAction = .none
        customized.padding = 19; customized.appearance = .dark; customized.material = .sidebar; customized.sort = .recent
        customized.reverseSort = true; customized.showRunningIndicator = false; customized.showActiveIndicator = false
        customized.backgroundMode = .image
        customized.hoverRAM = true; customized.hoverCPU = true; customized.hoverDisk = true; customized.hoverNetwork = true
        expect((try? JSONDecoder().decode(AppSwitcherConfiguration.self, from: JSONEncoder().encode(customized))) == customized, "new options round-trip")
        for (key, value) in [("windowSort", "bad" as Any), ("singleClickAction", "bad" as Any), ("doubleClickAction", true), ("middleClickAction", "bad" as Any), ("rightClickAction", true), ("autoShowDelay", -1 as Any), ("autoShowDelay", 5001), ("autoShowDelay", true), ("autoShowDelay", 0.5), ("autoHideDelay", -1 as Any), ("autoHideDelay", 5001), ("autoHideDelay", true), ("autoHideDelay", 0.5), ("mode", "bad" as Any), ("iconSize", 500), ("iconSize", true), ("iconSize", 40.5), ("spacing", -1), ("alignmentMargin", -1), ("alignmentMargin", 65), ("padding", -1), ("padding", 65), ("padding", true), ("displayID", "bad"), ("appearance", "bad"), ("material", "bad"), ("sort", "bad"), ("showRunningIndicator", 1), ("cycleFullScreen", 1), ("windowNames", "bad")] {
            var invalid = configuration; invalid[key] = value
            expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appSwitcher", "value": invalid])) == nil, "rejects invalid \(key)")
        }
        expect((try? BridgeRequest.decode(type: "appSwitcher.windows", payload: ["bundleID": "test.a", "pid": 42, "token": UUID().uuidString])) != nil, "window selection accepts an opaque token")
        expect((try? BridgeRequest.decode(type: "appSwitcher.windows", payload: ["bundleID": "test.a", "pid": 42, "token": "bad"])) == nil, "window selection rejects malformed tokens")
        for pid: Any in [true, -1, 0, 2.5, Double(Int32.max) + 1, "10"] {
            expect((try? BridgeRequest.decode(type: "appSwitcher.windows", payload: ["bundleID": "test.a", "pid": pid])) == nil, "window requests reject malformed process identity")
            expect((try? BridgeRequest.decode(type: "appSwitcher.action", payload: ["bundleID": "test.a", "pid": pid, "action": "quit", "hidePrevious": false])) == nil, "rejects malformed process identity")
        }
        expect((try? BridgeRequest.decode(type: "appSwitcher.action", payload: ["bundleID": "test.a", "action": "forceQuit", "hidePrevious": false])) != nil, "force quit crosses the bridge")
        expect(AppSwitcherConfiguration.ClickAction(rawValue: "forceQuit") == nil, "force quit is only in the menu, never a click action")
        expect(ApplicationTool.quit(pid: Int32.max, force: true) == "That app is no longer running.", "force quit needs a running app")
        expect((try? BridgeRequest.decode(type: "appSwitcher.choose", payload: ["excluding": 1])) == nil, "app picker rejects a numeric boolean")

        // Per-app click exceptions: saved with the configuration, nil is "Use default".
        expect(migrated.clickExceptions == AppSwitcherConfiguration.defaultClickExceptions
               && migrated.clickExceptions.map(\.bundleID) == ["com.openai.sky.dive"]
               && migrated.clickExceptions[0].singleClickAction == nil && migrated.clickExceptions[0].rightClickAction == nil,
               "settings saved before exceptions gain only Skydive, with every click on Use default")
        var excepted = migrated
        excepted.clickExceptions = [ClickException(bundleID: "com.openai.sky.dive", name: "Skydive", singleClickAction: .newWindow, middleClickAction: ClickException.ClickAction.none)]
        let exceptedData = try! JSONEncoder().encode(excepted)
        let exceptedJSON = try! JSONSerialization.jsonObject(with: exceptedData) as! [String: Any]
        let savedException = (exceptedJSON["clickExceptions"] as? [[String: Any]])?.first ?? [:]
        expect(savedException["doubleClickAction"] == nil && savedException["middleClickAction"] as? String == "none",
               "Use default is left out when saved, while Do nothing is saved")
        expect((try? JSONDecoder().decode(AppSwitcherConfiguration.self, from: exceptedData)) == excepted, "exceptions round-trip")
        var emptied = excepted; emptied.clickExceptions = []
        expect((try? JSONDecoder().decode(AppSwitcherConfiguration.self, from: JSONEncoder().encode(emptied)))?.clickExceptions == [],
               "removing every exception, Skydive included, stays removed after a relaunch")
        var withNull = configuration
        withNull["clickExceptions"] = [["bundleID": "com.apple.finder", "name": "Finder", "singleClickAction": NSNull(), "rightClickAction": "reveal"]]
        if case .settingsSet(_, .switcher(let decoded))? = try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appSwitcher", "value": withNull]) {
            expect(decoded.clickExceptions.first?.singleClickAction == nil && decoded.clickExceptions.first?.rightClickAction == .reveal,
                   "the settings page's null decodes as Use default")
        } else { expect(false, "an exception from the settings page decodes") }
        for bad: Any in [[["bundleID": "", "name": "Empty"]],
                         [["bundleID": "test.a", "name": "A"], ["bundleID": "TEST.A", "name": "A again"]],
                         [["bundleID": "test.a", "name": "A", "singleClickAction": "forceQuit"]],
                         [["name": "No id"]]] {
            var invalid = configuration; invalid["clickExceptions"] = bad
            expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appSwitcher", "value": invalid])) == nil,
                   "rejects an empty, repeated or unknown click exception")
        }
        if case .appSwitcherAddClickException(let app)? = try? BridgeRequest.decode(type: "appSwitcher.addClickException", payload: ["bundleID": "test.a", "name": "A"]) {
            expect(app == SwitcherSavedApp(bundleID: "test.a", name: "A"), "adding a running app crosses the bridge by id")
        } else { expect(false, "adding a running app decodes") }
        if case .appSwitcherAddClickException(let app)? = try? BridgeRequest.decode(type: "appSwitcher.addClickException", payload: [String: Any]()) {
            expect(app == nil, "adding without an app asks for the file panel")
        } else { expect(false, "adding from the file panel decodes") }
        expect((try? BridgeRequest.decode(type: "appSwitcher.addClickException", payload: ["bundleID": 4])) == nil, "adding rejects a numeric id")
        return failures
    }
}
#endif
