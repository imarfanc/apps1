import ApplicationServices
import Foundation

struct GestureRecognizer {
    private(set) var fingerCount = 0
    private var startPoint = MTPoint(x: 0, y: 0)
    private var startSpread: Float = 0
    private var startTime: Double = 0
    private var lastPoint = MTPoint(x: 0, y: 0)
    private var lastTime: Double = 0
    private var missingSince: Double?
    /// Also set, without firing, once a five-finger contact has moved as a swipe.
    private var fired = false
    /// Five contacts were down since the hand last came off. Contacts merge
    /// and lift during a pinch, so the three or four left behind must not
    /// count as a swipe; cleared below three contacts or on recovery.
    private var sawFiveFingers = false
    private(set) var lastFireTime: Double = -Double.infinity
    private(set) var recoveryReason: String?
    private var previousFrameTimestamp: Double?
    private var previousFrameUptime: TimeInterval?
    private var streamGeneration: Int?
    private var edge = EdgeSwipeRecognizer()

    mutating func process(_ frame: TouchFrame) -> (Int, GestureDirection)? {
        // A missing lift frame must not preserve `fired` forever. The native
        // timestamp can also restart after reconnecting: its old cooldown is
        // meaningless on the new clock.
        recoveryReason = nil
        if let streamGeneration, streamGeneration != frame.streamGeneration {
            recoveryReason = "contact stream changed"
        } else if previousFrameTimestamp.map({ frame.timestamp < $0 }) == true {
            recoveryReason = "native timestamp moved backwards"
        } else if previousFrameUptime.map({ frame.uptime - $0 > 0.8 }) == true {
            recoveryReason = "contact frames paused longer than the swipe window"
        }
        if recoveryReason != nil {
            reset()
            sawFiveFingers = false
            lastFireTime = -Double.infinity
            edge = EdgeSwipeRecognizer()
        }
        streamGeneration = frame.streamGeneration
        previousFrameTimestamp = frame.timestamp
        previousFrameUptime = frame.uptime
        let count = frame.points.count
        // Sees every frame, to know when the hand landed, but fires only on
        // two contacts, which reach the end below untouched by the rest.
        let edgeSwipe = edge.process(frame)
        if count < 3 { sawFiveFingers = false }
        if count == 5 { sawFiveFingers = true; return processPinch(frame) }
        if (count == 3 || count == 4) && !sawFiveFingers {
            let average = Self.centroid(frame.points)
            if fingerCount != count {
                reset(); fingerCount = count; startPoint = average; lastPoint = average
                startTime = frame.timestamp; lastTime = frame.timestamp
                return nil
            }
            missingSince = nil
            let dx = average.x - startPoint.x
            let dy = average.y - startPoint.y
            let duration = max(frame.timestamp - startTime, 0.001)
            let dominant = abs(dx) > abs(dy) ? dx : dy
            let previousDominant = abs(dx) > abs(dy) ? lastPoint.x : lastPoint.y
            let currentDominant = abs(dx) > abs(dy) ? average.x : average.y
            let velocity = Double(currentDominant - previousDominant) / max(frame.timestamp - lastTime, 0.001)
            lastPoint = average; lastTime = frame.timestamp
            guard !fired, frame.timestamp - lastFireTime > 0.45,
                  abs(dominant) >= 0.12, duration <= 0.8, abs(velocity) >= 0.08 else { return nil }
            fired = true; lastFireTime = frame.timestamp
            let direction: GestureDirection = abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .up : .down)
            return (count, direction)
        }
        if fingerCount > 0 {
            if count == 0 { reset() }
            else if missingSince == nil { missingSince = frame.timestamp }
            else if frame.timestamp - (missingSince ?? frame.timestamp) > 0.08 { reset() }
        }
        return edgeSwipe.map { (2, $0) }
    }

    /// A pinch or spread is the five contacts' mean distance to their centroid
    /// changing; a swipe is the centroid itself moving. Whichever moves more
    /// decides, and a contact that moved as a swipe first is spent.
    private mutating func processPinch(_ frame: TouchFrame) -> (Int, GestureDirection)? {
        let centroid = Self.centroid(frame.points)
        let spread = frame.points.reduce(Float(0)) { $0 + hypot($1.x - centroid.x, $1.y - centroid.y) } / Float(frame.points.count)
        if fingerCount != frame.points.count {
            reset(); fingerCount = frame.points.count; startPoint = centroid; startSpread = spread; startTime = frame.timestamp
            return nil
        }
        missingSince = nil
        guard !fired else { return nil }
        let travel = hypot(centroid.x - startPoint.x, centroid.y - startPoint.y)
        let change = spread - startSpread
        if travel >= 0.08 && travel > abs(change) { fired = true; return nil }
        guard frame.timestamp - lastFireTime > 0.45, frame.timestamp - startTime <= 1,
              abs(change) >= 0.05, abs(change) >= startSpread * 0.25, travel < abs(change) else { return nil }
        fired = true; lastFireTime = frame.timestamp
        return (fingerCount, change < 0 ? .pinch : .spread)
    }

    static func centroid(_ points: [MTPoint]) -> MTPoint {
        MTPoint(x: points.reduce(Float(0)) { $0 + $1.x } / Float(points.count),
                y: points.reduce(Float(0)) { $0 + $1.y } / Float(points.count))
    }

    mutating func reset() {
        fingerCount = 0; startPoint = MTPoint(x: 0, y: 0); startSpread = 0; startTime = 0; lastPoint = MTPoint(x: 0, y: 0); lastTime = 0
        missingSince = nil; fired = false
    }
}

