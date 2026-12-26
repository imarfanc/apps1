import AppKit
import ApplicationServices

/// An Accessibility window, comparable and hashable by the element itself.
struct AppPaletteWindowID: Hashable {
    let element: AXUIElement
    static func == (lhs: Self, rhs: Self) -> Bool { CFEqual(lhs.element, rhs.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}

/// A window that should carry a palette right now: a standard window of an app
/// the palette is on for, on screen in the current Space, not minimized, not
/// full screen, and its app not hidden.
struct AppPaletteWindow: Equatable {
    var id: AppPaletteWindowID
    var pid: pid_t
    var bundleID: String
    /// AppKit screen coordinates, origin at the bottom left of the main display.
    var frame: CGRect
    /// The window server's number, which the palette is ordered just above.
    var windowNumber: Int
    /// How many standard windows its app has open, in any state.
    var appWindowCount = 1
    /// The focused window of the app in front.
    var isActive = false
}

/// Follows the windows of the apps it is given, and reports the whole list
/// after anything that can change it: a window opening, closing, moving,
/// resizing, minimizing, going full screen or to another Space, or its app
/// hiding, launching, quitting or coming forward. Knows nothing of palettes.
///
/// Accessibility notifications say what changed; the window server's on-screen
/// list says what can be seen, since a window in another Space or in full
/// screen is still in its app's window list.
@MainActor
final class AppPaletteWindowTracker {
    /// Every visible window, after any change. Also sent when nothing changed
    /// but an app came forward, so palettes can be ordered above it again.
    var changed: (([AppPaletteWindow]) -> Void)?
    /// One window that is moving or resizing, each time its frame changes,
    /// without the rest of the list: only its palette needs to follow.
    var moved: ((AppPaletteWindow) -> Void)?
    /// A window started (true) or stopped (false) being dragged with the mouse.
    var dragging: ((AppPaletteWindowID, Bool) -> Void)?
    private(set) var windows: [AppPaletteWindow] = []
    private(set) var isTracking = false
    private var bundleIDs: Set<String> = []
    private var observations: [pid_t: Observation] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var displayWatcher: DisplayWatcher?
    private var timer: Timer?
    private var refreshScheduled = false
    /// The window being moved or resized, followed from the window server.
    private var follower: Follower?
    /// Starts following on the press itself, before Accessibility's first
    /// moved notice, which comes a few frames into a drag.
    private var mouseMonitor: Any?

    /// Accessibility only says a window moved, now and then, and its position
    /// lags behind a drag. The window server knows where the window is on every
    /// frame, so a moving window is read from there until it settles.
    private struct Follower {
        var id: AppPaletteWindowID
        var number: Int
        var frame: CGRect
        var settledAt: TimeInterval
        var dragging: Bool
        var timer: Timer
    }
    static let followInterval: TimeInterval = 1.0 / 120
    /// How long a window has to stay put, with the mouse up, before following stops.
    static let settleTime: TimeInterval = 0.15

    private final class Observation {
        let pid: pid_t
        let bundleID: String
        let app: AXUIElement
        let observer: AXObserver
        var windows: Set<AppPaletteWindowID> = []
        init(pid: pid_t, bundleID: String, app: AXUIElement, observer: AXObserver) {
            self.pid = pid; self.bundleID = bundleID; self.app = app; self.observer = observer
        }
    }

    private static let appNotifications = [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification,
                                            kAXApplicationHiddenNotification, kAXApplicationShownNotification,
                                            kAXApplicationActivatedNotification]
    private static let windowNotifications = [kAXWindowMovedNotification, kAXWindowResizedNotification,
                                              kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
                                              kAXUIElementDestroyedNotification]

    /// Lowercased bundle ids. An empty set stops tracking.
    func track(bundleIDs: Set<String>) {
        guard bundleIDs != self.bundleIDs || !isTracking else { return }
        self.bundleIDs = bundleIDs
        guard !bundleIDs.isEmpty, AXIsProcessTrusted() else { stop(); return }
        if !isTracking { begin() }
        syncObservations()
        refresh()
    }

    func stop() {
        guard isTracking else { bundleIDs = []; return }
        isTracking = false; bundleIDs = []
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        displayWatcher = nil
        timer?.invalidate(); timer = nil
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        endFollowing(refresh: false)
        for observation in observations.values { remove(observation) }
        observations.removeAll()
        if !windows.isEmpty { windows = []; changed?([]) }
    }

    private func begin() {
        isTracking = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncObservations(); self?.scheduleRefresh() }
            })
        }
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didWakeNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleRefresh() }
            })
        }
        // The Space animation runs a moment after the notification; read again once it settles.
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleRefresh()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.scheduleRefresh() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { self?.scheduleRefresh() }
            }
        })
        displayWatcher = DisplayWatcher { [weak self] in self?.scheduleRefresh() }
        // A press on or just outside a window with a palette may start a move or
        // a resize. Following ends by itself once the mouse is up and the window still.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let point = NSEvent.mouseLocation
                if let window = self.windows.first(where: { $0.frame.insetBy(dx: -6, dy: -6).contains(point) }) { self.follow(window) }
            }
        }
        // A safety net for what sends no notification, such as Mission Control
        // moving a window to another Space.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Observers

    private func syncObservations() {
        guard isTracking else { return }
        let running = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && bundleIDs.contains($0.bundleIdentifier?.lowercased() ?? "")
        }
        let live = Set(running.map(\.processIdentifier))
        for (pid, observation) in observations where !live.contains(pid) {
            remove(observation); observations[pid] = nil
        }
        for app in running where observations[app.processIdentifier] == nil {
            if let observation = observe(app) { observations[app.processIdentifier] = observation }
        }
    }

    private func observe(_ app: NSRunningApplication) -> Observation? {
        var created: AXObserver?
        guard let bundleID = app.bundleIdentifier,
              AXObserverCreate(app.processIdentifier, appPaletteObserverCallback, &created) == .success, let observer = created else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        let observation = Observation(pid: app.processIdentifier, bundleID: bundleID, app: element, observer: observer)
        for name in Self.appNotifications {
            _ = AXObserverAddNotification(observer, element, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        return observation
    }

    private func remove(_ observation: Observation) {
        for window in observation.windows {
            for name in Self.windowNotifications { _ = AXObserverRemoveNotification(observation.observer, window.element, name as CFString) }
        }
        for name in Self.appNotifications { _ = AXObserverRemoveNotification(observation.observer, observation.app, name as CFString) }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observation.observer), .defaultMode)
    }

    private func watch(_ window: AppPaletteWindowID, in observation: Observation) {
        guard observation.windows.insert(window).inserted else { return }
        for name in Self.windowNotifications {
            _ = AXObserverAddNotification(observation.observer, window.element, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
    }

    fileprivate func handle(element: AXUIElement, notification: String) {
        guard isTracking else { return }
        switch notification {
        case kAXWindowMovedNotification, kAXWindowResizedNotification:
            // A window with a palette is followed until it settles; the full read
            // afterwards catches full screen. Any other window is just read again.
            let id = AppPaletteWindowID(element: element)
            if let window = windows.first(where: { $0.id == id }) { follow(window) } else { scheduleRefresh(after: 0.25) }
        case kAXUIElementDestroyedNotification:
            let id = AppPaletteWindowID(element: element)
            if follower?.id == id { endFollowing(refresh: false) }
            for observation in observations.values { observation.windows.remove(id) }
            windows.removeAll { $0.id == id }
            changed?(windows)
            scheduleRefresh()
        default: scheduleRefresh()
        }
    }

    // MARK: Reading

    private func scheduleRefresh(after delay: TimeInterval = 0.05) {
        guard isTracking, !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.refreshScheduled = false
            self?.refresh()
        }
    }

    func refresh() {
        // Mid-drag, Accessibility and the window server disagree about where the
        // window is, so it would not match and its palette would flicker away.
        guard isTracking, follower == nil else { return }
        let onScreen = Self.onScreenWindows()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var next: [AppPaletteWindow] = []
        for observation in observations.values {
            guard let app = NSRunningApplication(processIdentifier: observation.pid), !app.isTerminated, !app.isHidden,
                  let elements = observation.app.attribute(kAXWindowsAttribute) as? [AXUIElement] else { continue }
            let visible = onScreen[observation.pid] ?? []
            let focused = observation.pid == frontPID ? observation.app.attribute(kAXFocusedWindowAttribute) : nil
            var found: [AppPaletteWindow] = []
            var count = 0
            for element in elements {
                let id = AppPaletteWindowID(element: element)
                watch(id, in: observation)
                guard AppWindowManager.isStandard(element) else { continue }
                count += 1
                guard (element.attribute(kAXMinimizedAttribute) as? Bool) != true,
                      (element.attribute("AXFullScreen") as? Bool) != true,
                      let frame = Self.frame(of: element),
                      let number = Self.match(frame, in: visible) else { continue }
                found.append(AppPaletteWindow(id: id, pid: observation.pid, bundleID: observation.bundleID, frame: frame, windowNumber: number,
                                              isActive: focused.map { CFEqual($0, element) } ?? false))
            }
            next += found.map { var window = $0; window.appWindowCount = count; return window }
        }
        windows = next
        changed?(next)
    }

    // MARK: Following a moving window

    private func follow(_ window: AppPaletteWindow) {
        if let follower {
            if follower.id == window.id { return }
            endFollowing(refresh: false)
        }
        let timer = Timer(timeInterval: Self.followInterval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(timer, forMode: .common)
        follower = Follower(id: window.id, number: window.windowNumber, frame: window.frame,
                            settledAt: ProcessInfo.processInfo.systemUptime, dragging: false, timer: timer)
        step()
    }

    private func step() {
        guard var follower, let index = windows.firstIndex(where: { $0.id == follower.id }) else { endFollowing(refresh: true); return }
        let now = ProcessInfo.processInfo.systemUptime
        let mouseDown = NSEvent.pressedMouseButtons & 1 != 0
        if mouseDown, !follower.dragging {
            follower.dragging = true
            dragging?(follower.id, true)
        }
        if let frame = Self.liveFrame(number: follower.number), frame != follower.frame {
            follower.frame = frame
            follower.settledAt = now
            windows[index].frame = frame
            moved?(windows[index])
        }
        self.follower = follower
        if !mouseDown, now - follower.settledAt >= Self.settleTime { endFollowing(refresh: true) }
    }

    private func endFollowing(refresh: Bool) {
        guard let follower else { return }
        follower.timer.invalidate()
        self.follower = nil
        if follower.dragging { dragging?(follower.id, false) }
        if refresh { self.refresh() }
    }

    /// One window's frame as the window server has it now, in AppKit coordinates.
    private static func liveFrame(number: Int) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(number)) as? [[String: Any]],
              let bounds = list.first?[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return appKitFrame(rect)
    }

    /// The window's frame in AppKit coordinates. Accessibility measures from
    /// the top left of the main display, the window server's way.
    static func frame(of element: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = element.attribute(kAXPositionAttribute), let extent = element.attribute(kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return appKitFrame(CGRect(origin: origin, size: size))
    }

    static func appKitFrame(_ rect: CGRect, mainHeight: CGFloat? = nil) -> CGRect {
        let height = mainHeight ?? NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Normal-level windows on screen now, by owner, in AppKit coordinates.
    private static func onScreenWindows() -> [pid_t: [(number: Int, frame: CGRect)]] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [:] }
        var result: [pid_t: [(Int, CGRect)]] = [:]
        for entry in list {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let number = entry[kCGWindowNumber as String] as? Int,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { continue }
            result[pid, default: []].append((number, appKitFrame(rect)))
        }
        return result
    }

    /// The on-screen window with this frame, give or take a point of rounding.
    static func match(_ frame: CGRect, in candidates: [(number: Int, frame: CGRect)]) -> Int? {
        candidates.first { candidate in
            abs(candidate.frame.minX - frame.minX) <= 2 && abs(candidate.frame.minY - frame.minY) <= 2
                && abs(candidate.frame.width - frame.width) <= 2 && abs(candidate.frame.height - frame.height) <= 2
        }?.number
    }

    // MARK: Acting

    /// Whether this is the window its app is working in.
    static func isFocused(_ id: AppPaletteWindowID, pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        return app.attribute(kAXFocusedWindowAttribute).map { CFEqual($0, id.element) } ?? false
    }

    /// Brings this window to the front, ready for a shortcut. Throws when
    /// macOS will not, as `AppWindowManager` does.
    func focus(_ id: AppPaletteWindowID, pid: pid_t) throws {
        guard AXIsProcessTrusted() else { throw AppWindowError.accessibilityRequired("App Palette needs Accessibility permission.") }
        if (id.element.attribute(kAXMinimizedAttribute) as? Bool) == true {
            _ = AXUIElementSetAttributeValue(id.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if NSRunningApplication(processIdentifier: pid)?.activate(options: []) != true {
            guard AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success else {
                throw AppWindowError.message("macOS could not bring this app forward. Try again.")
            }
        }
        _ = AXUIElementSetAttributeValue(id.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementPerformAction(id.element, kAXRaiseAction as CFString)
    }
}

/// Accessibility calls back on the main run loop, where the source was added.
/// The tracker removes every notification before it goes, in `stop()`.
private let appPaletteObserverCallback: AXObserverCallback = { _, element, notification, refcon in
    guard let refcon else { return }
    let tracker = Unmanaged<AppPaletteWindowTracker>.fromOpaque(refcon).takeUnretainedValue()
    let name = notification as String
    MainActor.assumeIsolated { tracker.handle(element: element, notification: name) }
}
