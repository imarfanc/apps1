import AppKit
import WebKit

// Never share configuration or handlers with the library page.
@MainActor final class Interface: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let document: URL
    let web: WKWebView
    let actions: Set<String>
    private var ready = false
    init(_ filename: String, actions: Set<String>) {
        self.actions = actions
        let root = Bundle.main.resourceURL!.appendingPathComponent("Web").appendingPathComponent(filename)
        document = root.appendingPathComponent(filename + ".html")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.configuration.userContentController.add(self, name: "libraryUI")
        web.loadFileURL(document, allowingReadAccessTo: root)
    }
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == document.absoluteString ? .allow : .cancel)
    }
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        ready = view.url?.absoluteString == document.absoluteString
        render()
    }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
        ready = false
        view.loadFileURL(document, allowingReadAccessTo: document.deletingLastPathComponent())
    }
    func render() {
        guard ready, let state else { return }
        web.callAsyncJavaScript("window.render(state)", arguments: ["state":state], in:nil, in:.page)
    }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard ready, message.webView === web, message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.absoluteString == document.absoluteString,
              web.url?.absoluteString == document.absoluteString,
              let body = message.body as? [String:Any], let action = body["action"] as? String,
              actions.contains(action), let data = try? JSONSerialization.data(withJSONObject: body),
              let callback else { return }
        String(decoding:data,as:UTF8.self).withCString { callback($0) }
    }
}
@MainActor private var callback: (@convention(c) (UnsafePointer<CChar>) -> Void)?
@MainActor private var state: [String:Any]?
@MainActor private var sidebar: Interface?
@MainActor private var settings: Interface?
@MainActor private var panel: NSWindow?

@MainActor @_cdecl("install_ui") public func installUI(_ action: @escaping @convention(c) (UnsafePointer<CChar>) -> Void, _ width: Double) {
    attachUI(action,width,attempts:50)
}
@MainActor private func attachUI(_ action: @escaping @convention(c) (UnsafePointer<CChar>) -> Void, _ width: Double, attempts: Int) {
    callback = action
    DispatchQueue.main.asyncAfter(deadline:.now() + 0.1) {
        guard let parent = NSApp.windows.first(where: { $0.title == "ArfanHtml4" && $0.isVisible })?.contentView else {
            guard attempts > 1 else { NSLog("Could not attach the sidebar to ArfanHtml4"); return }
            attachUI(action,width,attempts:attempts-1); return
        }
        let ui = Interface("sidebar", actions:["settings","refresh","switch","finder","open"])
        sidebar = ui
        let web = ui.web
        web.frame = NSRect(x:0,y:parent.isFlipped ? 38 : 0,width:width,height:parent.bounds.height-38)
        web.autoresizingMask = [.height,.maxXMargin]
        web.wantsLayer = true
        web.layer?.zPosition = 5
        web.isHidden = state?["hidden"] as? Bool == true
        parent.addSubview(web, positioned:.above, relativeTo:nil)
        #if LIVE_TESTS
        testInterface(web) { settings?.web }
        #endif
    }
}
@MainActor @_cdecl("update_ui") public func updateUI(_ json: UnsafePointer<CChar>) {
    guard let data = String(cString:json).data(using:.utf8), let value = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { return }
    var presentation = value
    presentation["version"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    state = presentation
    sidebar?.web.isHidden = value["hidden"] as? Bool == true
    sidebar?.render(); settings?.render()
}
@MainActor @_cdecl("show_settings") public func showSettings() {
    if let panel { panel.makeKeyAndOrderFront(nil); return }
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:718,height:460),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
    window.title = "Settings"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.minSize = NSSize(width:570,height:340)
    window.isReleasedWhenClosed = false
    let ui = Interface("settings", actions:["add","remove","run"])
    settings = ui; panel = window
    window.contentView = ui.web
    window.center(); window.makeKeyAndOrderFront(nil)
}
