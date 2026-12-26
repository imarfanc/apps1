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
}
