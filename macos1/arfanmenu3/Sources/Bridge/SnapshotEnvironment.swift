import AppKit
import Foundation

/// The parts of a State Snapshot read from the system rather than from the
/// App Model: hardware levels, the display list, and where the Dock sits.
///
/// With App Switcher on, every app switch rebuilds the snapshot, and these were
/// read fresh each time: CoreAudio and DisplayServices calls, display UUIDs and
/// the whole `com.apple.dock` defaults domain. They change far less often than
/// that, so each is kept until something says it changed, or briefly.
@MainActor
final class SnapshotEnvironment {
    static let shared = SnapshotEnvironment()

    /// Volume and brightness also change from the keyboard, which sends no
    /// notification this app can hear, so they are only kept for a moment.
    /// The Popover's Sound & display tab polls more slowly than this, so it still sees
    /// a change made elsewhere.
    static let systemControlsLifetime: TimeInterval = 1
    /// The Dock posts a distributed notification when its preferences change;
    /// this lifetime only covers a notification that never arrives.
    static let dockLifetime: TimeInterval = 30

    private var systemControls: (value: SystemControls.Snapshot, at: Date)?
    private var displays: [SwitcherDisplay]?
    private var dock: (position: String, at: Date)?
    private var trackpadGestures: (value: SystemTrackpadGestures, at: Date)?
    private var functionKeys: (value: SystemFunctionKeys, at: Date)?
    private var keyboardShortcuts: (value: SystemKeyboardShortcuts, at: Date)?
    private var installedApps: (value: [String: String?], at: Date)?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    /// Replaced in the self-test so expiry can be checked without waiting.
    var now: () -> Date = Date.init

    init() {
        let screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                             object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.displays = nil }
        }
        let dock = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.dock.prefchanged"),
                                                                        object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dock = nil; self?.trackpadGestures = nil }
        }
        observers = [(NotificationCenter.default, screens), (DistributedNotificationCenter.default(), dock)]
    }

    func systemControlsSnapshot(read: () -> SystemControls.Snapshot = SystemControls.snapshot) -> SystemControls.Snapshot {
        if let systemControls, now().timeIntervalSince(systemControls.at) < Self.systemControlsLifetime { return systemControls.value }
        let value = read()
        systemControls = (value, now())
        return value
    }

    /// Installed apps change rarely and announce nothing, so they are looked up
    /// again after this long. Only App Palette's presets ask.
    static let installedAppsLifetime: TimeInterval = 30

    /// The app's name when it is installed, by bundle id.
    func installedName(bundleID: String) -> String? {
        if let installedApps, now().timeIntervalSince(installedApps.at) >= Self.installedAppsLifetime { self.installedApps = nil }
        if let cached = installedApps?.value[bundleID] { return cached }
        let name = ApplicationTool.installedName(bundleID: bundleID)
        var value = installedApps?.value ?? [:]
        value[bundleID] = .some(name)
        installedApps = (value, installedApps?.at ?? now())
        return name
    }

    /// A page just changed volume or brightness; the next snapshot reads it again.
    func invalidateSystemControls() { systemControls = nil }

    var displayList: [SwitcherDisplay] {
        if let displays { return displays }
        let value = AppSwitcherPanelManager.displays
        displays = value
        return value
    }

    var dockPosition: String {
        if let dock, now().timeIntervalSince(dock.at) < Self.dockLifetime { return dock.position }
        let orientation = UserDefaults.standard.persistentDomain(forName: "com.apple.dock")?["orientation"] as? String ?? ""
        let position = ["left", "right"].contains(orientation) ? orientation : "bottom"
        dock = (position, now())
        return position
    }

    /// macOS's own gestures on ArfanMenu3's motions. The Apps and Show
    /// Desktop checkboxes live in the Dock's domain, so the Dock's
    /// notification clears this too; the trackpad ones wait out the lifetime.
    var systemTrackpadGestures: SystemTrackpadGestures {
        if let trackpadGestures, now().timeIntervalSince(trackpadGestures.at) < Self.dockLifetime { return trackpadGestures.value }
        let value = SystemTrackpadGestures.read()
        trackpadGestures = (value, now())
        return value
    }

    /// Whether the top row sends function keys, and macOS's own shortcuts on them.
    /// System Settings announces neither, so this waits out the lifetime.
    var systemFunctionKeys: SystemFunctionKeys {
        if let functionKeys, now().timeIntervalSince(functionKeys.at) < Self.dockLifetime { return functionKeys.value }
        let value = SystemFunctionKeys.read()
        functionKeys = (value, now())
        return value
    }

    /// macOS's own keyboard shortcuts, for the chords gestures send. System
    /// Settings announces no change to them, so this waits out the lifetime.
    var systemKeyboardShortcuts: SystemKeyboardShortcuts {
        if let keyboardShortcuts, now().timeIntervalSince(keyboardShortcuts.at) < Self.dockLifetime { return keyboardShortcuts.value }
        let value = SystemKeyboardShortcuts.read()
        keyboardShortcuts = (value, now())
        return value
    }
}
