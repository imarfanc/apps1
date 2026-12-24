import AppKit
import WebKit

/// Rectangles, in page coordinates, where the page has put its own controls.
/// The Drag Strip lies over the top of the web view, so without these the
/// buttons up there would never see a click.
final class ChromeRegions {
    var rects: [CGRect] = []
}

/// WebKit's own context menu (Reload, Back, Inspect Element…) belongs to a
/// browser, not to a settings window. Emptying the menu before it opens is
/// the supported way to keep it from appearing at all; a page that wants a
/// menu asks for a native one through `contextMenu.show`.
class QuietWebView: WKWebView {
    var acceptsInactiveClicks = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        acceptsInactiveClicks || super.acceptsFirstMouse(for: event)
    }
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.items.removeAll()
    }

    // MARK: Dragging the app itself

    /// Set by the `app.dragIcon` request, which the About Page sends when the
    /// app icon is pressed. The next mouse drag then carries the app bundle,
    /// as dragging it out of Finder would, so it can be dropped into a
    /// Privacy & Security list in System Settings. Releasing the button
    /// without dragging disarms it.
    private var appDragArmed = false
    private let appDragSource = AppBundleDragSource()

    func armAppDrag() {
        // The page's pointerdown can reach the app after the first drag event.
        if let event = NSApp.currentEvent, event.type == .leftMouseDragged, event.window === window {
            beginAppDrag(with: event)
        } else {
            appDragArmed = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard appDragArmed else { return super.mouseDragged(with: event) }
        beginAppDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        appDragArmed = false
        super.mouseUp(with: event)
    }

    private func beginAppDrag(with event: NSEvent) {
        appDragArmed = false
        let bundle = Bundle.main.bundleURL
        let item = NSDraggingItem(pasteboardWriter: bundle as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: bundle.path)
        let side: CGFloat = 64
        icon.size = NSSize(width: side, height: side)
        let point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side), contents: icon)
        appDragSource.view = self
        appDragSource.pressedAt = event.locationInWindow
        beginDraggingSession(with: [item], event: event, source: appDragSource)
    }
}

/// The source of a drag of the app bundle out of a web view. WebKit's own
/// dragging-source methods stay out of it, since WebKit did not start it.
@MainActor
final class AppBundleDragSource: NSObject, NSDraggingSource {
    weak var view: NSView?
    var pressedAt: NSPoint = .zero

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Never `.move`: a drop into a Finder folder must not move the app out of /Applications.
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // The drag swallowed the button release, so the page never saw it.
        // Send one where the press was, so the page does not think the
        // button is still down.
        guard let view, let window = view.window,
              let up = NSEvent.mouseEvent(with: .leftMouseUp, location: pressedAt, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 1, pressure: 0) else { return }
        view.mouseUp(with: up)
    }
}

