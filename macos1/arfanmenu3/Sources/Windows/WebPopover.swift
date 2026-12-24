import AppKit

/// The Popover: the panel that drops from the Menu Bar Icon on a left click.
///
/// An `NSPopover` draws its own arrow, material, and shadow, so this adds no
/// chrome of its own — the page paints rows onto AppKit's translucency. The
/// height is driven by the page, which reports the height its content needs.
@MainActor
final class WebPopover: NSObject, NSPopoverDelegate {
    static let width: CGFloat = 360
    private static let initialHeight: CGFloat = 520

    let content = WebContent(page: "popover")
    /// Called each time the Popover opens. Broadcasts skip a closed Popover,
    /// so the Window Manager pushes a fresh State Snapshot here.
    var didShow: (() -> Void)?
    private let popover = NSPopover()
    private let controller = NSViewController()

    override init() {
        super.init()
        controller.view = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.initialHeight))
        content.webView.frame = controller.view.bounds
        content.webView.autoresizingMask = [.width, .height]
        controller.view.addSubview(content.webView)

        popover.contentViewController = controller
        popover.contentSize = NSSize(width: Self.width, height: Self.initialHeight)
        // Transient: clicking anywhere else puts it away, like every other
        // menu bar panel.
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    var isShown: Bool { popover.isShown }

    func show(relativeTo button: NSStatusBarButton) {
        content.loadIfNeeded()
        // Making a window key does not activate an inactive menu bar app.
        // Activate before showing so WebKit can handle the first click.
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
        focusContent()
        didShow?()
    }

    func popoverDidShow(_ notification: Notification) {
        // AppKit finishes attaching the content during the opening animation.
        focusContent()
    }

    private func focusContent() {
        guard popover.isShown, let window = controller.view.window else { return }
        content.host = window
        window.makeKey()
        window.makeFirstResponder(content.webView)
    }

    func close() {
        content.hotkeys.cancel()
        popover.performClose(nil)
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if popover.isShown { close() } else { show(relativeTo: button) }
    }

    /// The page measures its own content and asks for the height it needs, so
    /// the popover fits its list instead of guessing.
    func setContentHeight(_ height: CGFloat) {
        let clamped = min(max(height, 160), 720)
        guard abs(popover.contentSize.height - clamped) > 0.5 else { return }
        popover.contentSize = NSSize(width: Self.width, height: clamped)
    }

    func popoverDidClose(_ notification: Notification) {
        content.hotkeys.cancel()
        content.host = nil
    }
}
