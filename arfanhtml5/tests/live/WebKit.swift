import WebKit
import AppKit

@MainActor func checkTestPage(view: WKWebView, host: NSView, validURL: Bool) {
    guard CommandLine.arguments.contains("--ui-test") else { return }
    print("Loaded WebKit page at \(host.frame), parent: \(String(describing: host.superview?.bounds))")
    guard validURL, host.frame.height == host.superview?.bounds.height else { exit(1) }
    guard let parent = host.superview, let toggle = parent.subviews.compactMap({ $0 as? SidebarToggle }).first else { exit(1) }
    let width = host.frame.width
    toggle.performClick(nil)
    parent.layoutSubtreeIfNeeded()
    let point = NSPoint(x: toggle.frame.midX,y: toggle.frame.midY)
    guard host.frame.width == parent.bounds.width, parent.hitTest(point) === toggle else {
        print("Toggle unreachable while collapsed"); exit(1)
    }
    let gap = NSPoint(x:toggle.frame.maxX + 18, y:point.y)
    guard parent.hitTest(gap) is CornerGrip, !(parent.hitTest(NSPoint(x:170,y:point.y)) is CornerGrip) else {
        print("Collapsed grip unavailable"); exit(1)
    }
    toggle.performClick(nil)
    guard host.frame.width == width else { exit(1) }
    print("Sidebar collapsed and restored with the page open")
    guard let port = listener?.port?.rawValue else { exit(1) }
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
    guard CommandLine.arguments.contains("--ui-test") else { return }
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
                guard let settingsView = web as? SidebarWebView else { exit(1) }
                @MainActor func drag(_ x: CGFloat, _ y: CGFloat) -> Bool {
                    settingsView.isDragPoint(NSPoint(x:x, y:web.isFlipped ? y : web.bounds.height-y))
                }
                guard drag(80,200), drag(80,82), drag(150,60), !drag(80,60), !drag(80,100),
                      !drag(220,200), !drag(2,200), !drag(16,16) else {
                    print("Incorrect settings drag region"); exit(1)
                }
                guard let side = sidebar as? SidebarWebView, side.frame.height == content.bounds.height else { exit(1) }
                @MainActor func sideDrag(_ x: CGFloat, _ y: CGFloat) -> Bool {
                    side.isDragPoint(NSPoint(x:x, y:side.isFlipped ? y : side.bounds.height-y))
                }
                let gapScript = "(document.querySelector('select').getBoundingClientRect().bottom + document.querySelector('input').getBoundingClientRect().top) / 2"
                guard let gapY = try? await side.evaluateJavaScript(gapScript) as? Double,
                      sideDrag(160,20), sideDrag(120,gapY), !sideDrag(85,55), !sideDrag(85,95),
                      !sideDrag(80,135), !sideDrag(220,755) else { print("Incorrect main sidebar drag areas"); exit(1) }
                print("Full-height main sidebar, empty areas and interactive controls verified")
                print("Settings drag gaps, tabs, traffic lights, content and resize edges verified")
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

import Network
private var listener: NWListener?
func prepareNetworkTest() {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
    do {
        let probe = try NWListener(using:parameters)
        listener = probe
        probe.newConnectionHandler = { _ in print("Unexpected cross-port connection"); exit(1) }
        probe.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+25) { print("UI test timed out"); exit(1) }
    } catch { print(error); exit(1) }
}
