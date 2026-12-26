import Foundation
import AppKit
import IOKit.pwr_mgt

enum SelfTest {
    @MainActor
    static func run() -> Bool {
        var failures: [String] = []
        #if SELFTEST
        defer { ClipboardSelfTest.cleanUpModels() }
        failures += FinderColumnsSelfTest.run()
        failures += MenuBarItemsSelfTest.run()
        failures += FunctionKeysSelfTest.run()
        failures += InputSelfTest.run()
        failures += AppSwitcherSelfTest.run()
        failures += AppSwitcherCenterSelfTest.run()
        failures += AppPaletteSelfTest.run()
        failures += AppPaletteMenuItemsSelfTest.run()
        failures += AppSwitcherUsageSelfTest.run()
        failures += AppSwitcherBackgroundSelfTest.run()
        failures += AppSwitcherWebSelfTest.run()
        failures += PopoverWebSelfTest.run()
        failures += LauncherSelfTest.run()
        failures += AppVolumeSelfTest.run()
        failures += SettingsBackupSelfTest.run()
        failures += ScreenshotSelfTest.run()
        failures += FeedbackSelfTest.run()
        failures += ScrollingCaptureSelfTest.run()
        failures += ClipboardSelfTest.run()
        failures += StateUpdatesSelfTest.run()
        #endif
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { failures.append(message) } }

        do {
            let suite = "statistics-selftest-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            var clock: TimeInterval = 100
            let statistics = UsageStatistics(defaults: defaults, automaticSaves: false, now: { clock })
            expect(statistics.snapshot.counts.isEmpty && statistics.snapshot.keepAwakeSeconds == 0,
                   "Statistics starts empty")
            for counter in UsageStatistics.Counter.allCases { statistics.record(counter) }
            statistics.record(.middleClicks)
            statistics.setKeepAwakeRunning(true)
            clock = 130
            statistics.setKeepAwakeRunning(true)
            expect(statistics.snapshot.keepAwakeSeconds == 30, "Statistics repeated sync preserves awake start")
            statistics.flush()
            clock = 145
            expect(statistics.snapshot.keepAwakeSeconds == 45, "Statistics checkpoint does not double count")
            statistics.setKeepAwakeRunning(false)
            clock = 200
            expect(statistics.snapshot.keepAwakeSeconds == 45, "Statistics excludes inactive awake time")
            let restored = UsageStatistics(defaults: defaults, automaticSaves: false, now: { clock })
            expect(restored.snapshot == statistics.snapshot, "Statistics persists totals and start date")
            expect(restored.snapshot.counts["middleClicks"] == 2 && restored.snapshot.counts.count == UsageStatistics.Counter.allCases.count,
                   "Statistics persists all feature counters")
            restored.setKeepAwakeRunning(true)
            clock = 210
            restored.setKeepAwakeRunning(false)
            expect(restored.snapshot.keepAwakeSeconds == 55, "Statistics accumulates across launches")
            defaults.set(Data("invalid".utf8), forKey: "localUsageStatistics.v1")
            expect(UsageStatistics(defaults: defaults, automaticSaves: false).snapshot.counts.isEmpty,
                   "Statistics safely recovers unreadable storage")
            expect(MainWindow.routes.contains("statistics"), "Statistics route is available")
        }

        do {
            var clock: TimeInterval = 100
            var created: [String] = []
            var released: [IOPMAssertionID] = []
            var engine: KeepAwakeEngine? = KeepAwakeEngine(createAssertion: { type in
                created.append(type)
                clock += 1
                return (kIOReturnSuccess, IOPMAssertionID(created.count))
            }, releaseAssertion: { released.append($0) }, now: { clock })
            expect(engine?.isRunning == false && engine?.elapsedSeconds == 0, "Keep Awake starts stopped with zero elapsed")
            engine?.stop()
            engine?.start()
            expect(created == [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventUserIdleDisplaySleep],
                   "Keep Awake acquires idle system and display assertions")
            expect(engine?.isRunning == true && engine?.elapsedSeconds == 0, "Keep Awake count starts after both assertions succeed")
            clock += 65.25
            engine?.start()
            expect(created.count == 2 && engine?.elapsedSeconds == 65.25, "Keep Awake repeated start preserves monotonic count")
            engine?.stop()
            engine?.stop()
            expect(released == [1, 2] && engine?.elapsedSeconds == 0 && engine?.isRunning == false,
                   "Keep Awake repeated stop releases each assertion once and resets count")
            engine?.start()
            expect(engine?.elapsedSeconds == 0 && created.count == 4, "Keep Awake restart begins a fresh count")
            engine = nil
            expect(released == [1, 2, 3, 4], "Keep Awake deinit releases active assertions")
        }
        for failureIndex in 1...2 {
            var attempts = 0
            var released: [IOPMAssertionID] = []
            let engine = KeepAwakeEngine(createAssertion: { _ in
                attempts += 1
                return (attempts == failureIndex ? kIOReturnError : kIOReturnSuccess, IOPMAssertionID(attempts))
            }, releaseAssertion: { released.append($0) }, now: { 100 })
            engine.start()
            expect(attempts == failureIndex && !engine.isRunning && engine.elapsedSeconds == 0 && engine.diagnostic != nil,
                   "Keep Awake assertion failure \(failureIndex) does not run or count")
            expect(released == (failureIndex == 2 ? [1] : []), "Keep Awake rolls back partial assertion acquisition")
            engine.start()
            expect(engine.isRunning && engine.diagnostic == nil, "Keep Awake can retry a failed start")
            engine.stop()
            expect(released.count == (failureIndex == 2 ? 3 : 2) && engine.diagnostic == nil,
                   "Keep Awake retry assertions release without duplicate rollback")
        }

