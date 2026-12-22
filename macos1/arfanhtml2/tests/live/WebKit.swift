import WebKit
import AppKit

@MainActor private var retriedPage = false
@MainActor private weak var testSidebar: WKWebView?

@MainActor private func checkDeveloperSettings(_ web: WKWebView, sidebar: WKWebView) async {
    guard NSApp.mainMenu?.items.contains(where:{ $0.submenu?.title == "Dev" }) == false,
          (try? await web.evaluateJavaScript("!document.getElementById('dev-mode').checked") as? Bool) == true else {
        print("Dev Mode should start off"); exit(1)
    }
    _ = try? await web.evaluateJavaScript("document.getElementById('developer-tab').click()")
    for enabled in [true, false, true] {
        _ = try? await web.evaluateJavaScript("document.getElementById('dev-mode').click()")
        for _ in 0..<40 {
            try? await Task.sleep(for:.milliseconds(50))
            if NSApp.mainMenu?.items.contains(where:{ $0.submenu?.title == "Dev" }) == enabled { break }
        }
        guard NSApp.mainMenu?.items.contains(where:{ $0.submenu?.title == "Dev" }) == enabled,
              [web,sidebar].allSatisfy({ $0.configuration.preferences.value(forKey:"_developerExtrasEnabled") as? Bool == enabled }),
              (try? await web.evaluateJavaScript("document.getElementById('dev-mode').checked") as? Bool) == enabled else {
            print("Dev Mode did not update menus and web views"); exit(1)
        }
    }
    print("Dev Mode toggled the menu and WebKit developer extras")
}

@MainActor private func checkContextMenu(_ web: WKWebView) async {
    guard let window = web.window else { exit(1) }
    window.makeKeyAndOrderFront(nil)
    @MainActor final class Probe: NSObject {
        var inspect: Bool?
        @objc func opened(_ note: Notification) {
            guard let menu = note.object as? NSMenu else { return }
            inspect = menu.items.contains { $0.identifier?.rawValue == "WKMenuItemIdentifierInspectElement" }
            menu.cancelTracking()
        }
    }
    let probe = Probe()
    NotificationCenter.default.addObserver(probe,selector:#selector(Probe.opened(_:)),name:NSMenu.didBeginTrackingNotification,object:nil)
    defer { NotificationCenter.default.removeObserver(probe) }
    let point = web.convert(NSPoint(x:web.bounds.midX,y:web.bounds.midY),to:nil)
    for type in [NSEvent.EventType.rightMouseDown,.rightMouseUp] {
        let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                       windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        if type == .rightMouseDown { web.rightMouseDown(with:event) } else { web.rightMouseUp(with:event) }
    }
    for _ in 0..<40 where probe.inspect == nil { try? await Task.sleep(for:.milliseconds(50)) }
    guard probe.inspect == true else { print("Missing Inspect Element in app context menu"); exit(1) }
    print("Right-click Inspect Element verified on the open app")
}

@MainActor private func checkDevMenu(_ web: WKWebView, sidebar: Bool) async {
    guard let menu = NSApp.mainMenu?.items.first(where:{ $0.submenu?.title == "Dev" })?.submenu else { exit(1) }
    menu.update()
    guard menu.item(withTitle:"Inspect Current App")?.isEnabled == !sidebar,
          menu.item(withTitle:"Inspect Sidebar")?.isEnabled == true,
          menu.item(withTitle:"Open Rex")?.action == #selector(Application.openRex) else {
        print("Incorrect Dev menu actions"); exit(1)
    }
    let title = sidebar ? "Inspect Sidebar" : "Inspect Current App"
    let frame = web.frame
    if sidebar { (web.window?.delegate as? Application)?.toggle() }
    menu.performActionForItem(at:menu.indexOfItem(withTitle:title))
    guard !web.isHidden, let inspector = web.value(forKey:"_inspector") as? NSObject else { exit(1) }
    for _ in 0..<60 {
        try? await Task.sleep(for:.milliseconds(50))
        if inspector.value(forKey:"isVisible") as? Bool == true {
            inspector.perform(NSSelectorFromString("close"))
            guard web.frame == frame else { print("Inspector changed the view size"); exit(1) }
            print("Dev → \(title) opened Web Inspector on the intended view")
            return
        }
    }
    print("\(title) did not open Web Inspector"); exit(1)
}