/// One bundled page in one `WKWebView`, with the Web Bridge attached.
///
/// Every web surface owns one of these: the Web Window, the Popover, the
/// Quick Panel, App Switcher and the App Launcher. They differ in the AppKit
/// container around them, not in how they talk to the app.
@MainActor
final class WebContent: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    let hotkeys = HotkeyCapture()
    let regions = ChromeRegions()
    let page: String
    private var didLoad = false
    /// The page has finished parsing, so `window.menu3` exists.
    private var isReady = false
    /// Events raised between the load starting and the page being ready. A
    /// route dispatched with the window's first `show` lands here.
    private var pending: [(event: String, payload: Any)] = []

    /// Set by the Window Manager; receives every `menu3` request from this page.
    var handler: ((BridgeRequest, WebContent, @escaping (Result<Any?, Error>) -> Void) -> Void)?
    /// The window a hotkey recording should listen in, and the surface's own.
    weak var host: NSWindow?
    /// The app changed while this surface was hidden, so its page is out of date.
    var needsState = false
    /// Sends a fresh State Snapshot; set by the Window Manager.
    var refreshState: (() -> Void)?

    /// Called by a surface just before it shows: a hidden page gets no State
    /// Snapshots, so it catches up here.
    func willShow() {
        guard needsState else { return }
        refreshState?()
    }

    /// `iconsAllowed`, when given, serves app icons to the page through
    /// `AppIconScheme` for the paths it accepts.
    init(page: String, iconsAllowed: ((String) -> Bool)? = nil) {
        self.page = page
        let configuration = WKWebViewConfiguration()
        if let iconsAllowed {
            configuration.setURLSchemeHandler(AppIconScheme(allows: iconsAllowed), forURLScheme: AppIconScheme.scheme)
        }
        let view = page == "switcher"
            ? AppSwitcherDropWebView(frame: .zero, configuration: configuration)
            : QuietWebView(frame: .zero, configuration: configuration)
        // Menu bar controls and the App Launcher must handle the activating click as well.
        view.acceptsInactiveClicks = ["switcher", "popover", "launcher"].contains(page)
        webView = view
        super.init()

        configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "menu3")
        configuration.userContentController.add(self, name: "chrome")
        webView.navigationDelegate = self
        // The surface behind is a real `NSVisualEffectView`; let it through.
        webView.setValue(false, forKey: "drawsBackground")
    }

    var isLoaded: Bool { didLoad }

    func loadIfNeeded() {
        guard !didLoad, let root = Self.webFolder else { return }
        didLoad = true
        webView.loadFileURL(root.appendingPathComponent("\(page).html"), allowingReadAccessTo: root)
    }

    /// Calls `window.menu3.dispatch(event)` with a JSON-encoded argument. Values
    /// are never interpolated into the script text.
    ///
    /// The JSON goes as an argument, not as script source: WebKit keeps a
    /// script's source until the page collects garbage, which a hidden,
    /// suspended page never does, and that memory is charged to this process.
    func dispatch(event: String, payload: Any) {
        guard didLoad else { return }
        guard isReady else {
            // One `state` is worth keeping, not a queue of them; everything
            // else is an instruction and keeps its order.
            if event == "state" { pending.removeAll { $0.event == "state" } }
            pending.append((event, payload))
            return
        }
        let json: String
        if let encoded = payload as? EncodedJSON {
            // The event name is a fixed internal word; the payload is already JSON.
            guard let name = try? JSONSerialization.data(withJSONObject: event, options: .fragmentsAllowed),
                  let quoted = String(data: name, encoding: .utf8) else { return }
            json = "{\"event\":\(quoted),\"payload\":\(encoded.text)}"
        } else {
            let body: [String: Any] = ["event": event, "payload": payload]
            guard JSONSerialization.isValidJSONObject(body),
                  let data = try? JSONSerialization.data(withJSONObject: body),
                  let text = String(data: data, encoding: .utf8) else { return }
            json = text
        }
        webView.callAsyncJavaScript("window.menu3?.dispatch?.(JSON.parse(message))", arguments: ["message": json],
                                    in: nil, in: .page, completionHandler: nil)
    }

    /// A payload already encoded as JSON text, so one State Snapshot is encoded
    /// once however many surfaces receive it.
    struct EncodedJSON { let text: String }

    /// Encodes a `Codable` value the same way, for snapshots and models.
    func dispatch<T: Encodable>(event: String, encodable: T) {
        guard let data = try? StateSnapshot.encoder().encode(encodable),
              let text = String(data: data, encoding: .utf8) else { return }
        dispatch(event: event, payload: EncodedJSON(text: text))
    }

    // MARK: Navigation policy

    #if SELFTEST
    static var webFolderForTesting: URL?
    static var webFolder: URL? { webFolderForTesting ?? Bundle.main.resourceURL?.appendingPathComponent("Web", isDirectory: true) }
    #else
    static var webFolder: URL? { Bundle.main.resourceURL?.appendingPathComponent("Web", isDirectory: true) }
    #endif

    /// True only for files that actually live inside the bundled `web` folder.
    /// The path is standardized first, so `web/../Info.plist` does not pass.
    static func isBundledFile(_ url: URL) -> Bool {
        guard url.isFileURL, let root = webFolder?.standardizedFileURL.resolvingSymlinksInPath() else { return false }
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return path.hasPrefix(root.path + "/")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        let queued = pending
        pending = []
        for item in queued { dispatch(event: item.event, payload: item.payload) }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if let switcher = webView as? AppSwitcherDropWebView {
            switcher.dropTargets = []; switcher.endFileDrag()
        }
    }

    /// A page that fails to load leaves an empty surface and no other clue, so
    /// say so on stderr rather than failing silently.
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        FileHandle.standardError.write(Data("ArfanMenu3: \(page).html failed: \(error.localizedDescription)\n".utf8))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        FileHandle.standardError.write(Data("ArfanMenu3: \(page).html could not load: \(error.localizedDescription)\n".utf8))
    }

    /// WebKit runs each page in its own process, and macOS may end it (memory
    /// pressure, a WebKit crash). The view then stays blank until reloaded, so
    /// reload it here; the page asks for a fresh State Snapshot as it starts.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        DebugLog.shared.log("web", "\(page).html content process ended; reloading")
        FileHandle.standardError.write(Data("ArfanMenu3: \(page).html content process ended; reloading.\n".utf8))
        isReady = false
        pending.removeAll()
        didLoad = false
        loadIfNeeded()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        switch url.scheme {
        case "file" where Self.isBundledFile(url):
            decisionHandler(.allow)
        case "http", "https":
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        default:
            decisionHandler(.cancel)
        }
    }
}

// MARK: - Bridge message handling

extension WebContent: WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
    /// The plain `chrome` channel: rectangles the Drag Strip must not swallow.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "chrome", isTrusted(message.frameInfo),
              let body = message.body as? [String: Any] else { return }
        let rects = body["rects"] as? [[String: Any]] ?? []
        regions.rects = rects.compactMap { rect in
            guard let x = rect["x"] as? Double, let y = rect["y"] as? Double,
                  let width = rect["width"] as? Double, let height = rect["height"] as? Double,
                  width > 0, height > 0 else { return nil }
            return CGRect(x: x, y: y, width: width, height: height)
        }
    }

    /// The `menu3` request channel. Every reply is `{ok, result}` or `{ok, error}`.
    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        func reply(_ value: Any?) { replyHandler(["ok": true, "result": value ?? NSNull()], nil) }
        func fail(_ message: String) { replyHandler(["ok": false, "error": message], nil) }

        guard isTrusted(message.frameInfo) else { return fail("Rejected.") }
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else {
            return fail("Malformed request.")
        }
        do {
            let request = try BridgeRequest.decode(type: type, payload: body["payload"])
            guard let handler else { return fail("The app is not ready.") }
            handler(request, self) { result in
                switch result {
                case .success(let value): reply(value)
                case .failure(let error): fail(error.localizedDescription)
                }
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func isTrusted(_ frame: WKFrameInfo) -> Bool {
        frame.isMainFrame && frame.request.url.map(Self.isBundledFile) == true
    }
}

// MARK: - Shared views

/// A `NSVisualEffectView` in the given material with a transparent web view on
/// top. macOS draws the translucency; the page paints only where it wants the
/// surface opaque, which is how the sidebar keeps real vibrancy.
@MainActor
func makeVibrantBackground(material: NSVisualEffectView.Material) -> NSVisualEffectView {
    let effect = NSVisualEffectView()
    effect.material = material
    effect.blendingMode = .behindWindow
    effect.state = .active
    return effect
}
