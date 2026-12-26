import AppKit
import ApplicationServices

/// App Palette: a small panel of buttons, for shortcuts and menu items, beside the active window, or
/// every window, of the apps it is turned on for. Joins three parts that know nothing of each
/// other: the tracker says which windows are where, the settings say what each
/// app's palette holds and where it sits (`AppPaletteLayout`), and a renderer
/// draws it. Needs Accessibility, to see other apps' windows and to send keys.
@MainActor
final class AppPaletteEngine: @preconcurrency FeatureEngine {
    private(set) var isRunning = false
    var diagnostic: String? {
        guard isRunning else { return nil }
        return AXIsProcessTrusted() ? nil : "App Palette needs Accessibility permission to follow windows."
    }
    /// Called after each action is sent, for Statistics.
    var actionPerformed: (() -> Void)?
    /// Called when an action could not be sent, with what to tell the person.
    var failed: ((String) -> Void)?
    /// Called when a menu item was not run, with its button's title and why.
    var menuItemFailed: ((String, String) -> Void)?
    /// A choice from a palette's menu that the Engine does not run itself, and
    /// the bundle id of the app whose palette it was. `AppPaletteMenu.applying`
    /// turns a settings choice into new settings.
    var menuChosen: ((String, String) -> Void)?
    private(set) var settings = AppPaletteSettings()
    private let tracker = AppPaletteWindowTracker()
    /// Next Window steps through an app's windows left to right, then top to bottom.
    private let windowCycler = AppWindowManager()
    private var panels: [AppPaletteWindowID: AppPalettePanel] = [:]
    /// Palettes put away while their window is dragged, with Hide while dragging on.
    private var hiddenForDrag: Set<AppPaletteWindowID> = []

    /// How many windows carry a palette now, for Settings.
    var windowCount: Int { panels.values.filter(\.isVisible).count }

    init() {
        windowCycler.sort = .layout
        tracker.changed = { [weak self] windows in self?.place(windows) }
        tracker.moved = { [weak self] window in self?.follow(window) }
        tracker.dragging = { [weak self] id, active in self?.dragging(id, active) }
    }

    func configure(_ settings: AppPaletteSettings) {
        guard settings != self.settings else { return }
        self.settings = settings
        guard isRunning else { return }
        tracker.track(bundleIDs: settings.enabledBundleIDs)
        place(tracker.windows)
    }

    func start() {
        guard !isRunning, AXIsProcessTrusted() else { return }
        isRunning = true
        tracker.track(bundleIDs: settings.enabledBundleIDs)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        tracker.stop()
        panels.values.forEach { $0.orderOut(nil) }
        panels.removeAll()
        hiddenForDrag.removeAll()
    }

    /// Puts a palette beside each window, ordered just above it, and removes
    /// the rest. Runs after each full read of the windows, not on every step of
    /// a drag, which only moves one palette (`follow`).
    private func place(_ windows: [AppPaletteWindow]) {
        guard isRunning else { return }
        var kept = Set<AppPaletteWindowID>()
        for window in windows where !settings.activeWindowOnly || window.isActive {
            guard let panel = layout(window) else { continue }
            kept.insert(window.id)
            if hiddenForDrag.contains(window.id) { continue }
            // Just above its window, so other apps' windows still cover it as they cover the window.
            panel.order(.above, relativeTo: window.windowNumber)
        }
        for (id, panel) in panels where !kept.contains(id) {
            panel.orderOut(nil)
            panels[id] = nil
        }
    }

    /// One step of a moving window: its palette moves, and nothing else is touched.
    private func follow(_ window: AppPaletteWindow) {
        guard isRunning, !hiddenForDrag.contains(window.id), panels[window.id] != nil else { return }
        _ = layout(window)
    }

    private func dragging(_ id: AppPaletteWindowID, _ active: Bool) {
        if active {
            guard settings.hideWhileDragging, let panel = panels[id] else { return }
            hiddenForDrag.insert(id)
            panel.orderOut(nil)
        } else {
            // The read that follows the drag shows it again where the window landed.
            hiddenForDrag.remove(id)
        }
    }

    /// Fills and frames a window's palette; nil when the window gets none.
    private func layout(_ window: AppPaletteWindow) -> AppPalettePanel? {
        guard let app = settings.app(bundleID: window.bundleID), app.enabled, app.hasButtons else { return nil }
        let placement = settings.placement(for: app)
        let panel = panels[window.id] ?? makePanel(for: window.id)
        panel.tracked = (window.id, window.pid)
        panel.show(actions: app.actions, display: settings.display(for: app), vertical: placement.side.isVertical,
                   footer: settings.showWindowCount ? String(window.appWindowCount) : nil)
        let size = panel.frame.size
        guard AppPaletteLayout.fits(window: window.frame, size: size, side: placement.side) else { panel.orderOut(nil); return nil }
        let screen = NSScreen.screens.max { $0.frame.intersection(window.frame).area < $1.frame.intersection(window.frame).area }
        let frame = AppPaletteLayout.frame(window: window.frame, size: size, placement: placement,
                                           screen: screen?.visibleFrame ?? window.frame.insetBy(dx: -2000, dy: -2000))
        if frame.size == panel.frame.size { if frame.origin != panel.frame.origin { panel.setFrameOrigin(frame.origin) } }
        else { panel.setFrame(frame, display: true) }
        return panel
    }

