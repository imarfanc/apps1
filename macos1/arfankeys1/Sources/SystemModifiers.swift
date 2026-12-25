import AppKit

/// Pure event policy, shared by the live tap and isolated tests.
final class ModifierEventState {
    var flags: CGEventFlags = []
    private var clicks: Set<CGEventType> = []
    private var keys: Set<Int64> = []

    func reset() { clicks = []; keys = [] }

    func process(type: CGEventType, keyCode: Int64 = 0, original: CGEventFlags,
                 ownWindow: Bool, menuBar: Bool) -> (flags: CGEventFlags, finished: Bool) {
        guard !flags.isEmpty, !ownWindow else { return (original, false) }
        var finished = false
        switch type {
        case .leftMouseDown:
            // Opening a menu must retain Option for its alternate items.
            if !menuBar { clicks.insert(.leftMouseUp) }
        case .otherMouseDown: clicks.insert(.otherMouseUp)
        case .leftMouseUp, .otherMouseUp: finished = clicks.remove(type) != nil
        // Right-click opens a context menu; retain modifiers through choosing an item.
        case .keyDown: keys.insert(keyCode)
        case .keyUp: finished = keys.remove(keyCode) != nil
        default: break
        }
        return (original.union(flags), finished)
    }
}

/// Makes sticky modifiers visible to Finder clicks, native menus and physical keys.
/// It changes flags in place, never suppresses or records input.
final class SystemModifierBridge {
    private let state = ModifierEventState()
    private let source = CGEventSource(stateID: .privateState)
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var generation = 0
    var onInputFinished: (() -> Void)?
    var onFailure: (() -> Void)?
    private static let modifiers: [(CGEventFlags, CGKeyCode)] = [
        (.maskShift, 56), (.maskControl, 59), (.maskAlternate, 58), (.maskCommand, 55), (.maskSecondaryFn, 63)
    ]

    func update(_ flags: CGEventFlags) {
        if !flags.isEmpty, !start() { onFailure?(); return }
        let old = state.flags
        guard old != flags else { return }
        generation += 1
        state.flags = flags
        if flags.isEmpty { state.reset() }
        let physical = CGEventSource.flagsState(.hidSystemState)
        for (flag, code) in Self.modifiers where old.contains(flag) != flags.contains(flag) {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: flags.contains(flag)) else { continue }
            event.type = .flagsChanged
            event.flags = physical.union(flags)
            event.setIntegerValueField(.eventSourceUserData, value: SystemKeyOutput.marker)
            event.post(tap: .cgSessionEventTap)
        }
    }

    private func start() -> Bool {
        if let tap { return CGEvent.tapIsEnabled(tap: tap) }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .mouseMoved, .leftMouseDown, .leftMouseUp,
                                   .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
                                   .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                         eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let bridge = Unmanaged<SystemModifierBridge>.fromOpaque(context).takeUnretainedValue()
            return bridge.handle(type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.tap = tap
        let loop = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = loop
        CFRunLoopAddSource(CFRunLoopGetMain(), loop, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            update([])
            onFailure?()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard event.getIntegerValueField(.eventSourceUserData) != SystemKeyOutput.marker, !state.flags.isEmpty else {
            return Unmanaged.passUnretained(event)
        }
        let isKey = type == .keyDown || type == .keyUp || type == .flagsChanged
        // Core Graphics uses a top-left screen origin, AppKit a bottom-left origin.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let point = NSPoint(x: event.location.x, y: top - event.location.y)
        let ownWindow = isKey
            ? NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
            : NSApp.windows.contains { $0.isVisible && ($0 is KeyboardPanel || $0.isKeyWindow) && $0.frame.contains(point) }
        let menuBar = NSScreen.screens.contains {
            point.x >= $0.frame.minX && point.x <= $0.frame.maxX && point.y <= $0.frame.maxY
                && point.y >= $0.frame.maxY - NSStatusBar.system.thickness
        }
        let result = state.process(type: type, keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                                   original: event.flags, ownWindow: ownWindow, menuBar: menuBar)
        event.flags = ownWindow
            ? event.flags.subtracting(state.flags).union(CGEventSource.flagsState(.hidSystemState)) : result.flags
        if result.finished {
            let version = generation
            // Deliver the modified mouse/key-up before releasing one-shot modifiers.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == version else { return }
                self.onInputFinished?()
            }
        }
        return Unmanaged.passUnretained(event)
    }

    func stop() {
        update([])
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
    }

    deinit { stop() }
}
