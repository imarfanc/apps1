import AppKit
import WebKit

// Keep the sidebar toggle reachable when collapsed.
private final class PageHost: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if frame.minX == 0 && local.x < CornerGrip.size.width && local.y < CornerGrip.size.height { return nil }
        return super.hitTest(point)
    }
    override func layout() {
        super.layout()
        guard frame.minX == 0 else { layer?.mask = nil; return }
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addRoundedRect(in: CGRect(x: -10, y: -10, width: CornerGrip.size.width + 10, height: CornerGrip.size.height + 10), cornerWidth: 10, cornerHeight: 10)
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = path
        mask.fillRule = .evenOdd
        layer?.mask = mask
    }
}
@MainActor final class Page: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let host = PageHost()
    private var web: WKWebView?
    private var library: Library?
    private var port: UInt16 { library?.port ?? 0 }
    private func valid(_ url: URL?) -> Bool {
        guard let url, let library else { return false }
        return library.allows(url)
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
    func resize(_ inset: CGFloat) {
        guard let parent = host.superview else { return }
        host.frame = NSRect(x:inset, y:0, width:max(0,parent.bounds.width-inset), height:parent.bounds.height)
        host.needsLayout = true
    }
    func clear() {
        web?.stopLoading(); web?.removeFromSuperview(); web = nil
        host.removeFromSuperview()
    }
    func open(_ url: URL, library: Library, id: String, in parent: NSView, inset: CGFloat) {
        guard library.allows(url) else { return }
        clear()
        self.library = library
        let page = self
        page.host.wantsLayer = true; page.host.layer?.zPosition = 10
        page.host.autoresizingMask = [.width,.height]
        parent.addSubview(page.host, positioned: .above, relativeTo: nil)
        resize(inset)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier:library.storeID(id))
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
    }
}
