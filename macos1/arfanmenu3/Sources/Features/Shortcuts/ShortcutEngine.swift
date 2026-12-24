import AppKit
import ApplicationServices
import Foundation

/// Global hotkeys for scripts, panels, and optional layout window cycling. A matched chord is swallowed so the front app never sees it.
final class ShortcutEngine: FeatureEngine {
    enum Action: Equatable { case run(UUID), openPanel, openSwitcher, openLauncher, screenshot, openClipboard, cycleWindow(backwards: Bool), assigned(AssignedAction) }
    // SuperKey transforms the primary key at the head of the session tap.
    // Listen at the tail so ArfanMenu3 hotkeys see that completed Hyper chord too.
    private lazy var tap: EventTap = {
        let tap = EventTap(events: [.keyDown, .keyUp], extraMask: FunctionKeyTopRow.eventMask, owner: self, name: "shortcuts", place: .tailAppendEventTap) { owner, type, event in
            owner.handle(type: type, event: event)
        }
        // A key-up lost while macOS had the tap disabled would otherwise leave
        // that key's next release and autorepeats swallowed.
        tap.didRecover = { [weak self] in self?.heldKeyCodes.removeAll(); self?.heldTopRowKeys.removeAll() }
        return tap
    }()
    private var actions: [KeyShortcut: Action] = [:]
    /// Key codes whose key-down was swallowed and whose key-up is still owed.
    /// Autorepeats and the key-up are swallowed too: a stray one reaching an
    /// AppKit app with a chord it does not know is what makes it beep.
    private var heldKeyCodes: Set<CGKeyCode> = []
    /// Function key actions the top row's brightness and sound keys stand in for, by key number.
    private var topRowActions: [Int: AssignedAction] = [:]
    /// As `heldKeyCodes`, for those keys.
    private var heldTopRowKeys: Set<Int> = []
    /// Replaced in the self-test, which must not depend on this Mac's setting.
    var functionKeysAreStandard: () -> Bool = { SystemFunctionKeys.readStandard() }

    #if SELFTEST
    func processForTesting(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        tap.receive(type: event.type, event: event)
    }
    /// A system-defined event, which `event.type` cannot name in Swift.
    func processTopRowForTesting(_ event: CGEvent) -> Unmanaged<CGEvent>? { handleTopRow(event) }
    #endif
    var cycleWindowHandler: ((Bool) -> Void)?
    var runHandler: ((UUID) -> Void)?
    var switcherHandler: (() -> Void)?
    var panelHandler: (() -> Void)?
    var launcherHandler: (() -> Void)?
    var screenshotHandler: (() -> Void)?
    var clipboardHandler: (() -> Void)?
    var assignedHandler: ((AssignedAction) -> Void)?
    private(set) var isRunning = false
    private(set) var diagnostic: String?

