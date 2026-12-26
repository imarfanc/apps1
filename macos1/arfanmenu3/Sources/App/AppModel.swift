import Combine
import AppKit
import Foundation
import ServiceManagement

/// Central lifecycle: owns the settings, the Shortcut Library, the Script
/// Runner, and every Engine. Any change to something a page renders ends in
/// `scheduleBroadcast()`, and any change an Engine cares about ends in `sync()`,
/// which is idempotent: it reads the settings and starts or stops each Engine
/// to match, so callers never need to know which one a setting drives.
@MainActor
final class AppModel: ObservableObject {
    let statistics: UsageStatistics
    let settings: AppSettings
    let permissions: PermissionCenter
    let shortcutLibrary: ShortcutLibrary
    let scriptRunner = ScriptRunner()
    /// The Launch Groups behind the Preset Shortcuts window.
    var presets: PresetSettings { settings.presetSettings }
    private let warmScreen = WarmScreenEngine()
    let keepAwakeEngine: KeepAwakeEngine
    private let oledDimmer = DimScreenEngine()
    private let middleClick = MiddleClickEngine()
    private let superKey = SuperKeyEngine()
    private let dockClick = DockClickEngine()
    private let finderColumns = FinderColumnsEngine()
    private lazy var gestureEngine = GestureEngine { [weak settings] in settings?.gestures ?? [] }
    private lazy var hotCornerEngine = HotCornerEngine { [weak settings] in settings?.hotCorners ?? [] }
    private let menuBarItemsEngine = MenuBarItemsEngine()
    let appVolumeEngine = AppVolumeEngine()
    let appSwitcherEngine = AppSwitcherEngine()
    let appSwitcherPanel = AppSwitcherPanelManager()
    let appSwitcherBackground: AppSwitcherBackgroundStore
    /// App Switcher's center switcher: hold a key, press Tab (`AppSwitcherConfiguration.centerEnabled`).
    private let centerSwitcherEngine: AppSwitcherCenterEngine
    let centerSwitcherPanel = AppSwitcherCenterPanel()
    let appPaletteEngine = AppPaletteEngine()
    private let shortcutEngine = ShortcutEngine()
    let launcherIndex = LauncherIndex()
    let launcherUsage: LauncherUsageStore
    let launcherPanel = LauncherPanelManager()
    let screenshots = ScreenshotManager()
    #if SELFTEST
    let clipboardHistory = ClipboardSelfTest.modelHistory()
    #else
    let clipboardHistory = ClipboardHistory()
    #endif
    let clipboardPanel = ClipboardPanelManager()
    /// Why the last screenshot failed, for the Screenshots Page; cleared by the next one that works.
    @Published private(set) var screenshotNotice: String?
    private let keyboardWindowManager = AppWindowManager()
    /// Whether macOS's own ⌘` is off because ArfanMenu3 takes the key (`applyNativeCycleKeyOverride`).
    private var overridesNativeCycleKey = false
    /// Engines that hold an event tap or input monitor, and so die with the
    /// Accessibility permission and come back when it is granted again. The
    /// Gesture Engine reads contact frames, which need no permission, and keeps
    /// running so a gesture made without it can ask for it.
    private var permissionEngines: [FeatureEngine] { [middleClick, superKey, dockClick, shortcutEngine, appPaletteEngine, centerSwitcherEngine] }
    private var cancellables: Set<AnyCancellable> = []
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    var superKeyReadiness: SuperKeyReadiness { superKey.readiness }

    /// Called whenever anything a page renders has changed. The Window Manager
    /// installs this; it is nil in the self-test and before the windows exist.
    var stateDidChange: (() -> Void)?
    var openSettingsRoute: (String) -> Void = { WindowManager.shared.showSettings(route: $0) }

    /// Sends a one-off event to every open page. Also installed by the Window
    /// Manager; the State Snapshot carries the same facts, this is the nudge.
    var eventDidOccur: ((String, [String: Any]) -> Void)?

    convenience init() {
        self.init(settings: AppSettings(), shortcutLibrary: ShortcutLibrary())
    }

    convenience init(settings: AppSettings) {
        self.init(settings: settings, shortcutLibrary: ShortcutLibrary())
    }

    init(settings: AppSettings, shortcutLibrary: ShortcutLibrary, keepAwakeEngine: KeepAwakeEngine = KeepAwakeEngine(), appSwitcherBackground: AppSwitcherBackgroundStore? = nil,
         permissions: PermissionCenter? = nil, centerSwitcherEngine: AppSwitcherCenterEngine = AppSwitcherCenterEngine()) {
        self.permissions = permissions ?? PermissionCenter()
        self.centerSwitcherEngine = centerSwitcherEngine
        self.statistics = settings.makeUsageStatistics()
        self.launcherUsage = settings.makeLauncherUsage()
        self.settings = settings
        self.shortcutLibrary = shortcutLibrary
        self.keepAwakeEngine = keepAwakeEngine
        self.appSwitcherBackground = appSwitcherBackground ?? AppSwitcherBackgroundStore()
        self.appSwitcherBackground.changed = { [weak self] in self?.updateSwitcherPanel(); self?.scheduleBroadcast() }
        settings.configureHotCornerDefaults()
        #if !SELFTEST
        NativeCommandTab.recoverIfNeeded()
        // The self-test must never touch the running app's live key mapping.
        if !(settings.superKeyEnabled && settings.superKeyTrigger == .capsLock) {
            superKey.removeLeftoverCapsLockMapping()
        }
        #endif
        wireEngines()
        observeChanges()
        sync()
    }

    // MARK: Wiring

