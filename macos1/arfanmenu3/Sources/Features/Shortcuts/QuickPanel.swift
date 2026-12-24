import AppKit

/// The Quick Panel: a floating search grid for running shortcuts by keyboard.
///
/// The grid, the search field, and the arrow-key selection all live in
/// `Web/quick.html`. This owns the floating `NSPanel` around it and the one
/// piece of state the Script Runner needs: which app was in front when the
/// panel opened, so `MENU3_TARGET_APP_BUNDLE_ID` points somewhere useful.
@MainActor
final class QuickPanelManager {
    static let shared = QuickPanelManager()
    private var panel: ShortcutPanel?
    private var content: WebContent?
    private var targetApplicationBundleIdentifier: String?

    /// Installed by the Window Manager so the panel's page joins the same Web
    /// Bridge as every other surface.
    var contentDidLoad: ((WebContent) -> Void)?

    var launchTargetBundleIdentifier: String? {
        if panel?.isVisible == true { return targetApplicationBundleIdentifier }
        let current = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return current == Bundle.main.bundleIdentifier ? targetApplicationBundleIdentifier : current
    }

    var webContent: WebContent? { content }

    func toggle(model: AppModel) {
        if panel?.isVisible == true, panel?.isKeyWindow == true { close() }
        else { show(model: model) }
    }

    func show(model: AppModel) {
        if panel?.isVisible != true || panel?.isKeyWindow != true { model.statistics.record(.quickPanelOpens) }
        if panel?.isVisible != true || panel?.isKeyWindow != true,
           let current = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           current != Bundle.main.bundleIdentifier {
            targetApplicationBundleIdentifier = current
        }
        if let panel, let content {
            content.willShow()
            content.dispatch(event: "quickPanel.opened", payload: [:])
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let content = WebContent(page: "quick")
        let panel = ShortcutPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.title = ""
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }

        // The rounded, translucent HUD surface is AppKit's, so the panel looks
        // like Spotlight rather than a web page pretending to be one.
        let container = NSView(frame: panel.contentLayoutRect)
        let effect = makeVibrantBackground(material: .hudWindow)
        effect.frame = container.bounds
        effect.autoresizingMask = [.width, .height]
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 16
        effect.layer?.masksToBounds = true
        content.webView.frame = container.bounds
        content.webView.autoresizingMask = [.width, .height]
        container.addSubview(effect)
        container.addSubview(content.webView)
        panel.contentView = container

        content.host = panel
        content.loadIfNeeded()
        contentDidLoad?(content)

        self.panel = panel
        self.content = content
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        content?.hotkeys.cancel()
        panel?.orderOut(nil)
    }
}

private final class ShortcutPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// A `WKWebView` is first responder and swallows Escape without passing it
    /// on, and AppKit never routes it to `cancelOperation:` either. `sendEvent`
    /// is the one place that sees the key before any of that.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            QuickPanelManager.shared.close()
            return
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow else { return }
            self.orderOut(nil)
        }
    }
}
