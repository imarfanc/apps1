import AppKit
import ApplicationServices

/// Workspace observation only; the panel lives separately and needs no event tap.
@MainActor
final class AppSwitcherEngine: @preconcurrency FeatureEngine {
    private(set) var isRunning = false
    var diagnostic: String? { nil }
    private(set) var items: [SwitcherApp] = []
    private(set) var previousApplication: NSRunningApplication?
    var changed: (() -> Void)?
    var accessibilityRequired: (() -> Void)?
    private var configuration = AppSwitcherConfiguration()
    private var pins: [SwitcherSavedApp] = []
    private var exclusions: [SwitcherSavedApp] = []
    private var observers: [NSObjectProtocol] = []
    /// Activation-policy observers, kept per process and retained alongside the
    /// app they observe. Rebuilding every observer on each launch or quit let
    /// AppKit's own running-app callback message an instance already released
    /// (the 1.4.4 `runningApplicationNotificationCallback` crash), so observers
    /// are now added and invalidated one process at a time.
    private var policyObservations: [pid_t: (app: NSRunningApplication, observation: NSKeyValueObservation)] = [:]
    /// `NSWorkspace` is a singleton, so this observer can never outlive its object.
    private var applicationsObservation: NSKeyValueObservation?
    private var scheduled = false
    private var generation = 0
    private var activationDates: [String: Double] = [:]
    private var lastFrontPID: Int32?
    private let windowManager = AppWindowManager()
    private var icons: [String: String] = [:]

    /// The ⌘` order when Keyboard › Window cycling shares it; nil uses the switcher's own Sort windows.
    private(set) var windowSortOverride: WindowSort?

