#if SELFTEST
import AppKit
import WebKit

/// Loads the real bundled-page sources offscreen. The bridge is a test double:
/// clicks are recorded, and never activate, launch, or quit any user application.
@MainActor
enum AppSwitcherWebSelfTest {
    static func run() -> [String] {
        _ = NSApplication.shared
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("App Switcher web: " + message) }
        }
        let handler = SwitcherTestBridge()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addScriptMessageHandler(handler, contentWorld: .page, name: "menu3")
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 72, height: 96), configuration: configuration)
        let root = WebSelfTest.webRoot
        view.loadFileURL(root.appendingPathComponent("switcher.html"), allowingReadAccessTo: root)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: "menu3", contentWorld: .page); view.stopLoading() }
        func wait(_ condition: () -> Bool) { WebSelfTest.wait(condition) }
        func evaluate(_ script: String) -> Any? {
            WebSelfTest.evaluate(script, in: view) { failures.append("App Switcher web: " + $0) }
        }
        wait { handler.ready }
        guard handler.ready else { return ["App Switcher web: the offscreen page did not request its initial state"] }
        var rendered = false
        wait {
            rendered = evaluate("document.querySelectorAll('.switcher-tile').length") as? Int == 2
            return rendered
        }
        expect(rendered, "renders both test apps")
        wait { !handler.dropTargets.isEmpty }
        expect(handler.dropTargets.count == 1 && handler.dropTargets.first?["bundleID"] as? String == "test.first",
               "only visible installed icons are reported as drop targets")
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.fileDrag',payload:{active:true,bundleID:'test.first'}}); true")
        expect(evaluate("document.querySelector('.file-drop-target')?.dataset.bundleId") as? String == "test.first", "native file drag highlights the target icon")
        expect(evaluate("getComputedStyle(document.querySelector('.file-drop-target')).outlineStyle") as? String == "solid", "file-drop target has a visible outline")
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.fileDrag',payload:{active:false,bundleID:null}}); true")
        expect(evaluate("document.querySelector('.file-drop-target') === null") as? Bool == true, "drag exit removes the highlight")
        let oldDropReports = handler.dropReports
        _ = evaluate("document.getElementById('switcher-apps').scrollTop=20; true")
        wait { handler.dropReports > oldDropReports }
        expect((handler.dropTargets.first?["rect"] as? [String: Any])?["y"] as? Int == 0,
               "scrolled drop rectangles are clipped to the visible viewport")
        let scrolledDropReports = handler.dropReports
        _ = evaluate("document.getElementById('switcher-apps').scrollTop=0; true")
        wait { handler.dropReports > scrolledDropReports && (handler.dropTargets.first?["rect"] as? [String: Any])?["y"] as? Int == 8 }
        // Hover arrives from the native pointer tracker: DOM hover events need a key window.
        let overFirstTile = "(() => { const r = document.querySelector('button').getBoundingClientRect(); return {x: r.x + r.width / 2, y: r.y + r.height / 2}; })()"
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.pointer',payload:{...\(overFirstTile),entered:true}}); true")
        wait { handler.hoverRequests.last?["bundleID"] as? String == "test.first" }
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.pointer',payload:\(overFirstTile)}); true")
        _ = evaluate("window.menu3.request('state.get').then(() => { window.hoverSettled = true; }); true")
        wait { evaluate("window.hoverSettled === true") as? Bool == true }
        expect(handler.hoverRequests.count == 1, "moving within one tile does not ask for its label again")
        expect((handler.hoverRequests.last?["rect"] as? [String: Any])?["width"] as? Int == 40, "hover sends tile bounds for native label placement")
        expect(evaluate("!document.querySelector('button').hasAttribute('title')") as? Bool == true, "native app labels replace delayed browser tooltips")
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.pointer',payload:{x:2,y:2}}); true")
        wait { handler.hoverRequests.last?.isEmpty == true }
        expect(handler.hoverRequests.last?.isEmpty == true, "moving onto blank space hides the label")
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.pointer',payload:\(overFirstTile)}); true")
        wait { handler.hoverRequests.count == 3 }
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.pointer',payload:{}}); true")
        wait { handler.hoverRequests.count == 4 }
        expect(handler.hoverRequests.count == 4 && handler.hoverRequests.last?.isEmpty == true, "the pointer leaving the switcher hides the label")
        let hoverCount = handler.hoverRequests.count
        _ = evaluate("document.getElementById('switcher-apps').dispatchEvent(new MouseEvent('click', {bubbles:true})); true")
        // A later request answers after any menu request the click could have sent.
        _ = evaluate("window.menu3.request('state.get').then(() => { window.leftClickSettled = true; }); true")
        wait { evaluate("window.leftClickSettled === true") as? Bool == true }
        expect(handler.backgroundMenus == 0 && handler.actions.isEmpty, "a left click on blank space does nothing")
        _ = evaluate("document.getElementById('switcher-apps').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true,cancelable:true})); true")
        wait { handler.backgroundMenus == 1 }
        expect(handler.backgroundMenus == 1, "a right-click on blank space opens the settings menu")
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.contextMenu',payload:{x:2,y:2}}); true")
        wait { handler.backgroundMenus == 2 }
        expect(handler.backgroundMenus == 2, "a native right-click on blank space opens the settings menu")
        expect(handler.hoverRequests.count == hoverCount, "hiding a label that is not showing sends nothing")
        expect(evaluate("document.querySelector('[aria-pressed=true]').dataset.bundleId") as? String == "test.first", "active app is highlighted")
        expect(evaluate("document.querySelector('[aria-pressed=true] .switcher-running')?.getBoundingClientRect().width > 0") as? Bool == true, "the active running tile keeps its running dot")
        expect(evaluate("document.querySelectorAll('.missing').length") as? Int == 1, "missing pins remain actionable")
        expect(evaluate("document.getElementById('switcher-apps').scrollHeight > document.getElementById('switcher-apps').clientHeight") as? Bool == true, "vertical strip scrolls at constrained height")
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.opened',payload:{}}); document.activeElement.dataset.bundleId")
        expect(evaluate("document.activeElement.dataset.bundleId") as? String == "test.first", "opening focuses the first tile")
        _ = evaluate("document.querySelector('button').dispatchEvent(new MouseEvent('click', {bubbles:true, shiftKey:true, altKey:true})); true")
        wait { handler.actions.count == 1 }
        expect(handler.actions.first?["action"] as? String == "activate" && handler.actions.first?["hidePrevious"] as? Bool == true, "modifier click sends activation and hide-previous")
        expect(handler.actions.first?["pid"] as? Int == 123, "actions carry process identity")
        _ = evaluate("document.querySelector('button').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true, cancelable:true})); true")
        wait { handler.actions.count == 2 }
        expect(handler.actions.last?["action"] as? String == "pin", "native context menu selection returns through the bridge")
        expect(handler.menuItems.first?["title"] as? String == "Test window", "app windows precede menu actions")
        expect(handler.menuItems.first(where: { $0["id"] as? String == "quit" })?["disabled"] as? Bool == true, "protected app quit is disabled")
        let quitIndex = handler.menuItems.firstIndex(where: { $0["id"] as? String == "quit" })
        expect(handler.menuItems.firstIndex(where: { $0["id"] as? String == "forceQuit" }) == quitIndex.map { $0 + 1 }, "Force Quit sits right after Quit")
        expect(handler.menuItems.first(where: { $0["id"] as? String == "forceQuit" })?["disabled"] as? Bool == true, "protected app force quit is disabled")
        _ = evaluate("window.menu3.dispatch({event:'appSwitcher.contextMenu', payload:{x:30,y:30}}); true")
        wait { handler.actions.count == 3 }
        expect(handler.actions.count == 3, "native secondary-click route resolves the tile under the pointer")
        _ = evaluate("window.menu3.request('state.get').then(s => { s.appSwitcher.configuration.showActiveIndicator=false; s.appSwitcher.configuration.showAppCount=true; s.appSwitcher.items[0].pinned=true; s.appSwitcher.items[1].pinned=false; window.menu3.dispatch({event:'state',payload:s}); }); true")
        wait { evaluate("document.querySelector('.switcher-count')?.textContent") as? String == "2" }
        expect(evaluate("document.querySelectorAll('.switcher-running').length") as? Int == 1, "running dot stays when active indicator is disabled")
        expect(evaluate("document.querySelectorAll('.switcher-separator').length") as? Int == 1, "pinned boundary has a default separator")
        expect(evaluate("document.querySelector('.switcher-count')?.textContent") as? String == "2", "optional count includes all displayed apps")
        _ = evaluate("document.querySelector('button').focus(); document.querySelector('button').dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowDown',bubbles:true})); true")
        expect(evaluate("document.activeElement.dataset.bundleId") as? String == "test.missing", "keyboard navigation skips separator and count")
        expect(handler.menuItems.first(where: { $0["id"] as? String == "quit" })?["symbol"] as? String == "power", "Quit carries a native icon")
        _ = evaluate("window.menu3.request('state.get').then(s => { s.appSwitcher.configuration.showRunningIndicator=false; s.appSwitcher.configuration.showActiveIndicator=false; s.appSwitcher.configuration.appearance='light'; window.menu3.dispatch({event:'state',payload:s}); }); true")
        wait { evaluate("document.getElementById('switcher-apps').classList.contains('hide-active-indicator')") as? Bool == true }
        expect(evaluate("document.querySelectorAll('.switcher-running').length") as? Int == 0, "running indicator can be hidden")
        expect(evaluate("document.documentElement.dataset.appearance") as? String == "light", "switcher appearance is independent")
        _ = evaluate("document.querySelector('button').dispatchEvent(new MouseEvent('auxclick', {button:1,bubbles:true})); true")
        wait { handler.actions.last?["action"] as? String == "quit" }
        expect(handler.actions.last?["action"] as? String == "quit", "middle click defaults to quit")
        _ = evaluate("window.menu3.request('state.get').then(s => { s.appSwitcher.configuration.rightClickAction='hide'; s.appSwitcher.configuration.middleClickAction='none'; window.menu3.dispatch({event:'state',payload:s}); }); true")
        _ = evaluate("document.querySelector('button').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true})); true")
        wait { handler.actions.last?["action"] as? String == "hide" }
        expect(handler.actions.last?["action"] as? String == "hide", "right click uses configured action")
        let clickCount = handler.actions.count
        _ = evaluate("document.querySelector('button').dispatchEvent(new MouseEvent('auxclick', {button:1,bubbles:true})); true")
        expect(handler.actions.count == clickCount, "middle click can do nothing")
        _ = evaluate("window.menu3.request('state.get').then(s => { s.appSwitcher.configuration.singleClickAction='activateOrCycle'; s.appSwitcher.configuration.doubleClickAction='newWindow'; window.menu3.dispatch({event:'state',payload:s}); }); true")
        let beforeSingle = handler.actions.count
        _ = evaluate("document.querySelector('button').dispatchEvent(new MouseEvent('click', {detail:1,bubbles:true})); true")
        expect(handler.actions.count == beforeSingle, "single click waits for the double-click interval")
        wait { handler.actions.count > beforeSingle }
        expect(handler.actions.last?["action"] as? String == "activateOrCycle", "single click uses the configured cycle action")
        let beforeDouble = handler.actions.count
        _ = evaluate("document.querySelector('button').dispatchEvent(new MouseEvent('click', {detail:1,bubbles:true})); document.querySelector('button').dispatchEvent(new MouseEvent('click', {detail:2,bubbles:true})); true")
        wait { handler.actions.count > beforeDouble }
        expect(handler.actions.count == beforeDouble + 1 && handler.actions.last?["action"] as? String == "newWindow", "double click sends only the double-click action")
        _ = evaluate("window.switcherClickSettled=false; setTimeout(() => window.switcherClickSettled=true, 650); true")
        wait { evaluate("window.switcherClickSettled") as? Bool == true }
        expect(handler.actions.count == beforeDouble + 1, "double click cancels the pending single-click action")
        // Click exceptions: the second tile's app has its own clicks; the first follows the global ones.
        // Each state sent here starts from the native snapshot, so the global clicks are set again.
        let tileIDs = evaluate("JSON.stringify([...document.querySelectorAll('.switcher-tile')].map(t => t.dataset.bundleId))") as? String ?? "[]"
        let ids = (try? JSONDecoder().decode([String].self, from: Data(tileIDs.utf8))) ?? []
        expect(ids.count >= 2, "two tiles to compare click exceptions")
        if ids.count >= 2 {
            _ = evaluate("window.menu3.request('state.get').then(s => { Object.assign(s.appSwitcher.configuration, {singleClickAction:'activateOrCycle', doubleClickAction:'newWindow', middleClickAction:'none', rightClickAction:'hide'}); s.appSwitcher.configuration.clickExceptions=[{bundleID:'\(ids[1].uppercased())', name:'Other', rightClickAction:'quit', doubleClickAction:'none', middleClickAction:null}]; window.menu3.dispatch({event:'state',payload:s}); }); true")
            let tiles = "document.querySelectorAll('.switcher-tile')"
            let beforeRight = handler.actions.count
            _ = evaluate("\(tiles)[1].dispatchEvent(new MouseEvent('contextmenu', {bubbles:true})); true")
            wait { handler.actions.count > beforeRight }
            expect(handler.actions.last?["action"] as? String == "quit" && handler.actions.last?["bundleID"] as? String == ids[1],
                   "an app's own right click wins, matched by bundle id")
            _ = evaluate("\(tiles)[0].dispatchEvent(new MouseEvent('contextmenu', {bubbles:true})); true")
            wait { handler.actions.count > beforeRight + 1 }
            expect(handler.actions.last?["action"] as? String == "hide", "an app with no exception uses the global right click")
            let beforeMiddle = handler.actions.count
            _ = evaluate("\(tiles)[1].dispatchEvent(new MouseEvent('auxclick', {button:1,bubbles:true})); true")
            expect(handler.actions.count == beforeMiddle, "Use default follows the global middle click (Do nothing)")
            // The first app waits for a double click; the second has none and runs at once, cancelling the first.
            let beforeMixed = handler.actions.count
            _ = evaluate("\(tiles)[0].dispatchEvent(new MouseEvent('click', {detail:1,bubbles:true})); \(tiles)[1].dispatchEvent(new MouseEvent('click', {detail:1,bubbles:true})); true")
            wait { handler.actions.count > beforeMixed }
            _ = evaluate("window.switcherClickSettled=false; setTimeout(() => window.switcherClickSettled=true, 650); true")
            wait { evaluate("window.switcherClickSettled") as? Bool == true }
            expect(handler.actions.count == beforeMixed + 1 && handler.actions.last?["bundleID"] as? String == ids[1],
                   "a click on another app cancels the first app's pending single click")
            _ = evaluate("window.menu3.request('state.get').then(s => { s.appSwitcher.configuration.clickExceptions=[]; window.menu3.dispatch({event:'state',payload:s}); }); true")
        }
        let suite = "SwitcherControlsTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(settings: AppSettings(defaults: defaults),
                             shortcutLibrary: ShortcutLibrary(fileURL: folder.appendingPathComponent("library.json"), defaults: defaults))
        handler.settingsState = try! JSONSerialization.jsonObject(with: StateSnapshot.encoder().encode(StateSnapshot(model: model))) as? [String: Any]
        view.frame = CGRect(x: 0, y: 0, width: 1000, height: 900)
        view.loadFileURL(root.appendingPathComponent("main.html"), allowingReadAccessTo: root)
        wait { evaluate("document.querySelectorAll('#sidebar-settings button').length") as? Int ?? 0 > 0 }
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'corners'}}); window.cornerMenuOptions = Array.from(document.querySelector('#page-corners select').children).map(n => n.tagName + ':' + n.textContent).join('|'); true")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'trackpad'}}); true")
        expect(evaluate("Array.from(document.querySelectorAll('#page-trackpad select')).every(s => Array.from(s.children).map(n => n.tagName + ':' + n.textContent).join('|') === window.cornerMenuOptions)") as? Bool == true,
               "gesture action menus match the corner action menu")
        // Function keys, in real WebKit: tabs outlive a snapshot, and every key has the shared picker.
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'keyboard'}}); document.getElementById('keyboard-tab-functionKeys').click(); true")
        expect(evaluate("document.querySelectorAll('#keyboard-panel-functionKeys select').length") as? Int == 12, "the Function keys tab has a picker for each key")
        expect(evaluate("Array.from(document.querySelector('select[aria-label=\"F5 action\"]').children).map(n => n.tagName + ':' + n.textContent).join('|') === window.cornerMenuOptions") as? Bool == true, "a function key offers what a corner offers, with no None")
        expect(evaluate("Array.from({length:12}, (_, i) => document.querySelector(`#keyboard-panel-functionKeys [role=switch][aria-label='Enable F${i+1}']`)).every(Boolean)") as? Bool == true, "each function key has a switch")
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.getElementById('keyboard-panel-functionKeys').hidden") as? Bool == false }
        expect(evaluate("document.getElementById('keyboard-panel-functionKeys').hidden") as? Bool == false, "a snapshot keeps the Keyboard tab")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'launcher'}}); true")
        expect(evaluate("[...document.querySelectorAll('#page-launcher [role=tab]')].map(t => t.textContent).join('|')") as? String == "General|Appearance|Apps", "the App Launcher has its tabs")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'trackpad'}}); true")
        expect(evaluate("[...document.querySelectorAll('#page-trackpad [role=tab]')].map(t => t.textContent).join('|')") as? String == "Swipes|Pinch|Edge swipes|Options", "the Trackpad has its tabs")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'trackpad'}}); true")
        for route in ["home", "mouse", "keyboard", "trackpad", "corners", "dock", "finder", "screenshots", "clipboard", "extras", "menuBarItems", "appPalette", "appSwitcher", "launcher", "quickPanel", "statistics", "transfer", "about"] {
            _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'\(route)'}}); true")
            expect(evaluate("!!document.querySelector('#page-\(route):not([hidden]) > *')") as? Bool == true,
                   "Settings page \(route) renders visible content")
        }
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'appPalette'}}); document.querySelector('#page-appPalette .page-link').click(); true")
        wait { evaluate("document.getElementById('page-transfer').hidden") as? Bool == false }
        expect(evaluate("document.getElementById('page-transfer').hidden") as? Bool == false, "App Palette's link opens Import & Export")
        expect(evaluate("[...document.querySelectorAll('#page-transfer [role=switch][aria-checked=true]')].length") as? Int == 1,
               "App Palette's link ticks only one part for export")
        expect(evaluate("[...document.querySelectorAll('#page-transfer .row')].find(r => r.querySelector('[role=switch][aria-checked=true]'))?.querySelector('strong')?.textContent") as? String == "App Palette",
               "the part App Palette's link ticks is App Palette")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'screenshots'}}); true")
        expect(evaluate("[...document.querySelectorAll('#page-screenshots [aria-label=\"Card position\"] button')].map(b => b.textContent).join('|')") as? String == "Left|Right",
               "the Screenshots Page offers Left and Right for the card")
        expect(evaluate("document.querySelector('#page-screenshots .screenshot-name')?.value") as? String == ScreenshotOptions.defaultFileName,
               "the Screenshots Page shows the file name pattern")
        expect((evaluate("document.getElementById('page-screenshots').textContent") as? String)?.contains("Next shot: ArfanMenu3-Screenshot-") == true,
               "the Screenshots Page shows the next file name")
        _ = evaluate("[...document.querySelectorAll('#page-screenshots [aria-label=\"Card position\"] button')].find(b => b.textContent === 'Left').click(); true")
        wait { handler.settingsRequests.last?["key"] as? String == "screenshotOptions" }
        let sentOptions = handler.settingsRequests.last?["value"] as? [String: Any]
        expect(sentOptions?["cardSide"] as? String == "left" && sentOptions?["format"] as? String == "png",
               "the card's Left sends every screenshot option, with the side changed")
        let requestsBeforeSound = handler.settingsRequests.count
        _ = evaluate("[...document.querySelectorAll('#page-screenshots .row')].find(r => r.querySelector('strong')?.textContent === 'Shot')?.querySelector('[role=switch]')?.click(); true")
        wait { handler.settingsRequests.count > requestsBeforeSound }
        expect((handler.settingsRequests.last?["value"] as? [String: Any])?["playSound"] as? Bool == false,
               "the Sounds card's Shot switch turns the chime off")
        let requestsBeforeDiscard = handler.settingsRequests.count
        _ = evaluate("[...document.querySelectorAll('#page-screenshots .row')].find(r => r.querySelector('strong')?.textContent === 'Discard')?.querySelector('[role=switch]')?.click(); true")
        wait { handler.settingsRequests.count > requestsBeforeDiscard }
        expect((handler.settingsRequests.last?["value"] as? [String: Any])?["playDiscardSound"] as? Bool == false,
               "the Sounds card's Discard switch turns the discard sound off")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'finder'}}); document.querySelector('#page-finder .switch').click(); true")
        wait { handler.settingsRequests.last?["key"] as? String == "finderAutoFitColumnsEnabled" }
        expect(handler.settingsRequests.last?["value"] as? Bool == true, "Finder toggle requests the enabled setting")
        _ = evaluate("window.menu3.request('state.get').then(s => { s.settings.finderAutoFitColumnsEnabled=true; s.permissions.accessibilityGranted=false; s.diagnostics.finderColumns='Automatic column sizing requires macOS 26.1 or later.'; window.menu3.dispatch({event:'state',payload:s}); }); true")
        wait { evaluate("document.querySelector('#page-finder .switch').getAttribute('aria-checked')") as? String == "true" }
        expect(evaluate("document.querySelector('#page-finder').textContent.includes('Automatic column sizing requires macOS 26.1 or later.')") as? Bool == true,
               "Finder page renders native diagnostics")
        expect(evaluate("!document.querySelector('#page-finder').textContent.includes('Accessibility access is off')") as? Bool == true,
               "native Finder fitting does not require Accessibility")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'extras'}}); true")
        expect(evaluate("document.querySelector('#page-extras .keep-awake-status').textContent") as? String == "Automatic sleep allowed", "Keep Awake starts with an idle status")
        expect(evaluate("document.querySelector('select[aria-label=\"Keep awake icon color\"]').value") as? String == "amber", "Keep Awake color picker defaults to amber")
        expect(evaluate("document.querySelector('select[aria-label=\"Keep awake icon color\"]').options.length") as? Int == 5, "Keep Awake offers five icon colors")
        _ = evaluate("window.menu3.request('state.get').then(s => { s.settings.keepAwakeEnabled=true; s.keepAwake={isRunning:true,elapsedSeconds:3661}; window.menu3.dispatch({event:'state',payload:s}); }); true")
        wait { evaluate("document.querySelector('#page-extras .keep-awake-status').textContent") as? String == "Awake for 01:01:01" }
        expect(evaluate("document.querySelector('#page-extras .keep-awake-status').textContent") as? String == "Awake for 01:01:01", "Keep Awake formats native elapsed hours, minutes, seconds")
        _ = evaluate("window.awakeStatusNode=document.querySelector('#page-extras .keep-awake-status'); true")
        wait { evaluate("window.awakeStatusNode.textContent !== 'Awake for 01:01:01'") as? Bool == true }
        expect(evaluate("window.awakeStatusNode === document.querySelector('#page-extras .keep-awake-status') && window.awakeStatusNode.textContent !== 'Awake for 01:01:01'") as? Bool == true, "count-up ticks without replacing controls")
        _ = evaluate("window.menu3.request('state.get').then(s => { s.keepAwake={isRunning:false,elapsedSeconds:0,diagnostic:'Test assertion failure'}; window.menu3.dispatch({event:'state',payload:s}); }); true")
        wait { evaluate("document.querySelector('#page-extras .keep-awake-status').textContent") as? String == "Test assertion failure" }
        expect(evaluate("document.querySelector('#page-extras .keep-awake-status').textContent") as? String == "Test assertion failure", "Keep Awake exposes assertion errors instead of a running counter")
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelector('#page-extras .keep-awake-status').textContent") as? String == "Automatic sleep allowed" }
        expect(evaluate("document.querySelector('#page-extras .keep-awake-status').textContent") as? String == "Automatic sleep allowed", "stopping clears the displayed count")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'quickPanel'}}); true")
        expect(evaluate("document.querySelector('#page-quickPanel').textContent.includes('Open Quick Panel')") as? Bool == true,
               "Quick Panel has its launch control")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'launcher'}}); true")
        expect(evaluate("document.querySelector('#page-launcher').textContent.includes('Open App Launcher') && document.querySelector('#page-launcher').textContent.includes('⌥Space')") as? Bool == true,
               "the App Launcher page has its launch control and default hotkey")
        expect(evaluate("(() => { const list = document.querySelector('#page-launcher .sortable'); const img = list.appendChild(document.createElement('img')); const style = getComputedStyle(img); const ok = style.webkitUserDrag === 'none' && getComputedStyle(list).webkitUserSelect === 'none'; img.remove(); return ok; })()") as? Bool == true,
               "icons and text in a reorderable list cannot start WebKit's own drag")
        expect(evaluate("Array.from(document.querySelectorAll('#page-launcher button')).some(b => b.textContent === 'Sort by name')") as? Bool == true,
               "the App Launcher's pinned apps can be sorted by name")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'appSwitcher'}}); true")
        _ = evaluate("window.menu3.activate('shortcuts'); window.menu3.dispatch({event:'navigate',payload:{route:'settings'}}); true")
        expect(evaluate("window.menu3.section === 'settings' && !document.getElementById('page-appSwitcher').hidden && document.getElementById('page-home').hidden") as? Bool == true,
               "reopening Settings returns to the Page it was left on, not Home")
        expect(evaluate("document.querySelectorAll('#page-appSwitcher .number-stepper').length") as? Int == 9, "Settings renders nine consistent numeric steppers")
        for (edge, alignment, other) in [("top", "start", "left"), ("right", "end", "bottom")] {
            _ = evaluate("window.menu3.request('state.get').then(s => { Object.assign(s.appSwitcher.configuration, {edge:'\(edge)', alignment:'\(alignment)', margin:13, alignmentMargin:27}); window.menu3.dispatch({event:'state',payload:s}); }); true")
            let check = "document.querySelector('input[aria-label=\"Distance from \(edge) edge\"]')?.value === '13' && document.querySelector('input[aria-label=\"Distance from \(other) edge\"]')?.value === '27'"
            wait { evaluate(check) as? Bool == true }
            expect(evaluate(check) as? Bool == true, "distance controls follow \(edge) and \(alignment)")
        }
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelector('input[aria-label=\"Distance from right edge\"]')?.value") as? String == "8" }
        expect(evaluate("getComputedStyle(document.querySelector('.number-stepper')).height") as? String == "30px", "stepper height is fixed")
        expect(evaluate("getComputedStyle(document.querySelector('#page-appSwitcher .switch'),'::after').width") as? String == "22px", "switch thumb includes its border in its 22-point width")
        expect(evaluate("document.querySelectorAll('#page-appSwitcher [role=tab]').length") as? Int == 5, "App Switcher settings has five tabs")
        expect(evaluate("(() => { const p = document.getElementById('switcher-panel-center'); return p.querySelector('[role=switch]').getAttribute('aria-checked') === 'true' && p.querySelector('select[aria-label=\"Hold key\"]').value === 'option'; })()") as? Bool == true,
               "the Center switcher tab starts on, holding Option")
        expect(evaluate("(() => { const p = document.getElementById('switcher-panel-center'); return p.querySelector('select[aria-label=\"Key 1\"]').value === '13' && p.querySelector('select[aria-label=\"Action for W\"]').value === 'quit' && p.querySelector('select[aria-label=\"Action for H\"]').value === 'hide'; })()") as? Bool == true,
               "Keys while it's open starts with W to quit and H to hide")
        _ = evaluate("document.querySelector('#switcher-panel-center [role=switch]').click(); true")
        wait { (handler.settingsRequests.last?["value"] as? [String: Any])?["centerEnabled"] as? Bool == false }
        let centerValue = handler.settingsRequests.last?["value"] as? [String: Any]
        expect(centerValue?["centerEnabled"] as? Bool == false && centerValue?["edge"] != nil && (centerValue?["centerKeyActions"] as? [Any])?.count == 2,
               "turning off the center switcher keeps the other switcher settings")
        expect(evaluate("document.querySelector('#page-appSwitcher [role=tabpanel]:not([hidden])').id") as? String == "switcher-panel-general", "General is the initial tab")
        // Diagnostics are native snapshot state. In particular, diagnostic-only
        // changes must bypass App Switcher's running-app-only render shortcut.
        let originalState = handler.settingsState
        let secureWarning = SecureInput.diagnostic(enabled: true, holder: "loginwindow")!
        var diagnosticState = handler.settingsState!
        var switcher = diagnosticState["appSwitcher"] as! [String: Any]
        var centerConfiguration = switcher["configuration"] as! [String: Any]
        centerConfiguration["centerEnabled"] = true
        switcher["configuration"] = centerConfiguration
        diagnosticState["appSwitcher"] = switcher
        diagnosticState["permissions"] = ["accessibilityGranted": false]
        var diagnostics = diagnosticState["diagnostics"] as! [String: Any]
        diagnostics["secureInput"] = secureWarning
        diagnostics["centerSwitcher"] = "Accessibility permission is required for the center switcher."
        diagnosticState["diagnostics"] = diagnostics
        handler.settingsState = diagnosticState
        _ = evaluate("document.getElementById('switcher-tab-center').click(); window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelectorAll('#switcher-panel-center .note.warn').length") as? Int == 2 }
        expect(evaluate("document.querySelectorAll('#switcher-panel-center .note.warn').length") as? Int == 2,
               "Center switcher shows Secure Input and one Accessibility diagnostic without a duplicate permission note")
        expect(evaluate("document.getElementById('switcher-panel-center').textContent.includes('loginwindow') && document.getElementById('switcher-panel-center').textContent.includes('⌃⌘Q')") as? Bool == true,
               "Center switcher names Secure Input's holder and screen-lock recovery")
        diagnostics["centerSwitcher"] = "macOS refused the center switcher's keyboard listener. Try restarting the app."
        diagnosticState["diagnostics"] = diagnostics
        diagnosticState["permissions"] = ["accessibilityGranted": true]
        handler.settingsState = diagnosticState
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.getElementById('switcher-panel-center').textContent.includes('macOS refused')") as? Bool == true }
        expect(evaluate("document.getElementById('switcher-panel-center').textContent.includes('macOS refused')") as? Bool == true,
               "listener failure remains visible when Accessibility is granted")
        for (name, appearance, width) in [("light", NSAppearance.Name.aqua, 820), ("dark", .darkAqua, 1000)] {
            view.appearance = NSAppearance(named: appearance)
            view.frame = CGRect(x: 0, y: 0, width: width, height: 900)
            _ = evaluate("document.getElementById('switcher-panel-center').scrollIntoView({block:'end'}); true")
            expect(evaluate("document.getElementById('switcher-panel-center').scrollWidth <= document.getElementById('switcher-panel-center').clientWidth") as? Bool == true,
                   "Center switcher diagnostic text wraps at \(width) points")
            WebSelfTest.savePicture(of: view, as: "center-diagnostics-\(name)")
        }
        diagnostics["secureInput"] = NSNull()
        diagnosticState["diagnostics"] = diagnostics
        handler.settingsState = diagnosticState
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelectorAll('#switcher-panel-center .note.warn').length") as? Int == 1 }
        expect(evaluate("document.querySelectorAll('#switcher-panel-center .note.warn').length") as? Int == 1,
               "clearing only Secure Input immediately removes its warning")
        diagnostics["centerSwitcher"] = NSNull()
        diagnosticState["diagnostics"] = diagnostics
        handler.settingsState = diagnosticState
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelectorAll('#switcher-panel-center .note.warn').length") as? Int == 0 }
        expect(evaluate("document.querySelectorAll('#switcher-panel-center .note.warn').length") as? Int == 0,
               "clearing only the listener diagnostic removes its warning without changing tabs")
        diagnostics["secureInput"] = secureWarning
        diagnosticState["diagnostics"] = diagnostics
        handler.settingsState = diagnosticState
        _ = evaluate("window.menu3.request('state.get').then(s => { window.menu3.dispatch({event:'state',payload:s}); window.menu3.dispatch({event:'navigate',payload:{route:'home'}}); }); true")
        wait { evaluate("document.querySelector('#page-home .card').textContent.includes('loginwindow')") as? Bool == true }
        expect(evaluate("document.querySelector('#page-home .card').textContent.includes('Permissions') && document.querySelector('#page-home .card').textContent.includes('loginwindow')") as? Bool == true,
               "Home shows Secure Input in its Permissions card, even with access granted")
        handler.settingsState = originalState
        _ = evaluate("window.menu3.request('state.get').then(s => { window.menu3.dispatch({event:'state',payload:s}); window.menu3.dispatch({event:'navigate',payload:{route:'appSwitcher'}}); }); true")
        wait { evaluate("!document.getElementById('page-appSwitcher').hidden") as? Bool == true }
        view.frame = CGRect(x: 0, y: 0, width: 1000, height: 900)
        _ = evaluate("document.getElementById('switcher-tab-clicks').click(); true")
        expect(evaluate("document.querySelector('select[aria-label=\"Double-click action\"]').value") as? String == "none", "double-click defaults to Do nothing")
        // By default App Switcher steps through windows in Keyboard › Window cycling's order.
        expect(evaluate("document.getElementById('page-appSwitcher').textContent.includes('in the ⌘` order')") as? Bool == true,
               "window sorting follows the ⌘` order by default")
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        expect(evaluate("document.getElementById('switcher-panel-clicks').hidden") as? Bool == false, "snapshot rendering retains the selected tab")
        _ = evaluate("document.getElementById('switcher-tab-clicks').dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowRight',bubbles:true})); true")
        expect(evaluate("document.activeElement.id") as? String == "switcher-tab-appearance", "arrow keys select and focus the next tab")
        expect(evaluate("document.querySelectorAll('#page-appSwitcher [role=tabpanel]:not([hidden])').length") as? Int == 1, "only the selected settings panel is visible")
        _ = evaluate("window.usageCard = [...document.querySelectorAll('#switcher-panel-appearance .card')].find(c => c.querySelector('h2')?.textContent === 'Hover usage'); true")
        expect(evaluate("window.usageCard.querySelectorAll('[role=switch][aria-checked=false]').length") as? Int == 4, "all four hover metrics default off in Settings")
        for (index, key) in ["hoverRAM", "hoverCPU", "hoverDisk", "hoverNetwork"].enumerated() {
            _ = evaluate("window.usageCard.querySelectorAll('[role=switch]')[\(index)].click(); true")
            wait { (handler.settingsRequests.last?["value"] as? [String: Any])?[key] as? Bool == true }
            let value = handler.settingsRequests.last?["value"] as? [String: Any]
            expect(value?[key] as? Bool == true && value?["edge"] != nil, "\(key) sends its choice and preserves other switcher settings")
        }
        expect(evaluate("document.querySelector('select[aria-label=\"Switcher background\"] option[value=image]').disabled") as? Bool == true, "Custom image cannot be chosen before an image is saved")
        expect(evaluate("[...document.querySelectorAll('.switcher-background .btn')].map(b => b.textContent).join()") as? String == "Choose image…,Use URL", "Remove is offered only for a saved image")
        _ = evaluate("document.querySelector('[aria-label=\"Background image URL\"]').value='https://example.com/draft.png'; document.querySelector('[aria-label=\"Background image URL\"]').dispatchEvent(new Event('input')); window.menu3.request('state.get').then(s => { s.appSwitcher.background={available:false,source:'',loading:true}; window.menu3.dispatch({event:'state',payload:s}); }); true")
        wait { evaluate("document.querySelector('[aria-label=\"Background image URL\"]').disabled") as? Bool == true }
        expect(evaluate("document.querySelector('[aria-label=\"Background image URL\"]').value") as? String == "https://example.com/draft.png", "background URL draft survives native state changes")
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelector('[aria-label=\"Background image URL\"]').disabled") as? Bool == false }
        _ = evaluate("document.querySelector('.switcher-background-form').dispatchEvent(new Event('submit',{cancelable:true})); true")
        wait { handler.backgroundURLs.last == "https://example.com/draft.png" }
        expect(handler.backgroundURLs.last == "https://example.com/draft.png", "background form sends typed URL to the native downloader")
        wait { evaluate("document.querySelector('[aria-label=\"Background image URL\"]').value") as? String == "" }
        for (name, appearance, width, height, saved) in [("light", NSAppearance.Name.aqua, 820, 680, false), ("dark", .darkAqua, 1000, 750, true)] {
            view.appearance = NSAppearance(named: appearance)
            view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            if saved {
                // The longest thing the row has to hold: a saved URL, and Remove beside Choose image.
                _ = evaluate("window.menu3.request('state.get').then(s => { s.appSwitcher.configuration.backgroundMode='image'; s.appSwitcher.background={available:true,source:'https://images.example.com/wallpapers/2026/october/a-long-file-name-for-a-switcher-background-image-that-will-not-fit.png',loading:false}; window.menu3.dispatch({event:'state',payload:s}); }); true")
                wait { evaluate("document.querySelector('select[aria-label=\"Switcher background\"]').value") as? String == "image" }
                expect(evaluate("[...document.querySelectorAll('.switcher-background .btn')].map(b => b.textContent).join()") as? String == "Choose image…,Remove,Use URL", "a saved image can be removed")
            }
            _ = evaluate("document.querySelector('.switcher-background').scrollIntoView({block:'center'}); true")
            expect(evaluate("document.querySelector('#page-appSwitcher').scrollWidth <= document.querySelector('#page-appSwitcher').clientWidth") as? Bool == true, "custom background controls fit \(width)-point Settings Window")
            WebSelfTest.savePicture(of: view, as: "switcher-background-\(name)")
        }
        view.frame = CGRect(x: 0, y: 0, width: 1000, height: 900)
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelector('select[aria-label=\"Switcher background\"]').value") as? String != "image" }
        _ = evaluate("document.getElementById('switcher-tab-clicks').click(); true")
        WebSelfTest.savePicture(of: view, as: "switcher-settings")
        _ = evaluate("document.getElementById('switcher-tab-appearance').click(); true")
        _ = evaluate("document.querySelector('input[aria-label=\"Custom icon size\"]').focus(); document.querySelector('input[aria-label=\"Custom icon size\"]').value=''; document.querySelector('input[aria-label=\"Custom icon size\"]').dispatchEvent(new Event('change')); true")
        expect(evaluate("document.querySelector('input[aria-label=\"Custom icon size\"]').value") as? String == "40", "blank input restores saved value rather than saving zero")
        _ = evaluate("document.querySelector('button[aria-label=\"Increase custom icon size\"]').click(); true")
        wait { !handler.settingsRequests.isEmpty }
        expect((handler.settingsRequests.last?["value"] as? [String: Any])?["iconSize"] as? Int == 41, "stepper increments the current value")
        _ = evaluate("document.querySelector('input[aria-label=\"Custom icon size\"]').scrollIntoView({block:'center'}); true")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'quickPanel'}}); true")
        WebSelfTest.savePicture(of: view, as: "quick-panel")

        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'menuBarItems'}}); window.menuTestClick = text => Array.from(document.querySelectorAll('#page-menuBarItems button')).find(b => b.textContent === text || b.getAttribute('aria-label') === text).click(); window.menuTestField = (label,value,event='input') => { const n=document.querySelector('#page-menuBarItems [aria-label=\"'+label+'\"]'); n.value=value; n.dispatchEvent(new Event(event)); }; menuTestClick('Add menu bar item'); true")
        expect(evaluate("!!document.querySelector('[aria-label=\"Menu bar item title\"]')") as? Bool == true, "Menu Bar Items creates an editable draft")
        expect(evaluate("document.querySelectorAll('#page-menuBarItems .mbi-item.is-selected').length") as? Int == 1, "the menu bar strip shows the new item, selected")
        _ = evaluate("menuTestField('Menu bar item title','Work'); menuTestField('Menu bar item icon','','change'); menuTestClick('Add action'); menuTestField('Entry 1 label','Example'); menuTestField('Entry 1 action','website','change'); menuTestField('Entry 1 destination','https://example.com'); menuTestClick('Add separator'); menuTestClick('Add action'); menuTestField('Entry 3 action','file','change'); menuTestClick('Browse…'); true")
        wait { evaluate("document.querySelector('[aria-label=\"Entry 3 destination\"]')?.value") as? String == "/tmp" }
        expect(evaluate("document.querySelector('[aria-label=\"Entry 3 destination\"]')?.value") as? String == "/tmp", "file picker result enters the draft")
        _ = evaluate("window.menu3.dispatch({event:'navigate',payload:{route:'home'}}); window.menu3.dispatch({event:'navigate',payload:{route:'menuBarItems'}}); true")
        expect(evaluate("document.querySelector('[aria-label=\"Menu bar item title\"]').value") as? String == "Work", "draft survives navigation")
        _ = evaluate("menuTestClick('Save menu bar items'); true")
        wait { handler.settingsRequests.last?["key"] as? String == "menuBarItems" }
        wait { evaluate("document.querySelector('#page-menuBarItems fieldset').disabled") as? Bool == false }
        let savedMenus = handler.settingsRequests.last?["value"] as? [[String: Any]]
        expect(savedMenus?.first?["title"] as? String == "Work" && savedMenus?.first?["symbolName"] as? String == "", "Save includes text edits and no-icon selection")
        expect((savedMenus?.first?["entries"] as? [[String: Any]])?.count == 3, "Save includes ordered dropdown entries")
        _ = evaluate("menuTestField('Menu bar item title','Discard me'); menuTestClick('Discard changes'); true")
        expect(evaluate("document.querySelector('[aria-label=\"Menu bar item title\"]').value") as? String == "Work", "Discard restores native saved values")
        _ = evaluate("document.querySelector('[aria-label=\"Move entry 3 up\"]').click(); true")
        expect(evaluate("document.querySelector('[aria-label=\"Entry 2 action\"]').value") as? String == "file", "reordering keeps the destination with its entry")
        _ = evaluate("menuTestField('Menu bar item display','both','change'); menuTestField('Menu bar custom text','Hello'); menuTestField('Menu bar item icon','custom','change'); menuTestField('Custom menu bar SF Symbol','paperplane'); true")
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        expect(evaluate("document.querySelector('[aria-label=\"Custom menu bar SF Symbol\"]').value") as? String == "paperplane", "fresh snapshot does not overwrite custom-symbol draft")
        for (theme, width, height) in [("classic", 820, 560), ("liquid", 1000, 680)] {
            view.appearance = NSAppearance(named: theme == "classic" ? .aqua : .darkAqua)
            view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            _ = evaluate("window.menu3.request('state.get').then(s => { s.settings.theme='\(theme)'; window.menu3.dispatch({event:'state',payload:s}); }); document.getElementById('content').scrollTop=0; true")
            expect(evaluate("document.querySelector('#page-menuBarItems').scrollWidth <= document.querySelector('#page-menuBarItems').clientWidth") as? Bool == true, "Menu Bar Items fits \(width)-point Window")
            WebSelfTest.savePicture(of: view, as: "menu-bar-items-\(theme)")
        }
        failures += AppPaletteWebSelfTest.run(in: view) { handler.settingsRequests }
        failures += AppPaletteWebSelfTest.runPicker(in: view, writes: { handler.settingsRequests }, reads: { handler.menuReads },
                                                    launches: { handler.menuLaunches }, answer: { handler.menuReply = $0 })
        return failures
    }
}

