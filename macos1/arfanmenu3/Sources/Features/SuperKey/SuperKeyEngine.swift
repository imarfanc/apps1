import AppKit
import ApplicationServices

enum SuperKeyTrigger: String, CaseIterable, Identifiable {
    case capsLock
    case fn

    var id: String { rawValue }
    var title: String { self == .capsLock ? "Caps Lock" : "Fn" }
}

enum SuperKeyReadiness: Equatable {
    case off
    case preparing
    case ready
    case failed(String)
}

/// Keeps physical-input decisions separate from event creation so every chord
/// has exactly one balanced modifier sequence.
struct SuperKeyState {
    enum Action: Equatable { case modifiersDown, modifiersUp, soloTrigger }

    private enum Phase { case idle, pressed, chord }
    private var phase = Phase.idle
    var held: Bool { phase != .idle }
    var active: Bool { phase == .chord }

    mutating func triggerChanged(isDown: Bool) -> [Action] {
        if isDown {
            guard !held else { return [] }
            phase = .pressed
            return []
        }

        guard held else { return [] }
        let action: Action = active ? .modifiersUp : .soloTrigger
        phase = .idle
        return [action]
    }

    mutating func primaryInputBegan() -> [Action] {
        guard phase == .pressed else { return [] }
        phase = .chord
        return [.modifiersDown]
    }

    mutating func cancel() -> [Action] {
        let actions: [Action] = active ? [.modifiersUp] : []
        phase = .idle
        return actions
    }
}

final class SuperKeyEngine: FeatureEngine {
    private struct Modifier { let keyCode: CGKeyCode; let flag: CGEventFlags }
    private let modifiers: [Modifier] = [
        Modifier(keyCode: 59, flag: .maskControl),
        Modifier(keyCode: 58, flag: .maskAlternate),
        Modifier(keyCode: 56, flag: .maskShift),
        Modifier(keyCode: 55, flag: .maskCommand),
    ]
    private let hyper: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
    private let capsLockRemapper: CapsLockRemapper
    private let eventSource = CGEventSource(stateID: .privateState)
    private let physicalFlags: () -> CGEventFlags
    private let postEvent: ((CGEvent) -> Void)?
    private let setCapsLock: (Bool) -> Bool
    private lazy var tap: EventTap = {
        let tap = EventTap(events: [.flagsChanged, .keyDown, .keyUp,
                                   .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                   .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                                   .otherMouseDown, .otherMouseUp, .otherMouseDragged,
                                   .mouseMoved, .scrollWheel], owner: self, name: "superkey") { owner, type, event in
            owner.handle(type: type, event: event)
        }
        // A tap macOS disabled may have missed the trigger's key-up; never
        // leave the synthetic modifiers held down.
        tap.didRecover = { [weak self] in self?.cancelPendingChord() }
        return tap
    }()
    private var state = SuperKeyState()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var terminationObserver: NSObjectProtocol?
    private(set) var trigger: SuperKeyTrigger = .capsLock
    private(set) var isRunning = false
    var diagnostic: String? {
        if case .failed(let message) = readiness { return message }
        return nil
    }
    private(set) var readiness: SuperKeyReadiness = .off
    var usageHandler: ((String) -> Void)?
    var readinessHandler: (() -> Void)?

    init(capsLockRemapper: CapsLockRemapper = CapsLockRemapper(),
         physicalFlags: @escaping () -> CGEventFlags = { CGEventSource.flagsState(.hidSystemState) },
         setCapsLock: @escaping (Bool) -> Bool = CapsLockRemapper.setCapsLockEnabled,
         postEvent: ((CGEvent) -> Void)? = nil) {
        self.capsLockRemapper = capsLockRemapper
        self.physicalFlags = physicalFlags
        self.setCapsLock = setCapsLock
        self.postEvent = postEvent
    }

    #if SELFTEST
    func startForTesting(tapStarted: Bool = true) { startListening { tapStarted } }
    func wakeForTesting() { recoverAfterWake() }
    func recoverTapForTesting() { tap.didRecover?() }

    func processForTesting(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        tap.receive(type: event.type, event: event)
    }
    #endif

    func configure(trigger: SuperKeyTrigger) {
        guard self.trigger != trigger else { return }
        stop()
        self.trigger = trigger
    }

    /// A crash cannot restore Caps Lock, so the F18 mapping outlives it until
    /// logout. When SuperKey will not install the mapping itself this launch,
    /// remove any copy a previous run left behind.
    func removeLeftoverCapsLockMapping() {
        guard !isRunning else { return }
        capsLockRemapper.removeArfanMenu3Mapping()
    }

    func reset() {
        stop()
        capsLockRemapper.removeArfanMenu3Mapping()
    }