    func configure(_ configuration: AppSwitcherConfiguration, pins: [SwitcherSavedApp], exclusions: [SwitcherSavedApp],
                   windowSort override: WindowSort? = nil) {
        guard self.configuration != configuration || self.pins != pins || self.exclusions != exclusions || windowSortOverride != override else { return }
        if self.configuration.iconSize != configuration.iconSize { icons.removeAll() }
        windowSortOverride = override
        windowManager.sort = override ?? configuration.windowSort
        windowManager.includesFullScreen = configuration.cycleFullScreen
        windowManager.names = configuration.windowNames
        self.configuration = configuration; self.pins = pins; self.exclusions = exclusions
        if isRunning { refresh() }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if name == NSWorkspace.didLaunchApplicationNotification || name == NSWorkspace.didTerminateApplicationNotification {
                        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                           let id = app.bundleIdentifier { self.icons.removeValue(forKey: id.lowercased()) }
                        self.syncPolicyObservations()
                    }
                    self.scheduleRefresh()
                }
            })
        }
        applicationsObservation = NSWorkspace.shared.observe(\.runningApplications, options: []) { [weak self] _, _ in
            DispatchQueue.main.async { self?.syncPolicyObservations(); self?.scheduleRefresh() }
        }
        syncPolicyObservations()
        refresh()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false; generation += 1; scheduled = false
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll(); icons.removeAll(); items = []
        applicationsObservation?.invalidate(); applicationsObservation = nil
        policyObservations.values.forEach { $0.observation.invalidate() }
        policyObservations.removeAll()
        changed?()
    }

    /// Adds observers for new processes and explicitly invalidates those whose
    /// process has gone, leaving every surviving observation untouched.
    private func syncPolicyObservations() {
        guard isRunning else { return }
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let live = Set(running.map(\.processIdentifier))
        for (pid, entry) in policyObservations where !live.contains(pid) || entry.app.isTerminated {
            entry.observation.invalidate()
            policyObservations[pid] = nil
        }
        for app in running where policyObservations[app.processIdentifier] == nil {
            let observation = app.observe(\.activationPolicy, options: []) { [weak self] _, _ in
                DispatchQueue.main.async { self?.scheduleRefresh() }
            }
            policyObservations[app.processIdentifier] = (app, observation)
        }
    }

    private func scheduleRefresh() {
        guard isRunning, !scheduled else { return }
        scheduled = true
        let expected = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRunning, self.generation == expected else { return }
            self.scheduled = false; self.refresh()
        }
    }

    func refresh() {
        guard isRunning else { return }
        let workspace = NSWorkspace.shared
        let front = workspace.frontmostApplication
        if let front, front.bundleIdentifier != Bundle.main.bundleIdentifier { previousApplication = front }
        if let front, front.processIdentifier != lastFrontPID {
            lastFrontPID = front.processIdentifier
            if let id = front.bundleIdentifier { activationDates[id.lowercased()] = Date().timeIntervalSince1970 }
        }
        let pinnedIDs = Set(pins.map { $0.bundleID.lowercased() })
        let running = workspace.runningApplications.filter {
            !$0.isTerminated && ($0.activationPolicy == .regular || pinnedIDs.contains($0.bundleIdentifier?.lowercased() ?? ""))
        }
            .sorted {
                if $0.isActive != $1.isActive { return $0.isActive }
                return $0.processIdentifier < $1.processIdentifier
            }
            .compactMap { app -> SwitcherApp? in
                guard let id = app.bundleIdentifier, !id.isEmpty else { return nil }
                return SwitcherApp(bundleID: id, name: app.localizedName ?? id, pid: app.processIdentifier,
                                   active: front?.bundleIdentifier == id, hidden: app.isHidden,
                                   guarded: ApplicationTool.guardedBundleIDs.contains(id.lowercased()),
                                   lastActivated: activationDates[id.lowercased()] ?? 0, launchedAt: app.launchDate?.timeIntervalSince1970 ?? 0)
            }
        var next = AppSwitcherLayout.items(running: running, pins: pins, exclusions: exclusions, sort: configuration.sort, reverse: configuration.reverseSort) { pin in
            let name = ApplicationTool.installedName(bundleID: pin.bundleID)
            return SwitcherApp(bundleID: pin.bundleID, name: name ?? pin.name, pid: nil, installed: name != nil,
                               guarded: ApplicationTool.guardedBundleIDs.contains(pin.bundleID.lowercased()))
        }
        for index in next.indices {
            let key = next[index].bundleID.lowercased()
            if icons[key] == nil {
                icons[key] = ApplicationTool.iconDataURL(bundleID: next[index].bundleID, pointSize: CGFloat(configuration.iconSize * 2))
            }
            next[index].icon = icons[key]
        }
        guard next != items else { return }
        items = next; changed?()
    }

    /// Both bundle identity and process identity must still match the rendered tile.
    static func targetIsCurrent(item: SwitcherApp?, bundleID: String, pid: Int32?) -> Bool {
        guard let item else { return false }
        return item.bundleID.lowercased() == bundleID.lowercased() && item.pid == pid
    }

    /// `keepingOthers` keeps other apps' window tokens valid, for the center
    /// switcher's every-app window lists; `refreshing` false skips re-reading the apps.
    func windows(bundleID: String, pid: Int32, token: String?, keepingOthers: Bool = false, refreshing: Bool = true) throws -> [[String: String]] {
        if refreshing { refresh() }
        guard Self.targetIsCurrent(item: items.first { $0.bundleID.lowercased() == bundleID.lowercased() }, bundleID: bundleID, pid: pid),
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier?.lowercased() == bundleID.lowercased() else {
            throw AppWindowError.message("That app is no longer running. Try its updated tile.")
        }
        if let token { try windowManager.focus(token: token, pid: pid); return [] }
        return windowManager.list(pid: pid, keepingOthers: keepingOthers)
    }

    /// Closes or minimizes one of the app's windows, by a token `windows` gave, or its front window.
    func perform(_ operation: AppWindowManager.WindowOperation, bundleID: String, pid: Int32, token: String?) throws {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier?.lowercased() == bundleID.lowercased() else {
            throw AppWindowError.message("That app is no longer running.")
        }
        try windowManager.perform(operation, token: token, pid: pid)
    }

    /// Present the warning before requesting recovery. The panel defers that
    /// recovery until its asynchronous sheet has actually been dismissed.
    func reportWindowError(_ error: Error, completion: (String?) -> Void) {
        completion(error.localizedDescription)
        if case AppWindowError.accessibilityRequired = error { accessibilityRequired?() }
    }

    private func hide(_ app: NSRunningApplication, completion: @escaping (String?) -> Void) {
        AppSwitcherHiding.run(isHidden: { app.isHidden || app.isTerminated },
            request: { _ = app.hide() },
            fallback: {
                guard AXIsProcessTrusted() else { return false }
                let element = AXUIElementCreateApplication(app.processIdentifier)
                return AXUIElementSetAttributeValue(element, kAXHiddenAttribute as CFString, kCFBooleanTrue) == .success
            }, completion: completion)
    }

    func openFiles(_ urls: [URL], bundleID: String, completion: @escaping (String?) -> Void) {
        refresh()
        guard items.contains(where: { $0.bundleID == bundleID && $0.installed }),
              let appURL = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return completion("That app is missing or no longer in App Switcher.")
        }
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }) else {
            return completion("One of the dropped files or folders is no longer available.")
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        options.createsNewApplicationInstance = false
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: options) { _, error in
            DispatchQueue.main.async { completion(error?.localizedDescription) }
        }
    }

    /// Like a Dock click, an app showing no window is asked to reopen. Most
    /// open a new window (Finder, Safari) or restore a minimized one, instead
    /// of App Switcher warning that there is nothing to cycle. Without
    /// Accessibility permission (`nil`) the windows are unknown, so no reopen.
    static func shouldReopen(action: SwitcherAction, hasVisibleWindow: @autoclosure () -> Bool?) -> Bool {
        [.activate, .activateOrCycle, .showAll, .showAllOrCycle].contains(action) && hasVisibleWindow() == false
    }

    func perform(bundleID: String, pid: Int32?, action: SwitcherAction, hidePrevious: Bool,
                 completion: @escaping (String?) -> Void) {
        refresh()
        guard Self.targetIsCurrent(item: items.first { $0.bundleID.lowercased() == bundleID.lowercased() }, bundleID: bundleID, pid: pid) else {
            return completion("That app changed or is no longer in App Switcher. Try its updated tile.")
        }
        let workspace = NSWorkspace.shared
        let previous = workspace.frontmostApplication.flatMap { $0.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : $0 }
            ?? previousApplication
        let app = pid.flatMap(NSRunningApplication.init(processIdentifier:))
        if action == .reveal {
            guard let url = workspace.urlForApplication(withBundleIdentifier: bundleID) else {
                return completion("This pinned app is missing. Reinstall it or remove its pin in App Switcher settings.")
            }
            workspace.activateFileViewerSelecting([url]); completion(nil); return
        }
        if action == .hide {
            guard let app else { return completion("That app is no longer running.") }
            hide(app, completion: completion); return
        }
        if action == .quit || action == .forceQuit {
            guard let pid else { return completion("That app is no longer running.") }
            completion(ApplicationTool.quit(pid: pid, force: action == .forceQuit)); return
        }
        if action == .toggleFullScreen {
            guard let app else { return completion("That app is no longer running.") }
            do { try windowManager.toggleFullScreen(pid: app.processIdentifier); completion(nil) }
            catch { reportWindowError(error, completion: completion) }
            return
        }
        let reopen = app.map { app in
            Self.shouldReopen(action: action, hasVisibleWindow: self.windowManager.hasVisibleStandardWindow(pid: app.processIdentifier))
        } ?? false
        if !reopen, (action == .activateOrCycle || action == .showAllOrCycle), let app,
           previous?.processIdentifier == app.processIdentifier {
            do { try windowManager.cycle(pid: app.processIdentifier); completion(nil) }
            catch { reportWindowError(error, completion: completion) }
            return
        }
        guard action == .showAllOrCycle || action == .activateOrCycle || action == .showAll || action == .activate || action == .newWindow else { return completion("Unsupported app action.") }
        if hidePrevious, !reopen, let app, previous?.processIdentifier == app.processIdentifier {
            hide(app, completion: completion); return
        }
        if action == .newWindow, app != nil, !AXIsProcessTrusted() {
            reportWindowError(AppWindowError.accessibilityRequired("Opening a new window needs Accessibility permission."), completion: completion)
            return
        }
        func finish(_ activated: NSRunningApplication) {
            // A freshly launched app supplies its initial window; do not create a second.
            if action == .newWindow, app != nil {
                ShortcutSender.emit(NewWindowShortcut.shortcut(bundleIdentifier: activated.bundleIdentifier,
                                                               localizedName: activated.localizedName), to: activated.processIdentifier)
            }
            // Hide only after successful activation, avoiding an empty desktop between apps.
            if hidePrevious, let previous, previous.processIdentifier != activated.processIdentifier {
                hide(previous, completion: completion)
                return
            }
            completion(nil)
        }
        let activationOptions: NSApplication.ActivationOptions = (action == .showAll || action == .showAllOrCycle) ? [.activateAllWindows] : []
        // NSRunningApplication may reject activation while our nonactivating
        // switcher's owner is inactive. Launch Services can perform that handoff.
        AppSwitcherActivation.run(reopen: reopen, request: { app?.activate(options: activationOptions) ?? false },
            isActive: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() == bundleID.lowercased() },
            open: { done in
                // The running copy, so a second copy with the same id is not launched instead.
                guard let url = app?.bundleURL ?? workspace.urlForApplication(withBundleIdentifier: bundleID) else {
                    return done("This pinned app is missing. Reinstall it or remove its pin in App Switcher settings.")
                }
                let options = NSWorkspace.OpenConfiguration()
                options.activates = true
                options.createsNewApplicationInstance = false
                workspace.openApplication(at: url, configuration: options) { _, error in
                    DispatchQueue.main.async { done(error?.localizedDescription) }
                }
            }, completion: { error in
                if let error { return completion(error) }
                guard let activated = workspace.frontmostApplication,
                      activated.bundleIdentifier?.lowercased() == bundleID.lowercased() else {
                    return completion("The app did not become active. Try again.")
                }
                // Preserve Show all windows after the Launch Services handoff.
                if action == .showAll || action == .showAllOrCycle { _ = activated.activate(options: [.activateAllWindows]) }
                finish(activated)
            })
    }
}

