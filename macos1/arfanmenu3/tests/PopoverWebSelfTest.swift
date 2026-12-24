#if SELFTEST
import AppKit
import WebKit

/// Loads the real Popover page offscreen against a State Snapshot from an
/// isolated App Model. The bridge is a test double: nothing it receives is acted on.
@MainActor
enum PopoverWebSelfTest {
    static func run() -> [String] {
        _ = NSApplication.shared
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("Popover web: " + message) }
        }
        let suite = "PopoverWebTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(settings: AppSettings(defaults: defaults),
                             shortcutLibrary: ShortcutLibrary(fileURL: folder.appendingPathComponent("library.json"), defaults: defaults))
        let handler = PopoverTestBridge()
        handler.state = try? JSONSerialization.jsonObject(with: StateSnapshot.encoder().encode(StateSnapshot(model: model))) as? [String: Any]
        guard handler.state != nil else { return ["Popover web: encodes a State Snapshot"] }

        // Start without host-specific warnings; exercise both explicitly below.
        var diagnostics = handler.state?["diagnostics"] as? [String: Any] ?? [:]
        diagnostics.removeValue(forKey: "secureInput")
        diagnostics.removeValue(forKey: "centerSwitcher")
        handler.state?["diagnostics"] = diagnostics
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addScriptMessageHandler(handler, contentWorld: .page, name: "menu3")
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 360, height: 700), configuration: configuration)
        let root = WebSelfTest.webRoot
        view.loadFileURL(root.appendingPathComponent("popover.html"), allowingReadAccessTo: root)
        defer { configuration.userContentController.removeScriptMessageHandler(forName: "menu3", contentWorld: .page); view.stopLoading() }
        func wait(_ condition: () -> Bool) { WebSelfTest.wait(condition) }
        func evaluate(_ script: String) -> Any? {
            WebSelfTest.evaluate(script, in: view) { failures.append("Popover web: " + $0) }
        }
        let groups = "Array.from(document.querySelectorAll('#list .group-label')).map(n => n.textContent).join('|')"
        /// Replaces the snapshot's App Volume part on the bridge, so the page's
        /// own polling sees it too, and waits for the page to draw it.
        func showVolume(_ volume: [String: Any], until headings: String) {
            handler.state?["volume"] = volume
            _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
            wait { evaluate(groups) as? String == headings }
        }

        wait { handler.ready && (evaluate("document.querySelectorAll('#tabs [role=tab]').length") as? Int ?? 0) > 0 }
        guard handler.ready else { return ["Popover web: the offscreen page did not request its initial state"] }
        expect(evaluate("Array.from(document.querySelectorAll('#tabs [role=tab]')).map(n => n.getAttribute('aria-label')).join('|')") as? String
                   == "Sound & display|Features|Shortcuts|Presets|Status", "the five tabs are in order")
        expect(evaluate("document.querySelector('#tabs [aria-selected=true]')?.getAttribute('aria-label')") as? String == "Sound & display",
               "the Popover opens on Sound & display")

        let music: [String: Any] = ["bundleID": "test.music", "name": "Music", "volume": 40, "muted": false, "running": true, "playing": true, "adjusted": true]
        let zoom: [String: Any] = ["bundleID": "test.zoom", "name": "Zoom", "volume": 100, "muted": false, "running": true, "playing": false, "adjusted": false]
        showVolume(["supported": true, "needsPermission": true, "adjusted": [music], "apps": [music, zoom]],
                   until: "Display|Volume|Permission|Add an app")
        expect(evaluate(groups) as? String == "Display|Volume|Permission|Add an app",
               "Sound & display holds Display, then Volume")
        expect(evaluate("document.querySelectorAll('#list input[aria-label=Volume]').length") as? Int == 1,
               "the Mac's volume slider appears once")
        expect(evaluate("document.querySelectorAll('#list .volume-controls').length") as? Int == 1
                   && evaluate("document.querySelectorAll('#list .volume-controls input[aria-label=Volume]').length") as? Int == 1,
               "the Mac's volume leads the one Volume card")
        expect(evaluate("document.querySelectorAll('#list .volume-controls .app-volume').length") as? Int == 1, "an adjusted app gets its own slider in that card")
        expect(evaluate("Array.from(document.querySelectorAll('#list .audio-apps button')).map(n => n.textContent).join('|')") as? String == "Zoom",
               "Add an app offers only apps not yet adjusted")

        showVolume(["supported": false, "needsPermission": false, "diagnostic": "Needs macOS 14.2 or later.", "adjusted": [], "apps": []],
                   until: "Display|Volume")
        expect(evaluate(groups) as? String == "Display|Volume", "an unsupported Mac still shows the Volume group")
        expect(evaluate("document.querySelectorAll('#list input[aria-label=Volume]').length") as? Int == 1, "an unsupported Mac keeps the Mac's volume")
        expect(evaluate("document.querySelector('#list').textContent.includes('Needs macOS 14.2 or later.')") as? Bool == true,
               "the per-app note says why")

        _ = evaluate("document.querySelectorAll('#tabs [role=tab]')[1].click(); true")
        wait { (evaluate(groups) as? String)?.hasPrefix("Input") == true }
        expect(evaluate(groups) as? String == "Input|Finder|App", "Features holds Input, Finder and App")
        expect(evaluate("document.querySelector('#list').textContent.includes('MiddleClick')") as? Bool == true, "Features lists MiddleClick")
        _ = evaluate("document.querySelector('#tabs [aria-label=Status]').click(); true")
        let originalDiagnostics = diagnostics
        diagnostics["secureInput"] = SecureInput.diagnostic(enabled: true, holder: "loginwindow")
        diagnostics["centerSwitcher"] = "macOS refused the center switcher's keyboard listener. Try restarting the app."
        handler.state?["diagnostics"] = diagnostics
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("document.querySelector('#list').textContent.includes('loginwindow') && document.querySelector('#list').textContent.includes('macOS refused')") as? Bool == true }
        expect(evaluate("Array.from(document.querySelectorAll('#list .group-label')).some(n => n.textContent === 'Diagnostics') && document.querySelector('#list').textContent.includes('loginwindow') && document.querySelector('#list').textContent.includes('macOS refused')") as? Bool == true,
               "Status Diagnostics shows both Secure Input and Center switcher warnings")
        expect(evaluate("!Array.from(document.querySelectorAll('#list .group-label')).some(n => n.textContent === 'Needs attention')") as? Bool == true,
               "Status lists the warnings once, under Diagnostics")
        _ = evaluate("document.querySelector('#tabs [aria-label=Features]').click(); true")
        wait { evaluate("document.querySelector('#list .group-label')?.textContent") as? String == "Needs attention" }
        expect(evaluate("document.querySelector('#list .group-label')?.textContent") as? String == "Needs attention"
               && evaluate("document.querySelector('#list .tile-group').textContent.includes('loginwindow')") as? Bool == true,
               "every other tab opens with the warnings on top")
        _ = evaluate("document.querySelector('#tabs [aria-label=Status]').click(); true")
        expect(evaluate("document.querySelector('#list').scrollWidth <= document.querySelector('#list').clientWidth") as? Bool == true,
               "long diagnostic text fits the Popover width")
        WebSelfTest.savePicture(of: view, as: "popover-diagnostics")
        handler.state?["diagnostics"] = originalDiagnostics
        _ = evaluate("window.menu3.request('state.get').then(s => window.menu3.dispatch({event:'state',payload:s})); true")
        wait { evaluate("!document.querySelector('#list').textContent.includes('loginwindow') && !document.querySelector('#list').textContent.includes('macOS refused')") as? Bool == true }
        expect(evaluate("!document.querySelector('#list').textContent.includes('loginwindow') && !document.querySelector('#list').textContent.includes('macOS refused')") as? Bool == true,
               "Status removes both warnings when they clear")
        return failures
    }
}

private final class PopoverTestBridge: NSObject, WKScriptMessageHandlerWithReply {
    var state: [String: Any]?
    var ready = false
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any] else { replyHandler(nil, "Bad test message"); return }
        let payload = body["payload"] as? [String: Any] ?? [:]
        switch body["type"] as? String {
        case "state.get":
            replyHandler(["ok": true, "result": state ?? [:]], nil)
            ready = true
        case "symbol.image":
            let name = payload["name"] as? String ?? "circle"
            let size = payload["pointSize"] as? Double ?? 14
            replyHandler(["ok": true, "result": ["dataURL": SymbolRenderer.dataURL(name: name, pointSize: size) ?? "", "name": SymbolRenderer.resolvedName(name)]], nil)
        case "presets.appIcon": replyHandler(["ok": true, "result": ["dataURL": ""]], nil)
        default: replyHandler(["ok": true], nil)
        }
    }
}
#endif
