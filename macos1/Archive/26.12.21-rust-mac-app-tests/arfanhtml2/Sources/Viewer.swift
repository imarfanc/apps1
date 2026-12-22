import AppKit
import WebKit

/// The page fills the entire right pane, including its top edge.
final class Viewer: NSViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    var catalog: Catalog?
    private var source: PreviewServer { app?.source ?? .python }
    private(set) var app: HtmlApp?
    private var back: [URL] = [], forward: [URL] = []
    var canGoBack: Bool { web.canGoBack || !back.isEmpty }
    var canGoForward: Bool { web.canGoForward || !forward.isEmpty }
    var current: URL? { web.url.flatMap { source.isPage($0) ? $0 : nil } }
    var onAddressChange: () -> Void = {}
    private var addressObservation: NSKeyValueObservation?
    private(set) var web: WKWebView!
    /// Called when a page opens, with the app it belongs to, also after Back and Forward.
    var onShow: (HtmlApp) -> Void = { _ in }
    override func loadView() {
        let size = NSSize(width: Config.windowWidth - Config.sidebarWidth, height: Config.windowHeight)
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        view = root
        replaceWebView(for: nil)
    }

    private func replaceWebView(for next: HtmlApp?) {
        addressObservation = nil
        web?.navigationDelegate = nil
        web?.uiDelegate = nil
        web?.stopLoading()
        web?.removeFromSuperview()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = next.map { WKWebsiteDataStore(forIdentifier: $0.storeID) } ?? .nonPersistent()
        config.preferences.isElementFullscreenEnabled = true
        config.applicationNameForUserAgent = "ArfanHtml2/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")"
        web = WKWebView(frame: view.bounds, configuration: config)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self; web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isInspectable = true  // right-click › Inspect Element, as in a browser
        view.addSubview(web)
        addressObservation = web.observe(\.url, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.onAddressChange() }
        }
    }

    // WebKit owns navigation within a page. Keep URL history across changes of data store.
    func open(_ next: HtmlApp, at url: URL, recording: Bool = true) {
        guard next.source.isPage(url) else { return }
        if recording { forward.removeAll() }
        if app?.storeID != next.storeID {
            if recording, let current {
                back += web.backForwardList.backList.map(\.url).filter(source.isPage)
                back.append(current)
            }
            replaceWebView(for: next)
        }
        app = next
        web.load(URLRequest(url: url))
    }

    func go(_ backwards: Bool) {
        if backwards && web.canGoBack { web.goBack(); return }
        if !backwards && web.canGoForward { web.goForward(); return }
        guard let current else { return }
        while let address = backwards ? back.popLast() : forward.popLast() {
            guard let next = catalog?.owner(of: address) else { continue }
            if backwards {
                forward += web.backForwardList.forwardList.reversed().map(\.url).filter(source.isPage)
                forward.append(current)
            } else {
                back += web.backForwardList.backList.map(\.url).filter(source.isPage)
                back.append(current)
            }
            open(next, at: address, recording: false)
            return
        }
    }

    func showMessage(_ title: String, detail: String) {
        if app != nil { replaceWebView(for: nil) }
        app = nil
        onAddressChange()
        back.removeAll(); forward.removeAll()
        let escape = { (s: String) in s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        view.window?.title = "ArfanHtml2"
        web.loadHTMLString("""
        <!doctype html><meta charset="utf-8"><style>
        :root { color-scheme: light dark; font: 14px -apple-system, system-ui; }
        body { margin: 0; height: 100vh; display: grid; place-items: center; background: Canvas; color: CanvasText; }
        main { max-width: 460px; padding: 24px; text-align: center; } h1 { font-size: 20px; font-weight: 600; margin: 0 0 8px; }
        p { margin: 0; opacity: .65; line-height: 1.5; }
        </style><main><h1>\(escape(title))</h1><p>\(escape(detail))</p></main>
        """, baseURL: nil)
    }

    // MARK: Links and downloads

    /// What a page may do with an address: stay here, go to the default browser (or Mail), or nothing.
    enum Way: Equatable { case here, outside, nowhere }
    static func way(_ url: URL, source: PreviewServer, mainFrame: Bool, clicked: Bool) -> Way {
        if source.isPage(url) { return .here }
        if PreviewServer.allCases.contains(where: { url.host == $0.base.host && url.port == $0.port }) { return .nowhere }
        switch url.scheme?.lowercased() {
        case "http", "https": return mainFrame && clicked ? .outside : .nowhere
        case "mailto", "tel": return mainFrame && clicked ? .outside : .nowhere
        default: return .nowhere  // file: and other apps' addresses
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.shouldPerformDownload {
            let allowed = source.isPage(url) && action.sourceFrame.isMainFrame
            decisionHandler(allowed ? .download : .cancel)
            return
        }
        // Only the isolated, nonpersistent status view uses loadHTMLString.
        if app == nil && url.absoluteString == "about:blank" { decisionHandler(.allow); return }
        // A link with target="_blank" has no frame yet; createWebViewWith takes it from here.
        guard let frame = action.targetFrame else { decisionHandler(action.sourceFrame.isMainFrame && action.navigationType == .linkActivated ? .allow : .cancel); return }
        let way = Self.way(url, source: source, mainFrame: frame.isMainFrame, clicked: action.navigationType == .linkActivated)
        if frame.isMainFrame, let next = catalog?.owner(of: url), next.id != app?.id {
            decisionHandler(.cancel)
            open(next, at: url)
            return
        }
        if way == .outside { NSWorkspace.shared.open(url) }
        decisionHandler(way == .here ? .allow : .cancel)
    }

    /// A link or script that asks for a new window: an app's own page opens here, a website in the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        switch Self.way(url, source: source, mainFrame: true, clicked: action.navigationType == .linkActivated) {
        case .here: if source.isPage(url) { webView.load(action.request) }
        case .outside: NSWorkspace.shared.open(url)
        case .nowhere: break
        }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard let url = response.response.url else { decisionHandler(.cancel); return }
        if app == nil && url.absoluteString == "about:blank" { decisionHandler(.allow); return }
        guard source.isPage(url) else { decisionHandler(.cancel); return }
        decisionHandler(response.canShowMIMEType ? .allow : (response.isForMainFrame ? .download : .cancel))
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void) {
        decisionHandler(.cancel)
    }

    /// Only verified library downloads reach the save panel.
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard let url = response.url, source.isPage(url) else { completionHandler(nil); return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename
        guard let window = view.window else { completionHandler(nil); return }
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let url = panel.url else { completionHandler(nil); return }
            // The panel has already asked about replacing a file, and a download won't write over one.
            if FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            completionHandler(url)
        }
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        alert("The file couldn’t be saved", error.localizedDescription) { _ in }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let app else { return }
        view.window?.title = app.name
        onShow(app)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled, webView === web else { return }
        showMessage("Couldn’t open this page", detail: "Check the selected server in Rex and press ⌘R. " + error.localizedDescription)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showMessage("This app stopped", detail: "Its page ran out of memory or crashed. Pick it again in the sidebar.")
    }

    // MARK: What pages ask for

    private func alert(_ title: String, _ detail: String = "", cancel: Bool = false, field: NSTextField? = nil, then: @escaping (Bool) -> Void) {
        guard let window = view.window else { then(false); return }
        let box = NSAlert()
        box.messageText = title; box.informativeText = detail
        box.addButton(withTitle: "OK")
        if cancel { box.addButton(withTitle: "Cancel") }
        if let field { box.accessoryView = field; box.window.initialFirstResponder = field }
        box.beginSheetModal(for: window) { then($0 == .alertFirstButtonReturn) }
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        alert(message) { _ in completionHandler() }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        alert(message, cancel: true, then: completionHandler)
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        alert(prompt, cancel: true, field: field) { completionHandler($0 ? field.stringValue : nil) }
    }

    /// A page's file input (<input type="file">) opens the Mac's file picker, attached to the window.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard let window = view.window else { completionHandler(nil); return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.beginSheetModal(for: window) { completionHandler($0 == .OK ? panel.urls : nil) }
    }
}