/// A two-finger swipe that starts at an edge of the trackpad and moves away
/// from it. Two fingers are also how macOS scrolls, so where a swipe ends
/// counts for nothing: the fingers must have landed at the edge, within a
/// moment of the hand touching down, with no third contact since.
struct EdgeSwipeRecognizer {
    /// How far in from an edge the two fingers' centroid may land.
    static let edgeZone: Float = 0.1
    /// From the first contact to the second, for a hand that lands at once
    /// rather than one finger that wanders to an edge and is joined there.
    static let landingWindow: Double = 0.25

    private var previousCount = 0
    private var landedAt: Double?
    private var sawMoreThanTwo = false
    /// Settled when two fingers first touch; nil until then or once the touch is spent.
    private var candidate: (edges: Set<GestureDirection>, start: MTPoint, startTime: Double, last: MTPoint, lastTime: Double)?
    private var missingSince: Double?
    /// One try per touch: set once two fingers have touched down, fired or not.
    private var spent = false

    /// The direction away from the edges a point sits at: `.left` for the right edge.
    static func edges(at point: MTPoint) -> Set<GestureDirection> {
        var edges: Set<GestureDirection> = []
        if point.x >= 1 - edgeZone { edges.insert(.left) }
        if point.x <= edgeZone { edges.insert(.right) }
        if point.y >= 1 - edgeZone { edges.insert(.down) }
        if point.y <= edgeZone { edges.insert(.up) }
        return edges
    }

    mutating func process(_ frame: TouchFrame) -> GestureDirection? {
        let count = frame.points.count
        defer { previousCount = count }
        if count == 0 { self = EdgeSwipeRecognizer(); return nil }
        if previousCount == 0 { landedAt = frame.timestamp; sawMoreThanTwo = false; spent = false; candidate = nil }
        if count > 2 { sawMoreThanTwo = true; candidate = nil; spent = true; return nil }
        guard count == 2 else {
            // A finger missing for a frame or two does not end the swipe.
            if candidate != nil {
                if missingSince == nil { missingSince = frame.timestamp }
                else if frame.timestamp - (missingSince ?? frame.timestamp) > 0.08 { candidate = nil }
            }
            return nil
        }
        missingSince = nil
        let centroid = GestureRecognizer.centroid(frame.points)
        guard var candidate else {
            guard !spent, !sawMoreThanTwo else { return nil }
            spent = true
            let edges = Self.edges(at: centroid)
            if !edges.isEmpty, let landedAt, frame.timestamp - landedAt <= Self.landingWindow {
                self.candidate = (edges, centroid, frame.timestamp, centroid, frame.timestamp)
            }
            return nil
        }
        let dx = centroid.x - candidate.start.x
        let dy = centroid.y - candidate.start.y
        let horizontal = abs(dx) > abs(dy)
        let direction: GestureDirection = horizontal ? (dx > 0 ? .right : .left) : (dy > 0 ? .up : .down)
        let travel = horizontal ? abs(dx) : abs(dy)
        let step = horizontal ? centroid.x - candidate.last.x : centroid.y - candidate.last.y
        let velocity = Double(abs(step)) / max(frame.timestamp - candidate.lastTime, 0.001)
        candidate.last = centroid; candidate.lastTime = frame.timestamp
        self.candidate = candidate
        guard candidate.edges.contains(direction), travel >= 0.12,
              frame.timestamp - candidate.startTime <= 0.8, velocity >= 0.08 else { return nil }
        self.candidate = nil
        return direction
    }
}

