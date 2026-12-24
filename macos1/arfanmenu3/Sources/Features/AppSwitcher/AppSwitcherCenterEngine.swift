import AppKit
import ApplicationServices

/// The center switcher's keys: hold the chosen modifier and press Tab, like ⌘Tab.
/// Holds an `EventTap` and turns key events into `AppSwitcherCenterKeys.Command`s
/// for the App Model; it knows nothing of apps or windows.
final class AppSwitcherCenterEngine: FeatureEngine {
    // Listen at the tail, as the Shortcut Engine does, so SuperKey has already
    // turned its trigger into a Hyper chord, which never matches a single modifier.
    private lazy var tap: EventTap = {
        let tap = EventTap(events: [.keyDown, .keyUp, .flagsChanged], owner: self, name: "center-switcher", place: .tailAppendEventTap) { owner, type, event in
            owner.handle(type: type, event: event)
        }
        // A key-up or modifier release lost while the tap was down would leave
        // the panel open with nothing to close it.
        tap.didRecover = { [weak self] in self?.endSession(notify: true) }
        return tap
    }()
    private let startTap: (() -> Bool)?
    private let accessibilityGranted: () -> Bool

    /// Injection lets tests exercise failed starts without installing a tap.
    init(startTap: (() -> Bool)? = nil, accessibilityGranted: @escaping () -> Bool = { AXIsProcessTrusted() }) {
        self.startTap = startTap
        self.accessibilityGranted = accessibilityGranted
    }

    private var keys = AppSwitcherCenterKeys()
    private var overridesCommandTab = false
    /// Secure Input hides every key from the tap, so Tab never arrives.
    private var secureInputOn = false
    var commandHandler: ((AppSwitcherCenterKeys.Command) -> Void)?
    private(set) var isRunning = false
    private(set) var diagnostic: String?

    #if SELFTEST
    func processForTesting(_ event: CGEvent) -> Unmanaged<CGEvent>? { tap.receive(type: event.type, event: event) }
    var overridesCommandTabForTesting: Bool { overridesCommandTab }
    #endif

    func configure(modifier: AppSwitcherConfiguration.CenterModifier, windows: Bool, actionKeys: Set<CGKeyCode> = []) {
        // New action keys need no new session: they only matter while one is open.
        keys.actionKeys = actionKeys
        guard keys.modifier != modifier || keys.windowsEnabled != windows else { return }
        endSession(notify: true)
        keys.modifier = modifier
        keys.windowsEnabled = windows
        if isRunning { applyCommandTabOverride() }
    }

    /// The App Model passes on whether macOS Secure Input is on. While it is,
    /// Command mode gives ⌘Tab back to macOS, whose own switcher still works,
    /// rather than leave the Mac with no app switcher at all.
    func setSecureInput(_ on: Bool) {
        guard on != secureInputOn else { return }
        secureInputOn = on
        if isRunning { applyCommandTabOverride() }
    }

    func start() {
        guard !isRunning else { return }
        guard startTap?() ?? tap.start() else {
            diagnostic = accessibilityGranted()
                ? "The center switcher could not start listening for the Tab key, although Accessibility is on. Restart ArfanMenu3. If that doesn't help, open System Settings › Privacy & Security › Accessibility, select ArfanMenu3, remove it with the − button, add it again, and restart ArfanMenu3."
                : "Accessibility permission is required for the center switcher."
            return
        }
        diagnostic = nil
        isRunning = true
        applyCommandTabOverride()
    }

    func stop() {
        diagnostic = nil
        tap.stop()
        endSession(notify: true)
        isRunning = false
        if overridesCommandTab { NativeCommandTab.setEnabled(true); overridesCommandTab = false }
    }

    /// The App Model calls this when the panel closes some other way (a click,
    /// or the modifier found released), so the next Tab opens it afresh.
    func endSession(notify: Bool = false) {
        guard keys.reset() else { return }
        if notify { DispatchQueue.main.async { [weak self] in self?.commandHandler?(.cancel) } }
    }

    /// macOS handles ⌘Tab before any event tap sees it, so with Command chosen
    /// its own switcher is turned off while this Engine runs, and back on after
    /// (and while Secure Input is on). `NativeCommandTab` covers a crash.
    /// macOS's ⌘` (27) is the App Model's, turned off while it cycles windows.
    private func applyCommandTabOverride() {
        let wanted = isRunning && keys.modifier == .command && !secureInputOn
        guard wanted != overridesCommandTab else { return }
        NativeCommandTab.setEnabled(!wanted)
        overridesCommandTab = wanted
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        // What ArfanMenu3 sent itself (a gesture's or a Hot Corner's chord,
        // SuperKey's modifiers, a replayed ⌘`) is not a hand on the keyboard:
        // it never opens, moves, switches or closes the panel, and never takes
        // the key-up of a key the person is holding.
        let marker = event.getIntegerValueField(.eventSourceUserData)
        if marker == ShortcutSender.eventMarker || marker == ShortcutSender.replayMarker { return pass }
        let result: (verdict: AppSwitcherCenterKeys.Verdict, command: AppSwitcherCenterKeys.Command?)
        switch type {
        case .flagsChanged: result = (.pass, keys.flagsChanged(event.flags))
        case .keyDown:
            result = keys.keyDown(CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags,
                                  repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .keyUp: result = (keys.keyUp(CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))), nil)
        default: return pass
        }
        if let command = result.command {
            DispatchQueue.main.async { [weak self] in self?.commandHandler?(command) }
        }
        return result.verdict == .pass ? pass : nil
    }
}

