import AppKit
import JavaScriptCore
import WebKit

/// A normal Mac window with its title bar hidden, made the way arfanhtml2's Window.swift does it.
/// The buttons are hidden too; ⌘W and ⌘M do their work.
/// It can't be dragged, on purpose: presets set where it goes. The edges still resize it.
final class PageWindow: NSWindow {
    static let nextPresetKey = String(UnicodeScalar(NSRightArrowFunctionKey)!)

    init(size: NSSize) {
        super.init(contentRect:NSRect(origin:.zero,size:size),
            styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView], backing:.buffered, defer:false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        for button in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] { standardWindowButton(button)?.isHidden = true }
        minSize = NSSize(width:200,height:150)
        isReleasedWhenClosed = false
        isMovable = false
    }
    /// A page can swallow shortcuts it handles itself. It must not swallow these, so they skip the menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command,.shift,.option,.control])
        if attachedSheet == nil {
            let action: Selector? = switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
            case ([.command,.shift], "c"): #selector(Application.pickElement)
            case ([.command,.shift], "i"): #selector(Application.inspectPage)
            case ([.command], "w"): #selector(Application.closePage)
            case ([.command], "m"): #selector(Application.minimizePage)
            case ([.command,.option], Self.nextPresetKey): #selector(Application.nextPreset)
            default: nil
            }
            if let action, NSApp.sendAction(action, to:NSApp.delegate, from:self) { return true }
        }
        return super.performKeyEquivalent(with:event)
    }
}

@MainActor final class Page: NSObject {
    enum Outcome { case copied(Element), cancelled }
    final class Pick { var outcome: Outcome?; var preview: Bool; init(preview: Bool) { self.preview = preview } }

    var lastPreset: Preset.ID?
    let id: String
    let window: PageWindow
    let web: WKWebView
    let overlay = PickOverlay()
    private weak var app: Application?
    private var address: URL?
    private(set) var loading = false
    /// The address to list under Recents once it has loaded.
    var remember: URL?
    private(set) var failure: String?
    private(set) var status: Int?
    private(set) var pick: Pick?
    private(set) var preview: PreviewWindow?
    private var choosing = false
    private var describing = false
    private let message = NSTextField(wrappingLabelWithString:"")
    private static let world = WKContentWorld.world(name:"peek")