    private func wireEngines() {
        finderColumns.changed = { [weak self] in self?.scheduleBroadcast() }
        middleClick.usageHandler = { [weak self] in self?.statistics.record(.middleClicks) }
        hotCornerEngine.usageHandler = { [weak self] in self?.statistics.record(.hotCorners) }
        dockClick.usageHandler = { [weak self] in self?.statistics.record(.dockClicks) }
        superKey.readinessHandler = { [weak self] in self?.scheduleBroadcast() }
        superKey.configure(trigger: settings.superKeyTrigger)
        superKey.usageHandler = { [weak self, weak settings] input in
            self?.statistics.record(.superKeyUses)
            guard settings?.superKeyNotificationsEnabled == true else { return }
            InputNotificationManager.shared.show(symbol: "command", title: "SuperKey \(input)", detail: "⌃⌥⇧⌘\(input)")
        }
        gestureEngine.feedbackHandler = { [weak self, weak settings, weak shortcutLibrary] definition in
            self?.statistics.record(.gestures)
            guard settings?.gestureNotificationsEnabled == true else { return }
            let detail: String
            switch definition.action {
            case .builtIn(let action): detail = action.title
            case .script(let id): detail = shortcutLibrary?.shortcut(id: id)?.name ?? ""
            case .keyboard(let chord): detail = chord.displayName
            case .open(let url): detail = url.isFileURL ? url.lastPathComponent : url.host ?? url.absoluteString
            case nil: detail = ""
            }
            InputNotificationManager.shared.show(symbol: definition.direction.symbol, title: definition.title, detail: detail)
        }
        gestureEngine.runActionHandler = { [weak self] action in self?.perform(action) }
        // The same request as Grant Access on the Home Page.
        gestureEngine.accessibilityRequiredHandler = { [weak self] in self?.permissions.requestAccessibility() }
        permissions.showGuide = { WindowManager.shared.showPermissions() }
        hotCornerEngine.runActionHandler = { [weak self] action in self?.perform(action) }
        menuBarItemsEngine.runActionHandler = { [weak self] action in
            self?.statistics.record(.menuBarActions)
            self?.perform(action)
        }
        // Keys behave like the panels' own hotkeys: press again to close.
        shortcutEngine.assignedHandler = { [weak self] action in
            self?.statistics.record(.functionKeys)
            self?.perform(action, toggling: true)
        }
        hotCornerEngine.cornerDidChange = { [weak self] position in
            self?.eventDidOccur?("hotcorner.active", ["position": position?.rawValue ?? NSNull()])
        }
        appSwitcherEngine.changed = { [weak self] in
            guard let self else { return }
            self.updateSwitcherPanel()
            self.scheduleBroadcast()
        }
        appSwitcherEngine.accessibilityRequired = { [weak self] in
            self?.appSwitcherPanel.afterErrorDismissed { [weak self] in
                self?.permissions.requestAccessibility()
                self?.permissions.openAccessibilitySettings()
            }
        }
        appSwitcherPanel.changed = { [weak self] in self?.scheduleBroadcast() }
        centerSwitcherEngine.commandHandler = { [weak self] command in self?.centerSwitcher(command) }
        centerSwitcherPanel.chosen = { [weak self] app in
            self?.centerSwitcherEngine.endSession()
            self?.centerSwitcherPanel.close()
            self?.switchFromCenter(to: app, window: nil)
        }
        centerSwitcherPanel.windowChosen = { [weak self] app, window in
            self?.centerSwitcherEngine.endSession()
            self?.centerSwitcherPanel.close()
            self?.switchFromCenter(to: app, window: window)
        }
        // The same list, in the same order (Window order › Sort windows), as
        // App Switcher's app menu. The apps were read when the panel opened, and
        // each app's window tokens stay valid while others are listed.
        centerSwitcherPanel.windowsFor = { [weak self] app in
            guard let self, let pid = app.pid,
                  let list = try? self.appSwitcherEngine.windows(bundleID: app.bundleID, pid: pid, token: nil, keepingOthers: true, refreshing: false) else { return [] }
            return list.compactMap(CenterWindow.init)
        }
        appPaletteEngine.actionPerformed = { [weak self] in self?.statistics.record(.appPaletteActions) }
        appPaletteEngine.menuChosen = { [weak self] choice, bundleID in self?.appPaletteMenuChosen(choice, bundleID: bundleID) }
        appPaletteEngine.failed = { [weak self] message in
            DebugLog.shared.log("app-palette", message)
            if !AXIsProcessTrusted() { self?.permissions.requestAccessibility() }
        }
        appPaletteEngine.menuItemFailed = { title, reason in
            DebugLog.shared.log("app-palette", reason)
            InputNotificationManager.shared.show(symbol: "exclamationmark.triangle", title: "\(title) did not run", detail: reason, isProblem: true)
        }
        appVolumeEngine.changed = { [weak self] in self?.scheduleBroadcast() }
        appSwitcherPanel.filesDropped = { [weak self] bundleID, urls in
            guard let self else { return }
            guard !self.appSwitcherPanel.actionPending else {
                self.appSwitcherPanel.showError("Wait for the current app action to finish, then drop the items again.")
                return
            }
            self.appSwitcherPanel.actionPending = true
            self.appSwitcherEngine.openFiles(urls, bundleID: bundleID) { [weak self] error in
                guard let self else { return }
                self.appSwitcherPanel.actionPending = false
                if let error { self.appSwitcherPanel.showError(error) }
                else { self.appSwitcherPanel.actionSucceeded() }
                self.appSwitcherEngine.refresh()
            }
        }
        shortcutEngine.cycleWindowHandler = { [weak self] backwards in
            guard let self, self.settings.windowCycleEnabled,
                  let app = NSWorkspace.shared.frontmostApplication else { return }
            do {
                self.keyboardWindowManager.sort = self.settings.windowCycleSort
                try self.keyboardWindowManager.cycle(pid: app.processIdentifier, backwards: backwards)
                self.statistics.record(.windowCycles)
            } catch {
                // The tap already took the chord. Hand it back so the app's own
                // ⌘` still runs rather than the key doing nothing at all.
                DebugLog.shared.log("window-cycle", "\(error.localizedDescription) Passed the key on to \(app.localizedName ?? "the app").")
                ShortcutSender.emit(ShortcutEngine.cycleShortcut(backwards: backwards), to: app.processIdentifier, marker: ShortcutSender.replayMarker)
            }
        }
        shortcutEngine.switcherHandler = { [weak self] in self?.toggleAppSwitcher() }
        shortcutEngine.runHandler = { [weak self] id in self?.runShortcut(id) }
        shortcutEngine.panelHandler = { [weak self] in self?.toggleQuickPanel() }
        shortcutEngine.launcherHandler = { [weak self] in self?.toggleLauncher() }
        shortcutEngine.screenshotHandler = { [weak self] in self?.takeScreenshot() }
        shortcutEngine.clipboardHandler = { [weak self] in self?.toggleClipboard() }
        clipboardHistory.options = { [weak settings] in settings?.clipboardOptions ?? ClipboardOptions() }
        clipboardHistory.changed = { [weak self] in
            guard let self else { return }
            // The page hears at once; Settings (the count) with the next broadcast.
            self.clipboardPanel.webContent?.dispatch(event: "clipboard.items", payload: self.clipboardPayload)
            self.scheduleBroadcast()
        }
        screenshots.folder = { [weak settings] in ScreenshotFiles.folder(settings?.screenshotFolder) }
        screenshots.options = { [weak settings] in settings?.screenshotOptions ?? ScreenshotOptions() }
        screenshots.didSave = { [weak self] _ in
            self?.screenshotNotice = nil
            self?.scheduleBroadcast()
        }
        screenshots.didTrash = { [weak self] _ in self?.scheduleBroadcast() }
        screenshots.didFail = { [weak self] reason in
            DebugLog.shared.log("screenshots", reason)
            self?.screenshotNotice = reason
            self?.scheduleBroadcast()
            // Without the permission, the Page says what to do about it.
            if !ScreenshotCapture.hasPermission { WindowManager.shared.showSettings(route: "screenshots") }
        }
        launcherPanel.iconsAllowed = { [weak launcherIndex] path in launcherIndex?.contains(path: path) == true }
        // Each opening rescans, so an app installed a moment ago is there; the
        // page hears about it only if the list changed.
        launcherPanel.willShow = { [weak self] in
            guard let self else { return }
            if !self.launcherPanel.isVisible { self.statistics.record(.appLauncherOpens) }
            self.launcherIndex.refresh()
        }
        launcherIndex.changed = { [weak self] in
            guard let self else { return }
            // Settings names pinned apps that are no longer installed.
            self.scheduleBroadcast()
            self.launcherPanel.webContent?.dispatch(event: "launcher.apps", payload: self.launcherAppsPayload)
        }
        #if !SELFTEST
        launcherIndex.refresh()
        #endif
    }