@MainActor
private final class SwitcherTestBridge: NSObject, WKScriptMessageHandlerWithReply {
    var settingsState: [String: Any]?
    var settingsRequests: [[String: Any]] = []
    /// What the menu item picker is told, and what it asked for.
    var menuReply: [String: Any] = ["status": "notRunning"]
    var menuReads: [String] = []
    var menuLaunches: [String] = []
    var ready = false
    var actions: [[String: Any]] = []
    var menuItems: [[String: Any]] = []
    var hoverRequests: [[String: Any]] = []
    var dropTargets: [[String: Any]] = []
    var dropReports = 0
    var backgroundMenus = 0
    var backgroundURLs: [String] = []
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any] else { replyHandler(nil, "Bad test message"); return }
        let payload = body["payload"] as? [String: Any] ?? [:]
        switch body["type"] as? String {
        case "appSwitcher.dropTargets":
            dropTargets = payload["targets"] as? [[String: Any]] ?? []; dropReports += 1
            replyHandler(["ok": true], nil)
        case "appSwitcher.hover": hoverRequests.append(payload); replyHandler(["ok": true], nil)
        case "appSwitcher.settingsMenu": backgroundMenus += 1; replyHandler(["ok": true], nil)
        case "appSwitcher.backgroundURL": backgroundURLs.append(payload["url"] as? String ?? ""); replyHandler(["ok": true], nil)
        case "state.get":
            let state: [String: Any] = ["settings": ["theme": "classic"], "appSwitcher": [
                "configuration": ["mode": "onDemand", "edge": "right", "iconSize": 40, "spacing": 8],
                "items": [
                    ["bundleID": "test.first", "name": "First", "pid": 123, "active": true, "installed": true, "guarded": true],
                    ["bundleID": "test.missing", "name": "Missing", "active": false, "installed": false, "pinned": true],
                ],
            ]]
            replyHandler(["ok": true, "result": settingsState ?? state], nil)
            ready = true
        case "symbol.image":
            let name = payload["name"] as? String ?? "terminal"
            let size = payload["pointSize"] as? Double ?? 14
            replyHandler(["ok": true, "result": ["dataURL": SymbolRenderer.dataURL(name: name, pointSize: size) ?? "", "name": SymbolRenderer.resolvedName(name)]], nil)
        case "appPalette.menuItems":
            menuReads.append(payload["bundleID"] as? String ?? ""); replyHandler(["ok": true, "result": menuReply], nil)
        case "presets.launch":
            menuLaunches.append(payload["bundleID"] as? String ?? ""); replyHandler(["ok": true], nil)
        case "actions.chooseFile":
            replyHandler(["ok": true, "result": "/tmp"], nil)
        case "settings.set":
            if payload["key"] as? String == "menuBarItems" {
                guard (try? BridgeRequest.decode(type: "settings.set", payload: payload)) != nil else {
                    replyHandler(nil, "Invalid menu bar items"); return
                }
                settingsState?["menuBarItems"] = payload["value"]
            }
            settingsRequests.append(payload); replyHandler(["ok": true], nil)
        case "appSwitcher.windows":
            replyHandler(["ok": true, "result": [["id": UUID().uuidString, "title": "Test window"]]], nil)
        case "appSwitcher.action":
            actions.append(payload); replyHandler(["ok": true], nil)
        case "contextMenu.show":
            menuItems = payload["items"] as? [[String: Any]] ?? []
            replyHandler(["ok": true, "result": "pin"], nil)
        default: replyHandler(["ok": true], nil)
        }
    }
}
#endif
