import AppKit

/// HIToolbox's switch for macOS's own keyboard shortcuts. Carbon still exports
/// both functions, but their header is gone from the SDK, so they are declared
/// here by symbol name; `build.sh` links Carbon for them.
@_silgen_name("PushSymbolicHotKeyMode") private func pushSymbolicHotKeyMode(_ options: UInt32) -> UnsafeMutableRawPointer?
@_silgen_name("PopSymbolicHotKeyMode") private func popSymbolicHotKeyMode(_ token: UnsafeMutableRawPointer)
/// `kHIHotKeyModeAllDisabled`.
private let symbolicHotKeysAllDisabled: UInt32 = 1 << 0

/// Records the next key chord typed in a Web Window.
///
/// The page cannot do this itself: a browser `KeyboardEvent` has no `CGKeyCode`,
/// and mapping `event.code` back to one by hand is a table that drifts. A local
/// AppKit monitor already hands over exactly the value `KeyShortcut` stores.
///
/// macOS runs its own shortcuts, such as ⌃→ for Move right a space, before any
/// app sees the key, so they are paused while a recording waits and restored
/// however it ends: a chord, Escape, the window closing, another app coming
/// forward, or quitting. Pausing needs the Accessibility permission; without it
/// macOS keeps its shortcuts and runs them as usual.
@MainActor
final class HotkeyCapture {
    private var monitor: Any?
    private var completion: ((KeyShortcut?) -> Void)?
    /// Set while macOS's shortcuts are paused for this recording.
    private var pauseToken: UnsafeMutableRawPointer?
    private var observers: [NSObjectProtocol] = []
    private let pauseSystemShortcuts: () -> UnsafeMutableRawPointer?
    private let resumeSystemShortcuts: (UnsafeMutableRawPointer) -> Void
    private let notifications: NotificationCenter

    /// The self-test replaces the pause so it never changes this Mac's shortcuts,
    /// and the notification center so it never tells the rest of the app anything.
    init(pause: @escaping () -> UnsafeMutableRawPointer? = { pushSymbolicHotKeyMode(symbolicHotKeysAllDisabled) },
         resume: @escaping (UnsafeMutableRawPointer) -> Void = { popSymbolicHotKeyMode($0) },
         notifications: NotificationCenter = .default) {
        pauseSystemShortcuts = pause
        resumeSystemShortcuts = resume
        self.notifications = notifications
    }

    /// Escape cancels and replies with nil. An invalid chord (no modifiers, or a
    /// key code the sender cannot emit) beeps and keeps waiting.
    func begin(in window: NSWindow?, completion: @escaping (KeyShortcut?) -> Void) {
        cancel()
        self.completion = completion
        pauseToken = pauseSystemShortcuts()
        // Shortcuts stay paused only while this app is in front to take the chord.
        observers = [NSApplication.didResignActiveNotification, NSApplication.willTerminateNotification].map { name in
            notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancel() }
            }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self else { return event }
            guard window == nil || event.window == nil || event.window === window else { return event }
            if event.keyCode == 53 {
                self.finish(nil)
                return nil
            }
            let shortcut = Self.shortcut(keyCode: event.keyCode, flags: event.modifierFlags)
            guard shortcut.isValid else {
                NSSound.beep()
                return nil
            }
            self.finish(shortcut)
            return nil
        }
    }

    /// Replies nil to a pending recording, if any. Safe to call repeatedly.
    func cancel() { finish(nil) }

    var isRecording: Bool { completion != nil }

    /// Arrows and other navigation keys also carry Fn and the numeric-pad flag;
    /// on those `KeyShortcut` keeps only ⌘⌃⌥⇧, so ⌃→ is stored as Control and →,
    /// and `ShortcutSender` adds the keyboard's flags back when it sends it. On
    /// any other key fn is kept, so fn-Space records as itself.
    static func shortcut(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> KeyShortcut {
        KeyShortcut(keyCode: CGKeyCode(keyCode), modifiers: CGEventFlags(rawValue: UInt64(flags.intersection(.deviceIndependentFlagsMask).rawValue)))
    }

    private func finish(_ shortcut: KeyShortcut?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach { notifications.removeObserver($0) }
        observers = []
        if let pauseToken { resumeSystemShortcuts(pauseToken) }
        pauseToken = nil
        let completion = self.completion
        self.completion = nil
        completion?(shortcut)
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        observers.forEach { notifications.removeObserver($0) }
        if let pauseToken { resumeSystemShortcuts(pauseToken) }
    }
}