    /// Every stored change funnels into one `sync()`. `@Published` emits in
    /// `willSet`, so the read is deferred a run-loop pass to see the new value.
    private func observeChanges() {
        let stores: [AnyPublisher<Void, Never>] = [
            settings.objectWillChange.eraseToAnyPublisher(),
            settings.gestureSettings.objectWillChange.eraseToAnyPublisher(),
            settings.hotCornerSettings.objectWillChange.eraseToAnyPublisher(),
            settings.presetSettings.objectWillChange.eraseToAnyPublisher(),
            shortcutLibrary.objectWillChange.eraseToAnyPublisher(),
        ]
        for store in stores {
            store.sink { [weak self] in self?.syncAfterPublishedChange() }.store(in: &cancellables)
        }

        permissions.$accessibilityGranted
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] granted in
                if granted { self?.restartPermissionFeatures() }
                else { self?.stopPermissionFeatures() }
            }
            .store(in: &cancellables)

        // With Secure Input on, Command mode hands ⌘Tab back to macOS, and ⌘` goes back too.
        // `@Published` emits before the value changes, so ⌘` is settled a moment later.
        permissions.$secureInputDiagnostic
            .map { $0 != nil }
            .removeDuplicates()
            .sink { [weak self] on in
                self?.centerSwitcherEngine.setSecureInput(on)
                DispatchQueue.main.async { self?.applyNativeCycleKeyOverride() }
            }
            .store(in: &cancellables)

        // Rendered by pages.
        for publisher in [
            permissions.$accessibilityGranted.map { _ in () }.eraseToAnyPublisher(),
            permissions.$screenRecordingGranted.map { _ in () }.eraseToAnyPublisher(),
            permissions.$waitingForRelaunch.map { _ in () }.eraseToAnyPublisher(),
            permissions.$secureInputDiagnostic.map { _ in () }.eraseToAnyPublisher(),
            scriptRunner.$runningIDs.map { _ in () }.eraseToAnyPublisher(),
            scriptRunner.$results.map { _ in () }.eraseToAnyPublisher(),
            $launchAtLogin.map { _ in () }.eraseToAnyPublisher(),
        ] {
            publisher.dropFirst().sink { [weak self] in self?.scheduleBroadcast() }.store(in: &cancellables)
        }
    }

    // MARK: Engine lifecycle

    var centerSwitcherDiagnostic: String? { centerSwitcherEngine.diagnostic }
    var finderColumnsDiagnostic: String? { finderColumns.diagnostic }
    var warmScreenDiagnostic: String? { warmScreen.diagnostic }
    var touchDiagnostic: String? { middleClick.diagnostic ?? gestureEngine.diagnostic }

    /// The Debug Page's snapshot of everything MiddleClick depends on.
    var debugReport: DebugReport {
        let health = TrackpadInput.shared.health
        return DebugReport(accessibilityGranted: permissions.accessibilityGranted,
                           middleClickEnabled: settings.middleClickEnabled,
                           middleClickRunning: middleClick.isRunning,
                           tapEnabled: middleClick.tapIsEnabled,
                           tapDisableCount: middleClick.tapDisableCount,
                           systemThreeFingerDrag: middleClick.systemThreeFingerDrag,
                           trackpadDevices: health.deviceCount,
                           contactFrames: health.frameCount,
                           secondsSinceLastFrame: health.secondsSinceLastFrame,
                           streamRestarts: health.restartCount,
                           trackpadDiagnostic: health.diagnostic,
                           uptime: ProcessInfo.processInfo.systemUptime,
                           entries: DebugLog.shared.recent())
    }

    /// Brings every Engine in line with the settings, then broadcasts.
    func sync() {
        menuBarItemsEngine.configure(settings.menuBarItems, shortcutIDs: Set(shortcutLibrary.shortcuts.map(\.id)))
        toggle(menuBarItemsEngine, settings.menuBarItems.contains(where: \.enabled))
        warmScreen.strength = settings.warmScreenStrength
        warmScreen.includesHDR = settings.warmScreenIncludesHDR
        oledDimmer.configure(strength: settings.oledDimmerStrength)
        toggle(oledDimmer, settings.oledDimmerEnabled)
        toggle(warmScreen, settings.warmScreenEnabled)
        toggle(keepAwakeEngine, settings.keepAwakeEnabled)
        statistics.setKeepAwakeRunning(keepAwakeEngine.isRunning)
        toggle(finderColumns, settings.finderAutoFitColumnsEnabled)
        toggle(middleClick, settings.middleClickEnabled)
        superKey.configure(trigger: settings.superKeyTrigger)
        toggle(superKey, settings.superKeyEnabled)
        // Keyboard › Window cycling can give DockClick and App Switcher its ⌘` order (on by default).
        let sharedWindowSort = settings.windowCycleOrderShared ? settings.windowCycleSort : nil
        dockClick.windowSort = sharedWindowSort ?? settings.dockWindowSort
        dockClick.cycleEnabled = settings.dockClickEnabled
        dockClick.middleClickNewWindowEnabled = settings.dockMiddleClickNewWindowEnabled
        toggle(dockClick, settings.dockClickEnabled || settings.dockMiddleClickNewWindowEnabled)
        toggle(gestureEngine, settings.gestures.contains(where: { $0.enabled }))
        toggle(hotCornerEngine, settings.hotCorners.contains(where: \.isConfigured))
        appVolumeEngine.configure(settings.appVolumes)
        #if !SELFTEST
        // Lists the apps that hold audio, and taps only the ones turned down.
        // The self-test must never tap the running Mac's audio.
        toggle(appVolumeEngine, true)
        #endif
        appSwitcherEngine.configure(settings.appSwitcher, pins: settings.appSwitcherPins, exclusions: settings.appSwitcherExclusions,
                                    windowSort: sharedWindowSort)
        // The center switcher reads the same app list, so it keeps the list
        // running even with the edge switcher off.
        let centerEnabled = settings.appSwitcher.centerEnabled
        toggle(appSwitcherEngine, settings.appSwitcherEnabled || centerEnabled)
        updateSwitcherPanel()
        centerSwitcherEngine.configure(modifier: settings.appSwitcher.centerModifier, windows: settings.appSwitcher.centerShowWindows,
                                       actionKeys: Set(settings.appSwitcher.centerKeyActions.map(\.keyCode)))
        toggle(centerSwitcherEngine, centerEnabled)
        if !centerEnabled { centerSwitcherPanel.close() }
        // With Command held, ⌘` belongs to the center switcher's window row.
        let windowCycling = settings.windowCycleEnabled && !centerHoldsCycleKey
        appPaletteEngine.configure(settings.appPalette)
        #if !SELFTEST
        toggle(appPaletteEngine, !settings.appPalette.enabledBundleIDs.isEmpty)
        #endif
        launcherPanel.configure(settings.launcher)
        clipboardPanel.configure(settings.clipboardOptions)
        #if !SELFTEST
        if settings.clipboardOptions.enabled { clipboardHistory.start() } else { clipboardHistory.stop(); clipboardPanel.close() }
        #endif
        clipboardHistory.prune()
        clipboardPanel.webContent?.dispatch(event: "clipboard.items", payload: clipboardPayload)
        shortcutEngine.configure(shortcuts: shortcutLibrary.shortcuts, panelHotkey: settings.shortcutPanelHotkey,
                                 switcherHotkey: settings.appSwitcherEnabled ? settings.appSwitcherHotkey : nil,
                                 launcherHotkey: settings.launcherHotkey, screenshotHotkey: settings.screenshotHotkey,
                                 clipboardHotkey: settings.clipboardOptions.enabled ? settings.clipboardHotkey : nil,
                                 windowCycleEnabled: windowCycling,
                                 functionKeys: settings.functionKeys, captureTopRow: settings.functionKeysCaptureTopRow)
        toggle(shortcutEngine, settings.functionKeys.contains { $0.activeAction != nil } || windowCycling || shortcutLibrary.shortcuts.contains { $0.hotkey != nil } || settings.shortcutPanelHotkey != nil
               || (settings.appSwitcherEnabled && settings.appSwitcherHotkey != nil) || settings.launcherHotkey != nil
               || settings.screenshotHotkey != nil || (settings.clipboardOptions.enabled && settings.clipboardHotkey != nil))
        applyNativeCycleKeyOverride()
        objectWillChange.send()
        scheduleBroadcast()
    }
    private func toggle(_ feature: FeatureEngine, _ enabled: Bool) { enabled ? feature.start() : feature.stop() }

    /// macOS runs its own ⌘` (Move focus to next window) whether or not an event
    /// tap takes the key, so with ArfanMenu3 cycling too, each press would move
    /// two windows on. macOS's is turned off only while ArfanMenu3's can work:
    /// the Engine that takes the key is running, and Secure Input is not hiding
    /// keys from it. Otherwise ⌘` would do nothing at all.
    private func applyNativeCycleKeyOverride() {
        let takesKey = centerHoldsCycleKey ? centerSwitcherEngine.isRunning : settings.windowCycleEnabled && shortcutEngine.isRunning
        let wanted = takesKey && permissions.secureInputDiagnostic == nil
        guard wanted != overridesNativeCycleKey else { return }
        NativeCommandTab.setEnabled(!wanted, .commandBacktick)
        overridesNativeCycleKey = wanted
    }

    private var syncScheduled = false
    private func syncAfterPublishedChange() {
        guard !syncScheduled else { return }
        syncScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.syncScheduled = false
            self?.sync()
        }
    }

    private func restartPermissionFeatures() {
        stopPermissionFeatures()
        sync()
    }

    private func stopPermissionFeatures() {
        permissionEngines.forEach { $0.stop() }
        applyNativeCycleKeyOverride()
    }

    // MARK: Broadcasting

    private var broadcastScheduled = false

    /// Coalesces to one snapshot per run loop pass: a single settings change can
    /// touch several publishers, and every page re-renders from the whole document.
    func scheduleBroadcast() {
        guard !broadcastScheduled else { return }
        broadcastScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.broadcastScheduled = false
            self.stateDidChange?()
        }
    }

    // MARK: Actions

    func resetSuperKey() {
        superKey.reset()
        settings.superKeyEnabled = false
        settings.superKeyTrigger = .capsLock
        sync()
    }

    private func updateSwitcherPanel() {
        // Window Manager attaches the bridge before any switcher can load.
        guard appSwitcherPanel.contentDidLoad != nil else { return }
        appSwitcherPanel.configure(enabled: settings.appSwitcherEnabled, configuration: settings.appSwitcher,
                                   count: appSwitcherEngine.items.count,
                                   hasPinnedBoundary: appSwitcherEngine.items.contains(where: \.pinned) && appSwitcherEngine.items.contains(where: { !$0.pinned }),
                                   backgroundImage: appSwitcherBackground.image)
    }

    /// Runs what any assignable Feature was set to. `toggling` closes a panel that is already open.
    func perform(_ action: AssignedAction, toggling: Bool = false) {
        switch action {
        case .builtIn(.quickPanel): toggling ? toggleQuickPanel() : showQuickPanel()
        case .builtIn(.appSwitcher): toggleAppSwitcher()
        case .builtIn(.launcher): toggling ? toggleLauncher() : showLauncher()
        case .builtIn(.screenshot): takeScreenshot()
        case .builtIn(.clipboard): toggling ? toggleClipboard() : showClipboard()
        case .script(let id): runShortcut(id)
        case .keyboard(let chord): ShortcutSender.emit(chord)
        case .open(let url):
            if !NSWorkspace.shared.open(url) {
                let alert = NSAlert()
                alert.messageText = "Could not open this item"
                alert.informativeText = url.isFileURL ? "Check that the file or folder still exists: \(url.path)" : url.absoluteString
                alert.runModal()
            }
        }
    }

    func toggleAppSwitcher() {
        guard settings.appSwitcherEnabled else {
            WindowManager.shared.showSettings(route: "appSwitcher")
            return
        }
        updateSwitcherPanel()
        appSwitcherPanel.toggle()
        if appSwitcherPanel.isVisible { statistics.record(.appSwitcherOpens) }
    }

    // MARK: Center switcher

    private func centerSwitcher(_ command: AppSwitcherCenterKeys.Command) {
        switch command {
        case .open:
            guard settings.appSwitcher.centerEnabled else { centerSwitcherEngine.endSession(); return }
            // Starts on what is in front now; Tab and Shift-Tab move on from it.
            openCenterSwitcher { items, front in AppSwitcherCenterOrder.frontIndex(items, frontPID: front) }
            centerSwitcherPanel.highlightFocusedWindow()
        case .openWindows(let backwards):
            guard settings.appSwitcher.centerEnabled else { centerSwitcherEngine.endSession(); return }
            openCenterSwitcher { items, front in AppSwitcherCenterOrder.frontIndex(items, frontPID: front) }
            centerSwitcherPanel.highlightInitialWindow(backwards: backwards)
        // Stop at the end: a held key stops at the last app (or the first); a fresh press wraps.
        case .move(let amount, let held): centerSwitcherPanel.move(by: amount, wraps: !(held && settings.appSwitcher.centerStopAtEnd))
        case .moveWindow(let amount): centerSwitcherPanel.moveWindow(by: amount)
        case .row(let down): centerSwitcherPanel.row(down: down)
        case .keyAction(let keyCode): centerKeyAction(keyCode)
        case .commit: if let chosen = centerSwitcherPanel.close() { switchFromCenter(to: chosen.app, window: chosen.window) }
        case .cancel: centerSwitcherPanel.close()
        }
    }

    /// Shows App Switcher's own list, in its own order, starting where `start` says.
    private func openCenterSwitcher(start: ([SwitcherApp], Int32?) -> Int) {
        appSwitcherEngine.refresh()
        let items = appSwitcherEngine.items
        guard !items.isEmpty else { centerSwitcherEngine.endSession(); return }
        centerSession += 1; centerQuit.removeAll()
        showCenterSwitcher(items, selected: start(items, NSWorkspace.shared.frontmostApplication?.processIdentifier))
        statistics.record(.appSwitcherOpens)
    }

    /// Counts openings, so a refresh left over from an earlier one never touches this one.
    private var centerSession = 0
    /// Apps quit with a key this opening: letting go on one never opens it again.
    private var centerQuit: Set<String> = []

    private func showCenterSwitcher(_ items: [SwitcherApp], selected: Int) {
        let flag = AppSwitcherCenterKeys.flag(settings.appSwitcher.centerModifier)
        centerSwitcherPanel.show(apps: items, selected: selected,
                                 configuration: settings.appSwitcher, backgroundImage: appSwitcherBackground.image,
                                 stillHeld: { CGEventSource.flagsState(.combinedSessionState).contains(flag) },
                                 released: { [weak self] in self?.centerSwitcherEngine.endSession(); self?.centerSwitcher(.commit) })
    }

    /// A key set under Keys while it's open: acts on the highlighted app, or on
    /// its highlighted window (else its front one), and leaves the switcher open.
    private func centerKeyAction(_ keyCode: CGKeyCode) {
        guard let entry = settings.appSwitcher.centerKeyActions.first(where: { $0.keyCode == keyCode }),
              let app = centerSwitcherPanel.selectedApp, let pid = app.pid else { return }
        let windows = centerSwitcherPanel.windows
        let window = centerSwitcherPanel.selectedWindow.flatMap { windows.indices.contains($0) ? windows[$0] : nil }
        switch entry.action {
        case .quit, .forceQuit, .hide:
            let action: SwitcherAction = entry.action == .quit ? .quit : entry.action == .forceQuit ? .forceQuit : .hide
            if action != .hide { centerQuit.insert(app.bundleID.lowercased()) }
            appSwitcherEngine.perform(bundleID: app.bundleID, pid: pid, action: action, hidePrevious: false) { [weak self] error in
                if let error { DebugLog.shared.log("center-switcher", error) }
                // An app takes a moment to quit (longer if it asks to save), so the row is read again a few times.
                self?.refreshCenterSwitcher(after: [0.25, 1, 2.5], windowsChanged: false)
            }
        case .closeWindow, .minimizeWindow:
            do {
                try appSwitcherEngine.perform(entry.action == .closeWindow ? .close : .minimize, bundleID: app.bundleID, pid: pid, token: window?.token)
                // A window can take a moment to close, or stop at a save sheet.
                refreshCenterSwitcher(after: [0.25, 1], windowsChanged: true)
            } catch { DebugLog.shared.log("center-switcher", error.localizedDescription) }
        }
    }

    /// Shows the row again when it changed (an app quit or hid) or the highlighted
    /// app's windows did, on whatever is highlighted by then and, for a window,
    /// the same place in its list. Only while this opening is still open.
    private func refreshCenterSwitcher(after delays: [Double], windowsChanged: Bool) {
        let session = centerSession
        for delay in delays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.centerSession == session, self.centerSwitcherPanel.isOpen else { return }
                let panel = self.centerSwitcherPanel
                let before = panel.apps, selected = panel.selected, window = panel.selectedWindow
                let current = panel.selectedApp?.bundleID.lowercased()
                self.appSwitcherEngine.refresh()
                let items = self.appSwitcherEngine.items
                func shape(_ apps: [SwitcherApp]) -> [String] { apps.map { "\($0.bundleID) \($0.pid ?? 0) \($0.hidden)" } }
                guard windowsChanged || shape(items) != shape(before) else { return }
                guard !items.isEmpty else { self.centerSwitcherEngine.endSession(); panel.close(); return }
                let index = items.firstIndex { $0.bundleID.lowercased() == current } ?? min(selected, items.count - 1)
                self.showCenterSwitcher(items, selected: index)
                if windowsChanged, items[index].bundleID.lowercased() == current { panel.highlightWindow(at: window) }
            }
        }
    }

    /// Brings one window forward, or the app and all its windows as ⌘Tab does.
    /// A pinned app that is not running is opened, as from App Switcher.
    private func switchFromCenter(to app: SwitcherApp, window: CenterWindow?) {
        // Quit with a key a moment ago: letting go must not bring it back.
        guard !centerQuit.contains(app.bundleID.lowercased()) else { return }
        if let window, let pid = app.pid {
            do {
                _ = try appSwitcherEngine.windows(bundleID: app.bundleID, pid: pid, token: window.token)
                statistics.record(.appSwitcherLaunches)
                return
            } catch { DebugLog.shared.log("center-switcher", error.localizedDescription) }
        }
        guard !app.active || window != nil else { return }
        appSwitcherEngine.perform(bundleID: app.bundleID, pid: app.pid, action: .showAll, hidePrevious: false) { [weak self] error in
            if let error { DebugLog.shared.log("center-switcher", error) }
            else { self?.statistics.record(.appSwitcherLaunches) }
        }
    }

    /// Gives these apps their own App Switcher icon clicks, each starting with
    /// every click on "Use default". An app already listed is left as it is.
    func addSwitcherClickExceptions(_ apps: [SwitcherSavedApp]) -> String? {
        var configuration = settings.appSwitcher
        defer { if configuration != settings.appSwitcher { settings.appSwitcher = configuration } }
        for app in apps where !configuration.clickExceptions.contains(where: { $0.bundleID.lowercased() == app.bundleID.lowercased() }) {
            guard configuration.clickExceptions.count < AppSwitcherConfiguration.maximumClickExceptions else {
                return "Remove an exception before adding another."
            }
            // One bad entry would make the whole saved configuration invalid.
            let name = app.name.trimmingCharacters(in: .whitespaces)
            let exception = ClickException(bundleID: app.bundleID, name: String((name.isEmpty ? app.bundleID : name).prefix(256)))
            guard exception.isValid else { return "That app’s identifier is too long to save." }
            configuration.clickExceptions.append(exception)
        }
        return nil
    }

    // MARK: App Palette

    /// Turns the palette on for these apps, each with its preset's actions.
    /// An app already in the list is turned back on rather than reset.
    func addAppPaletteApps(_ apps: [(bundleID: String, name: String?)]) -> String? {
        var palette = settings.appPalette
        for app in apps {
            if let index = palette.apps.firstIndex(where: { $0.bundleID.lowercased() == app.bundleID.lowercased() }) {
                palette.apps[index].enabled = true
                continue
            }
            guard palette.apps.count < AppPaletteSettings.maximumApps else { return "Remove an app before adding another." }
            palette.apps.append(AppPalettePresets.bundled.app(bundleID: app.bundleID, name: app.name))
        }
        guard palette.isValid else { return "Invalid App Palette configuration." }
        settings.appPalette = palette
        return nil
    }

    /// Runs a choice from a palette's menu.
    private func appPaletteMenuChosen(_ choice: String, bundleID: String) {
        switch choice {
        case "settings": WindowManager.shared.showSettings(route: "appPalette")
        case "actions":
            WindowManager.shared.showSettings(route: "appPalette")
            // The page may still be loading when the Window has just opened.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.eventDidOccur?("appPalette.select", ["bundleID": bundleID, "tab": "actions"])
            }
        case "quit": NSApp.terminate(nil)
        case "restart": AppRestart.run()
        default:
            if let next = AppPaletteMenu.applying(choice, bundleID: bundleID, to: settings.appPalette) { settings.appPalette = next }
        }
    }

    /// Puts an app's actions back to its preset's.
    func resetAppPaletteActions(bundleID: String) -> String? {
        guard let index = settings.appPalette.apps.firstIndex(where: { $0.bundleID.lowercased() == bundleID.lowercased() }) else {
            return "That app is no longer in App Palette."
        }
        settings.appPalette.apps[index].actions = AppPalettePresets.bundled.preset(bundleID: bundleID).actions
        return nil
    }

    func showQuickPanel() { QuickPanelManager.shared.show(model: self) }
    func toggleQuickPanel() { QuickPanelManager.shared.toggle(model: self) }

    // MARK: App Launcher

    func showLauncher() { launcherPanel.show() }
    /// Opens the screenshot picker; a second press while it is open closes it.
    func takeScreenshot() { screenshots.start() }
    func toggleLauncher() { launcherPanel.toggle() }

    // MARK: Clipboard History

    func showClipboard() {
        guard settings.clipboardOptions.enabled else { WindowManager.shared.showSettings(route: "clipboard"); return }
        clipboardPanel.show()
    }
    func toggleClipboard() { clipboardPanel.isVisible ? clipboardPanel.close() : showClipboard() }

    /// The history and the options, as the panel page reads them.
    var clipboardPayload: [String: Any] {
        ["items": clipboardHistory.payload, "options": settings.clipboardOptions.payload]
    }

    /// Return on an item: put it on the clipboard, close the panel, and, if
    /// Settings says so, press ⌘V in the app you were in. Returns why not, or nil.
    func pasteFromClipboard(id: UUID) -> String? {
        if let problem = clipboardHistory.write(id: id) { return problem }
        clipboardPanel.close()
        guard settings.clipboardOptions.pasteOnReturn else { return nil }
        // A moment for the panel to go and the app's window to take the keys again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            ShortcutSender.emit(KeyShortcut(keyCode: 9, modifiers: .maskCommand))
        }
        return nil
    }

    /// The page's app list: every indexed app with whether it is running now,
    /// and how often each was opened from here, for ranking.
    var launcherAppsPayload: [String: Any] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.standardizedFileURL.path })
        return [
            "apps": launcherIndex.apps.map { app in
                var payload = app.payload
                payload["running"] = running.contains(app.path)
                return payload
            },
            "usage": launcherUsage.payload,
            "scanned": launcherIndex.hasScanned,
        ]
    }

    /// Opens an app the way the Dock does: launched if it is not running,
    /// brought forward with a new window if it has none.
    func launchFromLauncher(id: String, completion: @escaping (String?) -> Void) {
        guard let app = launcherIndex.app(id: id) else { return completion("That app is no longer installed.") }
        launcherUsage.record(app.id)
        statistics.record(.appLauncherLaunches)
        launcherPanel.close()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: configuration) { _, error in
            DispatchQueue.main.async { completion(error?.localizedDescription) }
        }
    }

    func revealFromLauncher(id: String) -> String? {
        guard let app = launcherIndex.app(id: id) else { return "That app is no longer installed." }
        launcherPanel.close()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
        return nil
    }

    /// Pins, unpins, hides or shows one app. A pin keeps the name it had, so
    /// Settings can still name it after the app is removed.
    func editLauncher(id: String, action: LauncherEditAction) -> String? {
        let name = launcherIndex.app(id: id)?.name
            ?? (settings.launcherPins + settings.launcherHidden).first { $0.id == id }?.name
        switch action {
        case .pin, .hide:
            var list = action == .pin ? settings.launcherPins : settings.launcherHidden
            let original = list
            do { try LauncherPins.pin(id, name: name, in: &list) }
            catch { return (error as? ControlError)?.message ?? error.localizedDescription }
            guard list != original else { return nil }
            if action == .pin { settings.launcherPins = list } else { settings.launcherHidden = list }
        case .unpin: settings.launcherPins.removeAll { $0.id == id }
        case .unhide: settings.launcherHidden.removeAll { $0.id == id }
        }
        return nil
    }

    func moveLauncherPin(id: String, to index: Int) {
        var pins = settings.launcherPins
        guard let from = pins.firstIndex(where: { $0.id == id }) else { return }
        let pin = pins.remove(at: from)
        pins.insert(pin, at: min(max(index, 0), pins.count))
        if pins != settings.launcherPins { settings.launcherPins = pins }
    }

    /// Pins of a removed category become unassigned.
    func setLauncherCategories(_ categories: [LauncherCategory]) {
        settings.launcherCategories = categories
        let known = Set(categories.map(\.id))
        let pins = settings.launcherPins.map { pin -> LauncherSavedApp in
            var pin = pin
            if let id = pin.categoryID, !known.contains(id) { pin.categoryID = nil }
            return pin
        }
        if pins != settings.launcherPins { settings.launcherPins = pins }
    }

    /// A nil category unassigns the pin.
    func setLauncherPinCategory(id: String, categoryID: String?) -> String? {
        var pins = settings.launcherPins
        do { try LauncherPins.assign(id, to: categoryID, categories: settings.launcherCategories, in: &pins) }
        catch { return (error as? ControlError)?.message ?? error.localizedDescription }
        if pins != settings.launcherPins { settings.launcherPins = pins }
        return nil
    }

    /// Puts the pins in name order, by the name each app shows now.
    func sortLauncherPins() {
        let name = { (pin: LauncherSavedApp) in self.launcherIndex.app(id: pin.id)?.name ?? pin.name }
        let sorted = settings.launcherPins.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        if sorted != settings.launcherPins { settings.launcherPins = sorted }
    }

    /// Offers the Applications folder, for pinning apps from Settings.
    func chooseLauncherPins() {
        NSApp.activate(ignoringOtherApps: true)
        for app in ApplicationTool.chooseApps(title: "Pin Apps to the App Launcher") where !settings.launcherPins.contains(where: { $0.id == app.bundleID }) {
            guard settings.launcherPins.count < LauncherSavedApp.maximumCount else { break }
            settings.launcherPins.append(LauncherSavedApp(id: app.bundleID, name: app.name))
        }
    }

    func runShortcut(_ id: UUID, showFailure: Bool = true) {
        guard let shortcut = shortcutLibrary.shortcut(id: id) else { return }
        statistics.record(.shortcuts)
        scriptRunner.run(shortcut) { [weak self] result in
            self?.eventDidOccur?("run.finished", [
                "id": id.uuidString,
                "result": [
                    "stdout": result.stdout,
                    "stderr": result.stderr,
                    "exitCode": Int(result.exitCode),
                    "wasCancelled": result.wasCancelled,
                    "succeeded": result.succeeded,
                ],
            ])
            guard showFailure, !result.succeeded else { return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "\(shortcut.name) failed"
            alert.informativeText = result.wasCancelled ? "The script was stopped." : (result.stderr.isEmpty ? "Exited with status \(result.exitCode)." : result.stderr)
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            // The switch snaps back on its own; keep the reason for the Debug Page.
            DebugLog.shared.log("login", "launch at login \(enabled ? "register" : "unregister") failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: App volume

    /// Saves one app's volume. A new app must be one that holds audio now,
    /// which is where its name comes from; a saved one keeps its name.
    func setAppVolume(bundleID: String, volume: Int, muted: Bool) throws {
        var list = settings.appVolumes
        let key = bundleID.lowercased()
        if let index = list.firstIndex(where: { $0.bundleID.lowercased() == key }) {
            list[index].volume = volume
            list[index].muted = muted
        } else {
            guard let app = appVolumeEngine.apps.first(where: { $0.bundleID.lowercased() == key }) else {
                throw AppVolumeError.message("That app is not using sound any more.")
            }
            guard list.count < AppVolumeSetting.maximumCount else { throw AppVolumeError.message("Remove an app before adding another.") }
            list.append(AppVolumeSetting(bundleID: app.bundleID, name: app.name, volume: volume, muted: muted))
        }
        settings.appVolumes = list
    }

    /// Forgets an app's volume, which puts it back at 100%.
    func removeAppVolume(bundleID: String) {
        settings.appVolumes.removeAll { $0.bundleID.lowercased() == bundleID.lowercased() }
    }

    // MARK: Hotkey conflicts

    func hotkeyConflict(_ hotkey: KeyShortcut?, excluding shortcutID: UUID? = nil, includePanel: Bool = true, includeSwitcher: Bool = true,
                        includeLauncher: Bool = true, includeScreenshot: Bool = true, includeClipboard: Bool = true) -> String? {
        guard let hotkey else { return nil }
        if let conflict = centerSwitcherConflict(hotkey) { return conflict }
        if shortcutLibrary.shortcuts.contains(where: { $0.id != shortcutID && $0.hotkey == hotkey }) {
            return "This hotkey is already assigned to another script shortcut."
        }
        if includeSwitcher, settings.appSwitcherHotkey == hotkey { return "This hotkey opens App Switcher." }
        if includePanel, settings.shortcutPanelHotkey == hotkey { return "This hotkey opens the Quick Panel." }
        if includeLauncher, settings.launcherHotkey == hotkey { return "This hotkey opens the App Launcher." }
        if includeScreenshot, settings.screenshotHotkey == hotkey { return "This hotkey takes a screenshot." }
        if includeClipboard, settings.clipboardHotkey == hotkey { return "This hotkey opens the Clipboard History." }
        if settings.gestures.contains(where: { $0.enabled && $0.sentShortcut == hotkey }) { return "This hotkey is used by an enabled Trackpad gesture." }
        if settings.hotCorners.contains(where: { $0.enabled && $0.action == .keyboard(hotkey) }) { return "This hotkey is used by a Hot Corner." }
        return functionKeyAssignment(of: hotkey)
    }

    private func centerSwitcherConflict(_ hotkey: KeyShortcut) -> String? {
        guard settings.appSwitcher.centerEnabled,
              AppSwitcherCenterKeys.reservedChords(modifier: settings.appSwitcher.centerModifier, windows: settings.appSwitcher.centerShowWindows).contains(hotkey) else { return nil }
        return "This hotkey is used by the center switcher."
    }

    private func functionKeyAssignment(of hotkey: KeyShortcut) -> String? {
        settings.functionKeys.first { $0.plainKey == hotkey && $0.activeAction != nil }.map { "\($0.title) has an action on the Keyboard Page." }
    }

    /// A saved hotkey on the bare key keeps it, so an action there would never run.
    func functionKeyConflict(_ binding: FunctionKeyBinding) -> String? {
        let key = binding.plainKey
        if let shortcut = shortcutLibrary.shortcuts.first(where: { $0.hotkey == key }) { return "\(binding.title) is the hotkey of “\(shortcut.name)”. Clear it there first." }
        if settings.appSwitcherHotkey == key { return "\(binding.title) is App Switcher's hotkey. Clear it there first." }
        if settings.shortcutPanelHotkey == key { return "\(binding.title) is the Quick Panel's hotkey. Clear it there first." }
        if settings.launcherHotkey == key { return "\(binding.title) is the App Launcher's hotkey. Clear it there first." }
        if settings.screenshotHotkey == key { return "\(binding.title) is the screenshot hotkey. Clear it on the Screenshots Page first." }
        if settings.clipboardHotkey == key { return "\(binding.title) is the Clipboard History's hotkey. Clear it on the Clipboard Page first." }
        return nil
    }

    /// Hotkeys with modifiers on the same key, which an action on the bare key leaves alone.
    func functionKeyChords(_ binding: FunctionKeyBinding) -> String? {
        let named = shortcutLibrary.shortcuts.compactMap { shortcut in shortcut.hotkey.map { ($0, "“\(shortcut.name)”") } }
            + [(settings.appSwitcherHotkey, "App Switcher"), (settings.shortcutPanelHotkey, "the Quick Panel"), (settings.launcherHotkey, "the App Launcher"),
               (settings.screenshotHotkey, "screenshots"), (settings.clipboardHotkey, "the Clipboard History")]
                .compactMap { hotkey, name in hotkey.map { ($0, name) } }
        let chords = named.filter { $0.0.keyCode == binding.keyCode && !$0.0.modifiers.isEmpty }
        return chords.isEmpty ? nil : chords.map { "\($0.0.displayName) still runs \($0.1)." }.joined(separator: " ")
    }

    /// Saves the bindings unless a newly set one lands on a key a hotkey holds.
    func setFunctionKeys(_ bindings: [FunctionKeyBinding]) -> String? {
        let next = FunctionKeyBinding.normalized(bindings)
        for binding in next where binding.activeAction != nil && binding != settings.functionKeys.first(where: { $0.number == binding.number }) {
            if let conflict = functionKeyConflict(binding) { return conflict }
        }
        settings.functionKeys = next
        return nil
    }

    /// A saved script hotkey on ⌘` or ⇧⌘` wins over window cycling, which is
    /// allowed, but it should never happen without the person being told.
    func windowCycleNotice(for hotkey: KeyShortcut?) -> String? {
        guard settings.windowCycleEnabled, let hotkey,
              [false, true].contains(where: { ShortcutEngine.cycleShortcut(backwards: $0) == hotkey }) else { return nil }
        return "\(hotkey.displayName) also cycles windows. While this hotkey is set, it runs this shortcut instead."
    }

    /// With Command held and windows shown, ⌘` belongs to the center switcher's window row.
    var centerHoldsCycleKey: Bool {
        let c = settings.appSwitcher
        return c.centerEnabled && c.centerShowWindows && c.centerModifier == .command
    }

    /// The Keyboard Page's side of the same rule: which shortcuts took the chords.
    var windowCycleOverride: String? {
        guard settings.windowCycleEnabled else { return nil }
        if centerHoldsCycleKey {
            return "The center switcher uses Command, so it takes ⌘` and steps through windows in App Switcher’s Sort windows order, not this one. Set the center switcher to Option or Control to use this order."
        }
        let taken = [false, true].compactMap { backwards -> String? in
            let chord = ShortcutEngine.cycleShortcut(backwards: backwards)
            return shortcutLibrary.shortcuts.first { $0.hotkey == chord }.map { "\(chord.displayName) runs “\($0.name)”" }
        }
        return taken.isEmpty ? nil : taken.joined(separator: " and ") + " instead of cycling windows."
    }

    func panelHotkeyConflict(_ hotkey: KeyShortcut?) -> String? {
        guard let hotkey else { return nil }
        if let conflict = centerSwitcherConflict(hotkey) { return conflict }
        if settings.appSwitcherHotkey == hotkey { return "This hotkey opens App Switcher." }
        if settings.launcherHotkey == hotkey { return "This hotkey opens the App Launcher." }
        if settings.screenshotHotkey == hotkey { return "This hotkey takes a screenshot." }
        if settings.clipboardHotkey == hotkey { return "This hotkey opens the Clipboard History." }
        return shortcutLibrary.shortcuts.contains(where: { $0.hotkey == hotkey })
            ? "This hotkey is assigned to a script shortcut."
            : functionKeyAssignment(of: hotkey)
    }
}

enum AppVolumeError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { text } else { nil } }
}
