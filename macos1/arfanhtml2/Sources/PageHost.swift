import AppKit
import WebKit

// Keep the sidebar toggle reachable when collapsed.
private final class PageHost: NSView {
    override var isFlipped: Bool { true }
    private var needsCorner: Bool {
        frame.minX == 0 && superview?.subviews.contains { $0 is CornerGrip && !$0.isHidden } == true
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if frame.minX == 0, window?.styleMask.contains(.fullScreen) == true,
           let toggle = superview?.subviews.first(where: { $0 is SidebarToggle }),
           !toggle.isHidden, toggle.frame.contains(point) { return nil }
        if needsCorner && local.x < CornerGrip.size.width && local.y < CornerGrip.size.height { return nil }
        return super.hitTest(point)
    }
    override func layout() {
        super.layout()
        guard needsCorner else { layer?.mask = nil; return }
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
    private(set) var web: WKWebView?
    private var library: Library?
    private var entryURL: URL?
    private var appPath = ""
    var onAppLink: ((Library,String) -> Void)?
    private var rulesInstalled = false
    private var speechApp: SpeechApp?
    private var login: ShooLogin?
    var sessions = SpeechSessions()
    private let failure = NSStackView()
    private let message = NSTextField(wrappingLabelWithString:"")

    override init() {
        super.init()
        failure.orientation = .vertical
        failure.spacing = 12
        failure.isHidden = true
        message.alignment = .center
        failure.addArrangedSubview(message)
        failure.addArrangedSubview(NSButton(title:"Reload Page",target:self,action:#selector(reload)))
        host.addSubview(failure)
        failure.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            failure.centerXAnchor.constraint(equalTo:host.centerXAnchor),
            failure.centerYAnchor.constraint(equalTo:host.centerYAnchor),
            failure.widthAnchor.constraint(lessThanOrEqualTo:host.widthAnchor, multiplier:0.9)
        ])
    }
    private var port: UInt16 { library?.port ?? 0 }
    private func valid(_ url: URL?) -> Bool {
        guard let url, let library else { return false }
        return library.allows(url) && url.path(percentEncoded:true).hasPrefix(appPath)
    }
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        // A sign-out or rejected token only clears the current trusted app's session.
        if let speechApp, let library, url == library.resolve(speechApp.id + "/native-signout") {
            if view === web, view.url == entryURL, action.sourceFrame.isMainFrame, action.targetFrame?.isMainFrame == true {
                login?.cancel(); login = nil
                sessions.set(nil, for:speechApp)
            }
            decisionHandler(.cancel)
            return
        }
        if let speechApp, let library, url == library.resolve(speechApp.id + "/native-google") {
            decisionHandler(.cancel)
            guard view === web, view.url == entryURL, action.sourceFrame.isMainFrame,
                  action.targetFrame?.isMainFrame == true, action.navigationType == .linkActivated,
                  !action.shouldPerformDownload, let window = view.window, login == nil else { return }
            // A single clicked link, not a script message handler or an arbitrary URL opener.
            let flow = ShooLogin(window:window,app:speechApp)
            login = flow
            flow.start(library) { [weak self, weak view] identity, error in
                guard let self, let view, self.web === view, view.url == self.entryURL else { return }
                self.login = nil
                self.sessions.set(identity, for:speechApp)
                self.deliverLogin(to:view, error:error)
            }
            return
        }
        if valid(url), !action.shouldPerformDownload {
            if action.targetFrame?.isMainFrame != false { login?.cancel(); login = nil }
            if action.targetFrame == nil { view.load(action.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
            return
        }
        if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame, let url,
           let library, !action.shouldPerformDownload {
            // A clicked link to a sibling opens in that app’s own store, never in this view.
            if library.allows(url), let path = Library.relativePath(url.path(percentEncoded:true)) {
                onAppLink?(library,path)
            } else if Library.canOpenExternally(url) { NSWorkspace.shared.open(url) }
        }
        decisionHandler(.cancel)
    }
    func webView(_ view: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(valid(response.response.url) && response.canShowMIMEType ? .allow : .cancel)
    }
    // Only the trusted recorder's top-level page may ask the user for microphone access.
    func webView(_ view: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        guard speechApp == .spool, type == .microphone, frame.isMainFrame, view === web,
              view.url == entryURL, origin.host == "127.0.0.1", origin.port == Int(port) else {
            decisionHandler(.deny); return
        }
        decisionHandler(.prompt)
    }
    func webView(_ view: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { completionHandler(); return }
        let alert = dialog(message)
        alert.beginSheetModal(for:window) { _ in completionHandler() }
    }
    func webView(_ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { completionHandler(false); return }
        let alert = dialog(message)
        alert.addButton(withTitle:"Cancel")
        alert.beginSheetModal(for:window) { completionHandler($0 == .alertFirstButtonReturn) }
    }
    func webView(_ view: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (String?) -> Void) {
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
    private func showFailure(_ view: WKWebView, _ text: String) {
        guard view === web else { return }
        view.isHidden = true
        message.stringValue = text
        failure.isHidden = false
    }
    private func failed(_ view: WKWebView, _ error: Error) {
        let reason = error as NSError
        if reason.domain == NSURLErrorDomain && reason.code == NSURLErrorCancelled { return }
        showFailure(view, "Couldn’t load the page. Check the library folder and try again.")
    }
    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(view,error)
    }
    func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(view,error)
    }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
        showFailure(view,"The page stopped responding. Reload it to continue.")
    }
    @objc func reload() {
        // Only reload a viewer after its network rules were installed successfully.
        guard let web, rulesInstalled, let entryURL else { return }
        failure.isHidden = true
        web.isHidden = false
        if valid(web.url), web.reload() != nil { return }
        web.load(URLRequest(url:entryURL))
    }
    private func deliverLogin(to view: WKWebView, error: String? = nil) {
        guard view === web, let entryURL, view.url == entryURL, let speechApp else { return }
        let token = sessions.token(for:speechApp)
        guard token != nil || error != nil else { return }
        view.callAsyncJavaScript("""
            if (location.href === entry) window.dispatchEvent(new CustomEvent('\(speechApp.rawValue)-login', {detail:{token,error}}));
            """, arguments:["entry":entryURL.absoluteString, "token":token ?? "", "error":error ?? ""],
            in:nil,in:.page,completionHandler:nil)
    }
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        deliverLogin(to:view)
        #if LIVE_TESTS
        checkTestPage(view: view, host: host, validURL: valid(view.url))
        #endif
    }
    func resize(_ inset: CGFloat) {
        guard let parent = host.superview else { return }
        host.frame = NSRect(x:inset, y:0, width:max(0,parent.bounds.width-inset), height:parent.bounds.height)
        host.needsLayout = true
    }
    func clear() {
        login?.cancel(); login = nil; speechApp = nil
        web?.navigationDelegate = nil
        web?.uiDelegate = nil
        web?.stopLoading(); web?.removeFromSuperview(); web = nil
        library = nil; entryURL = nil; rulesInstalled = false
        failure.isHidden = true
        host.removeFromSuperview()
    }
    func open(_ url: URL, library: Library, id: String, in parent: NSView, inset: CGFloat) {
        guard library.allows(url), let root = library.resolve(id),
              url.path(percentEncoded:true).hasPrefix(root.path(percentEncoded:true) + "/") else { return }
        clear()
        appPath = root.path(percentEncoded:true) + "/"
        self.library = library
        entryURL = url
        let page = self
        page.host.wantsLayer = true; page.host.layer?.zPosition = 10
        page.host.autoresizingMask = [.width,.height]
        parent.addSubview(page.host, positioned: .above, relativeTo: nil)
        resize(inset)
        let config = WKWebViewConfiguration()
        speechApp = SpeechApp.trusted(library,id:id,entry:url)
        if let speechApp { config.applicationNameForUserAgent = speechApp.agent + " ArfanHtml2-Session/1" }
        #if LIVE_TESTS
        config.websiteDataStore = .nonPersistent()
        #else
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier:library.storeID(id))
        #endif
        let web = WKWebView(frame:page.host.bounds, configuration:config)
        web.uiDelegate = page
        web.navigationDelegate = page; web.allowsBackForwardNavigationGestures = true
        web.autoresizingMask = [.width,.height]
        page.host.addSubview(web); page.web = web
        // Install the rules before the first navigation; never fall back to an unrestricted load.
        let authority = port == 80 ? "127[.]0[.]0[.]1" : "127[.]0[.]0[.]1:\(port)"
        // An app may load its own data and library-wide assets, not a sibling’s private files.
        let pathFilter = appPath.map { ".+*?^$()[]{}|".contains($0) ? "[\($0)]" : String($0) }.joined()
        let speech = speechApp.map { #"{"trigger":{"url-filter":"^https://backend1[.]arfanc[.]com/\#($0.apiPattern)$","resource-type":["raw"]},"action":{"type":"ignore-previous-rules"}},"# } ?? ""
        let rules = """
        [
          {"trigger":{"url-filter":".*"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^http://\(authority)\(pathFilter)"},"action":{"type":"ignore-previous-rules"}},
          {"trigger":{"url-filter":"^http://\(authority)\(Library.sharedMount)"},"action":{"type":"ignore-previous-rules"}},
          \(speech)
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
            page.rulesInstalled = true
            web.load(URLRequest(url:url))
        }
    }
}