/// Hold-and-Tab key handling with no tap or window, so the self-test can drive it.
struct AppSwitcherCenterKeys {
    enum Command: Equatable {
        /// Tab with the panel closed; ` (the key above Tab) opens on the front app's windows.
        case open(backwards: Bool), openWindows(backwards: Bool)
        /// Along the app row, along the window row, or between the rows (`true` is down).
        /// `held` is a key-repeat from a key held down, which Stop at the end keeps from wrapping.
        case move(Int, held: Bool = false), moveWindow(Int), row(down: Bool)
        /// One of the keys set under Keys while it's open, by key code.
        case keyAction(CGKeyCode)
        case commit, cancel
    }
    enum Verdict: Equatable { case pass, swallow }
    static let tab: CGKeyCode = 48
    static let grave: CGKeyCode = 50
    var modifier: AppSwitcherConfiguration.CenterModifier = .option
    /// Whether ` works: off with Show windows off, so the key stays the app's.
    var windowsEnabled = true
    /// Keys that act on the highlighted app; a held one acts once, not on every repeat.
    var actionKeys: Set<CGKeyCode> = []
    private(set) var active = false
    /// Keys whose key-down was swallowed; their key-up is swallowed too, so no
    /// app sees half a key press.
    private var swallowed: Set<CGKeyCode> = []

    static func flag(_ modifier: AppSwitcherConfiguration.CenterModifier) -> CGEventFlags {
        switch modifier {
        case .option: .maskAlternate
        case .control: .maskControl
        case .command: .maskCommand
        }
    }
    /// Only the opening chords are reserved; navigation keys stay free while closed.
    static func reservedChords(modifier: AppSwitcherConfiguration.CenterModifier, windows: Bool) -> [KeyShortcut] {
        (windows ? [tab, grave] : [tab]).flatMap { code in
            [KeyShortcut(keyCode: code, modifiers: flag(modifier)),
             KeyShortcut(keyCode: code, modifiers: [flag(modifier), .maskShift])]
        }
    }

    /// The chosen modifier alone, with or without Shift. ⌥⌘Tab and Hyper+Tab stay free.
    func holds(_ flags: CGEventFlags) -> Bool {
        flags.intersection([.maskCommand, .maskControl, .maskAlternate]) == Self.flag(modifier)
    }

    /// `repeated` is a key-repeat: the key is being held down.
    mutating func keyDown(_ keyCode: CGKeyCode, flags: CGEventFlags, repeated: Bool = false) -> (Verdict, Command?) {
        let backwards = flags.contains(.maskShift)
        guard active else {
            guard holds(flags), keyCode == Self.tab || (keyCode == Self.grave && windowsEnabled) else { return (.pass, nil) }
            active = true; swallowed.insert(keyCode)
            return (.swallow, keyCode == Self.tab ? .open(backwards: backwards) : .openWindows(backwards: backwards))
        }
        // The release was missed; switch as if it had arrived, and let this key through.
        guard flags.contains(Self.flag(modifier)) else { active = false; return (.pass, .commit) }
        swallowed.insert(keyCode)
        switch keyCode {
        case Self.tab: return (.swallow, .move(backwards ? -1 : 1, held: repeated))
        case Self.grave: return (.swallow, windowsEnabled ? .moveWindow(backwards ? -1 : 1) : nil)
        case 123: return (.swallow, .move(-1, held: repeated)) // ←
        case 124: return (.swallow, .move(1, held: repeated))  // →
        case 125: return (.swallow, windowsEnabled ? .row(down: true) : nil)  // ↓
        case 126: return (.swallow, windowsEnabled ? .row(down: false) : nil) // ↑
        case 53: active = false; return (.swallow, .cancel) // Escape
        case 36, 76: active = false; return (.swallow, .commit) // Return, Enter
        case _ where actionKeys.contains(keyCode): return (.swallow, repeated ? nil : .keyAction(keyCode))
        default: return (.swallow, nil) // Nothing typed reaches the app behind.
        }
    }

    mutating func keyUp(_ keyCode: CGKeyCode) -> Verdict {
        swallowed.remove(keyCode) == nil ? .pass : .swallow
    }

    mutating func flagsChanged(_ flags: CGEventFlags) -> Command? {
        guard active, !flags.contains(Self.flag(modifier)) else { return nil }
        active = false
        return .commit
    }

    /// Returns whether a session was open.
    @discardableResult
    mutating func reset() -> Bool {
        let was = active
        active = false
        return was
    }
}

/// Where the highlight starts and how it moves. The row itself is App
/// Switcher's own list (`AppSwitcherEngine.items`), in its order.
enum AppSwitcherCenterOrder {
    /// Tab, Shift-Tab and ` all start on the front app, with its focused window
    /// highlighted (`AppSwitcherCenterPanel.highlightFocusedWindow`); the next
    /// press moves from there. With the front app not in the row, the first.
    static func frontIndex(_ items: [SwitcherApp], frontPID: Int32?) -> Int {
        items.firstIndex { $0.pid != nil && $0.pid == frontPID } ?? 0
    }

    /// Past either end it starts over at the other, unless `wraps` is false.
    static func step(_ index: Int, by amount: Int, count: Int, wraps: Bool = true) -> Int {
        guard count > 0 else { return 0 }
        guard wraps else { return max(0, min(count - 1, index + amount)) }
        return ((index + amount) % count + count) % count
    }
}
