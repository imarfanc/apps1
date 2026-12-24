#if SELFTEST
import AppKit

/// Exercise the actual tap handlers without installing taps, changing HID
/// mappings, posting input, or activating applications on the test machine.
enum InputSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) {
            if !value() { failures.append(message) }
        }
        let source = CGEventSource(stateID: .privateState)
        func event(_ type: CGEventType, key: CGKeyCode = 0, flags: CGEventFlags = [], repeatKey: Bool = false) -> CGEvent {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: type != .keyUp)!
            event.type = type
            event.flags = flags
            event.setIntegerValueField(.keyboardEventAutorepeat, value: repeatKey ? 1 : 0)
            return event
        }

        // This is the wrapper that previously replaced legitimate nil results
        // with the raw event. Also verify it does not retain a stopped engine.
        var owner: NSObject? = NSObject()
        let swallowingTap = EventTap(events: [.keyDown], owner: owner!) { _, _, _ in nil }
        let key = event(.keyDown, key: 40)
        expect(swallowingTap.receive(type: key.type, event: key) == nil, "a live tap owner's nil result swallows input")
        owner = nil
        expect(swallowingTap.receive(type: key.type, event: key)?.takeUnretainedValue() === key, "a released tap owner passes input through")

        var hardwareFlags: CGEventFlags = []
        var emitted: [CGEvent] = []
        var capsLockChanges: [Bool] = []
        var keyMappings: [[String: NSNumber]] = []
        var acceptMapping = true
        var allowToggle = true
        let superKeyMap = CapsLockRemapper(readMappings: { keyMappings }, writeMappings: { updated in
            if acceptMapping { keyMappings = updated }
            return true
        })
        let engine = SuperKeyEngine(capsLockRemapper: superKeyMap, physicalFlags: { hardwareFlags }, setCapsLock: { enabled in
            guard allowToggle else { return false }
            capsLockChanges.append(enabled)
            if enabled { hardwareFlags.insert(.maskAlphaShift) } else { hardwareFlags.remove(.maskAlphaShift) }
            return true
        }, postEvent: { emitted.append($0) })

        engine.startForTesting(tapStarted: false)
        expect(!engine.isRunning && engine.diagnostic != nil && keyMappings.isEmpty, "a refused tap leaves Caps Lock alone")
        engine.startForTesting()
        expect(engine.readiness == .ready && superKeyMap.isInstalled, "Caps Lock is ready before the first press")
        let unrelatedKey = event(.keyDown, key: 80)
        expect(engine.processForTesting(unrelatedKey)?.takeUnretainedValue() === unrelatedKey, "F19 still passes through with Caps Lock enabled")
        engine.configure(trigger: .capsLock)
        expect(engine.readiness == .ready, "choosing the current trigger keeps SuperKey ready")
        keyMappings.removeAll()
        engine.wakeForTesting()
        expect(engine.readiness == .ready && superKeyMap.isInstalled, "wake restores Caps Lock without a verification press")
        engine.recoverTapForTesting()
        expect(engine.readiness == .ready && emitted.isEmpty && capsLockChanges.isEmpty, "startup and recovery need no input and send no keys")

        expect(engine.processForTesting(event(.keyDown, key: 79)) == nil, "the real SuperKey tap swallows remapped Caps Lock")
        expect(engine.processForTesting(event(.keyDown, key: 79, repeatKey: true)) == nil && emitted.isEmpty, "trigger repeats do not leak or emit modifiers")
        let chord = event(.keyDown, key: 40)
        expect(engine.processForTesting(chord)?.takeUnretainedValue() === chord && chord.flags.intersection(.shortcutMask) == .shortcutMask, "SuperKey transforms the original primary key")
        expect(emitted.map { $0.getIntegerValueField(.keyboardEventKeycode) } == [59, 58, 56, 55], "modifier presses precede delivery of the primary key")
        expect(emitted.allSatisfy { $0.type == .flagsChanged && $0.getIntegerValueField(.eventSourceUserData) == ShortcutSender.eventMarker }, "generated modifier events cannot recurse through SuperKey")
        for type: CGEventType in [.keyUp, .leftMouseUp, .rightMouseUp, .otherMouseUp, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved, .scrollWheel] {
            let next = event(type)
            _ = engine.processForTesting(next)
            expect(next.flags.intersection(.shortcutMask) == .shortcutMask, "active SuperKey carries modifiers through \(type)")
        }
        expect(emitted.count == 4, "continuing a chord does not duplicate modifier presses")
        hardwareFlags = .maskShift
        _ = engine.processForTesting(event(.flagsChanged, key: 60, flags: .maskShift))
        expect(engine.processForTesting(event(.keyUp, key: 79)) == nil, "the trigger release is swallowed")
        expect(emitted.last?.flags == .maskShift, "release preserves Shift pressed during the chord")
        expect(capsLockChanges.isEmpty, "a chord never toggles Caps Lock")
        expect(!emitted.suffix(3).contains { $0.getIntegerValueField(.keyboardEventKeycode) == 56 }, "SuperKey does not release physically held Shift")
        let releasedCount = emitted.count
        engine.stop()
        engine.stop()
        expect(engine.readiness == .off && keyMappings.isEmpty && emitted.count == releasedCount, "repeated stop restores Caps Lock without extra modifiers")

        // A held modifier released during a chord must not be restored from a
        // stale snapshot. A synthetic shortcut must not start that chord.
        hardwareFlags = .maskCommand
        _ = engine.processForTesting(event(.keyDown, key: 79))
        let generated = event(.keyDown, key: 45, flags: .maskCommand)
        generated.setIntegerValueField(.eventSourceUserData, value: ShortcutSender.eventMarker)
        _ = engine.processForTesting(generated)
        expect(generated.flags == .maskCommand && emitted.count == releasedCount, "synthetic shortcuts retain their own modifiers")
        _ = engine.processForTesting(event(.keyDown, key: 40))
        hardwareFlags = []
        _ = engine.processForTesting(event(.flagsChanged, key: 55))
        _ = engine.processForTesting(event(.keyUp, key: 79))
        expect(emitted.last?.flags.isEmpty == true, "release does not resurrect Command released during the chord")

        // Resetting mid-chord releases once, never performs the solo action,
        // and ignores stale F18 autorepeats until the next physical press.
        _ = engine.processForTesting(event(.keyDown, key: 79))
        _ = engine.processForTesting(event(.keyDown, key: 40))
        engine.stop()
        let cancelledCount = emitted.count
        _ = engine.processForTesting(event(.keyDown, key: 79, repeatKey: true))
        _ = engine.processForTesting(event(.keyUp, key: 79))
        expect(emitted.count == cancelledCount && capsLockChanges.isEmpty, "cancellation cannot turn a missed release into a solo Caps Lock tap")
        let ordinary = event(.keyDown, key: 40)
        _ = engine.processForTesting(ordinary)
        expect(ordinary.flags.isEmpty, "ordinary input is unmodified after cancellation")

        hardwareFlags = .maskCommand
        engine.startForTesting()
        allowToggle = false
        _ = engine.processForTesting(event(.keyDown, key: 79))
        _ = engine.processForTesting(event(.keyUp, key: 79))
        engine.recoverTapForTesting()
        expect(engine.diagnostic != nil, "tap recovery preserves a failed Caps Lock toggle")
        allowToggle = true
        for _ in 0..<2 {
            _ = engine.processForTesting(event(.keyDown, key: 79))
            _ = engine.processForTesting(event(.keyUp, key: 79))
        }
        expect(capsLockChanges == [true, false], "solo Caps Lock updates the actual lock on and off")
        expect(engine.readiness == .ready && engine.diagnostic == nil, "a successful toggle clears the previous failure")
        expect(emitted.last?.flags == .maskCommand, "solo Caps Lock preserves physical modifiers")

        keyMappings.removeAll()
        acceptMapping = false
        engine.wakeForTesting()
        expect(!engine.isRunning && engine.diagnostic != nil, "wake reports a missing F18 mapping even when the write claimed success")
        engine.configure(trigger: .fn)
        engine.startForTesting()
        expect(engine.readiness == .ready && keyMappings.isEmpty, "Fn is immediately ready without a Caps Lock mapping")
        hardwareFlags = .maskSecondaryFn
        expect(engine.processForTesting(event(.flagsChanged, key: 63, flags: .maskSecondaryFn)) == nil, "Fn press is swallowed")
        let scroll = event(.scrollWheel, flags: .maskSecondaryFn)
        _ = engine.processForTesting(scroll)
        expect(scroll.flags == .shortcutMask, "Fn-scroll starts Hyper and removes the Fn flag")
        hardwareFlags = []
        expect(engine.processForTesting(event(.flagsChanged, key: 63)) == nil, "Fn release is swallowed")
        expect(emitted.last?.flags.isEmpty == true, "Fn chords release all synthetic modifiers")
        engine.stop()

        let shortcuts = ShortcutEngine()
        shortcuts.configure(shortcuts: [], panelHotkey: KeyShortcut(keyCode: 40, modifiers: .shortcutMask))
        expect(shortcuts.processForTesting(event(.keyDown, key: 40, flags: .shortcutMask)) == nil, "a handled Hyper shortcut is swallowed through its real tap")
        expect(shortcuts.processForTesting(event(.keyDown, key: 40, flags: .shortcutMask, repeatKey: true)) == nil, "a handled shortcut's repeats are swallowed")
        expect(shortcuts.processForTesting(event(.keyUp, key: 40)) == nil, "a handled shortcut's release is swallowed even after SuperKey is released")
        expect(shortcuts.processForTesting(event(.keyDown, key: 40)) != nil, "the same key works normally after the shortcut is released")

        let cycling = ShortcutEngine()
        var directions: [Bool] = []
        cycling.cycleWindowHandler = { directions.append($0) }
        cycling.configure(shortcuts: [], panelHotkey: nil)
        expect(cycling.processForTesting(event(.keyDown, key: 50, flags: .maskCommand)) != nil, "disabled cycling preserves native Command-grave")
        cycling.configure(shortcuts: [], panelHotkey: nil, windowCycleEnabled: true)
        for backwards in [false, true] {
            let flags: CGEventFlags = backwards ? [.maskCommand, .maskShift] : .maskCommand
            expect(cycling.processForTesting(event(.keyDown, key: 50, flags: flags)) == nil, "window cycling swallows both directions")
            expect(cycling.processForTesting(event(.keyDown, key: 50, flags: flags, repeatKey: true)) == nil, "window cycling swallows repeats")
            expect(cycling.processForTesting(event(.keyUp, key: 50)) == nil, "window cycling swallows release after modifiers lift")
        }
        // A chord handed back after cycling found no window reaches the app untouched.
        for type in [CGEventType.keyDown, .keyUp] {
            let replay = event(type, key: 50, flags: .maskCommand)
            replay.setIntegerValueField(.eventSourceUserData, value: ShortcutSender.replayMarker)
            expect(cycling.processForTesting(replay) != nil, "a replayed ⌘` passes through to the app")
        }
        expect(ShortcutSender.replayMarker != ShortcutSender.eventMarker, "a replayed chord is told apart from SuperKey's own events")
        expect(cycling.processForTesting(event(.keyDown, key: 50)) != nil, "plain grave still types")
        expect(cycling.processForTesting(event(.keyDown, key: 50, flags: [.maskCommand, .maskAlternate])) != nil, "unrelated modified grave passes through")
        let deadline = Date().addingTimeInterval(1)
        while directions.count < 2 && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        expect(directions == [false, true], "each press dispatches exactly one cycle in the correct direction")
        var openedPanel = false
        cycling.panelHandler = { openedPanel = true }
        cycling.configure(shortcuts: [], panelHotkey: KeyShortcut(keyCode: 50, modifiers: .maskCommand), windowCycleEnabled: true)
        _ = cycling.processForTesting(event(.keyDown, key: 50, flags: .maskCommand))
        _ = cycling.processForTesting(event(.keyUp, key: 50))
        let panelDeadline = Date().addingTimeInterval(1)
        while !openedPanel && Date() < panelDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        expect(openedPanel && directions.count == 2, "saved hotkeys take priority over window cycling")
        expect(WindowOrderManager.cycleIndex(count: 3, focusedIndex: 2, backwards: false) == 0, "forward cycling wraps")
        expect(WindowOrderManager.cycleIndex(count: 3, focusedIndex: 0, backwards: true) == 2, "reverse cycling wraps")
        expect(WindowOrderManager.cycleIndex(count: 3, focusedIndex: nil, backwards: false) == 0, "unknown focus starts at first window")
        expect(WindowOrderManager.cycleIndex(count: 1, focusedIndex: 0, backwards: true) == 0, "one window remains selected")
        expect(WindowOrderManager.cycleIndex(count: 0, focusedIndex: nil, backwards: false) == nil, "empty lists have no cycle target")

        // Contact frames carry the clock the engine compares against, so a
        // test can place three fingers "already resting" before the click.
        let now = ProcessInfo.processInfo.systemUptime
        let threeFingers = [MTPoint(x: 0.3, y: 0.5), MTPoint(x: 0.4, y: 0.5), MTPoint(x: 0.5, y: 0.5)]
        let middleClick = MiddleClickEngine()
        middleClick.processForTesting(TouchFrame(timestamp: 1, points: threeFingers, uptime: now - 0.1))
        middleClick.processForTesting(TouchFrame(timestamp: 1.1, points: threeFingers, uptime: now))
        for (input, output): (CGEventType, CGEventType) in [(.leftMouseDown, .otherMouseDown), (.leftMouseDragged, .otherMouseDragged), (.leftMouseUp, .otherMouseUp)] {
            let click = CGEvent(mouseEventSource: source, mouseType: input, mouseCursorPosition: CGPoint(x: 100, y: 200), mouseButton: .left)!
            click.flags = .shortcutMask
            click.setIntegerValueField(.mouseEventClickState, value: 2)
            let timestamp = click.timestamp
            expect(middleClick.processForTesting(click)?.takeUnretainedValue() === click, "middle-click conversion preserves the physical event")
            expect(click.type == output && click.getIntegerValueField(.mouseEventButtonNumber) == 2, "a three-finger click converts the complete mouse sequence")
            expect(click.flags == .shortcutMask && click.timestamp == timestamp && click.getIntegerValueField(.mouseEventClickState) == 2, "middle-click conversion preserves modifiers, timestamp, and click count")
        }
        middleClick.processForTesting(TouchFrame(timestamp: 2, points: [], uptime: now))
        let plainClick = event(.leftMouseDown)
        _ = middleClick.processForTesting(plainClick)
        expect(plainClick.type == .leftMouseDown, "a subsequent ordinary click stays a left click")

        // A press that lands with the third finger is tap-to-click, not a press.
        middleClick.processForTesting(TouchFrame(timestamp: 2.5, points: threeFingers, uptime: now))
        let tapClick = event(.leftMouseDown)
        _ = middleClick.processForTesting(tapClick)
        expect(tapClick.type == .leftMouseDown, "a click arriving with the third finger stays a left click")
        _ = middleClick.processForTesting(event(.leftMouseUp))

        // Frames stop the moment the fingers lift, so a stale count is not "now".
        middleClick.processForTesting(TouchFrame(timestamp: 2.7, points: threeFingers, uptime: now - 3))
        let staleClick = event(.leftMouseDown)
        _ = middleClick.processForTesting(staleClick)
        expect(staleClick.type == .leftMouseDown, "a click long after the last contact frame stays a left click")
        _ = middleClick.processForTesting(event(.leftMouseUp))

        // A fresh engine: the bounce guard below belongs to the click before it.
        let rejoinClick = MiddleClickEngine()
        rejoinClick.processForTesting(TouchFrame(timestamp: 3, points: threeFingers, uptime: now - 0.3))
        rejoinClick.processForTesting(TouchFrame(timestamp: 4, points: Array(threeFingers.prefix(2)), uptime: now - 0.2))
        rejoinClick.processForTesting(TouchFrame(timestamp: 5, points: threeFingers, uptime: now - 0.1))
        let rejoined = event(.leftMouseDown)
        _ = rejoinClick.processForTesting(rejoined)
        expect(rejoined.type == .otherMouseDown, "three fingers can qualify again after a partial lift")
        _ = rejoinClick.processForTesting(event(.leftMouseUp))

        // The synthesized click that follows a converted one is dropped rather
        // than reaching the app as a left click.
        rejoinClick.processForTesting(TouchFrame(timestamp: 6, points: threeFingers, uptime: now))
        expect(rejoinClick.processForTesting(event(.leftMouseDown)) == nil, "the click bouncing behind a converted one is swallowed")
        expect(rejoinClick.processForTesting(event(.leftMouseUp)) == nil, "the swallowed click's release is swallowed too")
        expect(MiddleClickSupport.action(fingerCount: 2, frameAge: 0, settledFor: 1, sinceThreeFingers: nil, recentTravel: 0,
                                         sinceLastTransformEnd: nil, threeFingerDragEnabled: false) == .passThrough,
               "two fingers never convert")
        expect(MiddleClickSupport.action(fingerCount: 3, frameAge: 0, settledFor: 1, sinceThreeFingers: 0, recentTravel: 0,
                                         sinceLastTransformEnd: nil, threeFingerDragEnabled: true) == .passThrough,
               "MiddleClick stands down while the system three-finger drag owns the gesture")
        expect(MiddleClickSupport.action(fingerCount: 4, frameAge: 0, settledFor: 1, sinceThreeFingers: 1, recentTravel: 0,
                                         sinceLastTransformEnd: nil, threeFingerDragEnabled: false) == .passThrough,
               "four fingers that have rested as four never convert")
        expect(MiddleClickSupport.action(fingerCount: 5, frameAge: 0, settledFor: 1, sinceThreeFingers: 0.01, recentTravel: 0,
                                         sinceLastTransformEnd: nil, threeFingerDragEnabled: false) == .passThrough,
               "a whole hand is not a flicker of three")

        // Real presses: three fingers neither in a line nor level, with the
        // hand turned, contacts that stray from three for a frame or two,
        // and a finger MultitouchSupport still lists while it hovers.
        func press(_ frames: [(age: TimeInterval, points: [MTPoint], states: [Int32])]) -> CGEventType {
            let engine = MiddleClickEngine()
            let clickAt = ProcessInfo.processInfo.systemUptime
            for frame in frames {
                engine.processForTesting(TouchFrame(timestamp: 0, points: frame.points, states: frame.states, uptime: clickAt - frame.age))
            }
            let down = event(.leftMouseDown)
            _ = engine.processForTesting(down)
            _ = engine.processForTesting(event(.leftMouseUp))
            return down.type
        }
        /// Three fingers at uneven spacing and height, turned by `angle` about their centroid.
        func hand(_ angle: Float, x: Float = 0.5, y: Float = 0.45) -> [MTPoint] {
            [MTPoint(x: -0.09, y: -0.03), MTPoint(x: 0.01, y: 0.04), MTPoint(x: 0.1, y: -0.05)].map {
                MTPoint(x: x + $0.x * cos(angle) - $0.y * sin(angle), y: y + $0.x * sin(angle) + $0.y * cos(angle))
            }
        }
        /// Frames every 10 ms from `from` seconds before the click up to `to`.
        func resting(_ points: [MTPoint], from: TimeInterval, to: TimeInterval = 0, states: [Int32] = []) -> [(age: TimeInterval, points: [MTPoint], states: [Int32])] {
            stride(from: from, through: to, by: -0.01).map { ($0, points, states) }
        }
        for angle: Float in [0, 0.5, -0.7, 1.4, .pi / 2, 2.6] {
            expect(press(resting(hand(angle), from: 0.4)) == .otherMouseDown, "an uneven three-finger press turned by \(angle) radians converts")
        }
        // Roll onto the third finger just before the physical click. Either
        // outer finger (or the middle one) can arrive last, in any frame order.
        for angle: Float in [0, 0.5, -0.7, 1.4, .pi / 2, 2.6] {
            let fingers = hand(angle)
            for last in fingers.indices {
                var pair = fingers
                pair.remove(at: last)
                let lead = resting(pair, from: 0.12, to: 0.025)
                let roll = lead + [(0.015, Array(fingers.reversed()), []), (0.005, fingers, [])]
                expect(press(roll) == .otherMouseDown, "a steady pair and late finger \(last) at angle \(angle) convert")
            }
        }
        let turned = hand(1.1)
        let two = Array(turned.prefix(2))
        let lead = resting(two, from: 0.12, to: 0.025)
        let finish = resting(turned, from: 0.015)
        expect(press(lead + [(0.015, turned, [])]) == .leftMouseDown, "one third-contact frame cannot qualify a quick press")
        expect(press(lead + resting(turned, from: 0.015, states: [4, 4, 2])) == .leftMouseDown, "a hovering third finger cannot complete a press")
        expect(press(lead + [(0.02, [], [])] + finish) == .leftMouseDown, "lifting clears the steady pair")
        expect(press(lead + [(0.02, turned + [two[0]], [])] + finish) == .leftMouseDown, "four contacts interrupt the steady pair")
        expect(press(lead + resting(hand(1.1, x: 0.7), from: 0.015)) == .leftMouseDown, "the third finger must join the same pair")
        let movingPair = (0...9).map { step -> (TimeInterval, [MTPoint], [Int32]) in
            let moved = hand(1.1, x: 0.32 + Float(step) * 0.02)
            return (0.12 - Double(step) * 0.01, Array(moved.prefix(2)), [])
        }
        expect(press(movingPair + finish) == .leftMouseDown, "two moving fingers cannot shorten the settle time")
        let beforeIdle = resting(hand(0, x: 0.2), from: 1.1, to: 1)
        expect(press(beforeIdle + resting(turned, from: 0.06)) == .otherMouseDown, "a new hand after idle is not a swipe")
        expect(press(beforeIdle + finish) == .leftMouseDown, "a fresh press cannot inherit an old rest")
        let newStream = MiddleClickEngine()
        let restartAt = ProcessInfo.processInfo.systemUptime
        newStream.processForTesting(TouchFrame(timestamp: 0, points: turned, uptime: restartAt - 0.1, streamGeneration: 1))
        newStream.processForTesting(TouchFrame(timestamp: 0, points: turned, uptime: restartAt, streamGeneration: 2))
        let afterRestart = event(.leftMouseDown)
        _ = newStream.processForTesting(afterRestart)
        expect(afterRestart.type == .leftMouseDown, "reconnecting does not inherit a pre-sleep rest")

        let shifted = resting(hand(0.6), from: 0.4, to: 0.05) + resting(hand(0.62, x: 0.51, y: 0.46), from: 0.04)
        expect(press(shifted) == .otherMouseDown, "pads flattening and the hand rolling a little still convert")
        let grazed = resting(hand(0.3), from: 0.4, to: 0.05) + [(0.04, hand(0.3) + [MTPoint(x: 0.2, y: 0.1)], [])] + resting(hand(0.3), from: 0.03)
        expect(press(grazed) == .otherMouseDown, "a fourth contact grazing for a frame does not restart the settle time")
        let merged = resting(hand(-0.4), from: 0.4, to: 0.03) + [(0.02, Array(hand(-0.4).prefix(2)), []), (0.01, Array(hand(-0.4).prefix(2)), [])]
        expect(press(merged) == .otherMouseDown, "two pads merging as the press lands still convert")
        let thumbAt = resting(hand(0.9), from: 0.4, to: 0.02) + [(0.01, hand(0.9) + [MTPoint(x: 0.3, y: 0.1)], [])]
        expect(press(thumbAt) == .otherMouseDown, "a thumb touching down with the click still converts")
        let hovering = resting(hand(1.1) + [MTPoint(x: 0.25, y: 0.15)], from: 0.4, states: [4, 4, 4, 2])
        expect(press(hovering) == .otherMouseDown, "a hovering fourth finger is not counted")
        let lingering = resting(hand(0.2) + [MTPoint(x: 0.8, y: 0.2)], from: 0.4, states: [4, 4, 4, 6])
        expect(press(lingering) == .otherMouseDown, "a lifted fourth finger lingering in range is not counted")
        let touchingFour = resting(hand(0.2) + [MTPoint(x: 0.8, y: 0.2)], from: 0.4, states: [4, 4, 4, 4])
        expect(press(touchingFour) == .leftMouseDown, "a fourth finger on the glass is counted")
        let fourResting = resting(hand(0), from: 0.6, to: 0.3) + resting(hand(0) + [MTPoint(x: 0.2, y: 0.1)], from: 0.29)
        expect(press(fourResting) == .leftMouseDown, "a four-finger press stays a left click")
        let twoResting = resting(hand(0), from: 0.6, to: 0.3) + resting(Array(hand(0).prefix(2)), from: 0.29)
        expect(press(twoResting) == .leftMouseDown, "a two-finger press after lifting a finger stays a left click")
        let late = resting(hand(0), from: 0.6, to: 0.1) + resting(hand(0) + [MTPoint(x: 0.2, y: 0.1)], from: 0.09)
        expect(press(late) == .leftMouseDown, "a fourth finger down for longer than a flicker counts as four")
        let landed = [(0.04, [MTPoint](), [Int32]()), (0.03, Array(hand(0).prefix(2)), [])] + resting(hand(0), from: 0.02)
        expect(press(landed) == .leftMouseDown, "three fingers that have only just landed are not a press")
        // A swipe at a modest 1 trackpad width a second, in a direction no
        // axis favours; and the same hand trembling in place.
        let swipe = (0...30).map { step -> (age: TimeInterval, points: [MTPoint], states: [Int32]) in
            let along = Float(step) * 0.01
            return (0.3 - Double(step) * 0.01, hand(0.8, x: 0.3 + along * 0.6, y: 0.3 + along * 0.8), [])
        }
        expect(press(swipe) == .leftMouseDown, "a click mid-swipe stays a left click")
        let trembling = (0...30).map { step -> (age: TimeInterval, points: [MTPoint], states: [Int32]) in
            let jitter: Float = step % 2 == 0 ? 0.004 : -0.004
            return (0.3 - Double(step) * 0.01, hand(-1.2, x: 0.5 + jitter, y: 0.5 - jitter), [])
        }
        expect(press(trembling) == .otherMouseDown, "a trembling hand still converts")
        expect(TouchFrame(timestamp: 0, points: hand(0) + [MTPoint(x: 0, y: 0)], states: [4, 3, 5, 1]).touchingPoints.count == 3,
               "make, touching, and break count as touching; start in range does not")
        expect(TouchFrame(timestamp: 0, points: hand(0), states: [4, 4]).touchingPoints.count == 3, "mismatched states fall back to every contact")
        let syntheticClick = event(.leftMouseDown)
        syntheticClick.setIntegerValueField(.eventSourceUserData, value: ShortcutSender.eventMarker)
        _ = middleClick.processForTesting(syntheticClick)
        expect(syntheticClick.type == .leftMouseDown, "synthetic clicks are not converted by physical touch state")

        let colors = WarmScreenEngine.Table(red: [0, 0.5, 1], green: [0, 0.5, 1], blue: [0, 0.5, 1])
        expect(colors.warmed.red == colors.red && colors.warmed.green[2] < colors.green[2] && colors.warmed.blue[2] < colors.warmed.green[2], "Warm Screen reduces blue more than green and preserves red")
        expect(colors.warmed(strength: 0).blue == colors.blue, "zero warmth preserves colors")
        expect(colors.warmed(strength: 100).blue[2] < colors.warmed(strength: 50).blue[2], "higher warmth reduces blue further")
        expect(colors.blue == [0, 0.5, 1], "warming preserves the original color table for restoration")

        let dock = DockClickEngine()
        dock.middleClickNewWindowEnabled = true
        dock.applicationItemForTesting = { _ in AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier) }
        func mouse(_ type: CGEventType, button: Int64 = 2) -> CGEvent {
            let click = event(type)
            click.setIntegerValueField(.mouseEventButtonNumber, value: button)
            return click
        }
        expect(dock.processForTesting(mouse(.otherMouseDown)) == nil, "Dock middle-down is swallowed through the actual tap")
        expect(dock.processForTesting(mouse(.otherMouseUp, button: 3)) != nil, "another mouse button cannot consume the pending middle-up")
        expect(dock.processForTesting(mouse(.otherMouseDragged)) == nil, "a swallowed Dock click does not leak its drag")
        dock.middleClickNewWindowEnabled = false
        expect(dock.processForTesting(mouse(.otherMouseUp)) == nil, "disabling after middle-down still swallows its matching release")
        expect(dock.processForTesting(mouse(.otherMouseDown)) != nil, "disabled Dock middle-click passes through")
        dock.middleClickNewWindowEnabled = true
        dock.applicationItemForTesting = { _ in nil }
        expect(dock.processForTesting(mouse(.otherMouseDown)) != nil, "middle-click outside a Dock application passes through")
        expect(dock.processForTesting(mouse(.otherMouseUp)) != nil, "an unhandled middle-down keeps its normal release")

        expect(NewWindowShortcut.shortcut(bundleIdentifier: "com.apple.Safari", localizedName: "Safari") == NewWindowShortcut.command,
               "an ordinary app opens a new window with Command-N")
        expect(NewWindowShortcut.shortcut(bundleIdentifier: "com.todesktop.230313mzl4w4u92", localizedName: "Cursor") == NewWindowShortcut.commandShift,
               "Cursor opens a new window with Command-Shift-N")
        expect(NewWindowShortcut.shortcut(bundleIdentifier: "com.microsoft.VSCode", localizedName: nil) == NewWindowShortcut.commandShift,
               "VS Code opens a new window with Command-Shift-N")
        expect(NewWindowShortcut.shortcut(bundleIdentifier: nil, localizedName: "Visual Studio Code - Insiders") == NewWindowShortcut.commandShift,
               "a VS Code build is recognised by name when its bundle is unknown")

        let sourceKey = "HIDKeyboardModifierMappingSrc", destinationKey = "HIDKeyboardModifierMappingDst"
        func mapping(_ source: UInt64, _ destination: UInt64) -> [String: NSNumber] {
            [sourceKey: NSNumber(value: source), destinationKey: NSNumber(value: destination)]
        }
        let originalCaps = mapping(0x700000039, 0x700000029)
        let otherKey = mapping(0x70000003A, 0x70000003B)
        let changedCaps = mapping(0x700000039, 0x7000000E0)
        var mappings = [originalCaps, otherKey]
        let remapper = CapsLockRemapper(readMappings: { mappings }, writeMappings: { mappings = $0; return true })
        expect(remapper.install() && remapper.install(), "Caps Lock mapping installation is idempotent")
        expect(mappings.contains(mapping(0x700000039, 0x70000006D)), "Caps Lock still maps to F18")
        remapper.restore()
        expect(Set(mappings) == Set([originalCaps, otherKey]), "stop restores the original mapping and preserves unrelated keys")
        _ = remapper.install()
        mappings = [changedCaps, otherKey]
        remapper.restore()
        expect(mappings == [changedCaps, otherKey], "stop preserves a Caps Lock mapping changed by another utility")
        var attemptedWrite = false
        let unreadable = CapsLockRemapper(readMappings: { nil }, writeMappings: { _ in attemptedWrite = true; return true })
        expect(!unreadable.install() && !attemptedWrite, "unreadable key mappings are never overwritten")
        let rejected = CapsLockRemapper(readMappings: { [] }, writeMappings: { _ in true })
        expect(!rejected.install(), "a write without the installed mapping does not report readiness")

        let appURL = URL(fileURLWithPath: "/Applications/Example.app")
        let target = DockApplicationTarget(subrole: "AXApplicationDockItem", url: appURL, title: "Renamed")
        expect(target?.matches(bundleURL: appURL, localizedName: "Example") == true, "Dock app identity follows its URL even when the title differs")
        expect(target?.matches(bundleURL: URL(fileURLWithPath: "/Other/Example.app"), localizedName: "Renamed") == false, "matching Dock titles cannot select a different app")
        expect(target == .url(appURL), "an application URL remains available to launch a stopped Dock app")
        for subrole in ["AXDocumentDockItem", "AXFolderDockItem", "AXMinimizedWindowDockItem", "AXTrashDockItem"] {
            expect(DockApplicationTarget(subrole: subrole, url: appURL, title: "Example") == nil, "\(subrole) never sends Command-N to a similarly named app")
        }
        expect(DockApplicationTarget(subrole: "AXApplicationDockItem", url: URL(string: "https://example.com/Example.app"), title: "Example") == nil, "Dock application targets must be local apps")
        return failures
    }
}
#endif
