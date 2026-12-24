import AppKit
import WebKit

/// Height of the Drag Strip standing in for the hidden titlebar. Matches the
/// `--chrome-height` strip in `Web/app.css`.
let titlebarHeight: CGFloat = 46

/// One `NSWindow` around a `WebContent`, the one `MainWindow`. Closing it only orders it out: the page keeps its scroll
/// position, its selection, and any draft the user is part-way through.
@MainActor
final class WebWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let content: WebContent

    init(page: String, title: String, defaultSize: NSSize, minimumSize: NSSize, autosaveName: String) {
        content = WebContent(page: page)
        window = EscapeClosingWindow(contentRect: NSRect(origin: .zero, size: defaultSize),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()

        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = minimumSize
        window.delegate = self
        window.setFrameAutosaveName(autosaveName)
        content.host = window

        // Real vibrancy, not a CSS blur: the page leaves its sidebar column
        // transparent and this shows through, the way a native sidebar does.
        let container = ContentView(frame: NSRect(origin: .zero, size: defaultSize))
        container.addSubview(makeVibrantBackground(material: .sidebar))
        container.addSubview(content.webView)
        container.addSubview(DragView(regions: content.regions))
        window.contentView = container

        TrafficLights.anchor(window, drop: 4.5)
    }

    var isVisible: Bool { window.isVisible }
    /// Called after the window is shown or hidden. Closing hides rather than
    /// closes, so `willClose` never fires; whoever counts windows needs this.
    var visibilityHandler: (() -> Void)?

    func show() {
        content.loadIfNeeded()
        content.willShow()
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        if window.frameAutosaveName.isEmpty || window.frame.origin == .zero { window.center() }
        window.makeKeyAndOrderFront(nil)
        visibilityHandler?()
    }

    func hide() {
        content.hotkeys.cancel()
        window.orderOut(nil)
        visibilityHandler?()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }
}

/// WKWebView consumes Escape before the responder chain reaches cancelOperation.
/// Route it through the same delegate path as the Window's close button.
final class EscapeClosingWindow: NSWindow {
    static func shouldClose(for event: NSEvent, hasSheet: Bool) -> Bool {
        event.type == .keyDown && event.keyCode == 53 && !hasSheet
    }

    override func sendEvent(_ event: NSEvent) {
        if Self.shouldClose(for: event, hasSheet: attachedSheet != nil) {
            if !event.isARepeat { performClose(nil) }
            return
        }
        super.sendEvent(event)
    }
}

// MARK: - Views

/// The Drag Strip. Moves the window, zooms on double-click, and steps aside
/// wherever the page reported a Chrome Region.
private final class DragView: NSView {
    private let regions: ChromeRegions

    init(regions: ChromeRegions) {
        self.regions = regions
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var mouseDownCanMoveWindow: Bool { false }

    // Flipped, so these coordinates are the page's own: y down from the top,
    // one point per CSS pixel.
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if regions.rects.contains(where: { $0.contains(local) }) { return nil }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if event.clickCount == 2 { window.performZoom(nil) } else { window.performDrag(with: event) }
    }
}

/// Lays its subviews out itself. Autoresizing masks are no good here: the
/// content view starts at the window's size but the window is resized once more
/// before it is first shown, and a mask would scale the web view from whatever
/// frame it happened to hold.
private final class ContentView: NSView {
    override func layout() {
        super.layout()
        guard subviews.count == 3 else { return }
        subviews[0].frame = bounds
        subviews[1].frame = bounds
        subviews[2].frame = NSRect(x: 0, y: bounds.height - titlebarHeight,
                                   width: bounds.width, height: titlebarHeight)
    }
}

/// Moves the traffic lights down inside the (invisible) titlebar.
///
/// AppKit re-lays the titlebar on resize, full-screen transitions, and key
/// changes, putting the buttons back each time, so this re-applies on those
/// notifications. The target is computed from the titlebar's own height rather
/// than as a nudge to wherever the button currently sits, which makes it
/// idempotent: running it twice lands in the same place instead of drifting.
private enum TrafficLights {
    static func anchor(_ window: NSWindow, drop: CGFloat) {
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                MainActor.assumeIsolated { guard let window else { return }; place(window, drop: drop) }
            }
        }
        DispatchQueue.main.async { place(window, drop: drop) }
    }

    static func place(_ window: NSWindow, drop: CGFloat) {
        guard let close = window.standardWindowButton(.closeButton), let titlebar = close.superview else { return }
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(type) else { continue }
            // The titlebar view is not flipped, so down means a smaller y.
            let resting = (titlebar.bounds.height - button.frame.height) / 2
            button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: resting - drop))
        }
    }
}