    func start() {
        guard !isRunning else { return }
        startListening { tap.start() && tap.isEnabled }
        guard isRunning else { return }
        let sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.cancelPendingChord() }
        let wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.recoverAfterWake() }
        workspaceObservers = [sleepObserver, wakeObserver]
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.stop() }
    }

    private func startListening(_ startTap: () -> Bool) {
        guard !isRunning else { return }
        setReadiness(.preparing)
        state = SuperKeyState()
        guard startTap() else {
            fail("Accessibility permission is required.")
            return
        }
        prepareTrigger()
    }

    /// The tap is live and install() checks the F18 mapping by reading it
    /// back. A solo press here would toggle Caps Lock or invoke Fn.
    private func prepareTrigger() {
        if trigger == .capsLock, !capsLockRemapper.install() {
            fail(capsLockRemapper.diagnostic ?? "Caps Lock could not be prepared for SuperKey.")
            return
        }
        isRunning = true
        setReadiness(.ready)
    }

    func stop() {
        cancelPendingChord()
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers = []
        if let terminationObserver { NotificationCenter.default.removeObserver(terminationObserver) }
        terminationObserver = nil
        capsLockRemapper.restore()
        tap.stop()
        isRunning = false
        setReadiness(.off)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if event.getIntegerValueField(.eventSourceUserData) == ShortcutSender.eventMarker { return Unmanaged.passUnretained(event) }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if let triggerIsDown = triggerState(type: type, keyCode: keyCode, event: event) {
            // Recovery can miss a release followed by an autorepeat. Wait for
            // a fresh physical press instead of starting a phantom chord.
            if triggerIsDown && !state.held && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return nil }
            perform(state.triggerChanged(isDown: triggerIsDown))
            return nil
        }
        let beginsInput = type == .keyDown || type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown || type == .scrollWheel
        if beginsInput {
            let actions = state.primaryInputBegan()
            perform(actions)
            if actions.contains(.modifiersDown) {
                // Off the tap callback: showing the notification builds a view
                // and animates a panel, and a slow callback gets the tap
                // disabled by macOS, letting the raw keys through to the app.
                let name = inputName(type: type, event: event)
                DispatchQueue.main.async { [weak self] in self?.usageHandler?(name) }
            }
        }
        if state.held && trigger == .fn { event.flags.remove(.maskSecondaryFn) }
        if state.active {
            event.flags.formUnion(hyper)
        }
        return Unmanaged.passUnretained(event)
    }

    private func perform(_ actions: [SuperKeyState.Action]) {
        for action in actions {
            switch action {
            case .modifiersDown: postModifiers(keyDown: true)
            case .modifiersUp: postModifiers(keyDown: false)
            case .soloTrigger: postSoloTrigger()
            }
        }
    }

    private func inputName(type: CGEventType, event: CGEvent) -> String {
        switch type {
        case .leftMouseDown: "Left Click"
        case .rightMouseDown: "Right Click"
        case .otherMouseDown: event.getIntegerValueField(.mouseEventButtonNumber) == 2 ? "Middle Click" : "Mouse Button \(event.getIntegerValueField(.mouseEventButtonNumber) + 1)"
        case .scrollWheel: "Scroll"
        default: KeyNames.name(for: CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)))
        }
    }

    private func postModifiers(keyDown: Bool) {
        // Read the hardware state at each transition. A modifier pressed or
        // released during the chord must retain its current physical state.
        let base = baseFlags
        var flags: CGEventFlags = keyDown ? base : base.union(hyper)
        let sequence = keyDown ? modifiers : Array(modifiers.reversed())
        for modifier in sequence {
            if keyDown {
                if base.contains(modifier.flag) { continue }
                flags.insert(modifier.flag)
            } else {
                if base.contains(modifier.flag) { continue }
                flags.remove(modifier.flag)
            }
            postKey(modifier.keyCode, keyDown: keyDown, flags: flags)
        }
    }

    private func postSoloTrigger() {
        switch trigger {
        case .capsLock:
            let enabled = !physicalFlags().contains(.maskAlphaShift)
            guard setCapsLock(enabled) else {
                setReadiness(.failed("macOS could not toggle Caps Lock. Try Reset SuperKey."))
                return
            }
            if isRunning { setReadiness(.ready) }
            var flags = baseFlags
            if enabled { flags.insert(.maskAlphaShift) } else { flags.remove(.maskAlphaShift) }
            postKey(57, keyDown: true, flags: flags)
            postKey(57, keyDown: false, flags: flags)
        case .fn:
            postKey(63, keyDown: true, flags: baseFlags.union(.maskSecondaryFn))
            postKey(63, keyDown: false, flags: baseFlags)
        }
    }

    private func postKey(_ keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags = []) {
        guard let event = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: keyDown) else { return }
        event.flags = flags
        event.setIntegerValueField(.eventSourceUserData, value: ShortcutSender.eventMarker)
        if let postEvent { postEvent(event) } else { tap.post(event) }
    }

    private func cancelPendingChord() {
        perform(state.cancel())
    }

    private var baseFlags: CGEventFlags {
        var flags = physicalFlags()
        if trigger == .fn { flags.remove(.maskSecondaryFn) }
        return flags
    }

    private func triggerState(type: CGEventType, keyCode: Int64, event: CGEvent) -> Bool? {
        switch trigger {
        case .capsLock:
            guard keyCode == 79 else { return nil } // Caps Lock is remapped to F18 at the HID layer.
            if type == .keyDown { return true }
            if type == .keyUp { return false }
        case .fn:
            guard type == .flagsChanged, keyCode == 63 else { return nil }
            return event.flags.contains(.maskSecondaryFn)
        }
        return nil
    }

    private func recoverAfterWake() {
        guard isRunning else { return }
        cancelPendingChord()
        setReadiness(.preparing)
        prepareTrigger()
    }

    private func setReadiness(_ newValue: SuperKeyReadiness) {
        guard readiness != newValue else { return }
        readiness = newValue
        // May be reached from the tap callback; keep that path quick.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.readiness == newValue else { return }
            self.readinessHandler?()
        }
    }

    private func fail(_ message: String) {
        stop()
        setReadiness(.failed(message))
    }
}
