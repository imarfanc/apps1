import AppKit

/// The borderless panel the App Launcher and Clipboard History float their
/// pages in. It takes the keyboard without activating ArfanMenu3, so the app
/// you were in keeps the focus.
final class FloatingWebPanel: NSPanel {
    /// Escape was pressed. A `WKWebView` swallows the key, so the panel hands it on.
    var onEscape: (() -> Void)?
    /// A click landed somewhere else.
    var onLostFocus: (() -> Void)?

    /// A clear, shadowed panel above other windows, on every Space.
    convenience init(size: NSSize) {
        self.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// `sendEvent` sees Escape before the page's `WKWebView` can swallow it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }

    /// Clicking anywhere else closes it, as Spotlight does.
    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow else { return }
            self.onLostFocus?()
        }
    }
}