@MainActor func checkTestPage(view: WKWebView, host: NSView, validURL: Bool) {
    guard CommandLine.arguments.contains("--ui-test") else { return }
    if checkingCadence { cadenceView = view; return }
    if checkingPrivate { privatePage = view; return }
    print("Loaded WebKit page at \(host.frame), parent: \(String(describing: host.superview?.bounds))")
    guard validURL, host.frame.height == host.superview?.bounds.height else { exit(1) }
    if view.url?.path.hasSuffix("/md-page1/index.html") == true {
        Task { @MainActor in
            for _ in 0..<40 {
                let rendered = "!!document.querySelector('#article h1') && document.styleSheets.length > 0"
                if (try? await view.evaluateJavaScript(rendered) as? Bool) == true {
                    print("Markdown page rendered with its stylesheet, scripts and fetched document")
                    await checkContextMenu(view)
                    await checkDevMenu(view,sidebar:false)
                    if let testSidebar { await checkCadence(testSidebar); await checkPrivateLibrary(testSidebar) }
                    exit(0)
                }
                try? await Task.sleep(for:.milliseconds(50))
            }
            print("Markdown document did not render"); exit(1)
        }
        return
    }
    if !retriedPage {
        guard let page = view.navigationDelegate as? Page,
              let stack = host.subviews.compactMap({ $0 as? NSStackView }).first,
              let retry = stack.arrangedSubviews.compactMap({ $0 as? NSButton }).first else { exit(1) }
        page.webView(view,didFailProvisionalNavigation:nil,withError:URLError(.cannotConnectToHost))
        guard view.isHidden, !stack.isHidden else { print("Missing load failure UI"); exit(1) }
        page.webViewWebContentProcessDidTerminate(view)
        guard !stack.isHidden else { exit(1) }
        retriedPage = true
        retry.performClick(nil)
        guard !view.isHidden, stack.isHidden else { exit(1) }
        return
    }
    print("Reload after simulated load failure and WebContent termination verified")
    guard let parent = host.superview, let toggle = parent.subviews.compactMap({ $0 as? SidebarToggle }).first else { exit(1) }
    guard let main = parent.window, let sidebar = testSidebar,
          let grip = parent.subviews.first(where:{ $0 is CornerGrip }) else { exit(1) }
    let lights = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { main.standardWindowButton($0) }
    let point = NSPoint(x:toggle.frame.midX,y:toggle.frame.midY)
    let gap = NSPoint(x:toggle.frame.maxX + 18,y:point.y)
    @MainActor func commandS() {
        let key = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:ProcessInfo.processInfo.systemUptime,
                                   windowNumber:main.windowNumber,context:nil,characters:"s",charactersIgnoringModifiers:"s",isARepeat:false,keyCode:1)!
        guard NSApp.mainMenu?.performKeyEquivalent(with:key) == true else { print("Missing ⌘S shortcut"); exit(1) }
        parent.layoutSubtreeIfNeeded()
    }
    @MainActor func checkContentOnly() {
        commandS()
        guard sidebar.isHidden, toggle.isHidden, grip.isHidden, lights.count == 3, lights.allSatisfy({ $0.isHidden }),
              host.frame == parent.bounds, host.layer?.mask == nil,
              [point,gap].allSatisfy({ parent.hitTest($0)?.isDescendant(of:view) == true }) else {
            print("⌘S left controls or an unusable corner over the page"); exit(1)
        }
        commandS()
        guard !toggle.isHidden, lights.allSatisfy({ !$0.isHidden }) else { print("⌘S did not restore controls"); exit(1) }
    }
    let width = host.frame.width
    checkContentOnly()
    guard !sidebar.isHidden, host.frame.width == width else { print("⌘S did not restore the sidebar"); exit(1) }
    toggle.performClick(nil)
    parent.layoutSubtreeIfNeeded()
    checkContentOnly()
    guard sidebar.isHidden, host.layer?.mask != nil, host.frame.width == parent.bounds.width, parent.hitTest(point) === toggle else {
        print("Toggle unreachable while collapsed"); exit(1)
    }
    guard parent.hitTest(gap) is CornerGrip, !(parent.hitTest(NSPoint(x:170,y:point.y)) is CornerGrip) else {
        print("Collapsed grip unavailable"); exit(1)
    }
    toggle.performClick(nil)
    guard host.frame.width == width else { exit(1) }
    print("⌘S hid all controls and restored both expanded and collapsed layouts")
    guard let port = listener?.port?.rawValue else { exit(1) }
    let script = """
    const local = await fetch('data/levels.js', {cache:'no-store'});
    if (!local.ok || typeof LEVELS === 'undefined' || !(await local.text()).includes('const LEVELS')) return false;
    if ((await fetch('_app.yaml')).status !== 404) return false;
    if ((await fetch('data/levels.js', {method:'POST'})).status !== 405) return false;
    try {
      await fetch(`http://127.0.0.1:${port}/probe`, {mode:'no-cors',cache:'no-store'});
      return false;
    } catch { return true; }
    """
    view.callAsyncJavaScript(script,arguments:["port":Int(port)],in:nil,in:.page) { result in
        guard case .success(let value) = result, value as? Bool == true else {
            print("Network policy failed: \(result)"); exit(1)
        }
        print("App scripts loaded, metadata, writes and cross-port fetch blocked")
        testSidebar?.evaluateJavaScript("document.querySelector('[data-app=md-page1]').click()")
    }
}

