import AppKit

@MainActor
final class AppSwitcherPanelManager {
    var contentDidLoad: ((WebContent) -> Void)?
    var changed: (() -> Void)?
    var filesDropped: ((String, [URL]) -> Void)?
    private(set) var webContent: WebContent?
    private var effect: NSVisualEffectView?
    private var backgroundView: SwitcherBackgroundView?
    private var tooltip: NSPanel?
    private var tooltipLabel: SwitcherUsageView?
    private let usageMonitor = AppSwitcherUsageMonitor()
    private var hoverDetails: (name: String, rect: SwitcherHover, pid: Int32?)?
    private var contextGraceUntil: TimeInterval = 0
    private var panel: SwitcherPanel?
    private var configuration = AppSwitcherConfiguration()
    private var enabled = false
    private var count = 0
    private var hasPinnedBoundary = false
    private var visibility = SwitcherVisibility()
    private var timer: Timer?
    private var displayWatcher: DisplayWatcher?
    private var spaceObserver: NSObjectProtocol?
    private var mouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var edgeFrame = CGRect.zero
    private var runway = CGRect.zero
    var contextMenuActive = false
    var actionPending = false
    private var fileDragActive = false
    private var errorPresented = false
    var isVisible: Bool { panel?.isVisible == true }

    static func displayID(_ screen: NSScreen) -> String {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return "main" }
        return CFUUIDCreateString(nil, uuid) as String
    }
    static var displays: [SwitcherDisplay] {
        NSScreen.screens.map { SwitcherDisplay(id: displayID($0), name: $0.localizedName) }
    }
    static func selectedDisplayIndex(ids: [String], preferred: String, main: Int) -> Int? {
        guard !ids.isEmpty else { return nil }
        return ids.firstIndex(of: preferred) ?? min(max(main, 0), ids.count - 1)
    }

    func configure(enabled: Bool, configuration: AppSwitcherConfiguration, count: Int, hasPinnedBoundary: Bool = false, backgroundImage: CGImage? = nil) {
        if self.configuration.hoverMetrics != configuration.hoverMetrics { hideHoverLabel() }
        let reset = self.enabled != enabled || self.configuration.mode != configuration.mode
        self.hasPinnedBoundary = hasPinnedBoundary
        self.enabled = enabled; self.configuration = configuration; self.count = count
        if !enabled { stop(); return }
        if reset { visibility.reset(mode: configuration.mode) }
        if panel == nil { build() }
        if displayWatcher == nil {
            displayWatcher = DisplayWatcher { [weak self] in self?.layout(); self?.changed?() }
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.layout() }
                }
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.outsideClick() }
            }
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.outsideClick() }
                return event
            }
        }
        // Reading the cursor location needs no Accessibility grant; there is no global input tap.
        if configuration.mode == .autoHide, timer == nil {
            timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.trackPointer() }
            }
            RunLoop.main.add(timer!, forMode: .common)
        } else if configuration.mode != .autoHide { timer?.invalidate(); timer = nil }
        panel?.acceptsKeyboard = configuration.mode == .onDemand
        panel?.collectionBehavior = configuration.mode == .persistent
            ? [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            : [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        switch configuration.appearance {
        case .system: panel?.appearance = nil
        case .light: panel?.appearance = NSAppearance(named: .aqua)
        case .dark: panel?.appearance = NSAppearance(named: .darkAqua)
        }
        switch configuration.material {
        case .hud: effect?.material = .hudWindow
        case .sidebar: effect?.material = .sidebar
        case .popover: effect?.material = .popover
        }
        backgroundView?.image = backgroundImage
        backgroundView?.isHidden = configuration.backgroundMode != .image || backgroundImage == nil
        layout()
    }

    private func build() {
        let content = WebContent(page: "switcher")
        let panel = SwitcherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.owner = self
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
        let effect = makeVibrantBackground(material: .hudWindow)
        self.effect = effect
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12; effect.layer?.masksToBounds = true
        let background = SwitcherBackgroundView(frame: effect.bounds)
        background.autoresizingMask = [.width, .height]; background.isHidden = true
        effect.addSubview(background); backgroundView = background
        content.webView.frame = effect.bounds
        content.webView.autoresizingMask = [.width, .height]
        effect.addSubview(content.webView)
        panel.contentView = effect
        // WebKit only hit-tests hover in a key window, and the switcher is rarely key,
        // so the pointer is tracked here and the page is told where it is.
        effect.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                              owner: panel, userInfo: nil))
        self.panel = panel; webContent = content
        if let dropView = content.webView as? AppSwitcherDropWebView {
            dropView.dragChanged = { [weak self, weak content] active, bundleID in
                self?.fileDragActive = active
                self?.hideHoverLabel()
                content?.dispatch(event: "appSwitcher.fileDrag", payload: ["active": active, "bundleID": bundleID as Any? ?? NSNull()])
            }
            dropView.filesDropped = { [weak self] bundleID, urls in self?.filesDropped?(bundleID, urls) }
        }
        content.host = panel
        contentDidLoad?(content)
        content.loadIfNeeded()
    }

    private func stop() {
        (webContent?.webView as? AppSwitcherDropWebView)?.endFileDrag()
        hideHoverLabel()
        visibility.dismiss(); panel?.orderOut(nil)
        timer?.invalidate(); timer = nil
        displayWatcher?.stop()
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        displayWatcher = nil; spaceObserver = nil; mouseMonitor = nil; localMouseMonitor = nil
        contextMenuActive = false; actionPending = false
    }

    private func layout() {
        guard enabled, let panel else { return }
        let screens = NSScreen.screens
        let main = screens.firstIndex(where: { $0 == NSScreen.main }) ?? 0
        guard let index = Self.selectedDisplayIndex(ids: screens.map(Self.displayID), preferred: configuration.displayID, main: main) else {
            hideHoverLabel(); panel.orderOut(nil); return
        }
        let screen = screens[index]
        let frame = AppSwitcherLayout.frame(configuration: configuration, available: screen.visibleFrame, count: count, hasPinnedBoundary: hasPinnedBoundary)
        // Every app activation lays out again, so the switcher follows the main
        // display; only a real move leaves the hover label in the wrong place.
        if panel.frame != frame { hideHoverLabel(); panel.setFrame(frame, display: true) }
        edgeFrame = AppSwitcherLayout.trigger(frame: frame, screen: screen.frame, edge: configuration.edge)
        runway = frame.union(edgeFrame).insetBy(dx: -10, dy: -10)
        applyVisibility()
    }

    private func trackPointer() {
        let point = NSEvent.mouseLocation
        visibility.update(now: ProcessInfo.processInfo.systemUptime, atEdge: AppSwitcherLayout.isAtEdge(point, trigger: edgeFrame),
                          inRunway: runway.contains(point), busy: fileDragActive || contextMenuActive || actionPending || errorPresented || ProcessInfo.processInfo.systemUptime < contextGraceUntil,
                          hideDelay: Double(configuration.autoHideDelay) / 1000,
                          showDelay: Double(configuration.autoShowDelay) / 1000)
        applyVisibility()
    }
    private func applyVisibility() {
        guard enabled, let panel else { return }
        if visibility.visible {
            if !panel.isVisible { webContent?.willShow(); panel.orderFrontRegardless() }
        } else if panel.isVisible { hideHoverLabel(); panel.orderOut(nil) }
    }
    func toggle() {
        guard enabled else { return }
        visibility.toggle(); applyVisibility()
        if visibility.visible, configuration.mode == .onDemand {
            panel?.makeKey()
            if let webContent { panel?.makeFirstResponder(webContent.webView) }
            webContent?.dispatch(event: "appSwitcher.opened", payload: [:])
        }
    }
    func pointerContextMenu(_ event: NSEvent) {
        guard let content = webContent else { return }
        hideHoverLabel()
        let point = content.webView.convert(event.locationInWindow, from: nil)
        contextGraceUntil = ProcessInfo.processInfo.systemUptime + 1
        content.dispatch(event: "appSwitcher.contextMenu", payload: [
            "button": event.type == .otherMouseDown ? "middle" : "right",
            "x": point.x, "y": content.webView.isFlipped ? point.y : content.webView.bounds.height - point.y,
        ])
    }
    /// `nil` means the pointer left; the page then forgets which tile it was over.
    func pointerMoved(_ event: NSEvent?, entered: Bool = false) {
        guard let content = webContent else { return }
        guard let event else { hideHoverLabel(); content.dispatch(event: "appSwitcher.pointer", payload: [:]); return }
        let point = content.webView.convert(event.locationInWindow, from: nil)
        content.dispatch(event: "appSwitcher.pointer", payload: [
            "x": point.x, "y": content.webView.isFlipped ? point.y : content.webView.bounds.height - point.y, "entered": entered,
        ])
    }
    func dismiss() { hideHoverLabel(); visibility.dismiss(); applyVisibility() }
    func settingsMenu(hasImage: Bool, cycling: AppSwitcherSettingsMenu.Cycling) -> String? {
        guard let view = webContent?.webView else { return nil }
        hideHoverLabel(); contextMenuActive = true
        defer { contextMenuActive = false; contextGraceUntil = ProcessInfo.processInfo.systemUptime + 0.5 }
        return AppSwitcherSettingsMenu().show(configuration: configuration, hasImage: hasImage, cycling: cycling, over: view.superview ?? view)
    }
    func hideHoverLabel() {
        usageMonitor.stop(); hoverDetails = nil
        if let tooltip { panel?.removeChildWindow(tooltip); tooltip.orderOut(nil) }
    }
    func showHoverLabel(name: String, rect: SwitcherHover, pid: Int32? = nil) {
        guard let panel, panel.isVisible, !fileDragActive, !contextMenuActive, !actionPending, webContent != nil else { hideHoverLabel(); return }
        hoverDetails = (name, rect, pid)
        if configuration.hasHoverUsage, let pid {
            usageMonitor.start(pid: pid, network: configuration.hoverNetwork) { [weak self] in self?.renderHoverLabel(snapshot: $0) }
        } else { usageMonitor.stop() }
        renderHoverLabel(snapshot: usageMonitor.snapshot)
    }
    private func renderHoverLabel(snapshot: SwitcherUsageSnapshot) {
        guard let (name, rect, pid) = hoverDetails, let panel, panel.isVisible, let content = webContent else { return }
        let bounds = content.webView.bounds
        let webRect = CGRect(x: rect.x, y: content.webView.isFlipped ? rect.y : Double(bounds.height) - rect.y - rect.height, width: rect.width, height: rect.height)
        guard bounds.intersects(webRect) else { hideHoverLabel(); return }
        let icon = panel.convertToScreen(content.webView.convert(webRect.intersection(bounds), to: nil))
        if tooltip == nil {
            let label = SwitcherUsageView(frame: .zero)
            let tip = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            tip.isOpaque = false; tip.backgroundColor = .clear; tip.hasShadow = true; tip.ignoresMouseEvents = true
            tip.hidesOnDeactivate = false; tip.isReleasedWhenClosed = false; tip.level = panel.level
            tip.contentView = Self.hoverCapsule(holding: label)
            tooltip = tip; tooltipLabel = label
        }
        tooltip?.appearance = panel.appearance
        guard let tooltip, let label = tooltipLabel else { return }
        label.update(name: name, configuration: configuration, snapshot: snapshot, running: pid != nil)
        let screen = panel.screen?.visibleFrame ?? panel.frame
        let width = min(screen.width - 16, label.preferredSize.width)
        let frame = Self.hoverFrame(icon: icon, size: NSSize(width: width, height: label.preferredSize.height), edge: configuration.edge, screen: screen)
        tooltip.setFrame(frame, display: true)
        label.frame = NSRect(origin: .zero, size: frame.size)
        if tooltip.parent != panel { panel.addChildWindow(tooltip, ordered: .above) }
        tooltip.orderFrontRegardless()
    }
    /// Liquid Glass where the system has it, the popover material before macOS 26.
    /// The compiler check keeps an older SDK, which lacks the glass view, building.
    private static func hoverCapsule(holding label: NSView) -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(); glass.cornerRadius = 14
            let content = NSView(); content.addSubview(label)
            glass.contentView = content
            return glass
        }
        #endif
        let material = makeVibrantBackground(material: .popover)
        material.wantsLayer = true; material.layer?.cornerRadius = 14; material.layer?.masksToBounds = true
        material.layer?.borderWidth = 0.5; material.layer?.borderColor = NSColor.separatorColor.cgColor
        material.addSubview(label)
        return material
    }
    static func hoverFrame(icon: CGRect, size: CGSize, edge: AppSwitcherConfiguration.Edge, screen: CGRect) -> CGRect {
        var x = icon.midX - size.width / 2, y = icon.midY - size.height / 2
        switch edge {
        case .left: x = icon.maxX + 12
        case .right: x = icon.minX - size.width - 12
        case .top: y = icon.minY - size.height - 12
        case .bottom: y = icon.maxY + 12
        }
        return CGRect(x: min(max(x, screen.minX + 4), screen.maxX - size.width - 4),
                      y: min(max(y, screen.minY + 4), screen.maxY - size.height - 4), width: size.width, height: size.height)
    }
    private var errorRecovery: (() -> Void)?
    func afterErrorDismissed(_ action: @escaping () -> Void) {
        if errorPresented { errorRecovery = action }
        else { action() }
    }
    private func finishError() {
        errorPresented = false
        let recover = errorRecovery; errorRecovery = nil
        recover?()
    }
    func showError(_ message: String) {
        guard let panel, !errorPresented else { return }
        errorPresented = true
        let alert = NSAlert()
        alert.messageText = "App Switcher"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        // A download can fail after the switcher hid; a sheet there could never be dismissed.
        guard panel.isVisible else {
            NSApp.activate(ignoringOtherApps: true); alert.runModal(); finishError(); return
        }
        alert.beginSheetModal(for: panel) { [weak self] _ in self?.finishError() }
    }
    func actionSucceeded() { if configuration.mode == .onDemand { dismiss() } }
    func lostFocus() {
        guard configuration.mode == .onDemand, !fileDragActive, !contextMenuActive, !actionPending, !errorPresented, ProcessInfo.processInfo.systemUptime >= contextGraceUntil else { return }
        dismiss()
    }
    private func outsideClick() {
        guard let panel, !panel.frame.contains(NSEvent.mouseLocation) else { return }
        lostFocus()
    }
}