    static func configuration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        if config.preferences.responds(to:NSSelectorFromString("_setDeveloperExtrasEnabled:")) {
            config.preferences.setValue(true, forKey:"developerExtrasEnabled")
        }
        #if LIVE_TESTS
        config.websiteDataStore = .nonPersistent()
        #endif
        config.userContentController.addUserScript(WKUserScript(source:pickerScript, injectionTime:.atDocumentStart, forMainFrameOnly:true, in:world))
        return config
    }

    init(id: String, app: Application, configuration: WKWebViewConfiguration, size: NSSize) {
        self.id = id; self.app = app
        window = PageWindow(size:size)
        web = WKWebView(frame:NSRect(origin:.zero,size:size), configuration:configuration)
        super.init()
        window.delegate = self
        web.isInspectable = true
        web.navigationDelegate = self; web.uiDelegate = self
        let root = NSView(frame:web.frame)
        window.contentView = root
        overlay.frame = web.frame; overlay.wantsLayer = true
        message.alignment = .center; message.isHidden = true; message.isSelectable = true
        message.translatesAutoresizingMaskIntoConstraints = false
        for view in [web, message, overlay] { root.addSubview(view) }
        for view in [web, overlay] { view.autoresizingMask = [.width,.height] }
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo:root.centerXAnchor), message.centerYAnchor.constraint(equalTo:root.centerYAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo:root.widthAnchor, multiplier:0.8)
        ])
        overlay.onMove = { [weak self] in self?.track("return peek.hover(x, y)", $0) }
        overlay.onClick = { [weak self] in self?.choose($0) }
        overlay.onScroll = { [weak self] in self?.web.scrollWheel(with:$0) }
        overlay.onKey = { [weak self] key in
            guard let self else { return }
            let point = overlay.pointer ?? lastPoint
            switch key {
            case .up: track("return peek.move(true, x, y)", point)
            case .down: track("return peek.move(false, x, y)", point)
            case .choose: choose(point)
            case .cancel: finish(.cancelled)
            }
        }
    }

    // MARK: Loading

    func load(_ request: URLRequest) {
        guard let url = request.url else { return }
        address = url; loading = true
        window.title = url.absoluteString
        if url.isFileURL {
            // Let a page use files outside its own folder (../shared/x.css), but nothing outside the home folder.
            let home = FileManager.default.homeDirectoryForCurrentUser
            let folder = url.path.hasPrefix(home.path + "/") ? home : url.deletingLastPathComponent()
            web.loadFileURL(url, allowingReadAccessTo:folder)
        } else { web.load(request) }
    }
    /// `hard` skips every cache, for the page and its files.
    func reload(hard: Bool = false) {
        guard let address else { return }
        if failure != nil || web.url == nil { load(URLRequest(url:address)); return }
        loading = true
        if hard { web.reloadFromOrigin() } else { web.reload() }
    }
    /// True when the page has loaded or failed, false when it still loads after `seconds`.
    func settled(_ seconds: Double) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while loading, Date() < end { try? await Task.sleep(for:.milliseconds(40)) }
        return !loading
    }
    var url: String { (failure == nil ? web.url : address)?.absoluteString ?? address?.absoluteString ?? "" }
    private func fail(_ text: String) {
        loading = false; failure = text
        message.stringValue = "\(text)\n\n\(address?.absoluteString ?? "")\n⌘R to try again"
        message.isHidden = false; web.isHidden = true
        finish(.cancelled)
    }

    // MARK: Elements

    /// Runs picker code in its own world. Its answer always travels as JSON.
    private func ask(_ body: String, _ arguments: [String:Any] = [:]) async throws -> Data {
        let code = "try { return JSON.stringify({ok: (() => { \(body) })() ?? null}); } catch (e) { return JSON.stringify({error: e.message}); }"
        guard let text = try await web.callAsyncJavaScript(code, arguments:arguments, in:nil, contentWorld:Self.world) as? String else { throw Problem("The page did not answer.") }
        return Data(text.utf8)
    }
    private struct Reply<Value: Decodable>: Decodable { var ok: Value?; var error: String? }
    private struct Box: Decodable { var x, y, width, height: Double; var rect: NSRect { NSRect(x:x,y:y,width:width,height:height) } }
    private struct Hover: Decodable { var rect: Box; var label: String }
    private struct Boxes: Decodable { var full, seen: Box }
    private func ask<Value: Decodable>(_ type: Value.Type, _ body: String, _ arguments: [String:Any] = [:]) async throws -> Value? {
        let reply = try JSONDecoder().decode(Reply<Value>.self, from:try await ask(body, arguments))
        if let error = reply.error { throw Problem(error) }
        return reply.ok
    }

    /// `how` is {selector} or {x, y}, with an optional `up`, {x, y, current} for the highlighted element, or {selected} for
    /// the one a preview shows.
    func describe(_ how: [String:Any]) async throws -> Element {
        if let failure { throw Problem("The page did not load: \(failure)") }
        // The script scrolls for one element at a time.
        while describing { try await Task.sleep(for:.milliseconds(20)) }
        describing = true
        defer { describing = false }
        guard var element = try await ask(Element.self, "return peek.choose(how)", ["how":how]) else { throw Problem("The page did not answer.") }
        do {
            try await Task.sleep(for:.milliseconds(50)) // Let a scroll reach the screen.
            guard let boxes = try await ask(Boxes.self, "return peek.targetBox()") else { throw Problem("The element is gone.") }
            let full = boxes.full.rect, seen = boxes.seen.rect.intersection(web.bounds)
            if seen.width < 1 || seen.height < 1 { element.screenshotNote = "None: the element is not visible." }
            else {
                element.screenshot = try await Shots.take(web, "element", rect:seen.integral.intersection(web.bounds))
                if seen.width < full.width - 1 || seen.height < full.height - 1 {
                    element.screenshotNote = "Shows the \(Int(seen.width))×\(Int(seen.height)) that fits on screen, of \(Int(full.width))×\(Int(full.height))."
                }
            }
        } catch { element.screenshotNote = "None: \(error.localizedDescription)" }
        _ = try? await ask("peek.unprepare()")
        if element.html.count > Element.htmlLimit {
            let file = try Shots.file("element", "html")
            try element.html.write(to:file, atomically:true, encoding:.utf8)
            element.htmlFile = file.path
            element.html = element.html.prefix(Element.htmlLimit) + "\n[cut: \(Element.htmlLimit) of \(element.html.count) characters]"
        }
        return element
    }

    /// Runs JavaScript in the page itself and returns its value as JSON text. Takes an expression or statements with return.
    func evaluate(_ source: String) async throws -> String {
        let source = source.trimmingCharacters(in:CharacterSet(charactersIn:"; \n\t"))
        let expression = "return (\(source)\n)"
        let context = JSContext()!
        let isExpression = JSStringCreateWithUTF8CString("(async () => { \(expression) })").map { script in
            defer { JSStringRelease(script) }
            return JSCheckScriptSyntax(context.jsGlobalContextRef, script, nil, 1, nil)
        } ?? false
        let code = "const value = await (async () => { \(isExpression ? expression : source)\n })(); return JSON.stringify(value) ?? 'null';"
        do { return try await web.callAsyncJavaScript(code, arguments:[:], in:nil, contentWorld:.page) as? String ?? "null" }
        catch {
            throw Problem((error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription)
        }
    }

    // MARK: Picking

    @discardableResult func startPick(preview wanted: Bool? = nil) -> Pick? {
        guard failure == nil else { NSSound.beep(); return nil }
        preview?.cancelPick()
        if let pick { if let wanted { pick.preview = wanted }; return pick }
        let pick = Pick(preview:wanted ?? app?.previewFirst ?? false)
        self.pick = pick
        beginTracking()
        return pick
    }
    private func beginTracking() {
        overlay.active = true
        lastPoint = overlay.pointer ?? NSPoint(x:-1,y:-1)
        window.makeFirstResponder(overlay)
        Task {
            _ = try? await ask("peek.reset()")
            // Follow scrolling, animation and page changes while the pointer rests.
            while overlay.active {
                if !choosing { track("return peek.hover(x, y)", overlay.pointer ?? lastPoint) }
                try? await Task.sleep(for:.milliseconds(120))
            }
        }
    }
    private var lastPoint = NSPoint(x:-1,y:-1)
    private func track(_ body: String, _ point: NSPoint) {
        lastPoint = point
        Task {
            let hover = try? await ask(Hover.self, body, ["x":point.x,"y":point.y])
            if overlay.active, !choosing { overlay.highlight(hover?.rect.rect, hover?.label ?? "") }
        }
    }
    private func choose(_ point: NSPoint) {
        guard let pick, !choosing else { return }
        choosing = true
        Task {
            defer { choosing = false }
            do {
                let element = try await describe(["x":point.x,"y":point.y,"current":true])
                guard self.pick === pick else { return }
                guard pick.preview else { copy(element, .text); return }
                stopTracking()
                let preview = PreviewWindow(element, over:window, step:{ [weak self = self] in self?.step(up:$0) }) { [weak self = self] choice in
                    guard let self, let shown = self.preview else { return }
                    self.preview = nil
                    overlay.pin(nil, "")
                    window.makeKeyAndOrderFront(nil)
                    switch choice {
                    case .copy(let what):
                        Task {
                            // An arrow just before Copy has to count.
                            while self.steps > 0 { try? await Task.sleep(for:.milliseconds(20)) }
                            if self.pick === pick { self.copy(shown.element, what) }
                        }
                    case .again: beginTracking()
                    case .cancel: finish(.cancelled)
                    }
                }
                self.preview = preview
                await pinSelection()
            } catch { NSSound.beep(); overlay.flash(error.localizedDescription) }
        }
    }
    /// Keeps the page's highlight on the element the preview shows.
    private func pinSelection() async {
        let hover = try? await ask(Hover.self, "return peek.selected()")
        if preview != nil { overlay.pin(hover?.rect.rect, hover?.label ?? "") }
    }
    private var steps = 0, lastStep = 0
    /// The preview's arrows. Quick presses all move; only the last one is captured.
    private func step(up: Bool) {
        guard let preview else { return }
        steps += 1; lastStep += 1
        let mine = lastStep
        Task {
            defer { steps -= 1 }
            do {
                guard try await ask(Bool.self, "return peek.step(up)", ["up":up]) == true else { NSSound.beep(); return }
                guard mine == lastStep else { return }
                await pinSelection()
                let element = try await describe(["selected":true])
                if mine == lastStep { preview.show(element) }
            } catch { NSSound.beep(); overlay.flash(error.localizedDescription) }
        }
    }
    private func copy(_ element: Element, _ what: Clipboard.What) {
        guard let app else { return }
        let overlay = overlay
        do {
            if what == .both { overlay.flash("Copying the picture, then the text…") }
            try app.clipboard.copy(element, what) {
                let done = switch what { case .text: "Copied text"; case .image: "Copied picture"; case .both: "Copied both" }
                overlay.flash(done)
            }
            finish(.copied(element))
        } catch { NSSound.beep(); overlay.flash(error.localizedDescription); finish(.cancelled) }
    }
    private func stopTracking() {
        overlay.active = false
        window.makeFirstResponder(web)
    }
    func finish(_ outcome: Outcome) {
        guard let pick else { return }
        self.pick = nil
        pick.outcome = outcome
        stopTracking()
        preview?.cancelPick()
    }

    // MARK: Web Inspector

    /// The window's own inspector has no public API; without it, Safari's Develop menu still works.
    func inspect() throws {
        let getter = NSSelectorFromString("_inspector"), show = NSSelectorFromString("show")
        guard web.responds(to:getter), let inspector = web.perform(getter)?.takeUnretainedValue() as? NSObject, inspector.responds(to:show) else {
            throw Problem("Web Inspector could not open here. In Safari, choose Develop, then this Mac, then ArfanPeek1.")
        }
        inspector.perform(show)
    }
}