    private func makePanel(for id: AppPaletteWindowID) -> AppPalettePanel {
        let panel = AppPalettePanel()
        panel.events = AppPaletteEvents(
            action: { [weak self, weak panel] action, click in
                guard let self, let panel, let tracked = panel.tracked else { return }
                if click == .left, let path = action.menuPath {
                    self.runMenuItem(path, title: action.title, window: tracked.id, pid: tracked.pid)
                    return
                }
                if action.shortcut(for: click) == nil {
                    // An action with nothing of its own on a right-click opens the menu.
                    if click == .right { self.showMenu(on: panel) }
                    return
                }
                self.perform(action, click: click, window: tracked.id, pid: tracked.pid)
            },
            count: { [weak self, weak panel] click in
                guard let self, let panel, let tracked = panel.tracked else { return }
                switch click {
                case .left: self.nextWindow(pid: tracked.pid)
                case .right: self.showMenu(on: panel)
                case .middle: break
                }
            })
        panel.onBackgroundRightClick = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.showMenu(on: panel)
        }
        panels[id] = panel
        return panel
    }

    /// The palette's menu, for the app whose window it is beside.
    private func showMenu(on panel: AppPalettePanel) {
        guard let tracked = panel.tracked, let view = panel.contentView,
              let bundleID = tracker.windows.first(where: { $0.id == tracked.id })?.bundleID,
              let app = settings.app(bundleID: bundleID),
              let choice = AppPaletteMenu().show(settings: settings, app: app, over: view) else { return }
        if choice == "nextWindow" { nextWindow(pid: tracked.pid) } else { menuChosen?(choice, bundleID) }
    }

    /// Brings the app's next window forward, in layout order, as ⌘` does.
    func nextWindow(pid: pid_t) {
        do { try windowCycler.cycle(pid: pid) }
        catch { failed?(error.localizedDescription) }
    }

    /// Brings the palette's window forward, then sends the shortcut for this
    /// click to its app once the app is in front, so it lands in that window.
    func perform(_ action: AppPaletteAction, click: AppPaletteClick = .left, window: AppPaletteWindowID, pid: pid_t) {
        guard let shortcut = action.shortcut(for: click) else { return }
        bringForward(window, pid: pid, until: { true }) { [weak self] _ in
            ShortcutSender.emit(shortcut, to: pid)
            self?.actionPerformed?()
        }
    }

    /// Brings the palette's window forward, then runs this item of its app's
    /// menus. Menus act on the window in use, so unlike a shortcut, nothing is
    /// run when the app does not come to the front.
    func runMenuItem(_ path: [String], title: String, window: AppPaletteWindowID, pid: pid_t) {
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "The app"
        func report(_ problem: AppMenuProblem) { menuItemFailed?(title, problem.message(path: path, app: name)) }
        bringForward(window, pid: pid, until: { AppPaletteWindowTracker.isFocused(window, pid: pid) }) { [weak self] inFront in
            guard inFront else { return report(.notInFront) }
            DispatchQueue.global(qos: .userInitiated).async {
                let problem = AppMenuReader.press(path, pid: pid)
                DispatchQueue.main.async {
                    if let problem { report(problem) } else { self?.actionPerformed?() }
                }
            }
        }
    }

    /// Focuses the window, waits up to half a second for its app to be in front
    /// and `ready`, then says whether the app is in front.
    private func bringForward(_ window: AppPaletteWindowID, pid: pid_t, until ready: @escaping () -> Bool, then: @escaping (Bool) -> Void) {
        do { try tracker.focus(window, pid: pid) }
        catch { failed?(error.localizedDescription); return }
        let deadline = Date().addingTimeInterval(0.5)
        func check() {
            let inFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            if (inFront && ready()) || Date() >= deadline { then(inFront); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { check() }
        }
        check()
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// One palette: a translucent rounded panel holding a renderer's buttons.
/// It never takes the focus, so clicking a button leaves the app in charge.
final class AppPalettePanel: NSPanel {
    var events = AppPaletteEvents(action: { _, _ in }, count: { _ in })
    var onBackgroundRightClick: (() -> Void)?
    /// The window this palette belongs to, and its app.
    var tracked: (id: AppPaletteWindowID, pid: pid_t)?
    private let effect: NSVisualEffectView
    private var shown: (actions: [AppPaletteAction], display: AppPaletteDisplay, vertical: Bool, footer: String?)?

    init() {
        effect = makeVibrantBackground(material: .hudWindow)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = false
        level = .normal
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        animationBehavior = .none
        collectionBehavior = [.ignoresCycle, .fullScreenNone]
        effect.wantsLayer = true
        effect.layer?.cornerRadius = AppPaletteMetrics.cornerRadius
        effect.layer?.masksToBounds = true
        contentView = effect
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// A right-click anywhere but on a button: the padding between and around them.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            var view = contentView?.hitTest(event.locationInWindow)
            while let current = view, !(current is AppPaletteButton) {
                if current is AppPaletteDecoration { return }
                view = current.superview
            }
            if view == nil { onBackgroundRightClick?(); return }
        }
        super.sendEvent(event)
    }

    /// Draws the buttons again only when what they show has changed.
    func show(actions: [AppPaletteAction], display: AppPaletteDisplay, vertical: Bool, footer: String?) {
        if let shown, shown.actions == actions, shown.display == display, shown.vertical == vertical, shown.footer == footer { return }
        shown = (actions, display, vertical, footer)
        effect.subviews.forEach { $0.removeFromSuperview() }
        // Through `self`, so events set after the buttons are made still reach them.
        let content = AppPaletteRenderers.renderer(for: display).view(for: actions, vertical: vertical, footer: footer, events: AppPaletteEvents(
            action: { [weak self] action, click in self?.events.action(action, click) },
            count: { [weak self] click in self?.events.count(click) }))
        content.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            content.topAnchor.constraint(equalTo: effect.topAnchor),
        ])
        content.layoutSubtreeIfNeeded()
        setContentSize(content.fittingSize)
    }
}
