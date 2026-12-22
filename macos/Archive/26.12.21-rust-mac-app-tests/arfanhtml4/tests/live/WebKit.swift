import WebKit
import AppKit

@MainActor func checkTestPage(view: WKWebView, host: NSView, validURL: Bool) {
    guard ProcessInfo.processInfo.environment["ARFAN_TEST"] == "1" || ProcessInfo.processInfo.environment["ARFAN_UI_TEST"] == "1" else { return }
    print("Loaded WebKit page at \(host.frame), parent: \(String(describing: host.superview?.bounds))")
    guard validURL, host.frame.height == host.superview?.bounds.height else { exit(1) }
    guard let port = ProcessInfo.processInfo.environment["TEST_LISTENER_PORT"].flatMap(UInt16.init) else { exit(0) }
    let script = """
    const local = await fetch('/catalog.json', {cache:'no-store'});
    if (!local.ok) return false;
    try {
      await fetch(`http://127.0.0.1:${port}/probe`, {mode:'no-cors',cache:'no-store'});
      return false;
    } catch { return true; }
    """
    view.callAsyncJavaScript(script,arguments:["port":Int(port)],in:nil,in:.page) { result in
        guard case .success(let value) = result, value as? Bool == true else {
            print("Network policy failed: \(result)"); exit(1)
        }
        print("Local catalog reachable, cross-port fetch blocked")
        exit(0)
    }
}

@MainActor func testInterface(_ sidebar: WKWebView, settings: @escaping () -> WKWebView?) {
    guard ProcessInfo.processInfo.environment["ARFAN_UI_TEST"] == "1" else { return }
    Task { @MainActor in
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(150))
            guard let count = try? await sidebar.evaluateJavaScript("document.querySelectorAll('.app').length") as? Int, count > 0 else {continue}
            print("Sidebar rendered \(count) apps")
            _ = try? await sidebar.evaluateJavaScript("document.getElementById('settings').click()")
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(150))
                guard let web = settings(), web.window?.isVisible == true,
                      let rows = try? await web.evaluateJavaScript("document.querySelectorAll('.item').length") as? Int, rows > 0 else {continue}
                print("Settings rendered \(rows) libraries")
                guard let panel = web.window, panel.titleVisibility == .hidden,
                      panel.titlebarAppearsTransparent, panel.styleMask.contains(.fullSizeContentView),
                      abs(web.frame.height - panel.frame.height) < 1,
                      let main = sidebar.window, main.styleMask.contains(.fullSizeContentView),
                      let content = main.contentView, abs(content.frame.height - main.frame.height) < 1 else {
                    print("Window chrome consumed content height"); exit(1)
                }
                let script = """
                (() => {
                    document.getElementById('about-tab').click();
                    const about = document.getElementById('about-panel');
                    const libraries = document.getElementById('libraries-panel');
                    const ok = !about.hidden && libraries.hidden && about.querySelector('img').naturalWidth > 0 &&
                        document.getElementById('version').textContent.length > 8;
                    document.getElementById('libraries-tab').click();
                    return ok && about.hidden && !libraries.hidden;
                })()
                """
                guard (try? await web.evaluateJavaScript(script) as? Bool) == true else {
                    print("About tab check failed"); exit(1)
                }
                print("Both windows use full-height content; About and Libraries tabs verified")
                web.window?.close()
                _ = try? await sidebar.evaluateJavaScript("Array.from(document.querySelectorAll('.app')).find(b=>b.textContent==='Contrast').click()")
                try? await Task.sleep(for: .seconds(6))
                print("Page did not load"); exit(1)
            }
            print("No settings entries"); exit(1)
        }
        print("No sidebar entries"); exit(1)
    }
}
