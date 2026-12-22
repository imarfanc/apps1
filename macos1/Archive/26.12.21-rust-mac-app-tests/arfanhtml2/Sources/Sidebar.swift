import AppKit
import WebKit

/// Takes a click even while another app is in front or the open page has the keyboard, as Finder's sidebar does.
/// An ordinary web view spends that first click on coming to the front.
final class SidebarWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The sidebar: Resources/Web/sidebar.html in a web view, over the Mac's own sidebar material.
/// The app sends `state` to `window.receive` whenever the list or the open app changes; the page sends `ready`,
/// `open` (with an app's id), `openFolder` through the `app` message handler.
final class Sidebar: NSViewController, WKScriptMessageHandler, WKNavigationDelegate {
    private let document = Bundle.main.resourceURL!.appendingPathComponent("Web/sidebar.html")
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == document.absoluteString ? .allow : .cancel)
    }
    var onDrawer: (Bool) -> Void = { _ in }
    var rail = UserDefaults.standard.bool(forKey: "sidebarRail")
    func toggleDrawer() {
        web.window?.makeFirstResponder(web)
        web.evaluateJavaScript("window.toggleDrawer()")
    }
    func place(in host: NSView, expanded: Bool, hidden: Bool) {
        let parent = rail ? host : view
        if web.superview !== parent {
            web.removeFromSuperview()
            if rail { host.addSubview(web) }
            else { parent.addSubview(web) }
        }
        web.isHidden = rail && hidden
        web.autoresizingMask = rail ? [.height] : [.width, .height]
        web.frame = rail ? NSRect(x: 0, y: 0, width: expanded ? 324 : 64, height: host.bounds.height) : parent.bounds
    }
    var onLibrary: (PreviewServer) -> Void = { _ in }
    var onCopy: () -> Bool = { false }
    var onFolder: () -> Void = {}
    var onOpen: (String, String?) -> Void = { _, _ in }
    var onServer: (String) -> Void = { _ in }
    var onBackgroundPress: () -> Void = {}
    private var web: SidebarWebView!
    var panelVisible = true { didSet { send() } }
    func renderedApps() async throws -> Bool {
        guard ready, web.window != nil, !web.isHiddenOrHasHiddenAncestor else { return false }
        return try await web.evaluateJavaScript("document.querySelectorAll('#list .app').length > 0 && document.body.clientWidth > 0") as? Bool == true
    }
    private var ready = false
    private var state: [String: Any] = [:]

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "app")
        web = SidebarWebView(frame: NSRect(x: 0, y: 0, width: Config.sidebarWidth, height: Config.windowHeight), configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        let root = Bundle.main.resourceURL!.appendingPathComponent("Web")
        web.navigationDelegate = self
        web.loadFileURL(document, allowingReadAccessTo: root)
        view = NSView(frame: web.frame)
        web.autoresizingMask = [.width, .height]
        view.addSubview(web)
    }

    func show(source: PreviewServer, open: String?, problem: String?, catalog: Catalog?, page: String?, address: URL?, busy: Bool, serverReady: Bool?) {
        state = ["type": "state", "folder": source.folder, "apps": catalog?.rows.map(\.message) ?? [], "open": open ?? "", "problem": problem ?? "",
                 "library": source.libraryName, "libraries": PreviewServer.allCases.map(\.libraryName), "mode": catalog?.mode ?? "folder", "page": page ?? "",
                 "address": address?.absoluteString ?? "", "server": true, "busy": busy, "running": serverReady == true, "checking": serverReady == nil]
        send()
    }

    private func send() {
        guard ready, !state.isEmpty else { return }
        state["rail"] = rail
        state["panelVisible"] = panelVisible
        web.callAsyncJavaScript("window.receive(state)", arguments: ["state": state], in: nil, in: .page)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === web, message.frameInfo.isMainFrame, message.frameInfo.request.url?.absoluteString == document.absoluteString, web.url?.absoluteString == document.absoluteString, let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "backgroundPress": onBackgroundPress()
        case "ready": ready = true; send()
        case "open": if let id = body["id"] as? String { onOpen(id, body["page"] as? String) }
        case "startServer", "openBrowser", "openLibrary": onServer(type)
        case "copyURL":
            web.evaluateJavaScript("window.copyResult(\(onCopy()))")
        case "openFolder": onFolder()
        case "drawer":
            if rail, let open = body["open"] as? Bool { onDrawer(open) }
        case "switchLibrary":
            if let id = body["id"] as? String, let source = PreviewServer.allCases.first(where: { $0.libraryName == id }) { onLibrary(source) }
        default: break
        }
    }
}
