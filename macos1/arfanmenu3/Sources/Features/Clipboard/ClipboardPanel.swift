import AppKit

/// The Clipboard History's panel: `Web/clipboard.html` on one native material,
/// placed as Settings › Clipboard says — a shelf along the bottom of the
/// screen, a column down the left or right side, or a window in the middle.
///
/// Like the App Launcher it never activates ArfanMenu3: the app you were in
/// keeps the focus, which is what lets Return paste straight into it.
@MainActor
final class ClipboardPanelManager {
    // ─── Sizes, in points ─────────────────────────────────────────────────────
    //
    // Space between the panel and the screen's edges.
    static let margin: CGFloat = 10
    // The side column's width, and the middle window's size.
    static let sideWidth: CGFloat = 360
    static let windowSize = NSSize(width: 780, height: 540)
    // The shelf is a card tall plus this, for the search row and padding.
    static let shelfExtra: CGFloat = 110
    static let cardHeights: [ClipboardOptions.Look.Size: CGFloat] = [.s: 180, .m: 230, .l: 290]

    private var panel: FloatingWebPanel?
    private var background: NSVisualEffectView?
    private(set) var webContent: WebContent?
    private var options = ClipboardOptions()

    /// Installed by the Window Manager so the page joins the Web Bridge.
    var contentDidLoad: ((WebContent) -> Void)?
    /// Called just before the panel shows.
    var willShow: (() -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    func configure(_ options: ClipboardOptions) {
        self.options = options
        if isVisible { place() }
    }

    func toggle() {
        if isVisible { close() } else { show() }
    }

    func show() {
        willShow?()
        let panel = panel ?? build()
        place()
        webContent?.willShow()
        webContent?.dispatch(event: "clipboard.opened", payload: ["layout": options.layout.rawValue])
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        if let view = webContent?.webView { panel.makeFirstResponder(view) }
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func escape() {
        webContent?.dispatch(event: "clipboard.escape", payload: [:])
    }

    /// The panel's frame on `visible` for `options`.
    static func frame(for options: ClipboardOptions, in visible: NSRect) -> NSRect {
        let m = margin
        switch options.layout {
        case .bottom:
            let height = min(visible.height - m * 2, (cardHeights[options.look.size] ?? 230) + shelfExtra)
            return NSRect(x: visible.minX + m, y: visible.minY + m, width: visible.width - m * 2, height: height)
        case .left:
            return NSRect(x: visible.minX + m, y: visible.minY + m, width: min(sideWidth, visible.width - m * 2), height: visible.height - m * 2)
        case .right:
            let width = min(sideWidth, visible.width - m * 2)
            return NSRect(x: visible.maxX - m - width, y: visible.minY + m, width: width, height: visible.height - m * 2)
        case .window:
            let size = NSSize(width: min(windowSize.width, visible.width - m * 2), height: min(windowSize.height, visible.height - m * 2))
            return NSRect(x: (visible.midX - size.width / 2).rounded(), y: (visible.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height)
        }
    }

    private func place() {
        guard let panel else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrame(Self.frame(for: options, in: visible), display: true)
        background?.layer?.cornerRadius = options.layout == .window ? 20 : 18
        panel.invalidateShadow()
    }

    private func build() -> FloatingWebPanel {
        let content = WebContent(page: "clipboard")
        let panel = FloatingWebPanel(size: NSSize(width: 780, height: 540))
        panel.onEscape = { [weak self] in self?.escape() }
        panel.onLostFocus = { [weak self] in self?.close() }

        let background = makeVibrantBackground(material: .hudWindow)
        background.frame = NSRect(origin: .zero, size: panel.frame.size)
        background.autoresizingMask = [.width, .height]
        background.wantsLayer = true
        background.layer?.masksToBounds = true
        background.layer?.cornerCurve = .continuous
        background.layer?.cornerRadius = 18
        background.layer?.borderWidth = 0.5
        background.layer?.borderColor = NSColor.separatorColor.cgColor
        content.webView.frame = background.bounds
        content.webView.autoresizingMask = [.width, .height]
        background.addSubview(content.webView)
        panel.contentView = background

        content.host = panel
        content.loadIfNeeded()
        contentDidLoad?(content)

        self.panel = panel
        self.background = background
        webContent = content
        return panel
    }
}
