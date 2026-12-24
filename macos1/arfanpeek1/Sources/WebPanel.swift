import AppKit
import WebKit

/// Lets the owner see keys before the page does.
final class PanelWindow: NSWindow {
    var onKey: ((UInt16) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.command,.shift,.option,.control]).isEmpty, onKey?(event.keyCode) == true { return }
        super.sendEvent(event)
    }
}

/// A window of the app's own, drawn by one of the pages in Resources/Web. It shares nothing with the web pages the app
/// shows: no storage, no network, and it goes nowhere else. The page gets its data through render(state) and answers
/// with {action, …} messages.
@MainActor final class WebPanel: NSObject, WKNavigationDelegate {
    let window: PanelWindow
    let web: WKWebView
    var onAction: (String, [String:Any]) -> Void = { _, _ in }
    private let html: String
    private var state: [String:Any] = [:]
    private var ready = false
    private var shown: (() -> Void)?

    /// WebKit keeps its message handler alive; this one does not keep the panel.
    private final class Bridge: NSObject, WKScriptMessageHandler {
        weak var owner: WebPanel?
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String:Any], let action = body["action"] as? String else { return }
            owner?.onAction(action, body)
        }
    }

    init(_ page: String, title: String, size: NSSize, minimum: NSSize, script: String? = nil) {
        func resource(_ name: String) -> String {
            Bundle.main.url(forResource:name, withExtension:nil).flatMap { try? String(contentsOf:$0, encoding:.utf8) } ?? ""
        }
        html = resource("Web/\(page).html").replacingOccurrences(of:"/*panel.css*/", with:resource("Web/panel.css"))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let bridge = Bridge()
        config.userContentController.add(bridge, name:"panel")
        if let script { config.userContentController.addUserScript(WKUserScript(source:resource(script), injectionTime:.atDocumentEnd, forMainFrameOnly:true)) }
        window = PanelWindow(contentRect:NSRect(origin:.zero,size:size), styleMask:[.titled,.closable,.resizable], backing:.buffered, defer:false)
        web = WKWebView(frame:NSRect(origin:.zero,size:size), configuration:config)
        super.init()
        bridge.owner = self
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = NSColor(name:nil) { look in // --bg in panel.css
            look.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? NSColor(srgbRed:0x17/255, green:0x21/255, blue:0x30/255, alpha:1)
                : NSColor(srgbRed:0xee/255, green:0xf3/255, blue:0xfa/255, alpha:1)
        }
        window.isReleasedWhenClosed = false
        window.contentMinSize = minimum
        web.underPageBackgroundColor = window.backgroundColor
        web.navigationDelegate = self
        window.contentView = web
        web.loadHTMLString(html, baseURL:nil)
    }

    func render(_ state: [String:Any]) {
        self.state = state
        guard ready else { return }
        web.callAsyncJavaScript("render(state)", arguments:["state":state], in:nil, in:.page) { [weak self] result in
            if case .failure(let error) = result { NSLog("ArfanPeek1: a window could not be drawn: \(error)") }
            guard let self, let shown = self.shown else { return }
            self.shown = nil
            shown()
        }
    }
    /// Calls back once the page has drawn its state, so a window never opens blank.
    func whenDrawn(_ action: @escaping () -> Void) { if ready { action() } else { shown = action } }
    @discardableResult func run(_ script: String, _ arguments: [String:Any] = [:]) async -> Any? {
        try? await web.callAsyncJavaScript(script, arguments:arguments, in:nil, contentWorld:.page)
    }

    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.absoluteString == "about:blank" && action.navigationType == .other ? .allow : .cancel)
    }
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { ready = true; render(state) }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { ready = false; view.loadHTMLString(html, baseURL:nil) }
}

/// Finds room for a window next to a page.
enum Beside {
    static let gap: CGFloat = 12

    /// On the right when it fits, narrowed if that is enough; otherwise left, below or above. With no room on any side,
    /// the smallest window in the screen corner that hides the least of the page, and not the picked element if possible.
    static func place(_ size: NSSize, minimum: NSSize, page: NSRect, element: NSRect, in area: NSRect) -> NSRect {
        let least = NSSize(width:min(minimum.width, area.width), height:min(minimum.height, area.height))
        func fit(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(value, high)) }
        /// Along the side of the page: level with its top left, moved to stay on screen.
        func x(_ width: CGFloat) -> CGFloat { fit(page.minX, area.minX, area.maxX - width) }
        func y(_ height: CGFloat) -> CGFloat { fit(page.maxY - height, area.minY, area.maxY - height) }
        let height = min(size.height, area.height), width = min(size.width, area.width)

        let right = min(width, area.maxX - page.maxX - gap), left = min(width, page.minX - gap - area.minX)
        if right >= least.width { return NSRect(x:page.maxX + gap, y:y(height), width:right, height:height).integral }
        if left >= least.width { return NSRect(x:page.minX - gap - left, y:y(height), width:left, height:height).integral }
        let below = min(height, page.minY - gap - area.minY), above = min(height, area.maxY - page.maxY - gap)
        if below >= least.height { return NSRect(x:x(width), y:page.minY - gap - below, width:width, height:below).integral }
        if above >= least.height { return NSRect(x:x(width), y:page.maxY + gap, width:width, height:above).integral }

        func hidden(_ frame: NSRect, _ what: NSRect) -> CGFloat { let both = frame.intersection(what); return both.isNull ? 0 : both.width * both.height }
        let corners = [(area.maxX - least.width, area.maxY - least.height), (area.maxX - least.width, area.minY),
                       (area.minX, area.maxY - least.height), (area.minX, area.minY)].map { NSRect(origin:NSPoint(x:$0.0,y:$0.1), size:least) }
        return corners.enumerated().min { a, b in
            let one = (hidden(a.element, page).rounded(), hidden(a.element, element).rounded(), a.offset)
            return one < (hidden(b.element, page).rounded(), hidden(b.element, element).rounded(), b.offset)
        }!.element.integral
    }
}