        if let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                         isARepeat: false, keyCode: 53),
           let ordinary = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: 0, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                                           isARepeat: false, keyCode: 0) {
            expect(EscapeClosingWindow.shouldClose(for: escape, hasSheet: false), "Escape closes a Web Window")
            expect(!EscapeClosingWindow.shouldClose(for: escape, hasSheet: true), "Escape belongs to an attached sheet")
            expect(!EscapeClosingWindow.shouldClose(for: ordinary, hasSheet: false), "ordinary typing does not close the Window")
        } else { failures.append("creates keyboard events for Window close checks") }

        do {
            let legacy = Data(#"{"position":"topLeft","scriptShortcutID":"11111111-1111-1111-1111-111111111111"}"#.utf8)
            var corner = try JSONDecoder().decode(HotCornerDefinition.self, from: legacy)
            expect(corner.enabled && corner.isConfigured, "legacy assigned corners remain enabled")
            corner.enabled = false
            let restored = try JSONDecoder().decode(HotCornerDefinition.self, from: JSONEncoder().encode(corner))
            expect(!restored.isConfigured && restored.scriptShortcutID == corner.scriptShortcutID,
                   "disabled corners retain their action through persistence")
            let empty = try JSONDecoder().decode(HotCornerDefinition.self, from: Data(#"{"position":"bottomRight"}"#.utf8))
            expect(!empty.enabled && !empty.isConfigured, "legacy empty corners remain disabled")
            for action in [BuiltInAction.quickPanel, .appSwitcher, .launcher] {
                let builtIn = HotCornerDefinition(position: .topLeft, keyboardShortcut: nil,
                                                  scriptShortcutID: nil, enabled: true, builtInAction: action)
                let decoded = try JSONDecoder().decode(HotCornerDefinition.self, from: JSONEncoder().encode(builtIn))
                expect(decoded.isConfigured && decoded.builtInAction == action, "built-in corner actions round trip")
            }
        } catch { failures.append("hot corner migration: \(error)") }

        do {
            let data = try JSONEncoder().encode(GestureDefaults.all[0])
            let legacy = try JSONDecoder().decode(GestureDefinition.self, from: data)
            expect(legacy.builtInAction == nil, "older gestures retain their keyboard action")
            for action in [BuiltInAction.quickPanel, .appSwitcher, .launcher] {
                var gesture = legacy
                gesture.builtInAction = action
                let restored = try JSONDecoder().decode(GestureDefinition.self, from: JSONEncoder().encode(gesture))
                expect(restored.builtInAction == action && restored.shortcut == legacy.shortcut,
                       "gesture built-in action persists without losing its keyboard chord")
            }
        } catch { failures.append("gesture action persistence: \(error)") }

        var recognizer = GestureRecognizer()
        let start = TouchFrame(timestamp: 1, points: points(3, 0.4))
        let finish = TouchFrame(timestamp: 1.2, points: points(3, 0.56))
        expect(recognizer.process(start) == nil, "gesture starts quietly")
        let up = recognizer.process(finish)
        expect(up?.0 == 3 && up?.1 == .up, "recognizes three-finger up")
        expect(recognizer.process(TouchFrame(timestamp: 1.25, points: points(3, 0.7))) == nil, "fires once")

        recognizer.reset()
        _ = recognizer.process(TouchFrame(timestamp: 2, points: points(4, 0.7)))
        let down = recognizer.process(TouchFrame(timestamp: 2.2, points: points(4, 0.52)))
        expect(down?.0 == 4 && down?.1 == .down, "recognizes four-finger down")

        recognizer.reset()
        _ = recognizer.process(TouchFrame(timestamp: 3, points: horizontalPoints(3, 0.7)))
        let left = recognizer.process(TouchFrame(timestamp: 3.2, points: horizontalPoints(3, 0.52)))
        expect(left?.0 == 3 && left?.1 == .left, "recognizes three-finger left")

        // Recover without a zero-contact frame or a change in finger count.
        // Explicit receipt times let this run without sleeping or live input.
        func swipeFrame(_ timestamp: Double, _ uptime: Double, _ y: Float, generation: Int = 0) -> TouchFrame {
            TouchFrame(timestamp: timestamp, points: points(3, y), uptime: uptime, streamGeneration: generation)
        }
        var interrupted = GestureRecognizer()
        _ = interrupted.process(swipeFrame(1000, 10, 0.4))
        expect(interrupted.process(swipeFrame(1000.2, 10.2, 0.56))?.1 == .up, "swipe fires before interruption")
        expect(interrupted.process(swipeFrame(1002, 12, 0.4)) == nil, "a lost lift starts a new swipe after silence")
        expect(interrupted.process(swipeFrame(1002.2, 12.2, 0.56))?.1 == .up, "gestures recover when the lift frame was lost")
        _ = interrupted.process(swipeFrame(0, 12.3, 0.4))
        expect(interrupted.process(swipeFrame(0.2, 12.5, 0.56))?.1 == .up, "a reset native timestamp cannot retain the previous clock's cooldown")
        _ = interrupted.process(swipeFrame(0.3, 12.6, 0.4, generation: 1))
        expect(interrupted.process(swipeFrame(0.5, 12.8, 0.56, generation: 1))?.1 == .up, "re-registering the stream clears a fired swipe even without a pause")
        _ = interrupted.process(TouchFrame(timestamp: 0.55, points: [], uptime: 12.85, streamGeneration: 1))
        _ = interrupted.process(swipeFrame(0.6, 12.9, 0.4, generation: 1))
        expect(interrupted.process(swipeFrame(0.7, 13, 0.56, generation: 1)) == nil, "ordinary finger lifts preserve the duplicate-swipe cooldown")

        // Five-finger pinch and spread: the contacts' mean distance to their
        // centroid changes while the centroid stays put.
        var pinch = GestureRecognizer()
        expect(pinch.process(TouchFrame(timestamp: 1, points: hand(0.5, 0.45, 0.2))) == nil, "a pinch starts quietly")
        expect(pinch.process(TouchFrame(timestamp: 1.05, points: hand(0.5, 0.45, 0.18))) == nil, "a small squeeze is not a pinch yet")
        let pinched = pinch.process(TouchFrame(timestamp: 1.15, points: hand(0.5, 0.45, 0.13)))
        expect(pinched?.0 == 5 && pinched?.1 == .pinch, "recognizes a five-finger pinch")
        expect(pinch.process(TouchFrame(timestamp: 1.2, points: hand(0.5, 0.45, 0.08))) == nil, "a pinch fires once")
        // The hand comes off one finger at a time, and the contacts left
        // behind slide as they lift: none of it is a swipe.
        expect(pinch.process(TouchFrame(timestamp: 1.25, points: Array(hand(0.5, 0.6, 0.08).prefix(4)))) == nil, "four contacts left by a pinch start no swipe")
        expect(pinch.process(TouchFrame(timestamp: 1.4, points: Array(hand(0.5, 0.8, 0.08).prefix(4)))) == nil, "four contacts left by a pinch never swipe")
        expect(pinch.process(TouchFrame(timestamp: 1.5, points: Array(hand(0.5, 0.2, 0.08).prefix(3)))) == nil, "three contacts left by a pinch never swipe")
        _ = pinch.process(TouchFrame(timestamp: 1.55, points: []))
        _ = pinch.process(TouchFrame(timestamp: 2, points: hand(0.5, 0.45, 0.12)))
        let spread = pinch.process(TouchFrame(timestamp: 2.15, points: hand(0.5, 0.47, 0.2)))
        expect(spread?.0 == 5 && spread?.1 == .spread, "recognizes a five-finger spread")
        _ = pinch.process(TouchFrame(timestamp: 2.2, points: []))
        _ = pinch.process(TouchFrame(timestamp: 2.3, points: hand(0.5, 0.45, 0.2)))
        expect(pinch.process(TouchFrame(timestamp: 2.4, points: hand(0.5, 0.45, 0.12))) == nil, "a second pinch inside the cooldown is ignored")
        _ = pinch.process(TouchFrame(timestamp: 2.45, points: []))
        _ = pinch.process(TouchFrame(timestamp: 3, points: hand(0.5, 0.45, 0.2)))
        expect(pinch.process(TouchFrame(timestamp: 4.5, points: hand(0.5, 0.45, 0.1))) == nil, "a slow squeeze past the window is not a pinch")
        _ = pinch.process(TouchFrame(timestamp: 4.55, points: []))

        // Thumb low and four fingers high, closing on a point: the centroid
        // drifts but the spread changes far more.
        let thumbAndFingers: [MTPoint] = [.init(x: 0.35, y: 0.15), .init(x: 0.3, y: 0.6), .init(x: 0.45, y: 0.68), .init(x: 0.6, y: 0.65), .init(x: 0.72, y: 0.55)]
        let closing = thumbAndFingers.map { MTPoint(x: 0.5 + ($0.x - 0.5) * 0.6, y: 0.45 + ($0.y - 0.45) * 0.6) }
        _ = pinch.process(TouchFrame(timestamp: 5, points: thumbAndFingers))
        expect(pinch.process(TouchFrame(timestamp: 5.15, points: closing))?.1 == .pinch, "recognizes a thumb-and-four-fingers pinch")
        _ = pinch.process(TouchFrame(timestamp: 5.2, points: []))

        // Four fingers landing first and the thumb after is still a pinch.
        _ = pinch.process(TouchFrame(timestamp: 6, points: Array(hand(0.5, 0.45, 0.2).prefix(4))))
        _ = pinch.process(TouchFrame(timestamp: 6.05, points: hand(0.5, 0.45, 0.2)))
        expect(pinch.process(TouchFrame(timestamp: 6.2, points: hand(0.5, 0.45, 0.12)))?.1 == .pinch, "a pinch whose thumb lands last still fires")
        _ = pinch.process(TouchFrame(timestamp: 6.25, points: []))

        // A five-finger swipe moves the centroid with the spread unchanged. It
        // fires nothing, and the contact stays spent if the hand then squeezes.
        _ = pinch.process(TouchFrame(timestamp: 7, points: hand(0.5, 0.3, 0.15)))
        expect(pinch.process(TouchFrame(timestamp: 7.1, points: hand(0.5, 0.45, 0.16))) == nil, "a five-finger swipe is not a pinch")
        expect(pinch.process(TouchFrame(timestamp: 7.2, points: hand(0.5, 0.65, 0.17))) == nil, "a long five-finger swipe is not a spread")
        expect(pinch.process(TouchFrame(timestamp: 7.3, points: hand(0.5, 0.65, 0.08))) == nil, "a squeeze after a five-finger swipe is not a pinch")
        _ = pinch.process(TouchFrame(timestamp: 7.35, points: []))
        _ = pinch.process(TouchFrame(timestamp: 8, points: hand(0.3, 0.5, 0.15)))
        expect(pinch.process(TouchFrame(timestamp: 8.15, points: hand(0.55, 0.5, 0.15))) == nil, "a sideways five-finger swipe is not a pinch")
        _ = pinch.process(TouchFrame(timestamp: 8.2, points: []))

        // Swipes still work once the hand has come off.
        _ = pinch.process(TouchFrame(timestamp: 9, points: points(3, 0.4)))
        expect(pinch.process(TouchFrame(timestamp: 9.2, points: points(3, 0.56)))?.1 == .up, "three-finger swipes still fire after a pinch")

        // Recovery: a pinch whose lift frame was lost, a restarted clock, and
        // a re-registered stream all leave the next pinch free to fire.
        func pinchFrame(_ timestamp: Double, _ uptime: Double, _ radius: Float, generation: Int = 0) -> TouchFrame {
            TouchFrame(timestamp: timestamp, points: hand(0.5, 0.45, radius), uptime: uptime, streamGeneration: generation)
        }
        var lostLift = GestureRecognizer()
        _ = lostLift.process(pinchFrame(1000, 10, 0.2))
        expect(lostLift.process(pinchFrame(1000.15, 10.15, 0.12))?.1 == .pinch, "pinch fires before interruption")
        expect(lostLift.process(pinchFrame(1002, 12, 0.12)) == nil, "a lost lift starts a new pinch after silence")
        expect(lostLift.process(pinchFrame(1002.15, 12.15, 0.2))?.1 == .spread, "pinches recover when the lift frame was lost")
        _ = lostLift.process(pinchFrame(0, 12.2, 0.2))
        expect(lostLift.process(pinchFrame(0.15, 12.35, 0.12))?.1 == .pinch, "a reset native timestamp clears the pinch cooldown")
        _ = lostLift.process(pinchFrame(0.2, 12.4, 0.2, generation: 1))
        expect(lostLift.process(pinchFrame(0.35, 12.55, 0.12, generation: 1))?.1 == .pinch, "re-registering the stream clears a fired pinch")
        // Five contacts whose lift was lost must not block swipes for good.
        _ = lostLift.process(TouchFrame(timestamp: 3, points: points(3, 0.4), uptime: 14, streamGeneration: 1))
        expect(lostLift.process(TouchFrame(timestamp: 3.2, points: points(3, 0.56), uptime: 14.2, streamGeneration: 1))?.1 == .up,
               "swipes recover after a five-finger contact lost its lift")

        // Two-finger edge swipes: both fingers land at an edge, moments after
        // the hand touches down, and move away from it.
        func two(_ x: Float, _ y: Float, across: Bool = false) -> [MTPoint] {
            across ? [MTPoint(x: x - 0.03, y: y), MTPoint(x: x + 0.03, y: y)] : [MTPoint(x: x, y: y - 0.04), MTPoint(x: x + 0.01, y: y + 0.04)]
        }
        func edgeSwipe(_ recognizer: inout GestureRecognizer, at time: Double, _ path: [[MTPoint]], step: Double = 0.1) -> [(Int, GestureDirection)] {
            _ = recognizer.process(TouchFrame(timestamp: time, points: Array(path[0].prefix(1))))
            let fired = path.enumerated().compactMap { index, points in
                recognizer.process(TouchFrame(timestamp: time + 0.02 + Double(index) * step, points: points))
            }
            _ = recognizer.process(TouchFrame(timestamp: time + 0.05 + Double(path.count) * step, points: []))
            return fired
        }
        var edges = GestureRecognizer()
        let fromRight = edgeSwipe(&edges, at: 1, [two(0.95, 0.5), two(0.9, 0.5), two(0.8, 0.52), two(0.6, 0.53)])
        expect(fromRight.count == 1 && fromRight.first?.0 == 2 && fromRight.first?.1 == .left, "recognizes a swipe left from the right edge, once")
        expect(edgeSwipe(&edges, at: 2, [two(0.04, 0.4), two(0.12, 0.4), two(0.25, 0.38)]).map(\.1) == [.right], "recognizes a swipe right from the left edge")
        expect(edgeSwipe(&edges, at: 3, [two(0.5, 0.96, across: true), two(0.5, 0.88, across: true), two(0.52, 0.75, across: true)]).map(\.1) == [.down],
               "recognizes a swipe down from the top edge")
        expect(edgeSwipe(&edges, at: 4, [two(0.4, 0.05, across: true), two(0.4, 0.12, across: true), two(0.41, 0.24, across: true)]).map(\.1) == [.up],
               "recognizes a swipe up from the bottom edge")
        let turned = [[MTPoint(x: 0.97, y: 0.42), MTPoint(x: 0.91, y: 0.5)], [MTPoint(x: 0.87, y: 0.44), MTPoint(x: 0.81, y: 0.52)], [MTPoint(x: 0.75, y: 0.47), MTPoint(x: 0.69, y: 0.55)]]
        expect(edgeSwipe(&edges, at: 5, turned).map(\.1) == [.left], "two fingers set down at a slant still swipe in from the edge")
        expect(edgeSwipe(&edges, at: 6, [two(0.5, 0.5), two(0.3, 0.5), two(0.1, 0.5), two(0.02, 0.5)]).isEmpty,
               "a scroll from mid-trackpad to the edge is not an edge swipe")
        expect(edgeSwipe(&edges, at: 7, [two(0.5, 0.5), two(0.7, 0.5), two(0.95, 0.5), two(0.7, 0.5), two(0.5, 0.5)]).isEmpty,
               "a scroll that reaches an edge and comes back is not an edge swipe")
        expect(edgeSwipe(&edges, at: 8, [two(0.5, 0.5, across: true), two(0.5, 0.7, across: true), two(0.5, 0.95, across: true), two(0.5, 0.6, across: true)]).isEmpty,
               "a vertical scroll that reaches the top and comes back is not an edge swipe")
        expect(edgeSwipe(&edges, at: 9, [two(0.95, 0.3), two(0.95, 0.5), two(0.94, 0.7)]).isEmpty,
               "scrolling along the right edge is not a swipe in from it")
        expect(edgeSwipe(&edges, at: 10, [two(0.95, 0.5), two(0.94, 0.5), two(0.93, 0.5), two(0.92, 0.5), two(0.91, 0.5), two(0.9, 0.51),
                                         two(0.89, 0.51), two(0.88, 0.51), two(0.87, 0.51), two(0.86, 0.51), two(0.85, 0.51), two(0.82, 0.51)]).isEmpty,
               "a slow drift in from the edge is not a swipe")
        expect(edgeSwipe(&edges, at: 12, [two(0.95, 0.5), two(0.95, 0.5)]).isEmpty, "two fingers resting at the edge do nothing")
        // One finger wandering to the edge and joined there is a scroll that began elsewhere.
        _ = edges.process(TouchFrame(timestamp: 13, points: [MTPoint(x: 0.5, y: 0.5)]))
        _ = edges.process(TouchFrame(timestamp: 13.2, points: [MTPoint(x: 0.8, y: 0.5)]))
        _ = edges.process(TouchFrame(timestamp: 13.4, points: [MTPoint(x: 0.95, y: 0.5)]))
        expect([two(0.95, 0.5), two(0.85, 0.5), two(0.7, 0.5)].enumerated().compactMap { edges.process(TouchFrame(timestamp: 13.5 + Double($0) * 0.1, points: $1)) }.isEmpty,
               "a second finger joining late at the edge is not an edge swipe")
        _ = edges.process(TouchFrame(timestamp: 14, points: []))
        // Three fingers at the edge that become two are a three-finger touch.
        _ = edges.process(TouchFrame(timestamp: 15, points: [MTPoint(x: 0.95, y: 0.4), MTPoint(x: 0.95, y: 0.5), MTPoint(x: 0.95, y: 0.6)]))
        expect([two(0.95, 0.5), two(0.85, 0.5), two(0.7, 0.5)].enumerated().compactMap { edges.process(TouchFrame(timestamp: 15.05 + Double($0) * 0.1, points: $1)) }.isEmpty,
               "two fingers left by a three-finger touch are not an edge swipe")
        _ = edges.process(TouchFrame(timestamp: 15.5, points: []))
        // A three-finger swipe ending at an edge is still only that swipe.
        _ = edges.process(TouchFrame(timestamp: 16, points: horizontalPoints(3, 0.3)))
        let threeToEdge = [edges.process(TouchFrame(timestamp: 16.2, points: horizontalPoints(3, 0.96)))]
            + [two(0.96, 0.15), two(0.8, 0.15)].enumerated().map { edges.process(TouchFrame(timestamp: 16.25 + Double($0) * 0.1, points: $1)) }
        expect(threeToEdge.compactMap { $0 }.map(\.0) == [3], "fingers left by a three-finger swipe start no edge swipe")
        _ = edges.process(TouchFrame(timestamp: 16.6, points: []))
        expect(edgeSwipe(&edges, at: 17, [two(0.95, 0.5), two(0.8, 0.5)]).map(\.1) == [.left], "edge swipes still fire after other gestures")
        _ = edges.process(TouchFrame(timestamp: 18, points: points(3, 0.4)))
        expect(edges.process(TouchFrame(timestamp: 18.2, points: points(3, 0.56)))?.1 == .up, "three-finger swipes still fire after an edge swipe")
        expect(EdgeSwipeRecognizer.edges(at: MTPoint(x: 0.95, y: 0.95)) == [.left, .down], "a corner offers both of its edges")
        expect(EdgeSwipeRecognizer.edges(at: MTPoint(x: 0.5, y: 0.5)).isEmpty, "mid-trackpad is no edge")

        let missingShortcut = GestureDefaults.all.first { $0.id == "5-pinch" }
        expect(missingShortcut?.shortcut == nil && missingShortcut?.enabled == false && missingShortcut?.sentShortcut == nil,
               "the pinch ships off and without an action")
        expect(GestureDefaults.all.first { $0.id == "5-spread" }.map { !$0.enabled && $0.shortcut == nil } == true,
               "the spread ships off and without an action")
        expect(GestureDefaults.all.filter(\.isEdgeSwipe).map(\.id) == ["2-left", "2-right", "2-down", "2-up"]
                && GestureDefaults.all.filter(\.isEdgeSwipe).allSatisfy { !$0.enabled && $0.shortcut == nil },
               "the four edge swipes ship off and without an action")
        expect(GestureDefaults.all.filter(\.isEdgeSwipe).map(\.rowTitle) == ["Swipe left from the right edge", "Swipe right from the left edge",
                                                                              "Swipe down from the top edge", "Swipe up from the bottom edge"],
               "edge swipes name the edge they start from")
        expect(GestureDefaults.all.first { $0.id == "4-up" }?.rowTitle == "Swipe up" && GestureDefaults.all.first { $0.id == "5-spread" }?.rowTitle == "Spread",
               "other rows keep their names")
        expect(GestureDefaults.all.first { $0.id == "5-pinch" }?.title == "5-finger pinch"
                && GestureDefaults.all.first { $0.id == "3-up" }?.title == "3-finger swipe up", "gestures name themselves")

        // Conflicts inside ArfanMenu3: the shipped defaults stay quiet, and a
        // five-finger gesture compares with every enabled gesture.
        let hyperT = KeyShortcut(keyCode: 17, modifiers: .maskCommand)
        var conflicting = GestureDefaults.all
        expect(conflicting.allSatisfy { StateSnapshot.gestureConflict($0, in: conflicting, reserved: []) == nil },
               "the default gestures do not conflict")
        if let index = conflicting.firstIndex(where: { $0.id == "5-pinch" }) {
            conflicting[index].shortcut = hyperT
            expect(StateSnapshot.gestureConflict(conflicting[index], in: conflicting, reserved: []) == "⌘T is also sent by 4-finger swipe up.",
                   "a pinch sharing a swipe's chord is flagged")
            expect(StateSnapshot.gestureConflict(conflicting[4], in: conflicting, reserved: []) == nil,
                   "a disabled pinch does not flag the swipe")
            conflicting[index].enabled = true
            expect(StateSnapshot.gestureConflict(conflicting[4], in: conflicting, reserved: []) == "⌘T is also sent by 5-finger pinch.",
                   "an enabled pinch flags the swipe that shares its chord")
            conflicting[index].builtInAction = .quickPanel
            expect(StateSnapshot.gestureConflict(conflicting[4], in: conflicting, reserved: []) == nil,
                   "a pinch running a built-in action sends no chord")
        }
        if let pinchIndex = conflicting.firstIndex(where: { $0.id == "5-pinch" }),
           let spreadIndex = conflicting.firstIndex(where: { $0.id == "5-spread" }) {
            conflicting[pinchIndex].builtInAction = nil
            conflicting[pinchIndex].shortcut = KeyShortcut(keyCode: 40, modifiers: .maskCommand)
            conflicting[spreadIndex].shortcut = KeyShortcut(keyCode: 40, modifiers: .maskCommand)
            conflicting[spreadIndex].enabled = true
            expect(StateSnapshot.gestureConflict(conflicting[spreadIndex], in: conflicting, reserved: []) == "⌘K is also sent by 5-finger pinch.",
                   "pinch and spread sharing a chord are flagged")
            expect(StateSnapshot.gestureConflict(conflicting[spreadIndex], in: conflicting, reserved: [KeyShortcut(keyCode: 40, modifiers: .maskCommand)]) != nil,
                   "a gesture conflict outranks a script hotkey")
            conflicting[pinchIndex].enabled = false
            expect(StateSnapshot.gestureConflict(conflicting[spreadIndex], in: conflicting, reserved: [KeyShortcut(keyCode: 40, modifiers: .maskCommand)])
                    == "This hotkey is assigned to a script shortcut.", "a spread on a script's hotkey is flagged")
        }
        // An edge swipe, like a pinch, compares with every finger count.
        if let edgeIndex = conflicting.firstIndex(where: { $0.id == "2-left" }),
           let threeRight = conflicting.firstIndex(where: { $0.id == "3-right" }) {
            conflicting[edgeIndex].shortcut = KeyShortcut(keyCode: 48, modifiers: .maskControl)
            expect(StateSnapshot.gestureConflict(conflicting[threeRight], in: conflicting, reserved: []) == nil, "a disabled edge swipe flags nothing")
            conflicting[edgeIndex].enabled = true
            expect(StateSnapshot.gestureConflict(conflicting[edgeIndex], in: conflicting, reserved: []) == "⌃Tab is also sent by 3-finger swipe right and 4-finger swipe right.",
                   "an edge swipe sharing the swipes' chord names both")
            expect(StateSnapshot.gestureConflict(conflicting[threeRight], in: conflicting, reserved: []) == "⌃Tab is also sent by 2-finger swipe left from the right edge.",
                   "a swipe names the edge swipe sharing its chord")
        }

        #if SELFTEST
        // A gesture that sends a chord without Accessibility asks for it,
        // at most once in the prompt interval, and sends nothing. Nothing
        // here posts a key: the permission is reported missing.
        var promptDefinitions = GestureDefaults.all
        let gestureEngine = GestureEngine { promptDefinitions }
        var prompts = 0, feedback = 0, builtIns: [BuiltInAction] = []
        gestureEngine.accessibilityTrusted = { false }
        gestureEngine.accessibilityRequiredHandler = { prompts += 1 }
        gestureEngine.feedbackHandler = { _ in feedback += 1 }
        gestureEngine.runActionHandler = { if case .builtIn(let action) = $0 { builtIns.append(action) } }
        func swipeLeft(at time: Double, uptime: TimeInterval) {
            gestureEngine.processForTesting(TouchFrame(timestamp: time, points: horizontalPoints(3, 0.7), uptime: uptime))
            gestureEngine.processForTesting(TouchFrame(timestamp: time + 0.2, points: horizontalPoints(3, 0.52), uptime: uptime + 0.2))
            gestureEngine.processForTesting(TouchFrame(timestamp: time + 0.25, points: [], uptime: uptime + 0.25))
        }
        swipeLeft(at: 1, uptime: 100)
        expect(prompts == 1 && feedback == 0, "a shortcut gesture without Accessibility asks for it and reports nothing as sent")
        swipeLeft(at: 2, uptime: 101)
        swipeLeft(at: 3, uptime: 100 + GestureEngine.accessibilityPromptInterval - 1)
        expect(prompts == 1, "later gestures inside the interval do not ask again")
        swipeLeft(at: 4, uptime: 100 + GestureEngine.accessibilityPromptInterval + 1)
        expect(prompts == 2, "a gesture after the interval asks again")
        if let index = promptDefinitions.firstIndex(where: { $0.id == "3-left" }) { promptDefinitions[index].builtInAction = .launcher }
        swipeLeft(at: 5, uptime: 1000)
        expect(builtIns == [.launcher] && feedback == 1 && prompts == 2, "a built-in action needs no Accessibility and never asks")
        #endif

        // macOS's own gestures, from fixed preference values: nothing is read
        // from or written to this Mac's trackpad settings.
        func systemGestures(_ values: [String: Int], major: Int = 27) -> SystemTrackpadGestures {
            SystemTrackpadGestures.read(majorVersion: major) { key, domain in values["\(domain) \(key)"].map { NSNumber(value: $0) } }
        }
        let trackpad = "com.apple.AppleMultitouchTrackpad TrackpadFiveFingerPinchGesture"
        let bluetooth = "com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadFiveFingerPinchGesture"
        let shipped = SystemTrackpadGestures(pinch: "Apps", spread: "Show Desktop", rightEdge: "Notification Center", pageSwipe: "Swipe between pages")
        expect(systemGestures([:]) == shipped, "absent keys mean every system gesture is on, as shipped")
        expect(systemGestures([:], major: 15).pinch == "Launchpad", "before macOS 26 the pinch opens Launchpad")
        expect(systemGestures([trackpad: 0, bluetooth: 0]).pinch == nil && systemGestures([trackpad: 0, bluetooth: 0]).spread == nil,
               "the five-finger pinch switch turns both off")
        expect(systemGestures([trackpad: 0, bluetooth: 2]).pinch == "Apps", "either trackpad domain turning it on counts")
        expect(systemGestures([trackpad: 2, "com.apple.dock showSpotlightGestureEnabled": 0]).pinch == nil
                && systemGestures([trackpad: 2, "com.apple.dock showSpotlightGestureEnabled": 0]).spread == "Show Desktop",
               "turning off Apps leaves Show Desktop")
        expect(systemGestures(["com.apple.dock showLaunchpadGestureEnabled": 0], major: 15).pinch == nil, "the older Launchpad key is read too")
        expect(systemGestures(["com.apple.dock showDesktopGestureEnabled": 0]).spread == nil, "turning off Show Desktop leaves Apps")
        let rightEdgeKey = "TrackpadTwoFingerFromRightEdgeSwipeGesture"
        let edgeOff = systemGestures(["com.apple.AppleMultitouchTrackpad \(rightEdgeKey)": 0, "com.apple.driver.AppleBluetoothMultitouch.trackpad \(rightEdgeKey)": 0])
        expect(edgeOff.rightEdge == nil && edgeOff.pinch == "Apps", "turning off Notification Center's edge swipe leaves the pinch")
        expect(systemGestures(["com.apple.AppleMultitouchTrackpad \(rightEdgeKey)": 3]).rightEdge == "Notification Center", "the edge swipe's on value is read")
        expect(systemGestures(["\(SystemTrackpadGestures.globalDomain) AppleEnableSwipeNavigateWithScrolls": 0]).pageSwipe == nil,
               "page swiping set to three fingers or off is read")
        expect(StateSnapshot.systemGestureConflict(GestureDefaults.all.first { $0.id == "5-pinch" }!, system: shipped)?.hasPrefix("macOS uses this for Apps, so both run.") == true,
               "the pinch row names macOS's Apps gesture")
        expect(StateSnapshot.systemGestureConflict(GestureDefaults.all.first { $0.id == "5-spread" }!, system: shipped)?.hasPrefix("macOS uses this for Show Desktop") == true,
               "the spread row names macOS's Show Desktop gesture")
        expect(StateSnapshot.systemGestureConflict(GestureDefaults.all[0], system: shipped) == nil, "three-finger swipes carry no system note")
        expect(StateSnapshot.systemGestureConflict(GestureDefaults.all.first { $0.id == "5-pinch" }!, system: SystemTrackpadGestures()) == nil,
               "no note while macOS's gesture is off")
        let rightEdgeRow = GestureDefaults.all.first { $0.id == "2-left" }!, leftEdgeRow = GestureDefaults.all.first { $0.id == "2-right" }!
        expect(StateSnapshot.systemGestureConflict(rightEdgeRow, system: shipped)?.hasPrefix("macOS uses this for Notification Center, so both run.") == true,
               "the right-edge row names Notification Center")
        expect(StateSnapshot.systemGestureConflict(rightEdgeRow, system: edgeOff)?.hasPrefix("macOS uses this for Swipe between pages") == true,
               "without Notification Center, the right-edge row names page swiping")
        expect(StateSnapshot.systemGestureConflict(leftEdgeRow, system: shipped)?.hasPrefix("macOS uses this for Swipe between pages") == true,
               "the left-edge row names page swiping")
        expect(StateSnapshot.systemGestureConflict(leftEdgeRow, system: SystemTrackpadGestures(rightEdge: "Notification Center")) == nil,
               "Notification Center does not overlap the left edge")
        expect(["2-down", "2-up"].allSatisfy { id in StateSnapshot.systemGestureConflict(GestureDefaults.all.first { $0.id == id }!, system: shipped) == nil },
               "the top and bottom edges carry no system note")

        // macOS's own keyboard shortcuts, from fixed values: nothing is read from this Mac.
        func symbolic(_ enabled: Int, _ parameters: [Int]? = nil) -> [String: Any] {
            var entry: [String: Any] = ["enabled": NSNumber(value: enabled)]
            if let parameters { entry["value"] = ["parameters": parameters.map { NSNumber(value: $0) }, "type": "standard"] }
            return entry
        }
        let controlLeft = KeyShortcut(keyCode: 123, modifiers: .maskControl), controlRight = KeyShortcut(keyCode: 124, modifiers: .maskControl)
        let spotlight = KeyShortcut(keyCode: 49, modifiers: .maskCommand)
        let freshShortcuts = SystemKeyboardShortcuts.read(symbolicHotKeys: nil)
        expect(freshShortcuts.shortcuts[controlLeft] == .init(name: "Move left a space") && freshShortcuts.shortcuts[controlRight] == .init(name: "Move right a space"),
               "⌃← and ⌃→ move a space until changed")
        expect(freshShortcuts.shortcuts[spotlight] == .init(name: "Show Spotlight search"), "⌘Space is Spotlight's")
        expect(freshShortcuts.shortcuts[KeyShortcut(keyCode: 18, modifiers: .maskControl)] == nil, "Switch to Desktop 1 ships off")
        expect(SystemKeyboardShortcuts.read(symbolicHotKeys: ["81": symbolic(1)]).shortcuts[controlRight]?.name == "Move right a space",
               "an entry turned on with no chord of its own keeps the shipped one")
        expect(SystemKeyboardShortcuts.read(symbolicHotKeys: ["81": symbolic(0)]).shortcuts[controlRight] == nil, "a shortcut turned off is not reported")
        // Arrows are saved with Fn and the numeric-pad flag; the chord is looked up without them.
        // A Globe-key shortcut is saved with Fn on a key that sends none, so no sent chord reaches it.
        let movedSpace = SystemKeyboardShortcuts.read(symbolicHotKeys: ["81": symbolic(1, [65535, 124, 0xAC_0000]), "164": symbolic(1, [65535, 65535, 0]),
                                                                        "200": symbolic(1, [107, 40, 0x10_0000]), "201": symbolic(1, [113, 12, 0x84_0000])])
        expect(movedSpace.shortcuts[controlRight] == nil
                && movedSpace.shortcuts[KeyShortcut(keyCode: 124, modifiers: [.maskControl, .maskAlternate])] == .init(name: "Move right a space"),
               "a moved shortcut is read at its new chord, without Fn")
        expect(movedSpace.shortcuts[KeyShortcut(keyCode: 40, modifiers: .maskCommand)] == .init(name: nil)
                && movedSpace.shortcuts.count == freshShortcuts.shortcuts.count + 1,
               "an unnamed shortcut is reported, and one with no key or with a Globe-key Fn is not")
        var spaceRow = GestureDefaults.all[0]
        spaceRow.shortcut = controlRight
        expect(StateSnapshot.systemShortcutNote(spaceRow, system: freshShortcuts)
                == "⌃→ runs macOS's Move right a space, so macOS takes it and the front app never gets it.",
               "a gesture on ⌃→ says macOS moves a space")
        // Sent chords carry what the keyboard adds, so macOS's own shortcuts on arrows and F-keys match.
        expect(ShortcutSender.flags(for: controlRight) == [.maskControl, .maskSecondaryFn, .maskNumericPad], "⌃→ is sent with Fn and the numeric-pad flag, as typed")
        expect(ShortcutSender.flags(for: KeyShortcut(keyCode: 103, modifiers: .maskCommand)) == [.maskCommand, .maskSecondaryFn], "⌘F11 is sent with Fn")
        expect(ShortcutSender.flags(for: KeyShortcut(keyCode: 115, modifiers: .maskCommand)) == [.maskCommand, .maskSecondaryFn], "⌘Home is sent with Fn")
        expect(ShortcutSender.flags(for: spotlight) == .maskCommand && ShortcutSender.flags(for: KeyShortcut(keyCode: 17, modifiers: .maskCommand)) == .maskCommand,
               "letters and Space are sent with their modifiers alone")
        expect(KeyShortcut(keyCode: 124, modifiers: ShortcutSender.flags(for: controlRight)) == controlRight, "the added flags never change which chord it is")
        spaceRow.shortcut = spotlight
        expect(StateSnapshot.systemShortcutNote(spaceRow, system: freshShortcuts)
                == "⌘Space runs macOS's Show Spotlight search, so macOS takes it and the front app never gets it.",
               "a gesture on ⌘Space says macOS takes it")
        spaceRow.shortcut = KeyShortcut(keyCode: 40, modifiers: .maskCommand)
        expect(StateSnapshot.systemShortcutNote(spaceRow, system: movedSpace)?.hasPrefix("⌘K runs a macOS keyboard shortcut, so macOS takes it") == true,
               "an unnamed shortcut still reads as a sentence")
        expect(StateSnapshot.systemShortcutNote(GestureDefaults.all[0], system: freshShortcuts) == nil, "a chord macOS leaves alone carries no note")
        spaceRow.builtInAction = .launcher
        expect(StateSnapshot.systemShortcutNote(spaceRow, system: movedSpace) == nil, "a gesture that sends no chord carries no note")

        // Recording a hotkey pauses macOS's own shortcuts and always restores them.
        // The pause here is a counter, so this Mac's shortcuts are never touched.
        var paused = 0, resumed = 0
        let pauseToken = UnsafeMutableRawPointer(bitPattern: 0x1)!
        let appNotices = NotificationCenter()
        var capture: HotkeyCapture? = HotkeyCapture(pause: { paused += 1; return pauseToken }, resume: { _ in resumed += 1 }, notifications: appNotices)
        var replies: [KeyShortcut?] = []
        capture?.begin(in: nil) { replies.append($0) }
        expect(paused == 1 && resumed == 0 && capture?.isRecording == true, "recording pauses macOS's shortcuts")
        capture?.cancel()
        capture?.cancel()
        expect(resumed == 1 && replies.count == 1 && replies[0] == nil, "cancelling restores them once and replies nil")
        capture?.begin(in: nil) { replies.append($0) }
        capture?.begin(in: nil) { replies.append($0) }
        expect(paused == 3 && resumed == 2 && replies.count == 2, "a new recording ends the one before it")
        appNotices.post(name: NSApplication.didResignActiveNotification, object: nil)
        expect(resumed == 3 && replies.count == 3 && capture?.isRecording == false, "another app coming forward ends the recording")
        capture?.begin(in: nil) { replies.append($0) }
        appNotices.post(name: NSApplication.willTerminateNotification, object: nil)
        expect(resumed == 4 && replies.count == 4, "quitting restores them")
        capture?.begin(in: nil) { replies.append($0) }
        capture = nil
        expect(paused == 5 && resumed == 5, "a capture released mid-recording restores them")
        appNotices.post(name: NSApplication.didResignActiveNotification, object: nil)
        expect(resumed == 5, "a finished recording stops listening")
        let unpaused = HotkeyCapture(pause: { nil }, resume: { _ in resumed += 1 }, notifications: appNotices)
        unpaused.begin(in: nil) { _ in }
        unpaused.cancel()
        expect(resumed == 5, "a pause that gave no token is not undone")
        let arrow = HotkeyCapture.shortcut(keyCode: 124, flags: [.control, .function, .numericPad])
        expect(arrow == controlRight && arrow.modifiers == .maskControl && arrow.displayName == "⌃→", "⌃→ records as Control and →, without Fn")
        expect(HotkeyCapture.shortcut(keyCode: 123, flags: [.control, .function, .numericPad, .capsLock]).displayName == "⌃←", "⌃← shows as ⌃←")
        let fnSpace = HotkeyCapture.shortcut(keyCode: 49, flags: [.function])
        expect(fnSpace.isValid && fnSpace.modifiers == .maskSecondaryFn && fnSpace.displayName == "fn Space", "fn-Space records as fn and Space")
        expect(fnSpace != KeyShortcut(keyCode: 49, modifiers: []) && KeyShortcut(keyCode: 49, modifiers: [.maskSecondaryFn, .maskAlternate]) != KeyShortcut(keyCode: 49, modifiers: .maskAlternate),
               "fn-Space is its own shortcut, apart from Space and ⌥Space")
        expect((try? JSONDecoder().decode(KeyShortcut.self, from: JSONEncoder().encode(fnSpace))) == fnSpace, "fn-Space is saved and read back")
        expect(HotkeyCapture.shortcut(keyCode: 122, flags: [.command, .function]).displayName == "⌘F1", "F-keys still drop the fn they always carry")
        expect(HotkeyCapture.shortcut(keyCode: 76, flags: [.command, .function]) == KeyShortcut(keyCode: 76, modifiers: .maskCommand), "a laptop's fn-Return still matches a saved ⌘Enter")

        let invalid = KeyShortcut(keyCode: 200, modifiers: [])
        expect(!invalid.isValid, "rejects empty/invalid shortcuts")
        expect(GestureDefaults.all.count == 14, "ships fourteen defaults")
        expect(Set(GestureDefaults.all.map(\.id)).count == 14, "default gestures are unique")
        let gestureMap = Dictionary(uniqueKeysWithValues: GestureDefaults.all.map { ($0.id, $0.shortcut?.displayName) })
        expect(gestureMap["3-up"] == "⌃⌥⇧⌘1", "three-finger up uses Hyper-1")
        expect(gestureMap["3-down"] == "⌃⌥⇧⌘E", "three-finger down uses Hyper-E")
        expect(gestureMap["3-left"] == "⌃⇧Tab" && gestureMap["4-left"] == "⌃⇧Tab", "horizontal left gestures use Control-Shift-Tab")
        expect(gestureMap["3-right"] == "⌃Tab" && gestureMap["4-right"] == "⌃Tab", "horizontal right gestures use Control-Tab")
        expect(GestureDefaults.all.filter { $0.fingerCount == 4 && [.left, .right].contains($0.direction) }.allSatisfy(\.enabled), "four-finger horizontal defaults are enabled")

        let gestureSuiteName = "ArfanMenu3GestureSelfTest.\(UUID().uuidString)"
        if let gestureDefaults = UserDefaults(suiteName: gestureSuiteName) {
            var legacyGestures = GestureDefaults.all
            legacyGestures[0].shortcut = KeyShortcut(keyCode: 22, modifiers: [.maskControl, .maskAlternate])
            legacyGestures[6].enabled = false
            gestureDefaults.set(try? JSONEncoder().encode(legacyGestures), forKey: "gestureDefinitions")
            let migratedSettings = AppSettings(defaults: gestureDefaults)
            expect(migratedSettings.gestures.first { $0.id == "3-up" }?.shortcut?.displayName == "⌃⌥⇧⌘1", "existing gesture settings migrate to Hyper-1")
            expect(migratedSettings.gestures.first { $0.id == "4-left" }?.enabled == true, "existing four-finger horizontal settings migrate enabled")
            expect(gestureDefaults.integer(forKey: "gestureDefaultsVersion") == GestureDefaults.version, "gesture migration is versioned")
            expect(migratedSettings.shortcutPanelHotkey == AppSettings.defaultShortcutPanelHotkey, "Quick Panel defaults to Hyper-1")
            expect(migratedSettings.shortcutPanelHotkey == migratedSettings.gestures.first { $0.id == "3-up" }?.shortcut, "three-finger up triggers the Quick Panel default")
            expect(migratedSettings.gestureNotificationsEnabled, "gesture notifications default on")
            expect(migratedSettings.superKeyNotificationsEnabled, "SuperKey notifications default on")
            expect(migratedSettings.openWindowAtStartup, "Window opens at startup by default")
            migratedSettings[.openWindowAtStartup] = false
            migratedSettings.gestureNotificationsEnabled = false
            migratedSettings.superKeyNotificationsEnabled = false
            let reloadedSettings = AppSettings(defaults: gestureDefaults)
            expect(!reloadedSettings.openWindowAtStartup, "disabled startup Window preference persists")
            expect(!reloadedSettings.gestureNotificationsEnabled, "disabled gesture notification preference persists")
            expect(!reloadedSettings.superKeyNotificationsEnabled, "disabled SuperKey notification preference persists")
            reloadedSettings.configureHotCornerDefaults()
            expect(reloadedSettings.hotCorners.allSatisfy { !$0.isConfigured }, "every Hot Corner defaults empty")
            expect(!(migratedSettings.gestures.first { $0.id == "3-up" }?.enabled ?? true), "three-finger up defaults off")
            expect(!(migratedSettings.gestures.first { $0.id == "3-down" }?.enabled ?? true), "three-finger down defaults off")
            gestureDefaults.removePersistentDomain(forName: gestureSuiteName)
        } else { failures.append("creates isolated gesture defaults") }

        // A list saved by 1.5.0 has eight swipes and no five-finger gestures.
        let swipesSuiteName = "ArfanMenu3GestureSelfTest.\(UUID().uuidString)"
        if let swipesDefaults = UserDefaults(suiteName: swipesSuiteName) {
            var saved = Array(GestureDefaults.all.prefix(8))
            saved[4].shortcut = KeyShortcut(keyCode: 40, modifiers: [.maskCommand, .maskShift])
            saved[4].scriptShortcutID = UUID()
            swipesDefaults.set(try? JSONEncoder().encode(saved), forKey: "gestureDefinitions")
            swipesDefaults.set(GestureDefaults.version, forKey: "gestureDefaultsVersion")
            let loaded = AppSettings(defaults: swipesDefaults).gestures
            expect(Array(loaded.prefix(8)) == saved, "saved swipes load unchanged beside the new gestures")
            expect(loaded.map(\.id).suffix(6) == ["5-pinch", "5-spread", "2-left", "2-right", "2-down", "2-up"],
                   "saved lists gain the pinch, the spread and the edge swipes")
            expect(loaded.suffix(6).allSatisfy { !$0.enabled && $0.shortcut == nil }, "added gestures stay off with no action")
            if let data = try? JSONEncoder().encode(loaded) {
                let reloaded = try? JSONDecoder().decode([GestureDefinition].self, from: data)
                expect(reloaded == loaded, "a gesture without a chord round-trips")
            }
            swipesDefaults.removePersistentDomain(forName: swipesSuiteName)
        } else { failures.append("creates isolated swipe defaults") }

        var superKey = SuperKeyState()
        expect(superKey.triggerChanged(isDown: true).isEmpty, "SuperKey begins without emitting modifiers")
        expect(superKey.triggerChanged(isDown: true).isEmpty, "duplicate trigger down is ignored")
        expect(superKey.primaryInputBegan() == [.modifiersDown], "SuperKey emits modifier-down before primary input")
        expect(superKey.primaryInputBegan().isEmpty, "SuperKey repeat does not duplicate modifier-down")
        expect(superKey.triggerChanged(isDown: false) == [.modifiersUp], "SuperKey emits one balanced modifier-up")
        expect(superKey.triggerChanged(isDown: false).isEmpty, "duplicate trigger up is ignored")
        expect(superKey.triggerChanged(isDown: true).isEmpty && superKey.triggerChanged(isDown: false) == [.soloTrigger], "solo trigger performs its normal action")
        expect(superKey.triggerChanged(isDown: true).isEmpty && superKey.primaryInputBegan() == [.modifiersDown] && superKey.cancel() == [.modifiersUp], "SuperKey cancellation releases active modifiers")

        expect(WindowOrderManager.cycleIndex(count: 2, focusedIndex: nil, backwards: false) == 0, "window cycle begins at zero")
        expect(WindowOrderManager.cycleIndex(count: 2, focusedIndex: 0, backwards: false) == 1, "window cycle advances from focus")
        expect(WindowOrderManager.cycleIndex(count: 2, focusedIndex: 1, backwards: false) == 0, "window cycle wraps")
        do {
            let order = ["a", "b", "c", "d", "e"], now = Date()
            let at = { (w: String) in order.firstIndex(of: w) }
            let recent = (pid: Int32(1), raised: "c", left: Optional("b"), at: now)
            expect(AppWindowManager.cycleStart(focused: "b", last: recent, now: now, index: at) == 2, "quick press past a stale focus goes on from the raised window")
            expect(AppWindowManager.cycleStart(focused: nil, last: recent, now: now, index: at) == 2, "quick press with no focus goes on from the raised window")
            expect(AppWindowManager.cycleStart(focused: "e", last: recent, now: now, index: at) == 4, "a window clicked since wins")
            expect(AppWindowManager.cycleStart(focused: "b", last: recent, now: now.addingTimeInterval(5), index: at) == 1, "a slow press trusts the focus")
        }
        expect(AppWindowManager.isStandardWindow(role: "AXWindow", subrole: "AXStandardWindow")
               && AppWindowManager.isStandardWindow(role: "AXWindow", subrole: nil)
               && !AppWindowManager.isStandardWindow(role: "AXWindow", subrole: "AXFloatingWindow")
               && !AppWindowManager.isStandardWindow(role: "AXSheet", subrole: nil),
               "window cycling keeps standard windows and skips panels and sheets")

        let fixedDate = Date(timeIntervalSince1970: 1_725_545_640)
        expect(ScriptShortcut.defaultName(at: fixedDate).hasPrefix("shortcut-"), "shortcut names use the corrected prefix")
        expect(ScriptLanguage.zsh.sample.contains("Hello from ArfanMenu3"), "zsh template is present")
        expect(ScriptLanguage.appleScript.sample.contains("Finder"), "AppleScript template is present")
        expect(ScriptLanguage.python.arguments == ["uv", "run", "python", "-"], "Python runs through uv")
        expect(ScriptLanguage.python.sample.contains("via uv"), "Python template is present")
        expect(ScriptLanguage.sourceAfterChanging(from: .appleScript, to: .zsh, currentSource: ScriptLanguage.appleScript.sample) == ScriptLanguage.zsh.sample, "language change replaces an untouched template")
        expect(ScriptLanguage.sourceAfterChanging(from: .appleScript, to: .zsh, currentSource: "custom") == "custom", "language change preserves edited source")

        let testRoot = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanMenu3SelfTest-\(UUID().uuidString)", isDirectory: true)
        let libraryURL = testRoot.appendingPathComponent("library.json")
        let suiteName = "ArfanMenu3SelfTest.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suiteName) {
            let library = ShortcutLibrary(fileURL: libraryURL, defaults: defaults, now: { fixedDate })
            expect(library.shortcuts.count == 7, "shortcut library seeds seven defaults once")
            let mixed = library.shortcuts.first { $0.name == "Zsh Language Mix" }
            expect(mixed?.language == .zsh && mixed?.source.contains("osascript -l JavaScript") == true && mixed?.source.contains("uv run python") == true, "mixed-language Zsh example includes AppleScript, Python, and JavaScript")
            expect(library.shortcuts.contains { $0.name == "resize1" }, "resize1 window shortcut is present")
            let exportedLibrary = try? library.exportData()
            expect(exportedLibrary != nil, "shortcut library exports as JSON")
            if let first = library.shortcuts.first { library.delete(id: first.id) }
            let reloaded = ShortcutLibrary(fileURL: libraryURL, defaults: defaults, now: { fixedDate })
            expect(reloaded.shortcuts.count == 6, "deleted seeded shortcuts stay deleted")
            expect(reloaded.shortcuts.map(\.order) == Array(0..<reloaded.shortcuts.count), "shortcut ordering survives persistence")
            if let exportedLibrary { try? reloaded.importData(exportedLibrary) }
            let importedReload = ShortcutLibrary(fileURL: libraryURL, defaults: defaults, now: { fixedDate })
            expect(importedReload.shortcuts.count == 7, "imported shortcut library replaces and persists all shortcuts")
            try? Data("not json".utf8).write(to: libraryURL, options: .atomic)
            let recovered = ShortcutLibrary(fileURL: libraryURL, defaults: defaults, now: { fixedDate })
            expect(recovered.shortcuts.isEmpty && recovered.loadError != nil, "malformed shortcut libraries recover with a diagnostic")
            defaults.removePersistentDomain(forName: suiteName)
        } else { failures.append("creates isolated shortcut defaults") }
        try? FileManager.default.removeItem(at: testRoot)

        let zsh = ScriptShortcut.new(at: fixedDate).with(language: .zsh, source: "printf '%s\\n' 'quotes \\\" and lines'\nprintf '%s' problem >&2\nexit 7")
        let zshResult = runScript(zsh)
        expect(zshResult?.stdout.contains("quotes") == true, "zsh captures stdout with quotes and newlines")
        expect(zshResult?.stderr == "problem", "zsh captures stderr")
        expect(zshResult?.exitCode == 7, "zsh reports nonzero exit status")

        let appleScript = ScriptShortcut.new(at: fixedDate).with(language: .appleScript, source: "return \"ArfanMenu3\"")
        expect(runScript(appleScript)?.stdout.contains("ArfanMenu3") == true, "AppleScript runs through stdin")

        let python = ScriptShortcut.new(at: fixedDate).with(language: .python, source: "print('ArfanMenu3 via uv')")
        expect(runScript(python)?.stdout.contains("ArfanMenu3 via uv") == true, "Python runs through uv and stdin")

        let cancellable = ScriptShortcut.new(at: fixedDate).with(language: .zsh, source: "while true; do :; done")
        let runner = ScriptRunner(); var cancelled: ScriptRunResult?
        runner.run(cancellable) { cancelled = $0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { runner.cancel(shortcutID: cancellable.id) }
        waitUntil { cancelled != nil }
        expect(cancelled?.wasCancelled == true, "running scripts can be cancelled")

        // Run pressed again while running: the replaced run ends silently and
        // must not clear the run that replaced it.
        let rerun = ScriptShortcut.new(at: fixedDate).with(language: .zsh, source: "while true; do :; done")
        let rerunner = ScriptRunner(); var rerunResults: [ScriptRunResult] = []
        rerunner.run(rerun) { rerunResults.append($0) }
        rerunner.run(rerun) { rerunResults.append($0) }
        let settled = Date().addingTimeInterval(0.3)
        waitUntil { Date() > settled }
        expect(rerunner.runningIDs.contains(rerun.id), "a replaced script run does not clear the newer run")
        rerunner.cancel(shortcutID: rerun.id)
        waitUntil { !rerunResults.isEmpty }
        expect(rerunResults.count == 1 && rerunResults.first?.wasCancelled == true, "only the current script run reports completion")

        let largeSource = "#!/bin/zsh\n" + String(repeating: "# padding past the pipe buffer\n", count: 4000) + "print large-ok"
        let large = ScriptShortcut.new(at: fixedDate).with(language: .zsh, source: largeSource)
        expect(runScript(large)?.stdout.contains("large-ok") == true, "a script larger than the pipe buffer runs")

        // --- Debug mode -----------------------------------------------------------

        let configDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let configURL = configDirectory.appendingPathComponent("config.yaml")
        if let debugDefaults = UserDefaults(suiteName: "ArfanMenu3Debug.\(UUID().uuidString)") {
            defer { try? FileManager.default.removeItem(at: configDirectory) }
            expect(!DebugMode.isEnabled(in: debugDefaults), "Debug is off by default")
            DebugMode.migrateConfigFile(at: configURL, into: debugDefaults)
            expect(!DebugMode.isEnabled(in: debugDefaults), "no config file leaves Debug off")
            try? FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
            try? "# ArfanMenu3 configuration.\ndebug: false\n".write(to: configURL, atomically: true, encoding: .utf8)
            DebugMode.migrateConfigFile(at: configURL, into: debugDefaults)
            expect(!DebugMode.isEnabled(in: debugDefaults) && !FileManager.default.fileExists(atPath: configURL.path),
                   "the default config file is retired without turning Debug on")
            try? "debug: true   # trailing comment\n".write(to: configURL, atomically: true, encoding: .utf8)
            DebugMode.migrateConfigFile(at: configURL, into: debugDefaults)
            expect(DebugMode.isEnabled(in: debugDefaults) && !FileManager.default.fileExists(atPath: configURL.path),
                   "debug: true in an old config file carries over to the defaults")
        }
        try? FileManager.default.removeItem(at: configDirectory)

        // --- Debug Log -------------------------------------------------------

        DebugLog.shared.clear()
        DebugLog.shared.log("selftest", "first")
        DebugLog.shared.log("selftest", "second")
        expect(DebugLog.shared.recent().first?.message == "second", "the Debug Log reads newest first")
        expect(DebugLog.shared.plainText.hasSuffix("second"), "the copied Debug Log reads oldest first")
        DebugLog.shared.clear()
        expect(DebugLog.shared.recent().isEmpty, "the Debug Log can be cleared")

        // --- Web Bridge ------------------------------------------------------

        let everyRequest: [(String, Any?)] = [
            ("settings.set", ["key": "dockWindowSort", "value": "layout"]),
            ("actions.chooseFile", nil),
            ("settings.set", ["key": "menuBarItems", "value": []]),
            ("appSwitcher.toggle", nil),
            ("appSwitcher.dismiss", nil),
            ("appSwitcher.dropTargets", ["targets": [["bundleID": "com.apple.Safari", "rect": ["x": 8, "y": 8, "width": 40, "height": 40]]]]),
            ("appSwitcher.hover", ["bundleID": "com.apple.Safari", "rect": ["x": 8, "y": 8, "width": 40, "height": 40]]),
            ("appSwitcher.settingsMenu", nil),
            ("appSwitcher.backgroundFile", nil),
            ("appSwitcher.backgroundURL", ["url": "https://example.com/image.png"]),
            ("appSwitcher.backgroundRemove", nil),
            ("appSwitcher.choose", ["excluding": false]),
            ("appSwitcher.addClickException", ["bundleID": "com.apple.Safari", "name": "Safari"]),
            ("appSwitcher.list", ["bundleID": "com.apple.Safari", "action": "up"]),
            ("appSwitcher.movePin", ["bundleID": "com.apple.Safari", "index": 0]),
            ("appSwitcher.sortPins", nil),
            ("launcher.sortPins", nil),
            ("appSwitcher.windows", ["bundleID": "com.apple.Safari", "pid": 42]),
            ("appSwitcher.action", ["bundleID": "com.apple.Safari", "pid": 42, "action": "showAll", "hidePrevious": false]),
            ("settings.set", ["key": "appSwitcherHotkey", "value": NSNull()]),
            ("state.get", nil),
            ("systemControls.set", ["kind": "volume", "value": 50]),
            ("settings.set", ["key": "middleClickEnabled", "value": true]),
            ("settings.set", ["key": "superKeyTrigger", "value": "fn"]),
            ("settings.set", ["key": "shortcutPanelHotkey", "value": NSNull()]),
            ("gestures.set", ["definitions": []]),
            ("gestures.restore", nil),
            ("hotCorners.set", ["definitions": []]),
            ("functionKeys.set", ["definitions": []]),
            ("permissions.openKeyboard", nil),
            ("superKey.reset", nil),
            ("permissions.request", nil),
            ("permissions.screenRecording", nil),
            ("permissions.watch", ["on": true]),
            ("permissions.relaunch", nil),
            ("permissions.relaunch", ["window": true]),
            ("permissions.show", nil),
            ("permissions.close", nil),
            ("permissions.openPrivacy", ["pane": "automation"]),
            ("settings.set", ["key": "windowCycleSort", "value": "stacks"]),
            ("permissions.openAccessibility", nil),
            ("permissions.openTrackpad", nil),
            ("hotkey.record", nil),
            ("hotkey.conflict", ["hotkey": ["keyCode": 18, "modifiers": 1_048_576]]),
            ("shortcuts.delete", ["id": UUID().uuidString]),
            ("shortcuts.duplicate", ["id": UUID().uuidString]),
            ("shortcuts.run", ["id": UUID().uuidString]),
            ("shortcuts.stop", ["id": UUID().uuidString]),
            ("shortcuts.togglePin", ["id": UUID().uuidString]),
            ("shortcuts.import", nil),
            ("shortcuts.export", nil),
            ("presets.launch", ["bundleID": "com.apple.Safari"]),
            ("presets.launchGroup", ["id": "daily"]),
            ("presets.groups.set", ["groups": [["id": "daily", "name": "Daily",
                                                "apps": [["bundleID": "com.apple.Safari", "name": "Safari"]]]]]),
            ("presets.chooseApps", ["groupID": "daily"]),
            ("presets.apps", nil),
            ("presets.quit", ["pid": 4242]),
            ("presets.windows", ["filter": "Safari"]),
            ("presets.appIcon", ["bundleID": "com.apple.Safari", "pointSize": 44]),
            ("presets.browsers", nil),
            ("presets.setBrowser", ["bundleID": "com.apple.Safari"]),
            ("window.open", ["name": "main", "route": "home"]),
            ("window.open", ["name": "presets"]),
            ("window.open", ["name": "shortcuts"]),
            ("quickPanel.open", nil),
            ("contextMenu.show", ["items": [["id": "pin", "title": "Pin", "symbol": "pin"], ["separator": true], ["id": "delete", "title": "Delete", "checked": false, "disabled": true]]]),
            ("symbol.image", ["name": "terminal", "pointSize": 15]),
            ("testpad.watch", ["name": "superkey", "on": true]),
            ("popover.height", ["height": 480]),
            ("popover.close", nil),
            ("quickPanel.close", nil),
            ("launcher.open", nil),
            ("launcher.close", nil),
            ("launcher.apps", nil),
            ("launcher.launch", ["id": "com.apple.Safari"]),
            ("launcher.reveal", ["id": "/Applications/No Bundle ID.app"]),
            ("launcher.edit", ["id": "com.apple.Safari", "action": "hide"]),
            ("launcher.movePin", ["id": "com.apple.Safari", "index": 2]),
            ("launcher.choosePins", nil),
            ("launcher.categories", ["categories": [["id": "first", "name": "First"]]]),
            ("launcher.pinCategory", ["id": "com.apple.Safari", "categoryID": "first"]),
            ("launcher.layout", ["width": 780, "height": 542, "surfaces": [["x": 0, "y": 72, "width": 780, "height": 470, "radius": 26]]]),
            ("settings.set", ["key": "launcherHotkey", "value": ["keyCode": 49, "modifiers": 524_288]]),
            ("debug.report", nil),
            ("debug.clear", nil),
            ("debug.copy", nil),
            ("feedback.open", nil),
            ("app.dragIcon", nil),
            ("permissions.openPrivacy", ["pane": "screenRecording"]),
            ("permissions.openPrivacy", ["pane": "accessibility"]),
            ("app.restart", nil),
            ("app.quit", nil),
            ("settings.export", nil),
            ("settings.export", ["format": "yaml", "parts": ["appPalette", "shortcuts"]]),
            ("settings.set", ["key": "backupFormat", "value": "yaml"]),
            ("settings.set", ["key": "appPalette", "value": ["placement": ["side": "top"], "display": "text", "apps": []]]),
            ("appPalette.addApps", nil),
            ("appPalette.addPreset", ["bundleID": "com.apple.finder"]),
            ("appPalette.resetActions", ["bundleID": "com.apple.finder"]),
            ("appPalette.menuItems", ["bundleID": "com.apple.finder"]),
            ("settings.import", nil),
            ("volume.set", ["bundleID": "com.apple.Music", "volume": 40, "muted": false]),
            ("volume.remove", ["bundleID": "com.apple.Music"]),
            ("volume.openPrivacy", nil),
            ("screenshots.take", nil),
            ("screenshots.chooseFolder", nil),
            ("screenshots.resetFolder", nil),
            ("screenshots.reveal", nil),
            ("screenshots.openPrivacy", nil),
            ("screenshots.playSound", nil),
            ("settings.set", ["key": "screenshotHotkey", "value": NSNull()]),
            ("settings.set", ["key": "screenshotOptions", "value": ["closeAction": "ask", "cardSize": "large", "cardSide": "left",
                                                                    "cardSeconds": 0, "format": "jpeg", "fileName": "{app} {date}"]]),
        ]
        for (type, payload) in everyRequest {
            expect((try? BridgeRequest.decode(type: type, payload: payload)) != nil, "bridge decodes \(type)")
        }

        let shortcutPayload = (try? JSONSerialization.jsonObject(
            with: StateSnapshot.encoder().encode(ScriptShortcut.new(at: fixedDate))))
        expect(shortcutPayload != nil, "a shortcut re-encodes as a bridge payload")
        if let shortcutPayload {
            expect((try? BridgeRequest.decode(type: "shortcuts.upsert", payload: ["shortcut": shortcutPayload])) != nil,
                   "bridge decodes shortcuts.upsert")
        }
        let gesturePayload = (try? JSONSerialization.jsonObject(
            with: StateSnapshot.encoder().encode(GestureDefaults.all))) as? [Any]
        if let gesturePayload,
           case .gesturesSet(let decodedGestures)? = try? BridgeRequest.decode(type: "gestures.set", payload: ["definitions": gesturePayload]) {
            expect(decodedGestures == GestureDefaults.all, "gesture definitions survive the bridge")
        } else { failures.append("gesture definitions survive the bridge") }

        expect((try? BridgeRequest.decode(type: "shortcuts.nuke", payload: nil)) == nil, "bridge rejects unknown types")
        expect((try? BridgeRequest.decode(type: "permissions.openPrivacy", payload: ["pane": "camera"])) == nil, "bridge rejects an unknown privacy pane")
        expect((try? BridgeRequest.decode(type: "permissions.watch", payload: ["on": "yes"])) == nil, "permissions.watch needs a Boolean")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "windowCycleSort", "value": "name"])) == nil, "window cycling offers only its four orders")
        if let introDefaults = UserDefaults(suiteName: "ArfanMenu3.SelfTest.PermissionIntro") {
            introDefaults.removePersistentDomain(forName: "ArfanMenu3.SelfTest.PermissionIntro")
            expect(PermissionIntro.shouldShow(accessibilityGranted: true, defaults: introDefaults), "the Permissions Page shows at first launch")
            PermissionIntro.markShown(defaults: introDefaults)
            expect(!PermissionIntro.shouldShow(accessibilityGranted: true, defaults: introDefaults), "the Permissions Page shows once when access is granted")
            expect(PermissionIntro.shouldShow(accessibilityGranted: false, defaults: introDefaults), "the Permissions Page shows at every launch without access")
            introDefaults.removePersistentDomain(forName: "ArfanMenu3.SelfTest.PermissionIntro")
        }
        let cascade = [CGPoint(x: 10, y: 40), CGPoint(x: 103, y: 103), CGPoint(x: 196, y: 166), CGPoint(x: 289, y: 229)]
        let row = [CGPoint(x: 45, y: 288), CGPoint(x: 118, y: 300), CGPoint(x: 210, y: 299), CGPoint(x: 311, y: 293)]
        expect(WindowOrderManager.geometricOrder(row + cascade, sort: .stacks) == [4, 5, 6, 7, 0, 1, 2, 3], "Stacks finishes the cascade, then the row")
        expect(WindowOrderManager.geometricOrder(row + cascade, sort: .layout) == [4, 0, 5, 1, 6, 2, 7, 3], "Left to right interleaves the two piles")
        // Tops 288 to 300 are one row, read left to right, not by a few points of height.
        expect(WindowOrderManager.geometricOrder(row + cascade, sort: .columns) == [4, 5, 6, 7, 0, 1, 2, 3], "Top to bottom reads a ragged row left to right")
        let ragged = [CGPoint(x: 300, y: 103), CGPoint(x: 10, y: 110), CGPoint(x: 600, y: 100), CGPoint(x: 20, y: 400)]
        expect(WindowOrderManager.geometricOrder(ragged, sort: .columns) == [1, 0, 2, 3], "Top to bottom bands tops within 24 points")
        expect(WindowOrderManager.geometricOrder([CGPoint(x: 100, y: 500), CGPoint(x: 110, y: 20), CGPoint(x: 400, y: 0)], sort: .layout) == [1, 0, 2],
               "Left to right reads lefts within 24 points top to bottom")
        expect(WindowOrderManager.samePlace(CGPoint(x: 10, y: 10), CGPoint(x: 11, y: 9)) && !WindowOrderManager.samePlace(CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 10))
               && WindowOrderManager.samePlace(nil, nil) && !WindowOrderManager.samePlace(nil, CGPoint.zero), "a window that moved is noticed")
        do {
            // What ⌘`, DockClick and App Switcher remember together: two windows, then a third opened to their left.
            var places: [String: CGPoint] = ["a": CGPoint(x: 100, y: 0), "b": CGPoint(x: 600, y: 0)]
            let position = { (window: String) in places[window] }
            let first = WindowOrderManager.remembered(["b", "a"], memory: nil, sort: .layout, position: position, same: ==)
            expect(first == ["a", "b"], "a first read orders windows by where they are")
            let memory = (order: first, places: first.map(position))
            places["c"] = CGPoint(x: 0, y: 0)
            expect(WindowOrderManager.remembered(["c", "b", "a"], memory: memory, sort: .layout, position: position, same: ==) == ["a", "b", "c"],
                   "a window opened since goes last while the others stay put")
            places["a"] = CGPoint(x: 900, y: 0)
            expect(WindowOrderManager.remembered(["c", "b", "a"], memory: memory, sort: .layout, position: position, same: ==) == ["c", "b", "a"],
                   "once a window has moved the order is read from positions again")
        }
        for key in ["warmScreenStrength", "oledDimmerStrength"] {
            expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": key, "value": 40])) != nil, "display strength accepts steps of ten")
            for invalid: Any in [-10, 110, true, "50", 40.5] {
                expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": key, "value": invalid])) == nil, "display strength rejects invalid values")
            }
        }
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "oledDimmerStrength", "value": 15])) != nil, "dimming supports fine safe steps")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "warmScreenStrength", "value": 15])) == nil, "warmth retains ten-point steps")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "oledDimmerStrength", "value": 100])) == nil, "dimming cannot completely black out displays")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "rootPassword", "value": true])) == nil, "bridge rejects unknown settings keys")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "middleClickEnabled", "value": "yes"])) == nil, "bridge rejects mistyped setting values")
        expect((try? BridgeRequest.decode(type: "shortcuts.delete", payload: ["id": "not-a-uuid"])) == nil, "bridge rejects malformed identifiers")
        expect((try? BridgeRequest.decode(type: "window.open", payload: ["name": "quickPanel"])) == nil, "bridge rejects unknown window names")
        expect((try? BridgeRequest.decode(type: "symbol.image", payload: ["name": "terminal", "pointSize": 4096])) == nil, "bridge rejects absurd symbol sizes")
        expect((try? BridgeRequest.decode(type: "presets.quit", payload: ["pid": 0])) == nil, "bridge rejects a zero process id")
        expect((try? BridgeRequest.decode(type: "presets.launch", payload: ["bundleID": ""])) == nil, "bridge rejects an empty bundle identifier")
        expect((try? BridgeRequest.decode(type: "presets.setBrowser", payload: ["bundleID": ""])) == nil, "bridge rejects a browser without a bundle identifier")
        expect((try? BridgeRequest.decode(type: "presets.setBrowser", payload: [:])) == nil, "bridge rejects a browser change with no browser")
        if case .presetsWindows(let filter)? = try? BridgeRequest.decode(type: "presets.windows", payload: [:]) {
            expect(filter.isEmpty, "an absent window filter means every app")
        } else {
            failures.append("presets.windows tolerates an absent filter")
        }

        let presetSuiteName = "ArfanMenu3PresetSelfTest.\(UUID().uuidString)"
        if let presetDefaults = UserDefaults(suiteName: presetSuiteName) {
            let presets = PresetSettings(defaults: presetDefaults)
            presets.launchGroups = [LaunchGroup(id: "work", name: "Work",
                                                apps: [LaunchApp(bundleID: "com.apple.Terminal", name: "Terminal")])]
            expect(PresetSettings(defaults: presetDefaults).launchGroups.first?.apps.first?.bundleID == "com.apple.Terminal",
                   "Launch Groups persist")
            presets.launchGroups = []
            expect(PresetSettings(defaults: presetDefaults).launchGroups.isEmpty,
                   "an emptied Launch Group list is not re-seeded")
            presetDefaults.removePersistentDomain(forName: presetSuiteName)
        }
        expect(ApplicationTool.guardedBundleIDs.contains("com.apple.finder"), "Finder is never quit from the Quit Apps page")
        expect((try? BridgeRequest.decode(type: "popover.height", payload: ["height": "tall"])) == nil, "bridge rejects a non-numeric popover height")
        expect((try? BridgeRequest.decode(type: "popover.height", payload: ["height": 9000])) == nil, "bridge rejects an absurd popover height")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "dockIconHidden", "value": true])) != nil, "settings.set accepts dockIconHidden")
        expect((try? BridgeRequest.decode(type: "contextMenu.show", payload: ["items": []])) == nil, "an empty context menu is rejected")
        expect((try? BridgeRequest.decode(type: "contextMenu.show", payload: ["items": [["separator": true]]])) == nil, "a context menu of separators alone is rejected")
        expect((try? BridgeRequest.decode(type: "contextMenu.show", payload: ["items": [["id": "", "title": "Run"]]])) == nil, "a context menu item needs an id")
        expect((try? BridgeRequest.decode(type: "contextMenu.show", payload: ["items": [["id": "run", "title": "Run"]]])) == .contextMenuShow([.init(id: "run", title: "Run")]), "a context menu item decodes")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "dockWindowSort", "value": "invalid"])) == nil, "rejects invalid DockClick window sort")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "dockIconMode", "value": "always"])) != nil, "settings.set accepts a Dock icon mode")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "dockIconMode", "value": "sometimes"])) == nil, "bridge rejects an unknown Dock icon mode")
        expect((try? BridgeRequest.decode(type: "window.open", payload: ["name": MainWindow.page])) != nil, "window.open accepts the window's own name")
        expect((try? BridgeRequest.decode(type: "window.open", payload: ["name": "elsewhere"])) == nil, "window.open rejects an unknown name")
        for name in ["settings", "presets", "shortcuts"] {
            expect((try? BridgeRequest.decode(type: "window.open", payload: ["name": name])) != nil, "window.open still accepts \(name)")
        }
        expect(["settings", "presets", "shortcuts"].allSatisfy { MainWindow.route(forName: $0) == $0 && MainWindow.routes.contains($0) },
               "the old window names route into the one window, each Section where it was left")
        expect(MainWindow.routes.contains("browser"), "the window can open at the Default browser Preset Page")
        expect(MainWindow.routes.contains("about") && MainWindow.routes.contains("launch"),
               "the one window carries every Sidebar route")
        expect(MainWindow.autosaveName == "Menu3.Main", "the window has its own frame autosave name")

        // --- Dock icon mode ---------------------------------------------------

        let dockSuite = "ArfanMenu3DockSelfTest.\(UUID().uuidString)"
        if let dockDefaults = UserDefaults(suiteName: dockSuite) {
            let dockSortSettings = AppSettings(defaults: dockDefaults)
            expect(dockSortSettings.dockWindowSort == .layout, "DockClick defaults to layout order")
            dockSortSettings.dockWindowSort = .name
            expect(AppSettings(defaults: dockDefaults).dockWindowSort == .name, "DockClick window sort persists")
            expect(AppSettings(defaults: dockDefaults).dockIconMode == .whileWindowOpen, "the Dock icon follows the windows by default")
            dockDefaults.removePersistentDomain(forName: dockSuite)
            dockDefaults.set(true, forKey: "dockIconHidden")
            let migrated = AppSettings(defaults: dockDefaults)
            expect(migrated.dockIconMode == .never && migrated.dockIconHidden, "a hidden Dock icon migrates to the never mode")
            expect(dockDefaults.string(forKey: "dockIconMode") == "never", "the migrated mode is written back")
            migrated.dockIconHidden = false
            expect(AppSettings(defaults: dockDefaults).dockIconMode == .whileWindowOpen, "the Dock icon switch writes the mode")
            migrated.dockIconMode = .always
            expect(AppSettings(defaults: dockDefaults).dockIconMode == .always && !migrated.dockIconHidden, "an explicit mode persists and reads as not hidden")
            migrated[.dockIconHidden] = true
            expect(migrated.dockIconMode == .never, "the bool key table reaches the Dock icon mode")
            for key in AppSettings.BoolKey.allCases {
                migrated[key] = true
                expect(migrated[key], "\(key.rawValue) is settable through its key")
            }
            dockDefaults.removePersistentDomain(forName: dockSuite)
        } else { failures.append("creates isolated dock defaults") }
        expect(DockIconMode.whileWindowOpen.policy(anyWindowVisible: true) == .regular
            && DockIconMode.whileWindowOpen.policy(anyWindowVisible: false) == .accessory
            && DockIconMode.never.policy(anyWindowVisible: true) == .accessory
            && DockIconMode.always.policy(anyWindowVisible: false) == .regular, "each Dock icon mode maps to one activation policy")
        expect((try? BridgeRequest.decode(type: "state.get", payload: nil)) == .stateGet, "state.get needs no payload")

        for kind in ["brightness", "volume"] {
            for value in [0, 50, 100] {
                expect((try? BridgeRequest.decode(type: "systemControls.set", payload: ["kind": kind, "value": value])) == .systemControlsSet(kind: kind, value: value), "hardware controls accept valid percentages")
            }
        }
        for value: Any in [-1, 101, 2.5, true, "50"] {
            expect((try? BridgeRequest.decode(type: "systemControls.set", payload: ["kind": "volume", "value": value])) == nil, "hardware controls reject invalid percentages")
        }
        expect((try? BridgeRequest.decode(type: "systemControls.set", payload: ["kind": "unknown", "value": 50])) == nil, "hardware controls reject unknown targets")

        for theme in AppTheme.allCases {
            expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "theme", "value": theme.rawValue])) == .settingsSet(key: "theme", value: .string(theme.rawValue)), "bridge accepts each theme")
        }
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "theme", "value": "unknown"])) == nil, "bridge rejects unknown themes")
        let themeSuite = "ArfanMenu3ThemeSelfTest.\(UUID().uuidString)"
        if let themeDefaults = UserDefaults(suiteName: themeSuite) {
            let settings = AppSettings(defaults: themeDefaults)
            expect(settings.theme == .liquid, "Liquid is the default theme")
            settings.theme = .classic
            expect(AppSettings(defaults: themeDefaults).theme == .classic, "theme choice persists")
            themeDefaults.set("unknown", forKey: "theme")
            expect(AppSettings(defaults: themeDefaults).theme == .liquid, "invalid saved themes fall back to Liquid")
            themeDefaults.removePersistentDomain(forName: themeSuite)
        }

        // --- State Snapshot ---------------------------------------------------

        let snapshotSuite = "ArfanMenu3SnapshotSelfTest.\(UUID().uuidString)"
        if let snapshotDefaults = UserDefaults(suiteName: snapshotSuite) {
            let snapshotRoot = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanMenu3Snapshot-\(UUID().uuidString)", isDirectory: true)
            let settings = AppSettings(defaults: snapshotDefaults)
            expect(!settings.keepAwakeEnabled, "Keep Awake defaults off")
            expect(settings.keepAwakeColor == .amber, "Keep Awake icon defaults to amber")
            for color in KeepAwakeColor.allCases {
                settings.keepAwakeColor = color
                expect(AppSettings(defaults: snapshotDefaults).keepAwakeColor == color, "Keep Awake color persists: \(color.rawValue)")
                expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "keepAwakeColor", "value": color.rawValue])) != nil,
                       "bridge accepts Keep Awake color: \(color.rawValue)")
                expect(StatusItemController.icon(awake: true, color: color)?.isTemplate == false, "active Keep Awake icon uses its color")
                expect(StatusItemController.icon(awake: false, color: color)?.isTemplate == true, "inactive Keep Awake icon is monochrome")
            }
            for invalid in ["unknown", 42, true, NSNull()] as [Any] {
                expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "keepAwakeColor", "value": invalid])) == nil,
                       "bridge rejects invalid Keep Awake color")
            }
            snapshotDefaults.set("unknown", forKey: "keepAwakeColor")
            expect(AppSettings(defaults: snapshotDefaults).keepAwakeColor == .amber, "invalid stored Keep Awake color falls back to amber")
            settings.keepAwakeColor = .blue
            settings[.keepAwakeEnabled] = true
            expect(settings.keepAwakeEnabled && AppSettings(defaults: snapshotDefaults).keepAwakeEnabled,
                   "Keep Awake left on is on in the next settings session")
            settings[.keepAwakeEnabled] = false
            expect(!AppSettings(defaults: snapshotDefaults).keepAwakeEnabled, "Keep Awake turned off stays off in the next settings session")
            var keepAwakeClock: TimeInterval = 100
            var keepAwakeCreates = 0
            var keepAwakeReleases = 0
            var keepAwakeFails = false
            let keepAwake = KeepAwakeEngine(createAssertion: { _ in
                keepAwakeCreates += 1
                return (keepAwakeFails ? kIOReturnError : kIOReturnSuccess, IOPMAssertionID(keepAwakeCreates))
            }, releaseAssertion: { _ in keepAwakeReleases += 1 }, now: { keepAwakeClock })
            let model = AppModel(settings: AppSettings(defaults: snapshotDefaults),
                                 shortcutLibrary: ShortcutLibrary(fileURL: snapshotRoot.appendingPathComponent("library.json"),
                                                                  defaults: snapshotDefaults, now: { fixedDate }),
                                 keepAwakeEngine: keepAwake)
            let snapshot = StateSnapshot(model: model)
            expect(snapshot.settings.keepAwakeColor == "blue", "snapshot includes saved Keep Awake color")
            expect(!snapshot.settings.keepAwakeEnabled && !snapshot.keepAwake.isRunning && snapshot.keepAwake.elapsedSeconds == 0,
                   "snapshot carries stopped Keep Awake state")
            expect(snapshot.settings.theme == model.settings.theme.rawValue, "snapshot carries the theme")
            expect(snapshot.app.name == "ArfanMenu3", "the snapshot names the app")
            expect(snapshot.gestures.count == 14, "the snapshot carries every gesture")
            expect(snapshot.gestures.first { $0.id == "2-left" }.map { $0.title == "Swipe left from the right edge" && $0.shortcut == nil && !$0.enabled } == true,
                   "the snapshot carries the right-edge swipe without an action")
            expect(snapshot.gestures.first { $0.id == "5-spread" }.map { $0.title == "Spread" && $0.shortcut == nil && !$0.enabled } == true,
                   "the snapshot carries the spread without an action")
            expect(snapshot.hotCorners.count == 4, "the snapshot carries every Hot Corner")
            expect(snapshot.shortcuts.languages.count == ScriptLanguage.allCases.count, "the snapshot carries every language")
            expect(snapshot.diagnostics.superKeyReadiness == "off", "the snapshot reports SuperKey readiness")
            let encoded = try? StateSnapshot.encoder().encode(snapshot)
            expect(encoded != nil, "the snapshot encodes")
            if let encoded {
                let decoded = try? BridgeRequest.decoder().decode(StateSnapshot.self, from: encoded)
                expect(decoded == snapshot, "the snapshot round-trips")
            }
            for key in BridgeRequest.booleanSettingKeys where key != "launchAtLogin" {
                expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": key, "value": false])) != nil,
                       "settings.set accepts \(key)")
            }
            // Every bridge key is a snapshot field, so a page can read back what it set.
            if let encoded, let object = try? JSONSerialization.jsonObject(with: encoded) as? [String: Any],
               let settingsObject = object["settings"] as? [String: Any] {
                for key in BridgeRequest.booleanSettingKeys {
                    expect(settingsObject[key] is Bool, "the snapshot carries \(key)")
                }
                expect(settingsObject["dockWindowSort"] as? String == "layout", "snapshot carries DockClick window sort")
                expect(settingsObject["dockIconMode"] as? String == "whileWindowOpen", "the snapshot carries the Dock icon mode")
            } else { failures.append("the snapshot settings decode as an object") }
            model.settings[.keepAwakeEnabled] = true
            model.sync()
            keepAwakeClock += 90.5
            model.settings.keepAwakeColor = .purple
            model.sync()
            let runningSnapshot = StateSnapshot(model: model)
            expect(runningSnapshot.settings.keepAwakeEnabled && runningSnapshot.keepAwake.isRunning && runningSnapshot.keepAwake.elapsedSeconds == 90.5,
                   "App Model starts Keep Awake and snapshot carries its count")
            expect(keepAwakeCreates == 2, "unrelated App Model sync does not reacquire Keep Awake assertions")
            model.settings[.keepAwakeEnabled] = false
            model.sync()
            expect(keepAwakeReleases == 2 && StateSnapshot(model: model).keepAwake.elapsedSeconds == 0,
                   "App Model stops Keep Awake and resets snapshot count")
            keepAwakeFails = true
            model.settings[.keepAwakeEnabled] = true
            model.sync()
            let failedSnapshot = StateSnapshot(model: model)
            expect(failedSnapshot.settings.keepAwakeEnabled && !failedSnapshot.keepAwake.isRunning && failedSnapshot.keepAwake.diagnostic != nil,
                   "snapshot distinguishes requested Keep Awake from failed assertion acquisition")
            model.settings[.keepAwakeEnabled] = false
            model.sync()
            snapshotDefaults.removePersistentDomain(forName: snapshotSuite)
            try? FileManager.default.removeItem(at: snapshotRoot)
        } else { failures.append("creates isolated snapshot defaults") }

        // --- Menu Panel -------------------------------------------------------

        let menuSuite = "ArfanMenu3MenuSelfTest.\(UUID().uuidString)"
        if let menuDefaults = UserDefaults(suiteName: menuSuite) {
            let menuRoot = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanMenu3Menu-\(UUID().uuidString)", isDirectory: true)
            let settings = AppSettings(defaults: menuDefaults)
            settings.middleClickEnabled = true
            settings.superKeyEnabled = false
            let model = AppModel(settings: settings,
                                 shortcutLibrary: ShortcutLibrary(fileURL: menuRoot.appendingPathComponent("library.json"),
                                                                  defaults: menuDefaults, now: { fixedDate }))
            let menu = MenuPanel(model: model).build()
            let titles = menu.items.map(\.title)
            expect(titles.first == "Settings…", "the Menu Panel opens with Settings")
            expect(titles.last == "Quit ArfanMenu3", "the Menu Panel ends with Quit")
            expect(titles.dropLast().last == "Restart ArfanMenu3", "Restart sits next to Quit")
            expect(titles.contains("Custom Shortcuts…"), "the Menu Panel opens the window at Custom Shortcuts")
            expect(titles.contains("Preset Shortcuts…"), "the Menu Panel opens the window at Preset Shortcuts")
            expect(titles.contains("Show App Switcher"), "the Menu Panel opens App Switcher")
            expect(titles.contains("Open Quick Panel…"), "the Menu Panel opens the Quick Panel")
            expect(titles.contains("Open App Launcher…"), "the Menu Panel opens the App Launcher")
            expect(titles.contains("Restart ArfanMenu3"), "the Menu Panel can restart the app")
            expect(titles.contains("Feedback…"), "the Menu Panel opens the Feedback window")
            let dockIcon = menu.items.first { $0.title == "Dock Icon" }?.submenu
            expect(dockIcon?.items.map(\.title) == ["Always", "While a window is open", "Never"], "the Menu Panel offers the three Dock icon modes")
            expect(dockIcon?.items.filter { $0.state == .on }.map(\.title) == ["While a window is open"], "the Menu Panel checks the current Dock icon mode")
            expect(menu.items.first { $0.title == "MiddleClick" }?.state == .on, "the Menu Panel checks enabled features")
            expect(menu.items.first { $0.title == "SuperKey" }?.state == .off, "the Menu Panel leaves disabled features unchecked")
            expect(menu.items.first { $0.title == "Open Downloads" } != nil, "pinned shortcuts reach the Menu Panel")
            expect(menu.items.first { $0.title == "Custom Shortcuts" }?.submenu?.items.isEmpty == false, "the Custom Shortcuts submenu is grouped by category")
            expect(menu.items.allSatisfy { $0.isSeparatorItem || $0.isEnabled }, "every Menu Panel item is enabled")
            menuDefaults.removePersistentDomain(forName: menuSuite)
            try? FileManager.default.removeItem(at: menuRoot)
        } else { failures.append("creates isolated menu defaults") }

        // --- Bundled files ----------------------------------------------------

        if let web = WebContent.webFolder {
            for page in ["main", "popover", "quick"] {
                expect(WebContent.isBundledFile(web.appendingPathComponent("\(page).html")), "the \(page) page is inside the web folder")
            }
            expect(WebContent.isBundledFile(web.appendingPathComponent("main.html")), "the web folder is reachable")
            expect(WebContent.isBundledFile(web.appendingPathComponent("app.css")), "bundled stylesheets are reachable")
            expect(!WebContent.isBundledFile(URL(fileURLWithPath: "/etc/hosts")), "files outside the bundle are refused")
            expect(!WebContent.isBundledFile(web.appendingPathComponent("../Info.plist")), "escaping the web folder is refused")
            expect(!WebContent.isBundledFile(URL(string: "https://example.com/page.html")!), "remote URLs are refused")
        } else { failures.append("locates the web folder") }

        if failures.isEmpty { print("SELFTEST OK"); return true }
        failures.forEach { print("SELFTEST FAILED: \($0)") }; return false
    }
    private static func points(_ count: Int, _ y: Float) -> [MTPoint] { (0..<count).map { MTPoint(x: Float($0) * 0.1, y: y) } }
    private static func horizontalPoints(_ count: Int, _ x: Float) -> [MTPoint] { (0..<count).map { MTPoint(x: x, y: Float($0) * 0.1) } }
    /// Five contacts evenly around a centre, so their mean distance to it is `radius`.
    private static func hand(_ x: Float, _ y: Float, _ radius: Float) -> [MTPoint] {
        (0..<5).map { index in
            let angle = Float(index) * 2 * .pi / 5
            return MTPoint(x: x + radius * cos(angle), y: y + radius * sin(angle))
        }
    }

    @MainActor private static func runScript(_ shortcut: ScriptShortcut) -> ScriptRunResult? {
        let runner = ScriptRunner(); var result: ScriptRunResult?
        runner.run(shortcut) { result = $0 }
        waitUntil { result != nil }
        return result
    }
    @MainActor private static func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
    }
}

private extension ScriptShortcut {
    func with(language: ScriptLanguage, source: String) -> ScriptShortcut {
        var copy = self; copy.language = language; copy.source = source; return copy
    }
}