/// Tests inject the activation requests and scheduler; no user apps are touched.
@MainActor
enum AppSwitcherActivation {
    /// `reopen` skips activation and goes straight to Launch Services, which
    /// activates the app and sends the reopen request a Dock click sends.
    static func run(reopen: Bool = false, request: () -> Bool, isActive: @escaping () -> Bool,
                    open: @escaping (@escaping (String?) -> Void) -> Void,
                    schedule: @escaping (@escaping () -> Void) -> Void = { work in DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { work() } },
                    completion: @escaping (String?) -> Void) {
        func awaitActivation(remaining: Int, otherwise: @escaping () -> Void) {
            if isActive() { completion(nil); return }
            guard remaining > 0 else { otherwise(); return }
            schedule { awaitActivation(remaining: remaining - 1, otherwise: otherwise) }
        }
        func fallback() {
            open { error in
                if let error { completion(error); return }
                awaitActivation(remaining: 20) { completion("macOS did not bring the app forward. Try again or open it from Finder.") }
            }
        }
        if reopen { fallback() }
        else if request() { awaitActivation(remaining: 4, otherwise: fallback) }
        else if isActive() { completion(nil) }
        else { fallback() }
    }
}


// A hide request is asynchronous; confirm state before dismissing the switcher.
@MainActor
enum AppSwitcherHiding {
    static func run(isHidden: @escaping () -> Bool, request: () -> Void,
                    fallback: @escaping () -> Bool,
                    schedule: @escaping (@escaping () -> Void) -> Void = { work in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { work() }
                    }, completion: @escaping (String?) -> Void) {
        func wait(_ remaining: Int, otherwise: @escaping () -> Void) {
            if isHidden() { completion(nil); return }
            guard remaining > 0 else { otherwise(); return }
            schedule { wait(remaining - 1, otherwise: otherwise) }
        }
        if isHidden() { completion(nil); return }
        request()
        wait(4) {
            let accepted = fallback()
            wait(20) {
                completion(accepted
                    ? "The app did not hide. Close any open dialog in that app and try again."
                    : "macOS refused to hide this app. Enable Accessibility for ArfanMenu3 in System Settings, then try again.")
            }
        }
    }
}
