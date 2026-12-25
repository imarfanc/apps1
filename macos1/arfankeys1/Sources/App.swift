import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private let vocabulary = LearnedVocabulary(url: LearnedVocabulary.standardURL)
    private let store = LayoutStore(bundledFolder: Bundle.main.resourceURL?.appendingPathComponent("Layouts", isDirectory: true),
                                    userFolder: LayoutStore.standardUserFolder)
    private let translator = KeyTranslator()
    private let hotkey = GlobalHotkey()
    private let corners = HotCornerMonitor()
    private let sound = KeySound()
    private let modifiers = SystemModifierBridge()
    private let keyStore = KeyStore.keychain
    /// API keys read so far, so the Keychain is asked once per launch and not once per keystroke.
    private var apiKeys: [PredictionProvider: String] = [:]
    private var keyboard: KeyboardPanelController!
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController?
    private var trusted = AXIsProcessTrusted()
    private var permissionTimer: Timer?
    /// True when macOS refused the chosen shortcut, so Settings can say so.
    private var hotkeyRefused = false
    /// Set while Settings records a shortcut, so pressing the old one does not fire it.
    private var hotkeyPaused = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let translator = translator
        let engine = KeyboardEngine(output: SystemKeyOutput()) { translator.string(for: $0, shift: $1, option: $2, caps: $3) }
        engine.onModifiersChanged = { [weak self] in self?.modifiers.update($0) }
        // After the click finishes, so the press never lands on the next layout's keys.
        engine.onSwitchLayout = { [weak self] id in
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.store.layouts.contains(where: { $0.id == id }) else { NSSound.beep(); return }
                self.settings.layoutID = id
            }
        }
        modifiers.onInputFinished = { [weak engine] in engine?.finishExternalInput() }
        modifiers.onFailure = { [weak engine] in engine?.reset() }
        keyboard = KeyboardPanelController(engine: engine, vocabulary: vocabulary)
        vocabulary.onChange = { [weak self] in self?.settingsWindow?.refreshLearning() }
        keyboard.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        keyboard.onPermissionRequest = { [weak self] in self?.requestAccessibility() }
        keyboard.onKeySound = { [weak self] in self?.sound.play($0) }
        keyboard.predictor.key = { [weak self] provider in
            guard let self else { return nil }
            if self.apiKeys[provider] == nil { self.apiKeys[provider] = self.keyStore.readWithoutPrompt?(provider) ?? "" }
            return self.apiKeys[provider]
        }
        keyboard.onPredictionStatus = { [weak self] in
            guard let self else { return }
            // A key the provider has started refusing is no longer a proven one.
            if self.keyboard.predictor.keyRefused { self.settings.verifiedProviders.remove(self.settings.aiProvider) }
            self.refreshSettingsWindow()
        }
        keyboard.onBadgeClick = { [weak self] in self?.openSettings(pane: 1) }
        keyboard.predictor.totals = settings.usageTotals
        keyboard.predictor.onUsage = { [weak self] in
            guard let self else { return }
            self.settings.usageTotals = self.keyboard.predictor.totals
        }
        hotkey.handler = { [weak self] in self?.keyboard.toggle() }
        corners.handler = { [weak self] _ in self?.keyboard.toggle() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "ArfanKeys1")
            button.toolTip = "ArfanKeys1: click to show or hide the keyboard"
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        NSApp.mainMenu = makeMainMenu()

        NotificationCenter.default.addObserver(self, selector: #selector(sync), name: Settings.didChange, object: settings)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(inputSourceChanged),
            name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil)
        // Accessibility access has no notification; it can be granted or taken away at any time.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, AXIsProcessTrusted() != self.trusted else { return }
            self.trusted.toggle()
            self.sync()
        }
        sync()
        if settings.showAtLaunch { keyboard.show() }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(releaseModifiers), name: name, object: nil)
        }
    }

    /// Opening the app again while it runs brings the keyboard back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        keyboard.show()
        return false
    }

    /// Brings every part of the app in line with the settings. Runs after any change.
    @objc private func sync() {
        if !trusted { keyboard.releaseModifiers() }
        keyboard.setShowsSuggestions(settings.showSuggestions)
        // Both local and provider predictions use temporary context while suggestions are on.
        let provider = settings.showSuggestions ? settings.aiProvider : .off
        keyboard.predictor.provider = provider
        updateSuggestionRows()
        keyboard.predictor.predictsNextWord = settings.predictNextWord
        keyboard.predictor.predictsCurrentWord = settings.predictCurrentWord
        keyboard.readsFocusedText = settings.showSuggestions && settings.readFocusedText && trusted
        keyboard.tracker.keepsContext = settings.showSuggestions
        keyboard.tracker.learnsWords = settings.showSuggestions && settings.learnWords
        keyboard.aboveLaunchers = settings.aboveLaunchers
        keyboard.smartPunctuation = settings.smartPunctuation
        keyboard.showsSpelling = settings.spellingWithAI
        keyboard.updateBadge()
        keyboard.setLayout(store.layout(id: settings.layoutID))
        sound.isEnabled = settings.keySounds
        keyboard.keyboardView.showIconTooltips = settings.showIconTooltips
        keyboard.keyboardView.tooltipDelay = settings.tooltipDelay
        keyboard.apply(opacity: settings.opacity, appearance: settings.appearance)
        keyboard.setTrusted(trusted)
        keyboard.followsPhysicalKeyboard = settings.highlightPhysicalKeys
        let wanted = hotkeyPaused ? nil : settings.hotkey
        if hotkey.current != wanted { hotkeyRefused = !hotkey.register(wanted) }
        corners.delay = settings.hotCornerDelay
        corners.corners = settings.hotCorners
        keyboard.refreshSuggestions()
        refreshSettingsWindow()
    }

    /// The provider's own row of suggestions, only while it can answer: chosen, and with a key if it needs one.
    private func updateSuggestionRows() {
        let provider = keyboard.predictor.provider
        keyboard.splitsSmartSuggestions = settings.splitAISuggestions && provider != .off && (!provider.needsKey || keyStore.has(provider))
    }

    private func refreshSettingsWindow() {
        let predictor = keyboard.predictor, provider = settings.aiProvider
        let usage = SettingsWindowController.Usage(session: predictor.session[provider] ?? PredictionUsage(),
                                                   total: predictor.totals[provider] ?? PredictionUsage(),
                                                   lastLatency: predictor.lastLatency, lastCount: predictor.lastCount)
        settingsWindow?.refresh(trusted: trusted, hotkeyRefused: hotkeyRefused, predictionStatus: predictor.status, usage: usage)
    }

    @objc private func inputSourceChanged() {
        translator.refresh()
        keyboard.redraw()
    }

    // MARK: Menus

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else {
            keyboard.toggle()
            return
        }
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// The one menu behind the menu bar icon, the panel's ••• button and a right-click on the keys.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        let toggle = menu.addItem(withTitle: keyboard.isVisible ? "Hide Keyboard" : "Show Keyboard",
                                  action: #selector(toggleKeyboard), keyEquivalent: "")
        toggle.target = self
        menu.addItem(.separator())
        KeyboardMenus.addChoices(to: menu, layouts: store.layouts, settings: settings,
                                 currentSize: keyboard.currentSizePreset, target: self,
                                 layoutAction: #selector(chooseLayout), sizeAction: #selector(chooseSize))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit ArfanKeys1", action: #selector(NSApplication.terminate), keyEquivalent: "")
        return menu
    }

    /// Never shown, since the app has no menu bar, but it makes ⌘W, ⌘, and ⌘Q work in Settings.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        app.addItem(withTitle: "Quit ArfanKeys1", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = app
        main.addItem(item)
        // Without these, ⌘V does nothing in the API key field.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }

    @objc private func toggleKeyboard() { keyboard.toggle() }
    @objc private func releaseModifiers() { keyboard.releaseModifiers() }

    func menuWillOpen(_ menu: NSMenu) { keyboard.menuTracking = true }
    func menuDidClose(_ menu: NSMenu) { keyboard.menuTracking = false }
    func applicationWillTerminate(_ notification: Notification) { modifiers.stop(); vocabulary.flush() }

    @objc private func chooseLayout(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { settings.layoutID = id }
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let percent = sender.representedObject as? Int else { return }
        keyboard.resize(to: percent)
        settings.recordSize(percent)
    }

    @objc private func showSettings() { openSettings(pane: nil) }

    private func openSettings(pane: Int?) {
        if settingsWindow == nil {
            let window = SettingsWindowController(settings: settings, store: store, translator: translator, keys: keyStore, vocabulary: vocabulary)
            window.onFocusChange = { [weak self] active in
                self?.keyboard.settingsActive = active
                if active { self?.keyboard.releaseModifiers() }
            }
            window.onLearningChange = { [weak self] in
                guard let self else { return }
                self.keyboard.predictor.totals = self.settings.usageTotals
                self.keyboard.tracker.reset()
                self.keyboard.predictor.forget()
                self.keyboard.refreshSuggestions()
                self.refreshSettingsWindow()
            }
            window.onKeyChange = { [weak self] provider in
                self?.apiKeys[provider] = nil
                self?.keyboard.predictor.forget()
                self?.updateSuggestionRows()
                self?.refreshSettingsWindow()
            }
            window.onKeyLoaded = { [weak self] provider, key in
                self?.apiKeys[provider] = key
                self?.keyboard.predictor.forget()
            }
            window.onTest = { [weak self] completion in self?.keyboard.predictor.test(completion) }
            window.onRefresh = { [weak self] in self?.refreshSettingsWindow() }
            window.onReloadLayouts = { [weak self] in
                self?.store.reload()
                self?.sync()
            }
            window.onRecording = { [weak self] recording in
                self?.hotkeyPaused = recording
                self?.sync()
            }
            window.onPermissionRequest = { [weak self] in self?.requestAccessibility() }
            settingsWindow = window
        }
        refreshSettingsWindow()
        if let pane { settingsWindow?.select(pane: pane) }
        settingsWindow?.show()
    }

    /// The prompt puts ArfanKeys1 in the Accessibility list, switched off, so it only needs switching on.
    /// A System Settings window that is already open keeps the list it loaded and would not show it,
    /// so it is asked to quit and the pane opens fresh once the prompt has added the app.
    private func requestAccessibility() {
        // The value of kAXTrustedCheckOptionPrompt, which Swift 6 will not read as a global.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        let open = AXIsProcessTrusted() ? [] : NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
        open.forEach { $0.terminate() }
        let deadline = Date(timeIntervalSinceNow: 3)
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { timer in
            guard open.allSatisfy(\.isTerminated) || Date() > deadline else { return }
            timer.invalidate()
            NSWorkspace.shared.open(url)
        }
    }
}
