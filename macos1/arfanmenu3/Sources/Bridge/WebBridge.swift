import AppKit
import Foundation
import UniformTypeIdentifiers

/// Turns a decoded `BridgeRequest` into work on the App Model and a JSON result.
/// The native side stays the source of truth: almost every request replies with
/// nothing and lets the following State Snapshot tell the page what changed.
@MainActor
final class WebBridge {
    private let model: AppModel
    private lazy var testPad = TestPadMonitor { [weak model] event in
        model?.eventDidOccur?("testpad.superkey", event)
    }

    init(model: AppModel) { self.model = model }

    func handle(_ request: BridgeRequest, from source: WebContent, reply: @escaping (Result<Any?, Error>) -> Void) {
        switch request {
        case .systemControlsSet(let kind, let value):
            do {
                try SystemControls.set(kind: kind, value: value)
                reply(.success(nil))
            } catch { reply(.failure(error)) }
            SnapshotEnvironment.shared.invalidateSystemControls()
            model.scheduleBroadcast()

        case .volumeSet(let bundleID, let volume, let muted):
            do { try model.setAppVolume(bundleID: bundleID, volume: volume, muted: muted); reply(.success(nil)) }
            catch { reply(.failure(error)) }
        case .volumeRemove(let bundleID):
            model.removeAppVolume(bundleID: bundleID)
            reply(.success(nil))
        case .volumeOpenPrivacy:
            // The System Audio Recording consent lives with Screen Recording.
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                NSWorkspace.shared.open(url)
            }
            WindowManager.shared.popover.close()
            reply(.success(nil))

        case .appSwitcherToggle:
            model.toggleAppSwitcher(); reply(.success(nil))
        case .appSwitcherDismiss:
            model.appSwitcherPanel.dismiss(); reply(.success(nil))
        case .appSwitcherDropTargets(let targets):
            guard source.page == "switcher", source === model.appSwitcherPanel.webContent else {
                return reply(.failure(SaveError.message("Drop targets belong to App Switcher.")))
            }
            (source.webView as? AppSwitcherDropWebView)?.dropTargets = targets.filter { target in
                model.appSwitcherEngine.items.contains { $0.bundleID == target.bundleID && $0.installed }
            }
            reply(.success(nil))
        case .appSwitcherHover(let hover):
            guard source.page == "switcher" else { return reply(.failure(SaveError.message("Hover labels belong to App Switcher."))) }
            if let hover, let item = model.appSwitcherEngine.items.first(where: { $0.bundleID == hover.bundleID }) {
                model.appSwitcherPanel.showHoverLabel(name: item.installed ? item.name : item.name + " — missing", rect: hover, pid: item.pid)
            } else { model.appSwitcherPanel.hideHoverLabel() }
            reply(.success(nil))
        case .appSwitcherSettingsMenu:
            guard source.page == "switcher" else { return reply(.failure(SaveError.message("This menu belongs to App Switcher."))) }
            let cycling = AppSwitcherSettingsMenu.Cycling(enabled: model.settings.windowCycleEnabled, sort: model.settings.windowCycleSort,
                                                          heldByCenter: model.centerHoldsCycleKey, shared: model.settings.windowCycleOrderShared)
            let selection = model.appSwitcherPanel.settingsMenu(hasImage: model.appSwitcherBackground.image != nil, cycling: cycling)
            switch selection {
            case "settings": WindowManager.shared.showSettings(route: "appSwitcher"); reply(.success(nil))
            case "restart": reply(.success(nil)); AppRestart.run()
            case "quit": reply(.success(nil)); NSApp.terminate(nil)
            case "windowCycleShared": model.settings.windowCycleOrderShared.toggle(); reply(.success(nil))
            case "backgroundFile": chooseSwitcherBackground(reply: backgroundReply(from: source, reply: reply))
            case "backgroundURL": promptSwitcherBackgroundURL(reply: backgroundReply(from: source, reply: reply))
            default:
                if let selection, let choice = AppSwitcherSettingsMenu.cycling(selection) {
                    if let sort = choice.sort { model.settings.windowCycleSort = sort }
                    model.settings.windowCycleEnabled = choice.enabled
                } else if let selection, let config = AppSwitcherSettingsMenu.applying(selection, to: model.settings.appSwitcher) {
                    model.settings.appSwitcher = config
                }
                reply(.success(nil))
            }
        case .appSwitcherBackgroundFile: chooseSwitcherBackground(reply: backgroundReply(from: source, reply: reply))
        case .appSwitcherBackgroundURL(let url): loadSwitcherBackground(url, reply: backgroundReply(from: source, reply: reply))
        case .appSwitcherBackgroundRemove:
            do {
                try model.appSwitcherBackground.remove()
                model.settings.appSwitcher.backgroundMode = .material
                reply(.success(nil))
            } catch { reply(.failure(error)) }
        case .appSwitcherChoose(let excluding):
            let chosen = ApplicationTool.chooseApps(title: excluding ? "Exclude Apps from App Switcher" : "Pin Apps to App Switcher")
            var list = excluding ? model.settings.appSwitcherExclusions : model.settings.appSwitcherPins
            for app in chosen where !list.contains(where: { $0.bundleID.lowercased() == app.bundleID.lowercased() }) { list.append(app) }
            if excluding { model.settings.appSwitcherExclusions = list } else { model.settings.appSwitcherPins = list }
            reply(.success(nil))
        case .appSwitcherAddClickException(let app):
            if app == nil { NSApp.activate(ignoringOtherApps: true) }
            let chosen = app.map { [$0] } ?? ApplicationTool.chooseApps(title: "Add App Switcher Click Exceptions")
            reply(.success(model.addSwitcherClickExceptions(chosen)))
        case .appSwitcherList(let id, let action):
            var list = action == .unexclude ? model.settings.appSwitcherExclusions : model.settings.appSwitcherPins
            guard let index = list.firstIndex(where: { $0.bundleID.lowercased() == id.lowercased() }) else {
                return reply(.failure(SaveError.message("That saved app is no longer in the list.")))
            }
            switch action {
            case .unpin, .unexclude: list.remove(at: index)
            case .up: if index > 0 { list.swapAt(index, index - 1) }
            case .down: if index + 1 < list.count { list.swapAt(index, index + 1) }
            }
            if action == .unexclude { model.settings.appSwitcherExclusions = list } else { model.settings.appSwitcherPins = list }
            reply(.success(nil))
        case .appSwitcherMovePin(let id, let index):
            var pins = model.settings.appSwitcherPins
            guard let from = pins.firstIndex(where: { $0.bundleID.lowercased() == id.lowercased() }) else {
                return reply(.failure(SaveError.message("That saved app is no longer in the list.")))
            }
            let pin = pins.remove(at: from)
            pins.insert(pin, at: min(index, pins.count))
            if pins != model.settings.appSwitcherPins { model.settings.appSwitcherPins = pins }
            reply(.success(nil))
        case .appSwitcherSortPins:
            let sorted = model.settings.appSwitcherPins.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if sorted != model.settings.appSwitcherPins { model.settings.appSwitcherPins = sorted }
            reply(.success(nil))
        case .appSwitcherWindows(let id, let pid, let token):
            do {
                let result = try model.appSwitcherEngine.windows(bundleID: id, pid: pid, token: token)
                reply(.success(result))
                if token != nil { model.appSwitcherPanel.actionSucceeded() }
            } catch {
                // The page only shows a status line, so a permission failure needs the
                // native warning that recovery waits for.
                if case AppWindowError.accessibilityRequired = error {
                    model.appSwitcherEngine.reportWindowError(error) { model.appSwitcherPanel.showError($0 ?? "") }
                }
                reply(.failure(error))
            }
        case .appSwitcherAction(let id, let pid, let action, let hidePrevious):
            switcherAction(id: id, pid: pid, action: action, hidePrevious: hidePrevious, reply: reply)
        case .appPaletteAddApps:
            NSApp.activate(ignoringOtherApps: true)
            let chosen = ApplicationTool.chooseApps(title: "Turn On App Palette for Apps")
            reply(.success(model.addAppPaletteApps(chosen.map { ($0.bundleID, $0.name) })))
        case .appPaletteAddPreset(let bundleID):
            reply(.success(model.addAppPaletteApps([(bundleID, ApplicationTool.installedName(bundleID: bundleID))])))
        case .appPaletteResetActions(let bundleID):
            reply(.success(model.resetAppPaletteActions(bundleID: bundleID)))
        case .appPaletteMenuItems(let bundleID):
            guard model.settings.appPalette.app(bundleID: bundleID) != nil else {
                return reply(.failure(SaveError.message("That app is no longer in App Palette.")))
            }
            guard AXIsProcessTrusted() else { return reply(.success(["status": "noAccess"])) }
            guard let app = NSWorkspace.shared.runningApplications.first(where: {
                !$0.isTerminated && $0.bundleIdentifier?.lowercased() == bundleID.lowercased()
            }) else { return reply(.success(["status": "notRunning"])) }
            let pid = app.processIdentifier
            // Waits for the other app, so it stays off the main thread.
            DispatchQueue.global(qos: .userInitiated).async {
                let listing = AppMenuReader.list(pid: pid)
                DispatchQueue.main.async {
                    reply(.success(["status": "ready", "menu": self.json(listing) as Any]))
                }
            }
        case .actionsChooseFile:
            let picker = NSOpenPanel()
            picker.title = "Choose a file or folder to open"
            picker.canChooseFiles = true
            picker.canChooseDirectories = true
            picker.allowsMultipleSelection = false
            reply(.success(picker.runModal() == .OK ? picker.url?.path : nil))
        case .stateGet:
            reply(.success(json(StateSnapshot(model: model))))

        case .settingsSet(let key, let value):
            reply(.success(apply(key: key, value: value)))

        case .settingsExport(let parts, let format):
            reply(exportSettings(parts: parts, format: format ?? model.settings.backupFormat))

        case .settingsImport:
            importSettings(reply: reply)

        case .gesturesSet(let definitions):
            model.settings.gestures = definitions
            reply(.success(nil))

        case .gesturesRestore:
            model.settings.restoreGestures()
            reply(.success(nil))

        case .hotCornersSet(let definitions):
            model.settings.hotCorners = definitions
            reply(.success(nil))

        case .functionKeysSet(let definitions):
            reply(.success(model.setFunctionKeys(definitions)))

        case .superKeyReset:
            model.resetSuperKey()
            reply(.success(nil))

        case .permissionsRequest:
            model.permissions.askForAccessibility()
            reply(.success(nil))

        case .permissionsScreenRecording:
            model.permissions.askForScreenRecording()
            reply(.success(nil))

        case .permissionsWatch(let on):
            model.permissions.setWatching(on, source: .page)
            reply(.success(nil))

        case .permissionsRelaunch(let window):
            reply(.success(nil))
            AppRestart.run(reopening: window ? PermissionIntro.windowRoute : "permissions")

        case .permissionsShow:
            WindowManager.shared.showPermissions()
            reply(.success(nil))

        case .permissionsClose:
            WindowManager.shared.closePermissions()
            reply(.success(nil))

        case .permissionsOpenAccessibility:
            model.permissions.openAccessibilitySettings()
            reply(.success(nil))

        case .permissionsOpenTrackpad:
            model.permissions.openTrackpadSettings()
            reply(.success(nil))

        case .permissionsOpenKeyboard:
            model.permissions.openKeyboardSettings()
            reply(.success(nil))

        case .permissionsOpenPrivacy(let pane):
            model.permissions.openPrivacySettings(pane)
            reply(.success(nil))

        case .hotkeyRecord:
            source.hotkeys.begin(in: source.host) { [weak self] (shortcut: KeyShortcut?) in
                guard let self, let shortcut else { return reply(.success(nil)) }
                var payload = self.json(shortcut) as? [String: Any] ?? [:]
                payload["displayName"] = shortcut.displayName
                reply(.success(payload))
            }

        case .hotkeyConflict(let hotkey, let excluded, let includePanel):
            reply(.success(model.hotkeyConflict(hotkey, excluding: excluded, includePanel: includePanel)))

        case .shortcutsUpsert(let shortcut):
            reply(upsert(shortcut))

        case .shortcutsDelete(let id):
            model.scriptRunner.cancel(shortcutID: id)
            model.shortcutLibrary.delete(id: id)
            reply(.success(nil))

        case .shortcutsDuplicate(let id):
            reply(.success(model.shortcutLibrary.duplicate(id: id).map { $0.id.uuidString }))

        case .shortcutsRun(let id):
            model.eventDidOccur?("run.started", ["id": id.uuidString])
            model.runShortcut(id, showFailure: false)
            reply(.success(nil))

        case .shortcutsStop(let id):
            model.scriptRunner.cancel(shortcutID: id)
            reply(.success(nil))

        case .shortcutsTogglePin(let id):
            model.shortcutLibrary.togglePin(id: id)
            reply(.success(nil))

        case .contextMenuShow(let items):
            let switcher = source.page == "switcher"
            if switcher { model.appSwitcherPanel.hideHoverLabel(); model.appSwitcherPanel.contextMenuActive = true }
            // Attach our NSMenu to the native container, not QuietWebView,
            // whose willOpenMenu intentionally empties WebKit menus.
            let result = ContextMenuPresenter.show(items, over: source.webView.superview ?? source.webView)
            if switcher { model.appSwitcherPanel.contextMenuActive = false }
            reply(.success(result))

        case .shortcutsImport:
            reply(importLibrary())

        case .shortcutsExport:
            reply(exportLibrary())

        case .presetsLaunch(let bundleID):
            ApplicationTool.launch(bundleID: bundleID) { failure in
                if let failure { reply(.failure(PresetService.PresetError.message(failure))) }
                else { reply(.success(nil)) }
            }

        case .presetsLaunchGroup(let id):
            guard let group = model.presets.launchGroups.first(where: { $0.id == id }) else {
                return reply(.failure(PresetService.PresetError.message("That group is gone.")))
            }
            model.statistics.record(.launchGroups)
            launch(group.apps.map(\.bundleID), reply: reply)

        case .presetsGroupsSet(let groups):
            model.presets.launchGroups = groups
            reply(.success(nil))

        case .presetsChooseApps(let groupID):
            reply(.success(chooseApps(for: groupID)))

        case .presetsApps:
            reply(.success(ApplicationTool.runningApps().map { app in
                ["pid": Int(app.pid), "name": app.name, "bundleID": app.bundleID, "guarded": app.guarded]
            }))

        case .presetsQuit(let pid):
            if let failure = ApplicationTool.quit(pid: pid) {
                reply(.failure(PresetService.PresetError.message(failure)))
            } else {
                reply(.success(nil))
            }

        case .presetsWindows(let filter):
            PresetService.windows(filter: filter) { result in
                switch result {
                case .success(let rows): reply(.success(["rows": rows]))
                case .failure(let error): reply(.failure(error))
                }
            }

        case .presetsAppIcon(let bundleID, let pointSize):
            guard let url = ApplicationTool.iconDataURL(bundleID: bundleID, pointSize: CGFloat(pointSize)) else {
                return reply(.failure(BridgeRequestError.malformedPayload("presets.appIcon")))
            }
            reply(.success(["dataURL": url]))

        case .presetsBrowsers:
            reply(.success(["browsers": DefaultBrowser.browsers().map(\.payload)]))

        case .presetsSetBrowser(let bundleID):
            DefaultBrowser.make(bundleID: bundleID) { [weak self] failure in
                let browsers: [String: Any] = ["browsers": DefaultBrowser.browsers().map(\.payload)]
                // Tell every open surface, so the Popover and the Preset Page
                // agree whichever one made the change.
                self?.model.eventDidOccur?("presets.browsers", browsers)
                if let failure { reply(.failure(PresetService.PresetError.message(failure))) }
                else { reply(.success(browsers)) }
            }

        case .windowOpen(let name, let route):
            WindowManager.shared.open(name: name, route: route)
            reply(.success(nil))

        case .quickPanelOpen:
            model.showQuickPanel()
            reply(.success(nil))

        case .symbolImage(let name, let pointSize):
            guard let url = SymbolRenderer.dataURL(name: name, pointSize: pointSize) else {
                return reply(.failure(BridgeRequestError.malformedPayload("symbol.image")))
            }
            reply(.success(["dataURL": url, "name": SymbolRenderer.resolvedName(name)]))

        case .testPadWatch(_, let on):
            if on { testPad.start(in: source.host) } else { testPad.stop() }
            reply(.success(nil))

        case .popoverHeight(let height):
            WindowManager.shared.popover.setContentHeight(CGFloat(height))
            reply(.success(nil))

        case .popoverClose:
            WindowManager.shared.popover.close()
            reply(.success(nil))

        case .quickPanelClose:
            QuickPanelManager.shared.close()
            reply(.success(nil))

        case .launcherOpen:
            model.showLauncher(); reply(.success(nil))
        case .launcherClose:
            model.launcherPanel.close(); reply(.success(nil))
        case .launcherApps:
            reply(.success(model.launcherAppsPayload))
        case .launcherLaunch(let id):
            model.launchFromLauncher(id: id) { failure in
                reply(failure.map { .failure(SaveError.message($0)) } ?? .success(nil))
            }
        case .launcherReveal(let id):
            reply(model.revealFromLauncher(id: id).map { .failure(SaveError.message($0)) } ?? .success(nil))
        case .launcherEdit(let id, let action):
            reply(model.editLauncher(id: id, action: action).map { .failure(SaveError.message($0)) } ?? .success(nil))
        case .launcherMovePin(let id, let index):
            model.moveLauncherPin(id: id, to: index); reply(.success(nil))
        case .launcherCategories(let categories):
            model.setLauncherCategories(categories); reply(.success(nil))
        case .launcherPinCategory(let id, let categoryID):
            reply(model.setLauncherPinCategory(id: id, categoryID: categoryID).map { .failure(SaveError.message($0)) } ?? .success(nil))
        case .launcherChoosePins:
            model.chooseLauncherPins(); reply(.success(nil))
        case .launcherSortPins:
            model.sortLauncherPins(); reply(.success(nil))
        case .launcherLayout(let layout):
            guard source.page == "launcher", source === model.launcherPanel.webContent else {
                return reply(.failure(SaveError.message("The layout belongs to the App Launcher.")))
            }
            model.launcherPanel.apply(layout); reply(.success(nil))

        case .screenshotsTake:
            model.takeScreenshot(); reply(.success(nil))
        case .screenshotsChooseFolder:
            let picker = NSOpenPanel()
            picker.title = "Choose where screenshots are saved"
            picker.prompt = "Choose"
            picker.canChooseFiles = false
            picker.canChooseDirectories = true
            picker.canCreateDirectories = true
            picker.allowsMultipleSelection = false
            picker.directoryURL = ScreenshotFiles.folder(model.settings.screenshotFolder)
            if picker.runModal() == .OK, let url = picker.url { model.settings.screenshotFolder = url.path }
            reply(.success(nil))
        case .screenshotsResetFolder:
            model.settings.screenshotFolder = nil; reply(.success(nil))
        case .screenshotsReveal:
            if let file = model.screenshots.lastFile, FileManager.default.fileExists(atPath: file.path) {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } else {
                NSWorkspace.shared.open(ScreenshotFiles.folder(model.settings.screenshotFolder))
            }
            reply(.success(nil))
        case .screenshotsOpenPrivacy:
            ScreenshotCapture.requestPermission()
            ScreenshotCapture.openPrivacySettings()
            reply(.success(nil))
        case .screenshotsPlaySound(let kind):
            ScreenshotSound.play(kind); reply(.success(nil))

        case .clipboardOpen:
            model.showClipboard(); reply(.success(nil))
        case .clipboardClose:
            model.clipboardPanel.close(); reply(.success(nil))
        case .clipboardItems:
            reply(.success(model.clipboardPayload))
        case .clipboardPaste(let id):
            reply(model.pasteFromClipboard(id: id).map { .failure(SaveError.message($0)) } ?? .success(nil))
        case .clipboardCopy(let id):
            reply(model.clipboardHistory.write(id: id).map { .failure(SaveError.message($0)) } ?? .success(nil))
        case .clipboardDelete(let id):
            model.clipboardHistory.delete(id: id); reply(.success(nil))
        case .clipboardTrash(let id):
            model.clipboardHistory.trash(id: id); reply(.success(nil))
        case .clipboardRestore(let id):
            model.clipboardHistory.restore(id: id); reply(.success(nil))
        case .clipboardEmptyTrash:
            model.clipboardHistory.emptyTrash(); reply(.success(nil))
        case .clipboardRename(let id, let name):
            model.clipboardHistory.rename(id: id, to: name); reply(.success(nil))
        case .clipboardPin(let id, let pinned):
            model.clipboardHistory.setPinned(id: id, pinned); reply(.success(nil))
        case .clipboardClear:
            model.clipboardHistory.clear(); reply(.success(nil))

        case .debugReport:
            reply(.success(json(model.debugReport)))

        case .debugClear:
            DebugLog.shared.clear()
            reply(.success(nil))

        case .debugCopy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(DebugLog.shared.plainText, forType: .string)
            reply(.success(nil))

        case .feedbackOpen:
            FeedbackWindow.shared.show()
            reply(.success(nil))

        case .appDragIcon:
            (source.webView as? QuietWebView)?.armAppDrag()
            reply(.success(nil))

        case .appRestart:
            AppRestart.run()
            reply(.success(nil))

        case .appQuit:
            NSApp.terminate(nil)
            reply(.success(nil))
        }
    }

    private func chooseSwitcherBackground(reply: @escaping (Result<Any?, Error>) -> Void) {
        guard !model.appSwitcherBackground.loading else { return reply(.failure(SaveError.message("Wait for the current image download."))) }
        model.appSwitcherPanel.hideHoverLabel(); model.appSwitcherPanel.actionPending = true
        defer { model.appSwitcherPanel.actionPending = false }
        let picker = NSOpenPanel(); picker.title = "Choose an App Switcher background"
        picker.allowedContentTypes = [.image]; picker.canChooseDirectories = false; picker.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard picker.runModal() == .OK, let url = picker.url else { return reply(.success(nil)) }
        do {
            guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= AppSwitcherBackgroundStore.maximumBytes else {
                throw SaveError.message("Choose an image smaller than 25 MB.")
            }
            try model.appSwitcherBackground.save(Data(contentsOf: url), source: url.lastPathComponent)
            model.settings.appSwitcher.backgroundMode = .image
            reply(.success(nil))
        } catch { reply(.failure(error)) }
    }
    private func promptSwitcherBackgroundURL(reply: @escaping (Result<Any?, Error>) -> Void) {
        guard !model.appSwitcherBackground.loading else { return reply(.failure(SaveError.message("Wait for the current image download."))) }
        let alert = NSAlert(); alert.messageText = "App Switcher background"
        alert.informativeText = "Enter an HTTPS image URL. The image is saved locally."
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        input.placeholderString = "https://example.com/image.png"; input.setAccessibilityLabel("Background image URL")
        alert.accessoryView = input; alert.addButton(withTitle: "Use image"); alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = input
        model.appSwitcherPanel.actionPending = true
        NSApp.activate(ignoringOtherApps: true)
        let accepted = alert.runModal() == .alertFirstButtonReturn
        model.appSwitcherPanel.actionPending = false
        guard accepted else { return reply(.success(nil)) }
        guard let url = AppSwitcherBackgroundStore.imageURL(input.stringValue) else { return reply(.failure(SaveError.message("Enter a valid HTTPS image URL."))) }
        // The switcher holds its menus until this request is answered, so answer
        // now and report a failed download when it happens.
        loadSwitcherBackground(url) { [weak self] result in
            if case .failure(let error) = result { self?.model.appSwitcherPanel.showError(error.localizedDescription) }
        }
        reply(.success(nil))
    }
    private func backgroundReply(from source: WebContent, reply: @escaping (Result<Any?, Error>) -> Void) -> (Result<Any?, Error>) -> Void {
        let switcher = source.page == "switcher"
        return { [weak self] result in
            if switcher, case .failure(let error) = result { self?.model.appSwitcherPanel.showError(error.localizedDescription) }
            reply(result)
        }
    }
    private func loadSwitcherBackground(_ url: URL, reply: @escaping (Result<Any?, Error>) -> Void) {
        model.appSwitcherBackground.load(url: url) { [weak self] result in
            if case .success = result { self?.model.settings.appSwitcher.backgroundMode = .image }
            reply(result.map { _ in nil })
        }
    }

    // MARK: Settings

    /// Returns a conflict string when a panel or App Launcher hotkey clashes, leaving the
    /// stored value untouched; nil otherwise.
    private func apply(key: String, value: BridgeRequest.SettingValue) -> Any? {
        let settings = model.settings
        switch (key, value) {
        case ("launchAtLogin", .bool(let on)): model.setLaunchAtLogin(on)
        case (_, .bool(let on)):
            guard let key = AppSettings.BoolKey(rawValue: key) else { break }
            settings[key] = on
        case ("warmScreenStrength", .integer(let value)): settings.warmScreenStrength = value
        case ("oledDimmerStrength", .integer(let value)): settings.oledDimmerStrength = value
        case ("windowCycleSort", .string(let raw)):
            if let sort = WindowSort(rawValue: raw) { settings.windowCycleSort = sort }
        case ("superKeyTrigger", .string(let raw)):
            if let trigger = SuperKeyTrigger(rawValue: raw) { settings.superKeyTrigger = trigger }
        case ("theme", .string(let raw)):
            if let theme = AppTheme(rawValue: raw) { settings.theme = theme }
        case ("keepAwakeColor", .string(let raw)):
            if let color = KeepAwakeColor(rawValue: raw) { settings.keepAwakeColor = color }
        case ("dockWindowSort", .string(let raw)):
            if let sort = WindowSort(rawValue: raw) { settings.dockWindowSort = sort }
        case ("dockIconMode", .string(let raw)):
            if let mode = DockIconMode(rawValue: raw) { settings.dockIconMode = mode }
        case ("menuBarItems", .menuBarItems(let items)): settings.menuBarItems = items
        case ("appSwitcher", .switcher(let configuration)): settings.appSwitcher = configuration
        case ("appPalette", .palette(let palette)): settings.appPalette = palette
        case (SettingsBackup.Format.defaultsKey, .string(let raw)):
            if let format = SettingsBackup.Format(rawValue: raw) { settings.backupFormat = format }
        case ("launcher", .launcher(let configuration)): settings.launcher = configuration
        case ("screenshotOptions", .screenshots(let options)): settings.screenshotOptions = options
        case ("clipboardOptions", .clipboard(let options)): settings.clipboardOptions = options
        case ("clipboardHotkey", .hotkey(let hotkey)):
            if let conflict = model.hotkeyConflict(hotkey, includeClipboard: false) { return conflict }
            settings.clipboardHotkey = hotkey
        case ("launcherHotkey", .hotkey(let hotkey)):
            if let conflict = model.hotkeyConflict(hotkey, includeLauncher: false) { return conflict }
            settings.launcherHotkey = hotkey
        case ("screenshotHotkey", .hotkey(let hotkey)):
            if let conflict = model.hotkeyConflict(hotkey, includeScreenshot: false) { return conflict }
            settings.screenshotHotkey = hotkey
        case ("appSwitcherHotkey", .hotkey(let hotkey)):
            if let conflict = model.hotkeyConflict(hotkey, includeSwitcher: false) { return conflict }
            settings.appSwitcherHotkey = hotkey
        case ("shortcutPanelHotkey", .hotkey(let hotkey)):
            if let conflict = model.panelHotkeyConflict(hotkey) { return conflict }
            settings.shortcutPanelHotkey = hotkey
        default: break
        }
        model.scheduleBroadcast()
        return nil
    }

    private func switcherAction(id: String, pid: Int32?, action: SwitcherAction, hidePrevious: Bool,
                                reply: @escaping (Result<Any?, Error>) -> Void) {
        model.appSwitcherEngine.refresh()
        guard let item = model.appSwitcherEngine.items.first(where: { $0.bundleID.lowercased() == id.lowercased() }),
              AppSwitcherEngine.targetIsCurrent(item: item, bundleID: id, pid: pid) else {
            let message = "That app changed or is no longer in App Switcher. Try its updated tile."
            model.appSwitcherPanel.showError(message)
            return reply(.failure(SaveError.message(message)))
        }
        let saved = SwitcherSavedApp(bundleID: item.bundleID, name: item.name)
        switch action {
        case .pin:
            if !model.settings.appSwitcherPins.contains(where: { $0.bundleID.lowercased() == id.lowercased() }) {
                model.settings.appSwitcherPins.append(saved)
            }
            reply(.success(nil))
        case .unpin:
            model.settings.appSwitcherPins.removeAll { $0.bundleID.lowercased() == id.lowercased() }
            reply(.success(nil))
        case .exclude:
            if !model.settings.appSwitcherExclusions.contains(where: { $0.bundleID.lowercased() == id.lowercased() }) {
                model.settings.appSwitcherExclusions.append(saved)
            }
            reply(.success(nil))
        default:
            if action == .forceQuit, !confirmForceQuit(pid: pid) { return reply(.success(nil)) }
            model.appSwitcherPanel.actionPending = true
            model.appSwitcherEngine.perform(bundleID: id, pid: pid, action: action, hidePrevious: hidePrevious) { [weak self] failure in
                guard let self else { return }
                self.model.appSwitcherPanel.actionPending = false
                if let failure {
                    self.model.appSwitcherPanel.showError(failure)
                    reply(.failure(SaveError.message(failure)))
                }
                else {
                    self.model.appSwitcherPanel.actionSucceeded()
                    if ![.reveal, .hide, .quit, .forceQuit, .toggleFullScreen].contains(action) { self.model.statistics.record(.appSwitcherLaunches) }
                    reply(.success(nil))
                }
                self.model.appSwitcherEngine.refresh()
            }
        }
    }

    /// It sits one row from Quit and cannot be undone, as macOS's own Force Quit window also asks.
    private func confirmForceQuit(pid: Int32?) -> Bool {
        let name = pid.flatMap(NSRunningApplication.init(processIdentifier:))?.localizedName ?? "this app"
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Force quit \(name)?"
        alert.informativeText = "Any unsaved changes will be lost."
        alert.addButton(withTitle: "Force Quit").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Presets

    /// Opens a whole Launch Group one app at a time, and answers with whatever
    /// refused so the page can say which rather than only that something did.
    private func launch(_ bundleIDs: [String], reply: @escaping (Result<Any?, Error>) -> Void) {
        var remaining = bundleIDs
        var failures: [String] = []
        func step() {
            guard !remaining.isEmpty else {
                return reply(failures.isEmpty
                    ? .success(nil)
                    : .failure(PresetService.PresetError.message(failures.joined(separator: "\n"))))
            }
            let next = remaining.removeFirst()
            ApplicationTool.launch(bundleID: next) { failure in
                if let failure { failures.append(failure) }
                step()
            }
        }
        step()
    }

    private func chooseApps(for groupID: String) -> Any? {
        let chosen = ApplicationTool.chooseApps(title: "Add Apps to the Group").map { LaunchApp(bundleID: $0.bundleID, name: $0.name) }
        guard !chosen.isEmpty,
              let index = model.presets.launchGroups.firstIndex(where: { $0.id == groupID }) else {
            return ["added": 0]
        }
        var group = model.presets.launchGroups[index]
        let existing = Set(group.apps.map(\.bundleID))
        let added = chosen.filter { !existing.contains($0.bundleID) }
        group.apps.append(contentsOf: added)
        model.presets.launchGroups[index] = group
        return ["added": added.count]
    }

    // MARK: Shortcuts

    private func upsert(_ shortcut: ScriptShortcut) -> Result<Any?, Error> {
        let name = shortcut.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = shortcut.category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(SaveError.message("Give the shortcut a name.")) }
        guard !category.isEmpty else { return .failure(SaveError.message("Give the shortcut a category.")) }
        if let conflict = model.hotkeyConflict(shortcut.hotkey, excluding: shortcut.id) {
            return .failure(SaveError.message(conflict))
        }
        var value = shortcut
        value.name = name
        value.category = category
        model.shortcutLibrary.upsert(value)
        return .success(json(value))
    }

    /// Today as year.month.day for export names, such as ArfanMenu3-settings-26.10.29.json.
    static func exportDay(_ date: Date = Date()) -> String {
        let format = DateFormatter(); format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yy.MM.dd"
        return format.string(from: date)
    }
    private func exportLibrary() -> Result<Any?, Error> {
        do {
            let data = try model.shortcutLibrary.exportData()
            let panel = NSSavePanel()
            panel.title = "Export Shortcut Library"
            panel.nameFieldStringValue = "ArfanMenu3-shortcuts-\(Self.exportDay()).json"
            panel.allowedContentTypes = [.json]
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return .success(nil) }
            try data.write(to: url, options: .atomic)
            return .success(["path": url.path])
        } catch {
            return .failure(error)
        }
    }

    private func importLibrary() -> Result<Any?, Error> {
        let panel = NSOpenPanel()
        panel.title = "Import Shortcut Library"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return .success(nil) }

        let confirmation = NSAlert()
        confirmation.alertStyle = .warning
        confirmation.messageText = "Replace the Shortcut Library?"
        confirmation.informativeText = "Importing replaces all current shortcuts. Export your current library first if you want a backup."
        confirmation.addButton(withTitle: "Import")
        confirmation.addButton(withTitle: "Cancel")
        guard confirmation.runModal() == .alertFirstButtonReturn else { return .success(nil) }

        do {
            try model.shortcutLibrary.importData(Data(contentsOf: url))
            return .success(["imported": true])
        } catch {
            return .failure(error)
        }
    }

    // MARK: Settings backup

    private func exportSettings(parts: Set<SettingsBackup.Part>, format: SettingsBackup.Format) -> Result<Any?, Error> {
        do {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unbundled"
            // Totals are saved about once a minute; the file gets them as they are now.
            if parts.contains(.statistics) { model.statistics.flush() }
            let data = try SettingsBackup.export(from: .standard, shortcuts: parts.contains(.shortcuts) ? model.shortcutLibrary.exportData() : nil,
                                                 parts: parts, format: format, appVersion: version)
            let panel = NSSavePanel()
            panel.title = "Export ArfanMenu3 Settings"
            let kind = parts.count == 1 ? parts.first!.rawValue : "settings"
            panel.nameFieldStringValue = "ArfanMenu3-\(kind)-\(Self.exportDay()).\(format.fileExtension)"
            panel.allowedContentTypes = [format == .json ? .json : (UTType(filenameExtension: "yaml") ?? .plainText)]
            panel.canCreateDirectories = true
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let url = panel.url else { return .success(nil) }
            try data.write(to: url, options: .atomic)
            return .success(["path": url.path])
        } catch {
            return .failure(error)
        }
    }

    /// Reads and checks the whole file before asking, writes only after a yes,
    /// and restarts so every Engine and page starts from the imported values.
    private func importSettings(reply: @escaping (Result<Any?, Error>) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Import ArfanMenu3 Settings"
        panel.allowedContentTypes = [.json] + ["yaml", "yml"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return reply(.success(nil)) }
        let contents: SettingsBackup.Contents
        do {
            let data = try Data(contentsOf: url)
            contents = try SettingsBackup.read(data, format: .of(fileExtension: url.pathExtension, data: data))
        } catch { return reply(.failure(error)) }

        let confirmation = NSAlert()
        confirmation.alertStyle = .warning
        let all = contents.parts.count == SettingsBackup.Part.allCases.count
        confirmation.messageText = all ? "Replace all ArfanMenu3 settings?" : "Replace these ArfanMenu3 settings?"
        let names = SettingsBackup.Part.allCases.filter(contents.parts.contains).map(\.title)
        confirmation.informativeText = (all ? "Importing replaces every setting" : "Importing replaces \(names.joined(separator: ", "))")
            + (contents.shortcuts == nil ? "" : ", including the Shortcut Library,") + " with the file’s"
            + (contents.appVersion.map { " (from ArfanMenu3 \($0))" } ?? "")
            + ". ArfanMenu3 then restarts. Export your current settings first if you want to keep them."
        confirmation.addButton(withTitle: "Import and Restart")
        confirmation.addButton(withTitle: "Cancel")
        guard confirmation.runModal() == .alertFirstButtonReturn else { return reply(.success(nil)) }

        do {
            if let shortcuts = contents.shortcuts { try model.shortcutLibrary.importData(shortcuts) }
        } catch { return reply(.failure(error)) }
        SettingsBackup.apply(contents, to: .standard)
        // Otherwise the save at quit would write back the totals counted before.
        if contents.parts.contains(.statistics) { model.statistics.reload() }
        _ = UserDefaults.standard.synchronize()
        reply(.success(["imported": true]))
        // Let the reply reach the page before the app goes away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { AppRestart.run() }
    }

    // MARK: Encoding

    private func json<T: Encodable>(_ value: T) -> Any? {
        guard let data = try? StateSnapshot.encoder().encode(value) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    enum SaveError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let value) = self { value } else { nil } }
    }
}

/// Puts up a real `NSMenu` where the pointer is and reports which item was
/// chosen. Tracking runs its own loop, so `popUp` returns once the menu is
/// gone and the chosen item's action has already fired.
@MainActor
private final class ContextMenuPresenter: NSObject {
    private var chosen: String?

    static func show(_ items: [BridgeRequest.ContextMenuItem], over view: NSView) -> String? {
        let presenter = ContextMenuPresenter()
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in items {
            if item.separator { menu.addItem(.separator()); continue }
            let entry = NSMenuItem(title: item.title, action: #selector(choose(_:)), keyEquivalent: "")
            entry.target = presenter
            entry.representedObject = item.id
            entry.state = item.checked ? .on : .off
            entry.isEnabled = !item.disabled
            if let symbol = item.symbol { entry.setVisibleImage(SymbolRenderer.menuImage(name: symbol)) }
            menu.addItem(entry)
        }
        let location = view.window.map { view.convert($0.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil) }
            ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        menu.popUp(positioning: nil, at: location, in: view)
        return presenter.chosen
    }

    @objc private func choose(_ sender: NSMenuItem) {
        chosen = sender.representedObject as? String
    }
}
