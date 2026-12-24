import AppKit
import Darwin

/// Turns one of macOS's own symbolic hotkeys on or off, declared by symbol
/// name like Carbon's in `HotkeyCapture`; CoreGraphics exports it.
@_silgen_name("CGSSetSymbolicHotKeyEnabled") private func cgsSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ enabled: Bool) -> Int32

/// Turns macOS's own ⌘Tab and ⇧⌘Tab (hotkeys 1 and 2) off while the center
/// switcher holds Command, and its ⌘` "Move focus to next window" (27) off
/// while ArfanMenu cycles windows, and makes sure they come back. Each is a
/// `Group`, turned off and on by itself. The switch lives in the window server, not in this
/// process, so it outlives ArfanMenu3. Three things turn it back on:
/// - turning Command off, stopping the Engine, or quitting (`setEnabled(true)`);
/// - a guard: this same binary started with `guardArgument`, which waits for
///   the app to end for any reason (a crash, Force Quit, `kill -9`) and turns
///   ⌘Tab back on at once;
/// - the next launch, which finds `disabledDefaultsKey` still set (`recoverIfNeeded`).
enum NativeCommandTab {
    enum Group: String, CaseIterable {
        case commandTab, commandBacktick
        var hotKeys: [Int32] { self == .commandTab ? [1, 2] : [27] }
        /// Set before the group is turned off and cleared once it is back on:
        /// recovery state for this Mac, never a saved choice, so never exported.
        var defaultsKey: String { self == .commandTab ? NativeCommandTab.disabledDefaultsKey : "nativeCommandBacktickDisabledByApp" }
    }
    static let disabledDefaultsKey = "nativeCommandTabDisabledByApp"
    static let guardArgument = "--restore-command-tab-after"
    private static var observer: NSObjectProtocol?
    private static var guardProcess: Process?

    /// Undoes a previous session that ended with ⌘Tab off, before the App
    /// Model applies this session's settings.
    static func recoverIfNeeded(defaults: UserDefaults = .standard) {
        for group in Group.allCases where defaults.bool(forKey: group.defaultsKey) { setEnabled(true, group, defaults: defaults) }
    }

    static func setEnabled(_ enabled: Bool, _ group: Group = .commandTab, defaults: UserDefaults = .standard) {
        #if !SELFTEST // The self-test must never change this Mac's own hotkeys.
        if enabled {
            setSystemHotKeys(true, group)
            defaults.removeObject(forKey: group.defaultsKey)
            if !Group.allCases.contains(where: { defaults.bool(forKey: $0.defaultsKey) }) { stopGuard() }
            return
        }
        // Mark and guard first, so the hotkeys can be recovered from any later moment.
        defaults.set(true, forKey: group.defaultsKey)
        startGuard()
        setSystemHotKeys(false, group)
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
                for group in Group.allCases where defaults.bool(forKey: group.defaultsKey) { setEnabled(true, group, defaults: defaults) }
            }
        }
        #endif
    }

    private static func setSystemHotKeys(_ enabled: Bool, _ group: Group) {
        #if !SELFTEST
        for hotKey in group.hotKeys { _ = cgsSetSymbolicHotKeyEnabled(hotKey, enabled) }
        #endif
    }

    // MARK: Guard

    /// The app this process guards, when it was started as a guard.
    static func guardedApp(arguments: [String]) -> pid_t? {
        guard arguments.count == 3, arguments[1] == guardArgument, let pid = pid_t(arguments[2]), pid > 1 else { return nil }
        return pid
    }

    /// The guard's whole life: wait for the app to end, then put ⌘Tab back if
    /// the app left it off. Started without AppKit, so it has no Dock icon,
    /// menu or window. The app stops it (SIGTERM) once ⌘Tab is back on.
    static func runGuard(for app: pid_t) -> Never {
        let ended = DispatchSource.makeProcessSource(identifier: app, eventMask: .exit, queue: .main)
        ended.setEventHandler { restoreAfterAppEnded() }
        ended.resume()
        // The app may have ended before the watch was in place.
        if kill(app, 0) != 0, errno == ESRCH { restoreAfterAppEnded() }
        dispatchMain()
    }

    private static func restoreAfterAppEnded() -> Never {
        // The same bundle, so the same settings domain as the app.
        let defaults = UserDefaults.standard
        for group in Group.allCases where defaults.bool(forKey: group.defaultsKey) {
            setSystemHotKeys(true, group)
            defaults.removeObject(forKey: group.defaultsKey)
        }
        defaults.synchronize() // This process exits next.
        exit(0)
    }

    private static func startGuard() {
        guard guardProcess?.isRunning != true, let executable = Bundle.main.executableURL else { return }
        let process = Process()
        process.executableURL = executable
        process.arguments = [guardArgument, String(getpid())]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run(); guardProcess = process } catch { guardProcess = nil }
    }

    private static func stopGuard() {
        if guardProcess?.isRunning == true { guardProcess?.terminate() }
        guardProcess = nil
    }
}
