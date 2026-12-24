import AppKit
import ApplicationServices

/// Turns a three-finger press on the trackpad into a middle click.
///
/// Two inputs meet here: the raw touch frames say how many fingers are on the
/// pad, and the event tap sees the physical click those fingers make. The
/// frames are read on MultitouchSupport's own thread rather than by way of the
/// main queue, because the click arrives a millisecond or two behind the touch
/// and a queue hop is long enough to read the contact count one frame stale.
final class MiddleClickEngine: FeatureEngine {
    var usageHandler: (() -> Void)?
    private var touchObserver: UUID?
    private lazy var tap: EventTap = {
        let tap = EventTap(events: [.leftMouseDown, .leftMouseUp, .leftMouseDragged], owner: self, name: "middleclick") { owner, type, event in
            owner.convert(event, type: type)
        }
        tap.didRecover = { [weak self] in
            // The release of a converted press may have been lost while the
            // tap was down; nothing may stay half-converted or swallowed.
            DebugLog.shared.log("middleclick", "event tap recovered; clearing click state")
            self?.converting = false
            self?.swallowing = false
            self?.resetContacts()
        }
        return tap
    }()

    /// Contact state, written on the multitouch thread and read inside the tap
    /// callback, so every access goes through `contactLock`.
    private let contactLock = NSLock()
    private var fingerCount = 0
    private var frameUptime: TimeInterval = 0
    private var streamGeneration: Int?
    private var leadingPair: MiddleClickSupport.RestingPair?
    /// When the current three-finger rest began. It survives a contact count
    /// that strays for up to `MiddleClickSupport.contactGlitch`.
    private var threeFingersSince: TimeInterval?
    private var lastThreeFingers: TimeInterval?
    /// Two samples of the three contacts' centroid, 0.1 s apart at least, so
    /// the newest frame can be compared with one 0.1 to 0.2 s old.
    private var motionSamples: (older: (MTPoint, TimeInterval), newer: (MTPoint, TimeInterval))?
    private var recentTravel: Float = 0

    private var converting = false
    private var convertingSince: TimeInterval = 0
    private var swallowing = false
    private var lastTransformEnd: TimeInterval?
    /// macOS's own three-finger drag, re-read at most every two seconds: it
    /// owns three-finger contact, so the feature has to stand down while it is
    /// on rather than fire on gestures.
    private var dragGesture: (enabled: Bool, readAt: TimeInterval) = (false, -10)
    private(set) var isRunning = false
    /// For the Debug Page: is the tap still live, and how often has macOS
    /// pulled it out from under the feature this session?
    var tapIsEnabled: Bool { tap.isEnabled }
    var tapDisableCount: Int { tap.disableCount }
    var systemThreeFingerDrag: Bool { threeFingerDragEnabled(now: ProcessInfo.processInfo.systemUptime) }
    private var eventTapDiagnostic: String?
    var diagnostic: String? {
        if let eventTapDiagnostic { return eventTapDiagnostic }
        if let trackpad = TrackpadInput.shared.diagnostic { return trackpad }
        if isRunning, threeFingerDragEnabled(now: ProcessInfo.processInfo.systemUptime) {
            return "macOS three-finger drag is on (Accessibility ▸ Pointer Control ▸ Trackpad Options). It owns three-finger presses, so MiddleClick stays inactive."
        }
        return nil
    }

    #if SELFTEST
    func processForTesting(_ frame: TouchFrame) { handle(frame) }
    func processForTesting(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        tap.receive(type: event.type, event: event)
    }
    #endif

    func start() {
        guard !isRunning else { return }
        touchObserver = TrackpadInput.shared.addLiveObserver { [weak self] frame in self?.handle(frame) }
        guard tap.start() else {
            TrackpadInput.shared.removeLiveObserver(touchObserver); touchObserver = nil
            eventTapDiagnostic = "Accessibility permission is required."
            return
        }
        eventTapDiagnostic = nil
        isRunning = true
        DebugLog.shared.log("middleclick", "started")
    }

    func stop() {
        TrackpadInput.shared.removeLiveObserver(touchObserver); touchObserver = nil
        tap.stop()
        isRunning = false; converting = false; swallowing = false; lastTransformEnd = nil
        resetContacts()
        DebugLog.shared.log("middleclick", "stopped")
    }

    private func resetContacts() {
        contactLock.withLock {
            fingerCount = 0; frameUptime = 0; streamGeneration = nil
            leadingPair = nil
            endRest()
        }
    }

    /// Called with `contactLock` held.
    private func endRest() {
        threeFingersSince = nil; lastThreeFingers = nil; motionSamples = nil; recentTravel = 0
    }