    /// The table is read on the tap callback, so it is replaced whole rather
    /// than edited in place. The tap itself stays up across changes.
    func configure(shortcuts: [ScriptShortcut], panelHotkey: KeyShortcut?, switcherHotkey: KeyShortcut? = nil,
                   launcherHotkey: KeyShortcut? = nil, screenshotHotkey: KeyShortcut? = nil, clipboardHotkey: KeyShortcut? = nil, windowCycleEnabled: Bool = false,
                   functionKeys: [FunctionKeyBinding] = [], captureTopRow: Bool = false) {
        var next: [KeyShortcut: Action] = [:]
        for shortcut in shortcuts { if let hotkey = shortcut.hotkey { next[hotkey] = .run(shortcut.id) } }
        if let panelHotkey { next[panelHotkey] = .openPanel }
        if let switcherHotkey, next[switcherHotkey] == nil { next[switcherHotkey] = .openSwitcher }
        if let launcherHotkey, next[launcherHotkey] == nil { next[launcherHotkey] = .openLauncher }
        if let screenshotHotkey, next[screenshotHotkey] == nil { next[screenshotHotkey] = .screenshot }
        if let clipboardHotkey, next[clipboardHotkey] == nil { next[clipboardHotkey] = .openClipboard }
        // Explicit saved hotkeys keep priority over this optional system override.
        if windowCycleEnabled {
            for backwards in [false, true] {
                let key = Self.cycleShortcut(backwards: backwards)
                if next[key] == nil { next[key] = .cycleWindow(backwards: backwards) }
            }
        }
        // A key whose script was deleted has nothing to run, so it stays the key's.
        let scripts = Set(shortcuts.map(\.id))
        var topRow: [Int: AssignedAction] = [:]
        for binding in functionKeys {
            guard let action = binding.activeAction else { continue }
            if case .script(let id) = action, !scripts.contains(id) { continue }
            // A saved hotkey on the bare key keeps it; the Keyboard Page says so.
            if next[binding.plainKey] == nil { next[binding.plainKey] = .assigned(action) }
            if captureTopRow, next[binding.plainKey] == .assigned(action) { topRow[binding.number] = action }
        }
        actions = next
        topRowActions = topRow
    }

    func start() {
        guard !isRunning, !actions.isEmpty else { return }
        guard tap.start() else { diagnostic = "Accessibility permission is required for script hotkeys."; return }
        diagnostic = nil
        isRunning = true
    }

    func stop() {
        tap.stop()
        heldKeyCodes.removeAll()
        heldTopRowKeys.removeAll()
        isRunning = false
    }

    /// ⌘` and ⇧⌘` when window cycling is on.
    static func cycleShortcut(backwards: Bool) -> KeyShortcut {
        KeyShortcut(keyCode: 50, modifiers: backwards ? [.maskCommand, .maskShift] : .maskCommand)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard type == .keyDown || type == .keyUp else { return handleTopRow(event) }
        // A chord handed back after its action could not run goes to the app as typed.
        if event.getIntegerValueField(.eventSourceUserData) == ShortcutSender.replayMarker { return Unmanaged.passUnretained(event) }
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp {
            return heldKeyCodes.remove(keyCode) == nil ? Unmanaged.passUnretained(event) : nil
        }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return heldKeyCodes.contains(keyCode) ? nil : Unmanaged.passUnretained(event)
        }
        let key = KeyShortcut(keyCode: keyCode, modifiers: event.flags)
        guard let action = actions[key] else { return Unmanaged.passUnretained(event) }
        heldKeyCodes.insert(keyCode)
        DispatchQueue.main.async { [weak self] in
            switch action {
            case .run(let id): self?.runHandler?(id)
            case .openPanel: self?.panelHandler?()
            case .openSwitcher: self?.switcherHandler?()
            case .openLauncher: self?.launcherHandler?()
            case .screenshot: self?.screenshotHandler?()
            case .openClipboard: self?.clipboardHandler?()
            case .cycleWindow(let backwards): self?.cycleWindowHandler?(backwards)
            case .assigned(let action): self?.assignedHandler?(action)
            }
        }
        return nil
    }

    /// The brightness and sound keys, standing in for function keys. With
    /// standard function keys on, the plain press is already the F-key and Fn
    /// reaches these, so they stay what they are.
    private func handleTopRow(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        guard !topRowActions.isEmpty || !heldTopRowKeys.isEmpty, let press = FunctionKeyTopRow.press(from: event) else { return pass }
        if !press.isDown { return heldTopRowKeys.remove(press.number) == nil ? pass : nil }
        if press.isRepeat { return heldTopRowKeys.contains(press.number) ? nil : pass }
        guard let action = topRowActions[press.number], event.flags.intersection(.shortcutMask).isEmpty,
              !functionKeysAreStandard() else { return pass }
        heldTopRowKeys.insert(press.number)
        DispatchQueue.main.async { [weak self] in self?.assignedHandler?(action) }
        return nil
    }
}