// A file-backed CSS mask can resolve in the DOM but paint no pixels in WKWebView.
@MainActor private func checkIcon(_ web: WKWebView, _ selector: String) async {
    let script = """
    (() => { const {x,y,width,height} = document.querySelector('\(selector) .icon').getBoundingClientRect();
             return [x,y,width,height]; })()
    """
    let config = WKSnapshotConfiguration()
    guard let rect = try? await web.evaluateJavaScript(script) as? [Double] else { exit(1) }
    config.rect = CGRect(x:rect[0],y:rect[1],width:rect[2],height:rect[3])
    guard let image = try? await web.takeSnapshot(configuration:config),
          let data = image.tiffRepresentation, let pixels = NSBitmapImageRep(data:data) else { exit(1) }
    var low: CGFloat = 1, high: CGFloat = 0
    for y in 0..<pixels.pixelsHigh {
        for x in 0..<pixels.pixelsWide {
            guard let color = pixels.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB) else { continue }
            low = min(low,color.greenComponent); high = max(high,color.greenComponent)
        }
    }
    guard high - low > 0.2 else { print("Missing icon: \(selector)"); exit(1) }
}

@MainActor func testInterface(_ sidebar: WKWebView, settings: @escaping () -> WKWebView?) {
    guard CommandLine.arguments.contains("--ui-test") else { return }
    testSidebar = sidebar
    Task { @MainActor in
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(150))
            guard let count = try? await sidebar.evaluateJavaScript("document.querySelectorAll('.app').length") as? Int, count > 0 else {continue}
            let iconReady = "Array.from(document.querySelectorAll('.app')).find(b=>b.textContent==='Contrast')?.querySelector('img.app-icon')?.naturalWidth > 0"
            guard (try? await sidebar.evaluateJavaScript(iconReady) as? Bool) == true else { continue }
            let grouped = "Array.from(document.querySelectorAll('#apps .source')).some(el=>el.textContent === 'Tests') && !!document.querySelector('[data-app=\"test1/contrast1\"]')"
            guard (try? await sidebar.evaluateJavaScript(grouped) as? Bool) == true else {
                print("Missing Tests group or grouped Contrast app"); exit(1)
            }
            if ProcessInfo.processInfo.environment["TEST_SPEECH_ONLY"] == "1" {
                guard (try? await sidebar.evaluateJavaScript("!!document.querySelector('[data-app=\"tests2/cadence\"]')") as? Bool) == true else {
                    print("Speech catalog not found"); exit(1)
                }
                await checkCadence(sidebar)
                exit(0)
            }
            print("Sidebar rendered \(count) apps, including the Contrast catalog icon")
            for selector in ["#search-toggle", "#refresh", "#finder", "#settings"] { await checkIcon(sidebar, selector) }
            _ = try? await sidebar.evaluateJavaScript("document.getElementById('settings').click()")
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(150))
                guard let web = settings(), web.window?.isVisible == true,
                      let rows = try? await web.evaluateJavaScript("document.querySelectorAll('.item').length") as? Int, rows > 0 else {continue}
                print("Settings rendered \(rows) libraries")
                for selector in ["#libraries-tab", "#developer-tab", "#about-tab", "#add"] { await checkIcon(web, selector) }
                let controls = "document.querySelector('.server')?.textContent === 'Running' && !!document.querySelector('.row-actions button[data-destructive]')"
                for _ in 0..<40 {
                    if (try? await web.evaluateJavaScript(controls) as? Bool) == true { break }
                    try? await Task.sleep(for:.milliseconds(50))
                }
                guard (try? await web.evaluateJavaScript(controls) as? Bool) == true else {
                    print("Server indicator or destructive Remove missing"); exit(1)
                }
                print("Running server, destructive Remove and icon pixels verified")
                guard let panel = web.window, panel.titleVisibility == .hidden,
                      panel.titlebarAppearsTransparent, panel.styleMask.contains(.fullSizeContentView),
                      abs(web.frame.height - panel.frame.height) < 1,
                      let main = sidebar.window, main.styleMask.contains(.fullSizeContentView),
                      let content = main.contentView, abs(content.frame.height - main.frame.height) < 1 else {
                    print("Window chrome consumed content height"); exit(1)
                }
                main.close()
                guard !main.isVisible, panel.isVisible, let app = main.delegate as? Application else { exit(1) }
                _ = app.applicationShouldHandleReopen(NSApp,hasVisibleWindows:true)
                guard main.isVisible else { print("Main window did not reopen"); exit(1) }
                print("Main window restored while Settings stayed open")
                guard let settingsView = web as? SidebarWebView else { exit(1) }
                @MainActor func drag(_ x: CGFloat, _ y: CGFloat) -> Bool {
                    settingsView.isDragPoint(NSPoint(x:x, y:web.isFlipped ? y : web.bounds.height-y))
                }
                guard drag(80,200), drag(80,82), drag(150,60), !drag(80,60), !drag(80,100), !drag(80,web.bounds.height - 30),
                      !drag(220,200), !drag(2,200), !drag(16,16) else {
                    print("Incorrect settings drag region"); exit(1)
                }
                guard let side = sidebar as? SidebarWebView, side.frame.height == content.bounds.height else { exit(1) }
                @MainActor func sideDrag(_ x: CGFloat, _ y: CGFloat) -> Bool {
                    side.isDragPoint(NSPoint(x:x, y:side.isFlipped ? y : side.bounds.height-y))
                }
                let gapScript = "(document.querySelector('#library').getBoundingClientRect().bottom + document.querySelector('.app').getBoundingClientRect().top) / 2"
                guard let gapY = try? await side.evaluateJavaScript(gapScript) as? Double,
                      sideDrag(160,20), !sideDrag(220,20), sideDrag(120,gapY), !sideDrag(85,55), !sideDrag(85,95),
                      !sideDrag(80,135), !sideDrag(220,755) else { print("Incorrect main sidebar drag areas"); exit(1) }
                guard (try? await side.evaluateJavaScript("!document.querySelector('#search')") as? Bool) == true else { exit(1) }
                _ = try? await side.evaluateJavaScript("document.getElementById('search-toggle').click()")
                for _ in 0..<40 {
                    try? await Task.sleep(for:.milliseconds(50))
                    if (try? await side.evaluateJavaScript("!!document.querySelector('.source')") as? Bool) == true { break }
                }
                guard (try? await side.evaluateJavaScript("!!document.querySelector('#search') && !!document.querySelector('.source')") as? Bool) == true else {
                    print("On-demand search failed"); exit(1)
                }
                try? await Task.sleep(for:.milliseconds(100))
                let icon = "document.querySelector('.lg-input-icon').getBoundingClientRect().toJSON()"
                guard let box = try? await side.evaluateJavaScript(icon) as? [String:Double],
                      let x = box["x"], let y = box["y"], !sideDrag(x+2,y+2) else { print("Search icon is draggable"); exit(1) }
                _ = try? await side.evaluateJavaScript("document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}))")
                for _ in 0..<20 {
                    try? await Task.sleep(for:.milliseconds(50))
                    if (try? await side.evaluateJavaScript("document.activeElement.id") as? String) == "search-toggle" { break }
                }
                guard (try? await side.evaluateJavaScript("!document.querySelector('#search') && document.activeElement.id === 'search-toggle'") as? Bool) == true else {
                    print("Search focus not restored"); exit(1)
                }
                print("Search, drag exclusion and focus restoration verified")
                print("Full-height main sidebar, empty areas and interactive controls verified")
                print("Settings drag gaps, tabs, traffic lights, content and resize edges verified")
                guard let help = NSApp.helpMenu, let info = help.item(withTitle:"ArfanHtml2 \(app.version)") else {
                    print("Missing Help version item"); exit(1)
                }
                help.performActionForItem(at:help.index(of:info))
                let script = """
                (() => {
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
                await checkDeveloperSettings(web,sidebar:sidebar)
                web.window?.close()
                await checkDevMenu(sidebar,sidebar:true)
                _ = try? await sidebar.evaluateJavaScript("Array.from(document.querySelectorAll('.app')).find(b=>b.textContent==='Contrast').click()")
                try? await Task.sleep(for: .seconds(6))
                if checkingCadence || checkingPrivate { return }
                print("Page did not load"); exit(1)
            }
            print("No settings entries"); exit(1)
        }
        print("No sidebar entries"); exit(1)
    }
}

import Network
@MainActor private var listener: NWListener?
@MainActor func prepareNetworkTest() {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
    do {
        let probe = try NWListener(using:parameters)
        listener = probe
        probe.newConnectionHandler = { _ in print("Unexpected cross-port connection"); exit(1) }
        probe.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+90) { print("UI test timed out"); exit(1) }
    } catch { print(error); exit(1) }
}
