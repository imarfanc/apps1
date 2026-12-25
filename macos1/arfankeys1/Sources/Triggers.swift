import AppKit
import Carbon.HIToolbox

/// One system-wide hotkey through Carbon, which needs no permission and keeps
/// the chord from reaching the front app.
final class GlobalHotkey {
    var handler: (() -> Void)?
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private(set) var current: Hotkey?

    deinit {
        unregister()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    /// Returns false when macOS refuses the chord, usually because another app holds it.
    @discardableResult
    func register(_ hotkey: Hotkey?) -> Bool {
        unregister()
        guard let hotkey, hotkey.isValid else { return hotkey == nil }
        installHandler()
        let id = EventHotKeyID(signature: 0x41_4B_31_48, id: 1)
        let status = RegisterEventHotKey(UInt32(hotkey.keyCode), hotkey.carbonModifiers, id,
                                         GetApplicationEventTarget(), 0, &hotKey)
        guard status == noErr else { hotKey = nil; return false }
        current = hotkey
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        current = nil
    }

    private func installHandler() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue().handler?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }
}

/// Watches the pointer and reports when it has rested in a chosen screen corner.
final class HotCornerMonitor {
    var handler: ((ScreenCorner) -> Void)?
    var delay: TimeInterval = 0.25
    var corners: Set<ScreenCorner> = [] {
        didSet { corners.isEmpty ? stop() : start() }
    }
    private var timer: Timer?
    private var current: ScreenCorner?
    private var entered: TimeInterval = 0
    private var fired = false

    private func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.poll(point: NSEvent.mouseLocation, screens: NSScreen.screens.map(\.frame),
                       buttonsDown: NSEvent.pressedMouseButtons != 0, now: ProcessInfo.processInfo.systemUptime)
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        current = nil
    }

    /// Fires once per visit: the pointer has to leave the corner to arm it again.
    /// A drag into a corner never counts.
    func poll(point: NSPoint, screens: [NSRect], buttonsDown: Bool, now: TimeInterval) {
        let corner = buttonsDown ? nil : Self.corner(at: point, screens: screens)
        if corner != current {
            current = corner
            entered = now
            fired = false
        }
        guard let corner, !fired, corners.contains(corner), now - entered >= delay else { return }
        fired = true
        handler?(corner)
    }

    static func corner(at point: NSPoint, screens: [NSRect]) -> ScreenCorner? {
        let reach: CGFloat = 4
        for frame in screens where frame.insetBy(dx: -1, dy: -1).contains(point) {
            let left = abs(point.x - frame.minX) <= reach, right = abs(point.x - frame.maxX) <= reach
            let bottom = abs(point.y - frame.minY) <= reach, top = abs(point.y - frame.maxY) <= reach
            if left && top { return .topLeft }
            if right && top { return .topRight }
            if left && bottom { return .bottomLeft }
            if right && bottom { return .bottomRight }
        }
        return nil
    }
}
