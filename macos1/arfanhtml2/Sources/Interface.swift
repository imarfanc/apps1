import AppKit
import WebKit

// WebKit supplies the native Inspect Element action, including the clicked DOM node.
// Local inspection uses SPI; public isInspectable is for the Safari fallback only.
extension WKWebView {
    var localInspector: NSObject? {
        let getter = NSSelectorFromString("_inspector")
        guard responds(to:getter), configuration.preferences.responds(to:NSSelectorFromString("_setDeveloperExtrasEnabled:")) else { return nil }
        return perform(getter)?.takeUnretainedValue() as? NSObject
    }

    func setDevMode(_ enabled: Bool) {
        let preferences = configuration.preferences
        if !enabled {
            isInspectable = false
            let close = NSSelectorFromString("close")
            if let inspector = localInspector, inspector.responds(to:close) { inspector.perform(close) }
        }
        if preferences.responds(to:NSSelectorFromString("_setDeveloperExtrasEnabled:")) {
            preferences.setValue(enabled,forKey:"developerExtrasEnabled")
        }
    }
}

// Use native window dragging only in the gaps between the HTML sidebar controls.
final class SidebarWebView: WKWebView {
    private var sidebarWidth: CGFloat = 0
    private var controls: [CGRect] = []

    func updateDragRegion(_ rows: [[Double]]) {
        guard let first = rows.first, rows.allSatisfy({ $0.count == 4 }) else { return }
        sidebarWidth = first[2]
        controls = rows.dropFirst().map { CGRect(x:$0[0], y:$0[1], width:$0[2], height:$0[3]) }
    }

    func isDragPoint(_ point: NSPoint) -> Bool {
        guard let window, !window.styleMask.contains(.fullScreen),
              bounds.insetBy(dx: 5, dy: 5).contains(point) else { return false }
        let css = CGPoint(x:point.x, y:isFlipped ? point.y : bounds.height - point.y)
        guard css.x < sidebarWidth, !controls.contains(where: { $0.contains(css) }) else { return false }
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = window.standardWindowButton(kind), button.convert(button.bounds, to:self).contains(point) { return false }
        }
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let event = NSApp.currentEvent, event.type == .leftMouseDown, !event.modifierFlags.contains(.control),
           isDragPoint(convert(point, from:superview)) { return self }
        return super.hitTest(point)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control), isDragPoint(convert(event.locationInWindow, from:nil)) else { super.mouseDown(with:event); return }
        window?.performDrag(with:event)
    }
}

// WKUserContentController retains its handler; do not let it retain the view owner.
@MainActor private final class Bridge: NSObject, WKScriptMessageHandler {
    weak var owner: Interface?
    init(_ owner: Interface) { self.owner = owner }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        owner?.receive(message)
    }
}

// Never share configuration or handlers with the library page.
@MainActor final class Interface: NSObject, WKNavigationDelegate {
    let document: URL
    let web: SidebarWebView
    let actions: Set<String>
    private var ready = false
    init(_ filename: String, actions: Set<String>) {
        self.actions = actions
        let root = Bundle.main.resourceURL!.appendingPathComponent("Web").appendingPathComponent(filename)
        document = root.appendingPathComponent(filename + ".html")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        web = SidebarWebView(frame:.zero, configuration:config)
        // Stay invisible until the first render so launch shows no white flash in dark mode.
        web.alphaValue = 0
        super.init()
        web.navigationDelegate = self
        web.configuration.userContentController.add(Bridge(self), name: "libraryUI")
        web.loadFileURL(document, allowingReadAccessTo: root)
    }
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == document.absoluteString ? .allow : .cancel)
    }
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        ready = view.url?.absoluteString == document.absoluteString
        if ready {
            // Report only visible controls, including rows changed by filtering or scrolling.
            web.evaluateJavaScript("""
            (() => {
                let pending = false;
                function measure() {
                    pending = false;
                    const side = document.querySelector('aside') || document.body;
                    const rects = [side, ...side.querySelectorAll('button, a, input, select, textarea, .lg-input, .lg-select')]
                      .map(node => node.getBoundingClientRect())
                      .filter(r => r.bottom > 0 && r.top < innerHeight && r.width > 0)
                      .map(r => [r.left, r.top, r.width, r.height]);
                    window.webkit.messageHandlers.libraryUI.postMessage({action:'dragRegion', rects});
                }
                function schedule() {
                    if (!pending) requestAnimationFrame(measure);
                    pending = true;
                }
                new MutationObserver(schedule).observe(document.body, {childList:true, subtree:true});
                new ResizeObserver(schedule).observe(document.body);
                window.addEventListener('resize', schedule);
                document.addEventListener('scroll', schedule, true);
                measure();
            })()
            """)
        }
        render()
    }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
        ready = false
        view.loadFileURL(document, allowingReadAccessTo: document.deletingLastPathComponent())
    }
    func render() {
        guard ready, let state else { return }
        web.callAsyncJavaScript("window.render(state)", arguments: ["state":state], in:nil, in:.page) { [weak self] _ in
            self?.web.alphaValue = 1
        }
    }
    fileprivate func receive(_ message: WKScriptMessage) {
        guard ready, message.webView === web, message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.absoluteString == document.absoluteString,
              web.url?.absoluteString == document.absoluteString,
              let body = message.body as? [String:Any], let action = body["action"] as? String else { return }
        if action == "dragRegion", let rows = body["rects"] as? [[Double]] {
            web.updateDragRegion(rows)
            return
        }
        guard actions.contains(action) else { return }
        onAction(action,body)
    }
    var onAction: (String,[String:Any]) -> Void = { _,_ in }
    var state: [String:Any]? { didSet { render() } }
}