final class GestureEngine: FeatureEngine {
    /// How long after asking for Accessibility a gesture may ask again, so a
    /// user swiping while the dialog is up, or after dismissing it, is not
    /// asked on every swipe.
    static let accessibilityPromptInterval: TimeInterval = 300

    private var observer: UUID?
    /// Fingers land one after another, so a browser sees the first two as a
    /// two-finger scroll and starts its swipe-back. From the moment a third
    /// contact touches until the hand lifts, scrolling is emptied of movement
    /// (phases kept, so the browser's own gesture ends cleanly and stays put).
    private var liveObserver: UUID?
    private let handLock = NSLock()
    private var multiFingerHand = false
    private lazy var scrollTap = EventTap(events: [.scrollWheel], owner: self, name: "gestures") { owner, _, event in
        owner.handLock.withLock { owner.multiFingerHand } ? Self.emptied(event) : Unmanaged.passUnretained(event)
    }
    private var recognizer = GestureRecognizer()
    private var lastAccessibilityPrompt: TimeInterval?
    var definitions: () -> [GestureDefinition]
    var feedbackHandler: ((GestureDefinition) -> Void)?
    var runActionHandler: ((AssignedAction) -> Void)?
    /// A gesture that sends a chord was made without Accessibility, which
    /// macOS needs before it delivers a posted key press. Rate-limited.
    var accessibilityRequiredHandler: (() -> Void)?
    /// Replaced in the self-test, which must not depend on this Mac's permission.
    var accessibilityTrusted: () -> Bool = { AXIsProcessTrusted() }
    private(set) var isRunning = false
    var diagnostic: String? { TrackpadInput.shared.diagnostic }

    init(definitions: @escaping () -> [GestureDefinition]) { self.definitions = definitions }

    #if SELFTEST
    func processForTesting(_ frame: TouchFrame) { handle(frame) }
    #endif

    func start() {
        guard !isRunning else { return }; isRunning = true
        observer = TrackpadInput.shared.addObserver { [weak self] frame in self?.handle(frame) }
        liveObserver = TrackpadInput.shared.addLiveObserver { [weak self] frame in self?.track(frame) }
        scrollTap.start()
    }
    func stop() {
        TrackpadInput.shared.removeObserver(observer); observer = nil
        TrackpadInput.shared.removeLiveObserver(liveObserver); liveObserver = nil
        scrollTap.stop(); handLock.withLock { multiFingerHand = false }
        recognizer = GestureRecognizer(); isRunning = false
    }

    /// Runs on MultitouchSupport's thread, so the flag is set before the
    /// matching scroll event reaches the tap.
    private func track(_ frame: TouchFrame) {
        let count = frame.points.count
        handLock.withLock {
            if count >= 3 { multiFingerHand = true } else if count == 0 { multiFingerHand = false }
        }
    }

    private static func emptied(_ event: CGEvent) -> Unmanaged<CGEvent> {
        for field: CGEventField in [.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                                    .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] {
            event.setIntegerValueField(field, value: 0)
        }
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
        return Unmanaged.passUnretained(event)
    }

    private func handle(_ frame: TouchFrame) {
        let result = recognizer.process(frame)
        if let reason = recognizer.recoveryReason {
            DebugLog.shared.log("gestures", "reset recognition: \(reason)")
        }
        guard let result,
              let mapping = definitions().first(where: { $0.fingerCount == result.0 && $0.direction == result.1 && $0.enabled }),
              let action = mapping.action else { return }
        if case .keyboard = action, !accessibilityTrusted() { requestAccessibility(at: frame.uptime, for: mapping); return }
        runActionHandler?(action)
        feedbackHandler?(mapping)
    }

    private func requestAccessibility(at now: TimeInterval, for mapping: GestureDefinition) {
        if let lastAccessibilityPrompt, now - lastAccessibilityPrompt >= 0, now - lastAccessibilityPrompt < Self.accessibilityPromptInterval {
            DebugLog.shared.log("gestures", "\(mapping.title) needs Accessibility; asked recently")
            return
        }
        lastAccessibilityPrompt = now
        DebugLog.shared.log("gestures", "\(mapping.title) needs Accessibility; asking for it")
        accessibilityRequiredHandler?()
    }
}
