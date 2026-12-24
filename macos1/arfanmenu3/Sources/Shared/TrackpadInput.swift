import AppKit
import Darwin
import Foundation

struct MTPoint { var x: Float; var y: Float }
struct MTVector { var position: MTPoint; var velocity: MTPoint }
struct MTTouch {
    var frame: Int32; var timestamp: Double; var identifier: Int32; var state: Int32
    var fingerID: Int32; var handID: Int32; var normalized: MTVector
    var size: Float; var zero1: Int32; var angle: Float; var majorAxis: Float; var minorAxis: Float
    var absolute: MTVector; var zero2: Int32; var zero3: Int32; var density: Float
}

struct TouchFrame {
    let timestamp: Double
    let points: [MTPoint]
    /// Each contact's `MTTouch.state`, in the order of `points`; empty when
    /// the frame did not come from the device, as in the self-test.
    let states: [Int32]
    /// When the frame reached this process, on the same clock the event tap
    /// uses. MultitouchSupport's own `timestamp` runs on a different one, so
    /// only this may be compared with the moment a click arrives.
    let uptime: TimeInterval
    /// Changes whenever the native contact stream is re-registered.
    let streamGeneration: Int

    init(timestamp: Double, points: [MTPoint], states: [Int32] = [], uptime: TimeInterval = ProcessInfo.processInfo.systemUptime,
         streamGeneration: Int = 0) {
        self.timestamp = timestamp
        self.points = points
        self.states = states
        self.uptime = uptime
        self.streamGeneration = streamGeneration
    }

    /// MultitouchSupport also lists a finger that is still approaching (start
    /// and hover in range, 1 and 2) or has just lifted (linger and out of
    /// range, 6 and 7). Those are not pressing anything. Any other state,
    /// including one this list does not know, counts as touching.
    static let notTouchingStates: Set<Int32> = [1, 2, 6, 7]

    /// The contacts actually on the glass. Every contact when the frame carries no states.
    var touchingPoints: [MTPoint] {
        guard states.count == points.count else { return points }
        return zip(points, states).compactMap { Self.notTouchingStates.contains($0.1) ? nil : $0.0 }
    }
}

private typealias MTContactCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>
private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void
private typealias UnregisterFn = @convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void
private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

private let touchCallback: MTContactCallback = { _, touches, count, timestamp, _ in
    guard count >= 0 else { return 0 }
    let contacts = touches?.assumingMemoryBound(to: MTTouch.self)
    let points = contacts.map { contacts in
        (0..<Int(count)).map { contacts[$0].normalized.position }
    } ?? []
    let states = contacts.map { contacts in
        (0..<Int(count)).map { contacts[$0].state }
    } ?? []
    TrackpadInput.shared.receive(TouchFrame(timestamp: timestamp, points: points, states: states))
    return 0
}

final class TrackpadInput {
    static let shared = TrackpadInput()
    typealias Observer = (TouchFrame) -> Void
    private var liveObservers: [UUID: Observer] = [:]
    private var wakeObserver: NSObjectProtocol?
    private var handle: UnsafeMutableRawPointer?
    private var devices: [UnsafeMutableRawPointer] = []
    /// Written on the main thread, read from MultitouchSupport's own thread.
    private var observers: [UUID: Observer] = [:]
    private let lock = NSLock()
    private var unregister: UnregisterFn?
    private var stopDevice: StopFn?
    private(set) var diagnostic: String?
    /// Stream health, for the Debug Page and for the stale-stream restart.
    private var frameCount = 0
    /// Mirrors `devices.count` for readers on other threads.
    private var deviceCount = 0
    private var lastFrameUptime: TimeInterval = 0
    private var lastRestart: TimeInterval = 0
    private var restartCount = 0
    private var streamGeneration = 0

    struct Health {
        var deviceCount: Int
        var frameCount: Int
        var secondsSinceLastFrame: TimeInterval?
        var restartCount: Int
        var diagnostic: String?
    }

    var health: Health {
        lock.withLock {
            Health(deviceCount: deviceCount, frameCount: frameCount,
                   secondsSinceLastFrame: lastFrameUptime == 0 ? nil : ProcessInfo.processInfo.systemUptime - lastFrameUptime,
                   restartCount: restartCount, diagnostic: diagnostic)
        }
    }

