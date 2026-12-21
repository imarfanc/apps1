import AppKit
import WebKit

// The only native child is the page. Keep the Rune toggle reachable when collapsed.
private final class PageHost: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if frame.minX == 0 && local.x < 115 && local.y < 36 { return nil }
        return super.hitTest(point)
    }
    override func layout() {
        super.layout()
        guard frame.minX == 0 else { layer?.mask = nil; return }
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addRoundedRect(in: CGRect(x: -10, y: -10, width: 125, height: 46), cornerWidth: 10, cornerHeight: 10)
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = path
        mask.fillRule = .evenOdd
        layer?.mask = mask
    }
}
private typealias Check = @convention(c) (UnsafePointer<CChar>, UInt16) -> Bool
@MainActor private final class Page: NSObject, WKNavigationDelegate, WKUIDelegate {
    static let shared = Page()
    let host = PageHost()
    var web: WKWebView?
    var port: UInt16 = 0
    var check: Check?
    func valid(_ url: URL?) -> Bool {
        guard let url, let check else { return false }
        return url.absoluteString.withCString { check($0, port) }
    }
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        if valid(url), !action.shouldPerformDownload {
            if action.targetFrame == nil { view.load(action.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
            return
        }
        if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame, let url,
           ["https", "http"].contains(url.scheme), url.host != "127.0.0.1" { NSWorkspace.shared.open(url) }
        decisionHandler(.cancel)
    }
    func webView(_ view: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(valid(response.response.url) && response.canShowMIMEType ? .allow : .cancel)
    }
    func webView(_ view: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { completionHandler(); return }
        let alert = dialog(message)
        alert.beginSheetModal(for:window) { _ in completionHandler() }
    }
    func webView(_ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { completionHandler(false); return }
        let alert = dialog(message)
        alert.addButton(withTitle:"Cancel")
        alert.beginSheetModal(for:window) { completionHandler($0 == .alertFirstButtonReturn) }
    }
    func webView(_ view: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { completionHandler(nil); return }
        let alert = dialog(prompt)
        let input = NSTextField(frame:NSRect(x:0,y:0,width:300,height:24))
        input.stringValue = defaultText ?? ""
        alert.accessoryView = input
        alert.addButton(withTitle:"Cancel")
        alert.beginSheetModal(for:window) { completionHandler($0 == .alertFirstButtonReturn ? input.stringValue : nil) }
    }
    private func dialog(_ message: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Library page · 127.0.0.1:\(port)"
        alert.informativeText = String(message.prefix(4096))
        alert.addButton(withTitle:"OK")
        return alert
    }
    #if LIVE_TESTS
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        checkTestPage(view: view, host: host, validURL: valid(view.url))
    }
    #endif
}
@MainActor private var page: Page { Page.shared }
@MainActor @_cdecl("page_width") public func resize(_ inset: Double) {
    guard let parent = page.host.superview else { return }
    page.host.frame = NSRect(x: inset, y: 0, width: max(0,parent.bounds.width-inset), height: parent.bounds.height)
    page.host.needsLayout = true
}
@MainActor @_cdecl("page_clear") public func clear() {
    page.web?.stopLoading(); page.web?.removeFromSuperview(); page.web = nil
    page.host.removeFromSuperview()
}
@MainActor @_cdecl("page_open") public func load(_ address: UnsafePointer<CChar>, _ uuid: UnsafePointer<CChar>, _ port: UInt16, _ inset: Double, _ check: @convention(c) (UnsafePointer<CChar>, UInt16) -> Bool) -> Bool {
    guard let parent = NSApp.windows.first(where: { $0.isVisible && $0.title == "ArfanHtml4" })?.contentView,
          let id = UUID(uuidString: String(cString:uuid)), let url = URL(string:String(cString:address)), check(address,port) else { return false }
    clear()
    page.port = port; page.check = check
    page.host.wantsLayer = true; page.host.layer?.zPosition = 10
    page.host.autoresizingMask = [.width,.height]
    parent.addSubview(page.host, positioned: .above, relativeTo: nil)
    resize(inset)
    let config = WKWebViewConfiguration()
    config.websiteDataStore = WKWebsiteDataStore(forIdentifier:id)
    let web = WKWebView(frame:page.host.bounds, configuration:config)
    web.uiDelegate = page
    web.navigationDelegate = page; web.allowsBackForwardNavigationGestures = true
    web.autoresizingMask = [.width,.height]
    page.host.addSubview(web); page.web = web
    // Install the rules before the first navigation; never fall back to an unrestricted load.
    let authority = port == 80 ? "127[.]0[.]0[.]1" : "127[.]0[.]0[.]1:\(port)"
    let rules = """
    [
      {"trigger":{"url-filter":".*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^http://\(authority)/"},"action":{"type":"ignore-previous-rules"}},
      {"trigger":{"url-filter":"^ws://\(authority)/"},"action":{"type":"ignore-previous-rules"}},
      {"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}},
      {"trigger":{"url-filter":"^blob:http://\(authority)/"},"action":{"type":"ignore-previous-rules"}}
    ]
    """
    WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"library-local-\(port)", encodedContentRuleList:rules) { [weak web] list, error in
        guard let web, web === page.web else { return }
        guard let list else {
            let alert = NSAlert()
            alert.messageText = "Library page blocked"
            alert.informativeText = error?.localizedDescription ?? "WebKit could not install the network rules."
            if let window = web.window { alert.beginSheetModal(for:window) }
            return
        }
        web.configuration.userContentController.add(list)
        web.load(URLRequest(url:url))
    }
    return true
}

// Track in screen coordinates: moving the window must not reset the drag distance.
@MainActor @_cdecl("install_controls") public func installControls(_ toggle: @escaping @convention(c) () -> Void) {
    var start: (window: NSWindow, mouse: NSPoint, origin: NSPoint)?
    var moved = false
    NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown,.leftMouseDragged,.leftMouseUp,.keyDown]) { event in
        if event.type == .keyDown {
            if event.modifierFlags.intersection([.command,.option,.shift,.control]) == .command && event.charactersIgnoringModifiers == "q" {
                NSApp.terminate(nil); return nil
            }
            return event
        }
        if event.type == .leftMouseDown {
            start = nil
            guard let window = event.window, window.title == "ArfanHtml4", let view = window.contentView else { return event }
            let p = view.convert(event.locationInWindow, from: nil)
            let y = view.isFlipped ? p.y : view.bounds.height - p.y
            guard (77..<107).contains(p.x), (5..<31).contains(y) else { return event }
            start = (window,window.convertPoint(toScreen:event.locationInWindow),window.frame.origin); moved = false
            return nil
        }
        guard let press = start else { return event }
        let mouse = press.window.convertPoint(toScreen:event.locationInWindow)
        let dx = mouse.x - press.mouse.x, dy = mouse.y - press.mouse.y
        moved = moved || hypot(dx,dy) >= 4
        if event.type == .leftMouseUp {
            start = nil
            if !moved { toggle() }
        } else if moved && !press.window.styleMask.contains(.fullScreen) {
            press.window.setFrameOrigin(NSPoint(x:press.origin.x+dx,y:press.origin.y+dy))
        }
        return nil
    }
}
