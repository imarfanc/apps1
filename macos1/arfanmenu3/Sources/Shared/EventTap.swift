import ApplicationServices
import Foundation

/// One `CGEvent` tap on the main run loop, with the bookkeeping every Engine
/// used to repeat: creating the port, attaching the run-loop source, enabling,
/// re-enabling after macOS disables the tap for a slow or busy callback, and
/// tearing it all down again.
///
/// An Engine keeps one of these and supplies a handler. The handler runs on the
/// main run loop inside the tap callback, so it must be quick: return the event
/// to pass it on, a replacement to substitute it, or nil to swallow it.
final class EventTap {
    typealias Handler = (_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>?

    /// Called after the tap was disabled by macOS and has been re-enabled, so
    /// an Engine holding modifier state can release it rather than leave a
    /// key stuck down.
    var didRecover: (() -> Void)?

    /// Names the tap in the Debug Log.
    private let name: String
    private var watchdog: Timer?
    private(set) var disableCount = 0
    private(set) var lastDisabled: TimeInterval?
    private let place: CGEventTapPlacement
    private let options: CGEventTapOptions
    private let mask: CGEventMask
    private let handler: Handler
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var currentProxy: CGEventTapProxy?

    /// `extraMask` asks for event types Swift's `CGEventType` has no case for.
    /// The handler can only tell those by their not being any named type.
    init(events: [CGEventType],
         extraMask: CGEventMask = 0,
         name: String = "tap",
         place: CGEventTapPlacement = .headInsertEventTap,
         options: CGEventTapOptions = .defaultTap,
         handler: @escaping Handler) {
        self.name = name
        self.place = place
        self.options = options
        self.mask = events.reduce(extraMask) { $0 | (1 << CGEventMask($1.rawValue)) }
        self.handler = handler
    }

    /// A nil handler result means “swallow”, even when the owner is weak.
    /// Optional chaining followed by `?? event` would undo that decision.
    convenience init<Owner: AnyObject>(events: [CGEventType], extraMask: CGEventMask = 0, owner: Owner,
                                      name: String = "tap",
                                      place: CGEventTapPlacement = .headInsertEventTap,
                                      options: CGEventTapOptions = .defaultTap,
                                      handler: @escaping (Owner, CGEventType, CGEvent) -> Unmanaged<CGEvent>?) {
        self.init(events: events, extraMask: extraMask, name: name, place: place, options: options) { [weak owner] type, event in
            guard let owner else { return Unmanaged.passUnretained(event) }
            return handler(owner, type, event)
        }
    }

    /// Inside a callback, insert events before its returned event, without
    /// sending them back through this tap or altering hardware input state.
    func post(_ event: CGEvent) {
        if let currentProxy { event.tapPostEvent(currentProxy) }
        else { event.post(tap: .cgSessionEventTap) }
    }

    deinit { stop() }

    var isRunning: Bool { port != nil }

    /// True while macOS considers the tap live; false before `start()`, after
    /// `stop()`, or when it was disabled and not yet recovered.
    var isEnabled: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// Creates the tap. Returns false when macOS refuses, which in practice means
    /// the Accessibility permission is missing.
    @discardableResult
    func start() -> Bool {
        if port != nil { return true }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: place, options: options,
                                           eventsOfInterest: mask, callback: eventTapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.port = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        DebugLog.shared.log(name, "tap created and enabled")
        startWatchdog()
        return true
    }

    /// macOS can leave a tap disabled without the callback ever hearing about
    /// it — the disable notification is delivered through the very port that
    /// just went quiet. A cheap poll catches that case, which is what a feature
    /// that "stopped working until relaunch" looks like from the inside.
    private func startWatchdog() {
        watchdog?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, let port = self.port else { return }
            guard !CGEvent.tapIsEnabled(tap: port) else { return }
            self.disableCount += 1
            self.lastDisabled = ProcessInfo.processInfo.systemUptime
            CGEvent.tapEnable(tap: port, enable: true)
            DebugLog.shared.log(self.name, "found disabled by macOS and re-enabled (watchdog, \(self.disableCount) so far)")
            self.didRecover?()
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    func stop() {
        watchdog?.invalidate()
        watchdog = nil
        if port != nil { DebugLog.shared.log(name, "tap stopped") }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        source = nil
        port = nil
    }

    func receive(type: CGEventType, event: CGEvent, proxy: CGEventTapProxy? = nil) -> Unmanaged<CGEvent>? {
        currentProxy = proxy
        defer { currentProxy = nil }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            disableCount += 1
            lastDisabled = ProcessInfo.processInfo.systemUptime
            let reason = type == .tapDisabledByTimeout ? "timeout" : "user input"
            DebugLog.shared.log(name, "disabled by macOS (\(reason)) and re-enabled (\(disableCount) so far)")
            // Worth a line on stderr: while the tap was down, every event it
            // would have handled went straight to the front app.
            FileHandle.standardError.write(Data("ArfanMenu3: an event tap was disabled by macOS (\(reason)) and re-enabled.\n".utf8))
            didRecover?()
            return Unmanaged.passUnretained(event)
        }
        return handler(type, event)
    }
}

private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    return Unmanaged<EventTap>.fromOpaque(userInfo).takeUnretainedValue().receive(type: type, event: event, proxy: proxy)
}
