import AppKit

/// One rounded shape the page draws on, which the native side backs with a
/// material: the search field and the results, in the default layout. In the
/// page's coordinates, from the panel's top left.
struct LauncherSurface: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var radius: Double
}

/// The panel's size and the shapes in it, as the page measured them. The page
/// owns the layout; the native side only follows it, so a new arrangement is a
/// change to `launcher.css` alone.
struct LauncherLayout: Equatable {
    static let maximumSurfaces = 8
    static let sizes = 120.0...2400.0
    var width: Double
    var height: Double
    var surfaces: [LauncherSurface]
}

/// The App Launcher: a Spotlight-style panel for finding and opening apps.
///
/// The search, the grid and every key live in `Web/launcher.html`. This owns
/// the panel around it. It is non-activating, like Spotlight: it takes the
/// keyboard without bringing ArfanMenu3 forward, so the app you were in keeps
/// its menu bar and gets the focus back when the panel closes. Translucency is
/// native: a material view sits under each surface the page reports.
@MainActor
final class LauncherPanelManager {
    private var panel: FloatingWebPanel?
    private var container: NSView?
    private(set) var webContent: WebContent?
    private var backgrounds: [NSView] = []
    private var backgroundMaterial: LauncherConfiguration.Material?
    private var layout: LauncherLayout?
    private var configuration = LauncherConfiguration()
    /// The panel's top centre, chosen on the screen with the pointer as it
    /// opens, so a change of height grows or shrinks it downwards only.
    private var anchor = NSPoint.zero
    private var screenFrame = NSRect.zero

    /// Installed by the Window Manager so the page joins the Web Bridge.
    var contentDidLoad: ((WebContent) -> Void)?
    /// Which app bundles the page may load icons for.
    var iconsAllowed: ((String) -> Bool)?
    /// Called just before the panel shows.
    var willShow: (() -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    func configure(_ configuration: LauncherConfiguration) {
        guard configuration != self.configuration else { return }
        self.configuration = configuration
        guard panel != nil else { return }
        applyAppearance()
        updateBackgrounds()
    }

    func toggle() {
        if isVisible, panel?.isKeyWindow == true { close() } else { show() }
    }

    func show() {
        willShow?()
        let panel = panel ?? build()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        anchor = NSPoint(x: screenFrame.midX, y: screenFrame.maxY - (screenFrame.height * 0.14).rounded())
        place()
        webContent?.willShow()
        webContent?.dispatch(event: "launcher.opened", payload: [:])
        panel.orderFrontRegardless()
        panel.makeKey()
        if let view = webContent?.webView { panel.makeFirstResponder(view) }
    }

    func close() {
        panel?.orderOut(nil)
    }

    /// Escape never reaches a `WKWebView` page, so the panel forwards it: the
    /// page clears its search first and closes only when there is none.
    private func escape() {
        webContent?.dispatch(event: "launcher.escape", payload: [:])
    }

    func apply(_ layout: LauncherLayout) {
        let first = self.layout == nil
        self.layout = layout
        place()
        updateBackgrounds()
        // Shown only once there is a material behind the page's text.
        if first { panel?.alphaValue = 1 }
    }

    // MARK: Building

    private func build() -> FloatingWebPanel {
        let content = WebContent(page: "launcher", iconsAllowed: iconsAllowed)
        let panel = FloatingWebPanel(size: NSSize(width: 760, height: 600))
        panel.onEscape = { [weak self] in self?.escape() }
        panel.onLostFocus = { [weak self] in self?.close() }
        panel.alphaValue = 0

        let container = LauncherContainerView(frame: NSRect(origin: .zero, size: panel.frame.size))
        content.webView.frame = container.bounds
        content.webView.autoresizingMask = [.width, .height]
        container.addSubview(content.webView)
        panel.contentView = container

        content.host = panel
        content.loadIfNeeded()
        contentDidLoad?(content)

        self.panel = panel
        self.container = container
        webContent = content
        applyAppearance()
        return panel
    }

    private func applyAppearance() {
        switch configuration.appearance {
        case .system: panel?.appearance = nil
        case .light: panel?.appearance = NSAppearance(named: .aqua)
        case .dark: panel?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// Keeps the top centre at the anchor, and the whole panel on the screen.
    private func place() {
        guard let panel else { return }
        let size = layout.map { NSSize(width: $0.width, height: $0.height) } ?? panel.frame.size
        let top = min(screenFrame.maxY, max(anchor.y, screenFrame.minY + size.height))
        let frame = NSRect(x: (anchor.x - size.width / 2).rounded(), y: (top - size.height).rounded(),
                           width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// One material view under each surface. Views are reused while the count
    /// and material stay the same, which is every report but the first.
    private func updateBackgrounds() {
        guard let container, let view = webContent?.webView, let layout else { return }
        if backgrounds.count != layout.surfaces.count || backgroundMaterial != configuration.material {
            backgrounds.forEach { $0.removeFromSuperview() }
            backgrounds = layout.surfaces.map { _ in
                let background = Self.background(configuration.material)
                container.addSubview(background, positioned: .below, relativeTo: view)
                return background
            }
            backgroundMaterial = configuration.material
        }
        for (background, surface) in zip(backgrounds, layout.surfaces) {
            background.frame = NSRect(x: surface.x, y: surface.y, width: surface.width, height: surface.height)
            Self.round(background, radius: surface.radius)
        }
        panel?.invalidateShadow()
    }

    private static func background(_ material: LauncherConfiguration.Material) -> NSView {
        #if compiler(>=6.2)
        if material == .glass, #available(macOS 26.0, *) {
            // Under the web view, glass fills its whole square frame faintly, and
            // the window shadow traces that square as a dark outline. Clipped to
            // its own shape, the shadow follows the rounded corners instead.
            let glass = NSGlassEffectView()
            glass.wantsLayer = true
            glass.layer?.masksToBounds = true
            glass.layer?.cornerCurve = .continuous
            return glass
        }
        #endif
        let effect = makeVibrantBackground(material: {
            switch material {
            case .hud: .hudWindow
            case .sidebar: .sidebar
            case .menu: .menu
            case .glass, .popover: .popover
            }
        }())
        effect.wantsLayer = true
        effect.layer?.masksToBounds = true
        effect.layer?.cornerCurve = .continuous
        effect.layer?.borderWidth = 0.5
        effect.layer?.borderColor = NSColor.separatorColor.cgColor
        return effect
    }

    private static func round(_ view: NSView, radius: Double) {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView {
            glass.cornerRadius = radius
        }
        #endif
        view.layer?.cornerRadius = radius
    }
}

/// Flipped, so a surface's frame is the page's own top-left rectangle.
private final class LauncherContainerView: NSView {
    override var isFlipped: Bool { true }
}
