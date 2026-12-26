import WebKit

/// Uses main.html in the existing offscreen settings harness. No real settings or key events.
@MainActor
enum AppPaletteWebSelfTest {
    static func run(in view: WKWebView, writes: () -> [[String: Any]]) -> [String] {
        var failures = [String]()
        func evaluate(_ script: String) -> Any? {
            WebSelfTest.evaluate(script, in: view) { failures.append("Palette editor: " + $0) }
        }
        func expect(_ condition: Bool, _ label: String) {
            if !condition { failures.append("Palette editor: " + label) }
        }
        let before = writes().count
        _ = evaluate("""
        window.menu3.request('state.get').then(s => {
          const item = {id:'test',title:'Test',symbol:'command',shortcut:{keyCode:4,modifiers:1048576,displayName:'⌘H'}};
          s.appPalette.settings.apps = [
            {bundleID:'fixture.one', name:'One', enabled:true, actions:[item]},
            {bundleID:'fixture.two', name:'Two', enabled:false, display:'text', actions:[{...item,id:'other',title:'Different'}]},
            {bundleID:'fixture.three', name:'Three', enabled:true, actions:[{...item,id:'third'}]}
          ];
          window.menu3.dispatch({event:'state',payload:s});
          window.menu3.dispatch({event:'navigate',payload:{route:'appPalette'}});
          document.getElementById('palette-tab-actions').click();
          window.pApps = () => [...document.querySelectorAll('#palette-panel-actions .palette-app')];
          window.pClick = label => [...document.querySelectorAll('dialog[open] button, #palette-panel-actions button')]
            .find(b => (b.textContent === label || b.getAttribute('aria-label') === label) && (!document.querySelector('dialog[open]') || b.closest('dialog'))).click();
        }); true
        """)
        WebSelfTest.wait { evaluate("window.pApps?.().length") as? Int == 3 }
        guard evaluate("window.pApps?.().length") as? Int == 3 else { return failures + ["Palette app buttons missing"] }
        expect(evaluate("pApps().every(b=>b.title && b.textContent && b.querySelector('img') && b.tabIndex===0) && pApps().filter(b=>b.ariaPressed==='true').length===1") as? Bool == true, "labelled app icons and single selection")
        expect(evaluate("pApps()[0].dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight'})); document.activeElement===pApps()[1]") as? Bool == true, "arrow key focus")
        expect(evaluate("pApps()[1].click(); pApps().map(b=>b.ariaPressed).join()") as? String == "false,true,false", "ordinary click replaces selection")
        _ = evaluate("pApps()[0].click(); pClick('Select multiple'); pApps()[1].click(); pClick('Add spacer'); pClick('Apply to selected…'); true")
        expect(evaluate("document.querySelector('dialog[open]')?.textContent.includes('different layouts')") as? Bool == true, "different layouts warned")
        _ = evaluate("pClick('Cancel'); true")
        WebSelfTest.wait { evaluate("!document.querySelector('dialog')") as? Bool == true }
        expect(writes().count == before && evaluate("document.querySelectorAll('.palette-action').length") as? Int == 1, "cancel discards draft without writes")
        _ = evaluate("pClick('Select multiple'); pApps()[2].click(); pClick('Apply to selected…'); true")
        expect(evaluate("!!document.querySelector('dialog[open]') && !document.querySelector('dialog').textContent.includes('different layouts')") as? Bool == true, "equal layouts still require confirmation; IDs do not count as differences")
        _ = evaluate("pClick('Cancel'); true")
        WebSelfTest.wait { evaluate("!document.querySelector('dialog')") as? Bool == true }
        _ = evaluate("""
        pClick('Select multiple'); pApps()[1].click(); pClick('Add divider'); pClick('Add spacer');
        pClick('Move Blank spacer up'); pClick('Remove Divider'); pClick('Add divider'); pClick('Move Divider up');
        pClick('Apply to selected…'); true
        """)
        expect(writes().count == before, "reorder and remove stay local before confirmation")
        _ = evaluate("pClick('Replace layouts'); true")
        WebSelfTest.wait { writes().count > before }
        guard writes().count == before + 1, let payload = writes().last,
              let decoded = try? BridgeRequest.decode(type: "settings.set", payload: payload),
              case .settingsSet(key: "appPalette", value: .palette(let result)) = decoded, result.apps.count == 3 else {
            return failures + ["Palette editor must submit one valid shared layout"]
        }
        let apps = result.apps
        expect(apps[0].actions.map(\.kind) == [.shortcut, .divider, .spacer] && apps[0].actions == apps[1].actions,
               "shared order and IDs")
        expect(!apps[1].enabled && apps[1].display == .text && apps[2].actions.map(\.id) == ["third"], "preserve overrides and unselected app")
        return failures
    }
    /// The menu item picker. The test bridge answers with made-up menus and opens nothing.
    static func runPicker(in view: WKWebView, writes: () -> [[String: Any]], reads: () -> [String], launches: () -> [String],
                          answer: ([String: Any]) -> Void) -> [String] {
        var failures = [String]()
        func evaluate(_ script: String) -> Any? { WebSelfTest.evaluate(script, in: view) { failures.append("Menu item picker: " + $0) } }
        func expect(_ condition: Bool, _ label: String) { if !condition { failures.append("Menu item picker: " + label) } }
        func status() -> String { evaluate("document.querySelector('.palette-menu-status')?.textContent || ''") as? String ?? "" }
        _ = evaluate("window.menu3.request('state.get').then(() => { pApps()[0].click(); pClick('Pick menu item…'); }); window.pRows = () => [...document.querySelectorAll('.palette-menu-item')]; true")
        WebSelfTest.wait { status().contains("not running") }
        expect(status().contains("One is not running") && reads().last == "fixture.one", "an app that is not running is named")
        expect(launches().isEmpty && evaluate("pRows().length === 0 && [...document.querySelectorAll('.palette-menu button')].some(b => b.textContent === 'Open One' && !b.hidden)") as? Bool == true,
               "opening it is offered, not done")

        func item(_ path: [String], _ state: String = "ready", _ shortcut: String? = nil) -> [String: Any] {
            var item: [String: Any] = ["path": path, "name": path.last!, "symbol": "star", "state": state]
            item["shortcut"] = shortcut
            return item
        }
        let hostile = "<img src=x onerror=\"window.pwned=1\">"
        answer(["status": "ready", "menu": ["complete": false, "items": [
            item(["View", "Appearance", "Zen Mode"]), item(["File", "Save"], "off", "⌘S"), item(["File", "Eject"], "duplicate"), item(["File", "Eject"], "duplicate"),
            item(["File", "Open Recent"], "empty"), item(["Window", hostile])] + (0..<300).map { item(["History", "Page \($0)"]) }]])
        _ = evaluate("pClick('Open One'); true")
        WebSelfTest.wait { evaluate("pRows().length") as? Int == 200 }
        expect(launches() == ["fixture.one"], "Open opens the app once")
        expect(status().contains("Showing 200 of 306") && status().contains("may be missing"), "a long and incomplete list says so: \(status())")
        expect(evaluate("pRows().slice(0,6).map(b => b.disabled).join()") as? String == "false,false,true,true,true,false", "items with one name, and unopened submenus, cannot be picked")
        expect(evaluate("pRows()[5].querySelector('strong').textContent") as? String == hostile
               && evaluate("!window.pwned && !document.querySelector('.palette-menu-list img')") as? Bool == true, "titles are plain text")
        expect(evaluate("pRows()[1].textContent.includes('⌘S') && pRows()[1].textContent.includes('Off now')") as? Bool == true, "a shortcut and an off item are shown")
        WebSelfTest.savePicture(of: view, as: "palette-menu-picker")
        _ = evaluate("{ const s = document.querySelector('.palette-menu input'); s.value = 'appear zen'; s.dispatchEvent(new Event('input')); } true")
        expect(evaluate("pRows().length === 1 && pRows()[0].textContent") as? String == "View > Appearance > Zen Mode", "search matches words anywhere in the path")
        let before = writes().count
        _ = evaluate("pRows()[0].click(); true")
        WebSelfTest.wait { writes().count > before }
        guard writes().count == before + 1, let payload = writes().last,
              case .settingsSet(key: "appPalette", value: .palette(let result))? = try? BridgeRequest.decode(type: "settings.set", payload: payload),
              let added = result.apps.first?.actions.last else { return failures + ["Menu item picker: picking must save one valid menu item"] }
        expect(added.kind == .menuItem && added.title == "Zen Mode" && added.symbol == "star" && added.menuPath == ["View", "Appearance", "Zen Mode"], "the pick becomes a button")
        expect(evaluate("!document.querySelector('.palette-menu')") as? Bool == true, "picking closes the picker")

        // The saved button can be renamed and pointed at another item.
        guard let value = payload["value"], let data = try? JSONSerialization.data(withJSONObject: value), let text = String(data: data, encoding: .utf8) else { return failures }
        _ = evaluate("window.menu3.request('state.get').then(s => { s.appPalette.settings = \(text); window.menu3.dispatch({event:'state',payload:s}); }); true")
        WebSelfTest.wait { evaluate("!!document.querySelector('.palette-menu-pill')") as? Bool == true }
        expect(evaluate("document.querySelector('.palette-menu-pill')?.textContent") as? String == "View > Appearance > Zen Mode", "its row shows the path")
        _ = evaluate("document.querySelector('.palette-menu-pill').click(); true")
        WebSelfTest.wait { evaluate("pRows().length") as? Int == 200 }
        _ = evaluate("pRows()[1].click(); true")
        WebSelfTest.wait { writes().count > before + 1 }
        let changed = writes().last.flatMap { ($0["value"] as? [String: Any])?["apps"] as? [[String: Any]] }?.first.flatMap { ($0["actions"] as? [[String: Any]])?.last }
        expect(changed?["menuPath"] as? [String] == ["File", "Save"] && changed?["title"] as? String == "Zen Mode" && changed?["id"] as? String == added.id,
               "picking again changes only the path")
        return failures
    }
}
