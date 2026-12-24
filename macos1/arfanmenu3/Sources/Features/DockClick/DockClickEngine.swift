import AppKit
import ApplicationServices

final class DockClickEngine: FeatureEngine {
    /// The Dock opens a context menu for a middle click. Take the complete
    /// click away from it, after MiddleClick has converted trackpad input.
    private lazy var tap = EventTap(events: [.leftMouseDown, .otherMouseDown, .otherMouseUp, .otherMouseDragged], owner: self,
                                    name: "dockclick", place: .tailAppendEventTap) { owner, type, event in
        owner.handle(type: type, event: event)
    }
    private var swallowingMiddleUp = false

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let point = event.location
        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        let generation = generation
        let activeAtClick = lastActiveApplication
        if type == .leftMouseDown {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isRunning, self.generation == generation else { return }
                self.inspect(point: point, activeAtClick: activeAtClick)
            }
        } else if button == 2 {
            if type == .otherMouseUp, swallowingMiddleUp {
                swallowingMiddleUp = false
                return nil
            }
            if type == .otherMouseDragged, swallowingMiddleUp { return nil }
            guard type == .otherMouseDown, middleClickNewWindowEnabled,
                  let item = applicationDockItem(at: point) else { return Unmanaged.passUnretained(event) }
            swallowingMiddleUp = true
            // Only the bounded hit test is needed to decide whether to consume
            // this click. URL resolution, launching, and activation happen later.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isRunning, self.middleClickNewWindowEnabled,
                      self.generation == generation else { return }
                AXUIElementSetMessagingTimeout(item, 0)
                let title = item.string(kAXTitleAttribute) ?? item.string(kAXDescriptionAttribute)
                guard let target = self.target(for: item, title: title) else { return }
                self.usageHandler?()
                self.openNewWindow(for: target)
            }
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    #if SELFTEST
    var applicationItemForTesting: ((CGPoint) -> AXUIElement?)?
    func processForTesting(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        tap.receive(type: event.type, event: event)
    }
    #endif
    private var activationObserver: NSObjectProtocol?
    private var lastActiveApplication: NSRunningApplication?
    /// Shared with ⌘` and App Switcher: one window order, one way to raise a window.
    /// Built on the main queue, where every cycle runs.
    private var windowManager: AppWindowManager?
    private var generation = 0
    private var windowRequest: UUID?
    private(set) var isRunning = false
    private(set) var diagnostic: String?
    var usageHandler: (() -> Void)?
    var windowSort: WindowSort = .layout
    var cycleEnabled = false
    var middleClickNewWindowEnabled = false {
        didSet { if !middleClickNewWindowEnabled { windowRequest = nil } }
    }

    func start() {
        guard !isRunning else { return }
        guard tap.start() else { diagnostic = "Accessibility permission is required."; return }
        isRunning = true
        remember(NSWorkspace.shared.frontmostApplication)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.remember(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        diagnostic = nil
    }

    func stop() {
        generation += 1
        windowRequest = nil
        swallowingMiddleUp = false
        tap.stop()
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil; lastActiveApplication = nil; windowManager = nil; isRunning = false
    }

    private func remember(_ app: NSRunningApplication?) {
        guard let app, app.bundleIdentifier != "com.apple.dock", app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        lastActiveApplication = app
    }

    private func inspect(point: CGPoint, activeAtClick: NSRunningApplication?) {
        guard AXIsProcessTrusted() else { return }
        guard let dockItem = dockItem(at: point) else { return }
        AXUIElementSetMessagingTimeout(dockItem, 0)
        let title = dockItem.string(kAXTitleAttribute) ?? dockItem.string(kAXDescriptionAttribute)
        guard let target = target(for: dockItem, title: title) else { return }
        windowRequest = nil

        guard cycleEnabled,
              let activeApp = activeAtClick, !activeApp.isTerminated,
              target.matches(bundleURL: activeApp.bundleURL, localizedName: activeApp.localizedName) else { return }
        let generation = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, weak activeApp] in
            guard let self, self.isRunning, self.cycleEnabled, self.generation == generation, let activeApp,
                  !activeApp.isTerminated,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == activeApp.processIdentifier else { return }
            self.cycle(activeApp)
        }
    }

    private func openNewWindow(for target: DockApplicationTarget) {
        if let app = application(for: target) {
            openNewWindow(in: app)
        } else if case .url(let url) = target {
            // Launching creates the initial window; Command-N could add a second.
            windowRequest = nil
            let configuration = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, error in
                DispatchQueue.main.async {
                    if let error { self?.diagnostic = error.localizedDescription }
                }
            }
        }
    }

    private func applicationDockItem(at point: CGPoint) -> AXUIElement? {
        #if SELFTEST
        if let applicationItemForTesting { return applicationItemForTesting(point) }
        #endif
        guard AXIsProcessTrusted(), let item = dockItem(at: point),
              item.string(kAXSubroleAttribute) == "AXApplicationDockItem" else { return nil }
        return item
    }

    private func target(for dockItem: AXUIElement, title: String?) -> DockApplicationTarget? {
        let rawURL = dockItem.attribute(kAXURLAttribute)
        let url = (rawURL as? URL) ?? (rawURL as? String).flatMap(URL.init(string:))
        return DockApplicationTarget(subrole: dockItem.string(kAXSubroleAttribute), url: url, title: title)
    }

    private func application(for target: DockApplicationTarget) -> NSRunningApplication? {
        let matches = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && target.matches(bundleURL: $0.bundleURL, localizedName: $0.localizedName)
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private func openNewWindow(in app: NSRunningApplication) {
        let request = UUID()
        windowRequest = request
        diagnostic = nil
        app.activate(options: [.activateAllWindows])
        sendNewWindowWhenActive(in: app, request: request)
    }

    private func sendNewWindowWhenActive(in app: NSRunningApplication, request: UUID, attempt: Int = 0) {
        // Keep the application alive across retries, and cancel obsolete work
        // when disabled, stopped, or another Dock app is clicked.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.isRunning, self.middleClickNewWindowEnabled,
                  self.windowRequest == request, !app.isTerminated else { return }
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
                self.windowRequest = nil
                let shortcut = NewWindowShortcut.shortcut(bundleIdentifier: app.bundleIdentifier,
                                                         localizedName: app.localizedName)
                ShortcutSender.emit(shortcut, to: app.processIdentifier)
            } else if attempt < 39 {
                self.sendNewWindowWhenActive(in: app, request: request, attempt: attempt + 1)
            } else {
                self.windowRequest = nil
                self.diagnostic = "The clicked app did not become active in time."
            }
        }
    }

    private func dockItem(at point: CGPoint) -> AXUIElement? {
        var value: AXUIElement?
        let system = AXUIElementCreateSystemWide()
        // A stalled Accessibility server must not disable the input tap.
        AXUIElementSetMessagingTimeout(system, 0.01)
        defer { AXUIElementSetMessagingTimeout(system, AccessibilityTimeout.standard) }
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &value) == .success else { return nil }
        var candidate = value
        for _ in 0..<4 {
            guard let element = candidate else { return nil }
            AXUIElementSetMessagingTimeout(element, 0.01)
            if element.string(kAXRoleAttribute) == "AXDockItem" { return element }
            guard let next = element.attribute(kAXParentAttribute), CFGetTypeID(next) == AXUIElementGetTypeID() else { return nil }
            candidate = (next as! AXUIElement)
        }
        return nil
    }

    /// Runs on the main queue, from `inspect`'s delayed check.
    private func cycle(_ app: NSRunningApplication) {
        let sort = windowSort
        MainActor.assumeIsolated {
            let manager = windowManager ?? AppWindowManager()
            windowManager = manager
            manager.sort = sort
            do {
                try manager.cycle(pid: app.processIdentifier)
                usageHandler?()
            }
            catch { DebugLog.shared.log("dockclick", error.localizedDescription) }
        }
    }
}