    /// Called when a click arrives with no recent contact frame. The most
    /// likely cause is that MultitouchSupport quietly stopped streaming — a
    /// reconnected Magic Trackpad, or a device the framework dropped — so the
    /// devices are re-registered. Throttled, because a mouse user's every
    /// click looks exactly like this.
    func restartIfStale() {
        let now = ProcessInfo.processInfo.systemUptime
        let shouldRestart = lock.withLock { () -> Bool in
            guard handle != nil, now - lastRestart > 30, now - lastFrameUptime > 10 else { return false }
            lastRestart = now
            restartCount += 1
            return true
        }
        guard shouldRestart else { return }
        DebugLog.shared.log("trackpad", "no contact frame for over 10s at a click; re-registering devices")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.restartDevices()
        }
    }

    func addObserver(_ observer: @escaping Observer) -> UUID {
        let id = UUID()
        lock.withLock { observers[id] = observer }
        startIfNeeded()
        return id
    }

    /// A frame delivered on MultitouchSupport's own thread, the instant it
    /// arrives. MiddleClick needs this: a click reaches its event tap within a
    /// millisecond or two of the touch, so contact state that hops through the
    /// main queue first is routinely read one frame stale — which is exactly
    /// the press being missed. The observer must be quick and thread-safe.
    func addLiveObserver(_ observer: @escaping Observer) -> UUID {
        let id = UUID()
        lock.withLock { liveObservers[id] = observer }
        startIfNeeded()
        return id
    }

    /// Starts on the first observer, and retries on a later one if an earlier
    /// start could not load MultitouchSupport.
    private func startIfNeeded() {
        guard handle == nil else { return }
        start()
    }

    func removeLiveObserver(_ id: UUID?) {
        guard let id else { return }
        let count = lock.withLock { liveObservers[id] = nil; return observers.count + liveObservers.count }
        if count == 0 { stop() }
    }

    func removeObserver(_ id: UUID?) {
        guard let id else { return }
        let count = lock.withLock { observers[id] = nil; return observers.count + liveObservers.count }
        if count == 0 { stop() }
    }

    fileprivate func receive(_ frame: TouchFrame) {
        let (ids, live, generation) = lock.withLock { () -> ([UUID], [Observer], Int) in
            frameCount += 1
            lastFrameUptime = frame.uptime
            return (Array(observers.keys), Array(liveObservers.values), streamGeneration)
        }
        let frame = TouchFrame(timestamp: frame.timestamp, points: frame.points, states: frame.states, uptime: frame.uptime,
                               streamGeneration: generation)
        live.forEach { $0(frame) }
        guard !ids.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let callbacks = self.lock.withLock {
                generation == self.streamGeneration ? ids.compactMap { self.observers[$0] } : []
            }
            callbacks.forEach { $0(frame) }
        }
    }

    private func start() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_NOW) else { diagnostic = "MultitouchSupport is unavailable."; return }
        self.handle = handle
        lock.withLock { streamGeneration += 1 }
        guard let listSymbol = dlsym(handle, "MTDeviceCreateList"),
              let registerSymbol = dlsym(handle, "MTRegisterContactFrameCallback"),
              let startSymbol = dlsym(handle, "MTDeviceStart") else {
            diagnostic = "Required MultitouchSupport functions are unavailable."; dlclose(handle); self.handle = nil; return
        }
        if let value = dlsym(handle, "MTUnregisterContactFrameCallback") { unregister = unsafeBitCast(value, to: UnregisterFn.self) }
        if let value = dlsym(handle, "MTDeviceStop") { stopDevice = unsafeBitCast(value, to: StopFn.self) }
        registerDevices(createList: unsafeBitCast(listSymbol, to: CreateListFn.self),
                        register: unsafeBitCast(registerSymbol, to: RegisterFn.self),
                        startDevice: unsafeBitCast(startSymbol, to: StartFn.self))
        DebugLog.shared.log("trackpad", "listening to \(devices.count) multitouch device(s)")
        observeWake()
        retryMissingDeviceOnce()
    }

    /// A Bluetooth trackpad can appear just after login or wake. Try once
    /// without waiting for the user's first click to detect an empty stream.
    private func retryMissingDeviceOnce() {
        guard devices.isEmpty else { return }
        let generation = streamGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.streamGeneration == generation, self.devices.isEmpty else { return }
            self.restartDevices()
        }
    }

    /// Re-registers the contact callback on the current device list without
    /// touching observers or unloading the framework.
    private func restartDevices() {
        guard handle != nil else { return }
        devices.forEach { device in unregister?(device, touchCallback); stopDevice?(device) }
        devices.removeAll()
        lock.withLock { streamGeneration += 1 }
        guard let handle,
              let listSymbol = dlsym(handle, "MTDeviceCreateList"),
              let registerSymbol = dlsym(handle, "MTRegisterContactFrameCallback"),
              let startSymbol = dlsym(handle, "MTDeviceStart") else { return }
        registerDevices(createList: unsafeBitCast(listSymbol, to: CreateListFn.self),
                        register: unsafeBitCast(registerSymbol, to: RegisterFn.self),
                        startDevice: unsafeBitCast(startSymbol, to: StartFn.self))
        DebugLog.shared.log("trackpad", "re-registered \(devices.count) multitouch device(s)")
    }

    /// The device list is deliberately never released: the raw device pointers
    /// kept in `devices` are only guaranteed alive while it is. One small list
    /// per start or wake is the price of never touching a freed device.
    private func registerDevices(createList: CreateListFn, register: RegisterFn, startDevice: StartFn) {
        let list = createList().takeUnretainedValue()
        for index in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            register(device, touchCallback); startDevice(device, 0); devices.append(device)
        }
        let found = devices.count
        lock.withLock { deviceCount = found; diagnostic = found == 0 ? "No trackpad was found." : nil }
    }

    /// Trackpads stop streaming across sleep, and a Magic Trackpad may only
    /// appear afterwards. Without this the feature silently goes dead until
    /// the app is relaunched.
    private func observeWake() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.handle != nil else { return }
            DebugLog.shared.log("trackpad", "system woke; restarting the contact stream")
            self.restartDevices()
            self.retryMissingDeviceOnce()
        }
    }

    private func stop() {
        if let wakeObserver, lock.withLock({ observers.isEmpty && liveObservers.isEmpty }) {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        devices.forEach { device in unregister?(device, touchCallback); stopDevice?(device) }
        devices.removeAll()
        lock.withLock { streamGeneration += 1 }
        lock.withLock { deviceCount = 0 }
        if let handle { dlclose(handle); self.handle = nil }
        DebugLog.shared.log("trackpad", "stopped listening")
    }
}