extension Page: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        finish(.cancelled)
        web.stopLoading()
        app?.closed(self)
    }
}

extension Page: WKNavigationDelegate, WKUIDelegate {
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { decisionHandler(.cancel); return }
        let clicked = action.navigationType == .linkActivated
        guard ["http","https","file","about","data","blob"].contains(scheme) else {
            if clicked { NSWorkspace.shared.open(url) } // mailto: and the like.
            decisionHandler(.cancel); return
        }
        // One window, one page: a link to another page opens its own window. Redirects, forms and scripts stay.
        func bare(_ url: URL?) -> String? { url?.absoluteString.split(separator:"#", maxSplits:1, omittingEmptySubsequences:false).first.map(String.init) }
        if clicked, action.targetFrame?.isMainFrame == true, ["http","https","file"].contains(scheme), bare(url) != bare(view.url) {
            decisionHandler(.cancel)
            if scheme != "file" || view.url?.isFileURL == true { app?.open(action.request, focus:true, remember:false) }
            return
        }
        decisionHandler(.allow)
    }
    func webView(_ view: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame {
            status = (response.response as? HTTPURLResponse)?.statusCode
            if !response.canShowMIMEType {
                decisionHandler(.cancel)
                fail("This is a \(response.response.mimeType ?? "file"), not a page.")
                return
            }
        }
        decisionHandler(response.canShowMIMEType ? .allow : .cancel)
    }
    /// target=_blank and window.open get a window of their own.
    func webView(_ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        app?.add(configuration, focus:true).web
    }
    func webViewDidClose(_ view: WKWebView) { window.close() }
    func webView(_ view: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true }
    func webView(_ view: WKWebView, didCommit navigation: WKNavigation!) {
        failure = nil; message.isHidden = true; web.isHidden = false
        address = view.url
    }
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        window.title = view.title.flatMap { $0.isEmpty ? nil : $0 } ?? url
        app?.renamed(self)
        if let remember, let recents = app?.recents, status ?? 200 < 400 {
            self.remember = nil
            recents.add(remember, title:view.title ?? "")
            Task {
                let icons = (try? await ask([String].self, "return peek.icons()")) ?? []
                let icon = await Favicon.load(icons, for:view.url ?? remember)
                recents.update(remember, title:view.title ?? "", icon:icon) // Scripts often set the title late.
            }
        }
    }
    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) {
        let reason = error as NSError
        // Cancelled, or handed over to something else: another load or a download.
        if reason.code == NSURLErrorCancelled || (reason.domain == "WebKitErrorDomain" && reason.code == 102) {
            if !web.isLoading { loading = false }
            return
        }
        fail(reason.localizedDescription)
    }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { fail("The page crashed.") }

    // MARK: Page dialogs
    private func dialog(_ text: String, input: NSTextField? = nil, cancel: Bool = true) async -> Bool {
        guard window.attachedSheet == nil, window.isVisible else { return false }
        let alert = NSAlert()
        alert.messageText = web.url?.host ?? "This page"
        alert.informativeText = String(text.prefix(4000))
        alert.accessoryView = input
        alert.addButton(withTitle:"OK")
        if cancel { alert.addButton(withTitle:"Cancel") }
        return await alert.beginSheetModal(for:window) == .alertFirstButtonReturn
    }
    func webView(_ view: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await dialog(message, cancel:false)
    }
    func webView(_ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await dialog(message)
    }
    func webView(_ view: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        let input = NSTextField(frame:NSRect(x:0,y:0,width:260,height:24))
        input.stringValue = defaultText ?? ""
        return await dialog(prompt, input:input) ? input.stringValue : nil
    }
    func webView(_ view: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        return await panel.beginSheetModal(for:window) == .OK ? panel.urls : nil
    }
}