/// The image is layer contents, so the compositor scales it; nothing redraws
/// when the switcher is configured again on every app activation.
final class SwitcherBackgroundView: NSView {
    private let tint = CALayer()
    var image: CGImage? { didSet { if image !== oldValue { needsDisplay = true } } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.contentsGravity = .resizeAspectFill; layer?.masksToBounds = true
        tint.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(tint)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// Also runs on an appearance change, which is when the tint needs resolving again.
    override func updateLayer() {
        layer?.contents = image
        tint.frame = bounds
        effectiveAppearance.performAsCurrentDrawingAppearance {
            tint.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.25).cgColor
        }
    }
}

private final class SwitcherPanel: NSPanel {
    weak var owner: AppSwitcherPanelManager?
    var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }
    override func mouseEntered(with event: NSEvent) { owner?.pointerMoved(event, entered: true) }
    override func mouseMoved(with event: NSEvent) { owner?.pointerMoved(event) }
    override func mouseExited(with event: NSEvent) { owner?.pointerMoved(nil) }
    override func sendEvent(_ event: NSEvent) {
        // Middle down is handled natively; suppress its WebKit auxclick on release.
        if event.type == .otherMouseUp && event.buttonNumber == 2 { return }
        if (event.type == .otherMouseDown && event.buttonNumber == 2) || event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            owner?.pointerContextMenu(event)
            return
        }
        if event.type == .keyDown, event.keyCode == 53, attachedSheet == nil { owner?.dismiss(); return }
        super.sendEvent(event)
    }
    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow else { return }
            self.owner?.lostFocus()
        }
    }
}