    /// Counts only contacts on the glass, and keys nothing to how the three
    /// sit: no line, order, or axis, so an uneven or turned hand reads the
    /// same as a neat one.
    private func handle(_ frame: TouchFrame) {
        let points = frame.touchingPoints
        let count = points.count
        let now = frame.uptime
        contactLock.withLock {
            let gap = now - frameUptime
            if frame.streamGeneration != streamGeneration || gap < 0 || gap > MiddleClickSupport.fingerFreshness {
                // A previous hand position cannot describe a new stream or
                // a press after an idle gap, even if both had three fingers.
                endRest()
                leadingPair = nil
                streamGeneration = frame.streamGeneration
            }
            if gap > MiddleClickSupport.contactGlitch { leadingPair = nil }
            if count == 2 {
                if fingerCount != 2 || leadingPair?.matches(points) != true {
                    leadingPair = .init(first: points[0], second: points[1], since: now)
                }
            } else if let pair = leadingPair {
                // Only carry a pair into a third contact if it was already
                // steady in the preceding frames and both pads stay put.
                if count != 3 || frameUptime - pair.since < MiddleClickSupport.minimumPairRest || !pair.matches(points) {
                    leadingPair = nil
                }
            }

            if count == 3 {
                let strayedTooLong = fingerCount != 3 && lastThreeFingers.map({ now - $0 > MiddleClickSupport.contactGlitch }) != false
                if threeFingersSince == nil || strayedTooLong {
                    endRest()
                    threeFingersSince = now
                }
                lastThreeFingers = now
                let centroid = MTPoint(x: (points[0].x + points[1].x + points[2].x) / 3, y: (points[0].y + points[1].y + points[2].y) / 3)
                var samples = motionSamples ?? ((centroid, now), (centroid, now))
                if now - samples.newer.1 >= 0.1 { samples = (samples.newer, (centroid, now)) }
                motionSamples = samples
                recentTravel = hypot(centroid.x - samples.older.0.x, centroid.y - samples.older.0.y)
            } else if count < 2 || lastThreeFingers.map({ now - $0 > MiddleClickSupport.contactGlitch }) != false {
                // The hand is lifting, or the stray count outlasted a flicker.
                endRest()
            }
            fingerCount = count
            frameUptime = now
        }
    }

    private func threeFingerDragEnabled(now: TimeInterval) -> Bool {
        if now - dragGesture.readAt > 2 {
            dragGesture = (MiddleClickSupport.systemThreeFingerDragEnabled(), now)
        }
        return dragGesture.enabled
    }

    private func convert(_ event: CGEvent, type: CGEventType) -> Unmanaged<CGEvent>? {
        if event.getIntegerValueField(.eventSourceUserData) == ShortcutSender.eventMarker { return Unmanaged.passUnretained(event) }
        switch type {
        case .leftMouseDown:
            let (now, count, age, settled, sinceThree, travel, confirmedRoll) = contactLock.withLock {
                // Read the clock after locking. An incoming frame could
                // otherwise be newer than the click snapshot.
                let now = ProcessInfo.processInfo.systemUptime
                let overlap = (lastThreeFingers ?? 0) - (threeFingersSince ?? 0)
                let roll = leadingPair != nil && overlap >= MiddleClickSupport.minimumOverlap
                return (now, fingerCount, now - frameUptime, threeFingersSince.map { now - $0 } ?? 0,
                        lastThreeFingers.map { now - $0 }, recentTravel, roll)
            }
            // A press whose release was lost must not swallow clicks forever.
            if converting, now - convertingSince > 10 { converting = false }
            guard !converting else { return Unmanaged.passUnretained(event) }
            let dragEnabled = threeFingerDragEnabled(now: now)
            let action = MiddleClickSupport.action(fingerCount: count, frameAge: age, settledFor: settled,
                                                   sinceThreeFingers: sinceThree, recentTravel: travel, confirmedRoll: confirmedRoll,
                                                   sinceLastTransformEnd: lastTransformEnd.map { now - $0 },
                                                   threeFingerDragEnabled: dragEnabled)
            DebugLog.shared.log("middleclick", "click: fingers=\(count) frameAge=\(debugSeconds(age)) settled=\(debugSeconds(settled))"
                                + " travel=\(String(format: "%.3f", travel))"
                                + (confirmedRoll && count == 3 ? " roll" : "")
                                + (dragEnabled ? " systemDrag=on" : "") + " → \(action)")
            // A click with no fresh contact frame usually means the trackpad
            // stopped streaming rather than that a mouse was used, and that is
            // exactly how this feature dies mid-session.
            if age > 10 { TrackpadInput.shared.restartIfStale() }
            switch action {
            case .passThrough:
                return Unmanaged.passUnretained(event)
            case .swallow:
                swallowing = true
                return nil
            case .transform:
                converting = true
                convertingSince = now
                DispatchQueue.main.async { [weak self] in self?.usageHandler?() }
                return Unmanaged.passUnretained(middle(event, .otherMouseDown))
            }
        case .leftMouseDragged:
            if converting { return Unmanaged.passUnretained(middle(event, .otherMouseDragged)) }
            return swallowing ? nil : Unmanaged.passUnretained(event)
        case .leftMouseUp:
            if swallowing { swallowing = false; return nil }
            guard converting else { return Unmanaged.passUnretained(event) }
            converting = false
            lastTransformEnd = ProcessInfo.processInfo.systemUptime
            return Unmanaged.passUnretained(middle(event, .otherMouseUp))
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// Reuse the physical event so flags, click count, timestamp, and source
    /// survive conversion and downstream taps see the same click sequence.
    private func middle(_ event: CGEvent, _ type: CGEventType) -> CGEvent {
        event.type = type
        event.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        return event
    }
}
