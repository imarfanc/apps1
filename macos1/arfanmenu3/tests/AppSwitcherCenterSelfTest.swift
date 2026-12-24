#if SELFTEST
import AppKit
import Combine

/// The center switcher's keys, order, selection and sizes. Never starts the
/// Engine's tap and never changes this Mac's ⌘Tab.
@MainActor
enum AppSwitcherCenterSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append("Center switcher: " + message) }
        }
        let option = CGEventFlags.maskAlternate, shift = CGEventFlags.maskShift
        let tab = AppSwitcherCenterKeys.tab

        // Keys
        var keys = AppSwitcherCenterKeys()
        expect(keys.modifier == .option, "Option is the default hold key")
        expect(keys.keyDown(tab, flags: []) == (.pass, nil), "plain Tab passes through")
        expect(keys.keyDown(tab, flags: [option, .maskCommand]) == (.pass, nil), "⌥⌘Tab is left alone")
        expect(keys.keyDown(12, flags: option) == (.pass, nil), "⌥ with another key passes through")
        expect(keys.keyDown(tab, flags: option) == (.swallow, .open(backwards: false)) && keys.active, "⌥Tab opens and is swallowed")
        expect(keys.keyDown(tab, flags: option) == (.swallow, .move(1)), "another Tab moves forward")
        expect(keys.keyDown(tab, flags: [option, shift]) == (.swallow, .move(-1)), "Shift-Tab moves back")
        expect(keys.keyDown(tab, flags: option, repeated: true) == (.swallow, .move(1, held: true))
               && keys.keyDown(124, flags: option, repeated: true) == (.swallow, .move(1, held: true))
               && keys.keyDown(tab, flags: option) != (.swallow, .move(1, held: true)), "a held Tab or arrow says it is held; a fresh press does not")
        expect(keys.keyDown(13, flags: option) == (.swallow, nil), "W does nothing until it is set as a key")
        keys.actionKeys = [13, 4]
        expect(keys.keyDown(13, flags: option) == (.swallow, .keyAction(13)) && keys.keyDown(4, flags: [option, shift]) == (.swallow, .keyAction(4)),
               "a set key acts while the switcher is open, with or without Shift")
        expect(keys.keyDown(13, flags: option, repeated: true) == (.swallow, nil), "a held key acts once, not on every repeat")
        keys.actionKeys = [13, 4, tab]
        expect(keys.keyDown(tab, flags: option) == (.swallow, .move(1)), "Tab keeps moving even if it is listed")
        keys.actionKeys = []
        expect(keys.keyDown(123, flags: option) == (.swallow, .move(-1)) && keys.keyDown(124, flags: option) == (.swallow, .move(1)), "arrows move")
        expect(keys.keyDown(0, flags: option) == (.swallow, nil), "other keys never reach the app behind while open")
        expect(keys.keyUp(tab) == .swallow && keys.keyUp(tab) == .pass, "a swallowed key's release is swallowed once")
        expect(keys.flagsChanged([option, shift]) == nil && keys.active, "pressing Shift keeps it open")
        expect(keys.flagsChanged([]) == .commit && !keys.active, "letting go of Option switches")
        expect(keys.flagsChanged([]) == nil, "a release with nothing open does nothing")
        _ = keys.keyDown(tab, flags: [option, shift])
        expect(keys.keyDown(53, flags: option) == (.swallow, .cancel) && !keys.active, "Esc closes without switching")
        _ = keys.keyDown(tab, flags: option)
        expect(keys.keyDown(36, flags: option) == (.swallow, .commit) && !keys.active, "Return switches")
        _ = keys.keyDown(tab, flags: option)
        expect(keys.keyDown(0, flags: []) == (.pass, .commit) && !keys.active, "a missed release switches and lets the key through")
        _ = keys.keyDown(tab, flags: option)
        expect(keys.reset() && !keys.active && !keys.reset(), "reset ends a session once")
        for (modifier, flag) in [(AppSwitcherConfiguration.CenterModifier.control, CGEventFlags.maskControl), (.command, .maskCommand)] {
            var other = AppSwitcherCenterKeys(); other.modifier = modifier
            expect(other.keyDown(tab, flags: option) == (.pass, nil), "\(modifier) ignores ⌥Tab")
            expect(other.keyDown(tab, flags: flag) == (.swallow, .open(backwards: false)), "\(modifier) opens on its own chord")
        }
        let grave = AppSwitcherCenterKeys.grave
        var windowKeys = AppSwitcherCenterKeys()
        expect(windowKeys.keyDown(grave, flags: []) == (.pass, nil), "plain ` passes through")
        expect(windowKeys.keyDown(grave, flags: option) == (.swallow, .openWindows(backwards: false)), "⌥` opens on the front app's windows")
        expect(windowKeys.keyDown(grave, flags: option) == (.swallow, .moveWindow(1)) && windowKeys.keyDown(grave, flags: [option, shift]) == (.swallow, .moveWindow(-1)),
               "` and Shift-` move along the window row")
        expect(windowKeys.keyDown(125, flags: option) == (.swallow, .row(down: true)) && windowKeys.keyDown(126, flags: option) == (.swallow, .row(down: false)),
               "↓ and ↑ move between the rows")
        expect(windowKeys.keyDown(tab, flags: option) == (.swallow, .move(1)), "Tab after ` moves to another app")
        expect(windowKeys.flagsChanged([]) == .commit, "letting go switches to what is highlighted")
        expect(windowKeys.keyDown(grave, flags: [option, shift]) == (.swallow, .openWindows(backwards: true)), "⇧⌥` opens going back")
        windowKeys.reset()
        windowKeys.windowsEnabled = false
        expect(windowKeys.keyDown(grave, flags: option) == (.pass, nil), "with Show windows off, ⌥` stays the app's")
        _ = windowKeys.keyDown(tab, flags: option)
        expect(windowKeys.keyDown(grave, flags: option) == (.swallow, nil) && windowKeys.keyDown(125, flags: option) == (.swallow, nil),
               "and does nothing while the panel is open")

        // The Engine's tap handler, driven without a tap.
        let engine = AppSwitcherCenterEngine()
        func key(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) -> CGEvent {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
            event.flags = flags
            return event
        }
        expect(engine.processForTesting(key(tab, down: true, flags: option)) == nil, "the Engine swallows ⌥Tab")
        expect(engine.processForTesting(key(tab, down: false, flags: option)) == nil, "and its release")
        engine.endSession()
        expect(engine.processForTesting(key(tab, down: true, flags: [])) != nil, "and passes plain Tab")
        engine.configure(modifier: .control, windows: true)
        expect(engine.processForTesting(key(tab, down: true, flags: option)) != nil, "a changed hold key applies at once")
        expect(!engine.isRunning, "the self-test never starts the tap")

        // Generated and replayed chords must never open or steer the switcher,
        // or consume the physical key-up tracked by an already-open session.
        for modifier in [AppSwitcherConfiguration.CenterModifier.option, .control, .command] {
            let flags = AppSwitcherCenterKeys.flag(modifier)
            engine.configure(modifier: modifier, windows: true)
            for marker in [ShortcutSender.eventMarker, ShortcutSender.replayMarker] {
                for backwards in [false, true] {
                    let chordFlags = backwards ? flags.union(.maskShift) : flags
                    for code in [tab, grave] {
                        for down in [true, false] {
                            let event = key(code, down: down, flags: chordFlags)
                            event.setIntegerValueField(.eventSourceUserData, value: marker)
                            expect(engine.processForTesting(event)?.takeUnretainedValue() === event,
                                   "\(modifier) synthetic \(code), down=\(down), marker=\(marker) passes unchanged")
                        }
                        expect(engine.processForTesting(key(12, down: true, flags: flags)) != nil,
                               "synthetic opening chords leave the physical session closed")
                    }
                }
                expect(engine.processForTesting(key(tab, down: true, flags: flags)) == nil, "a physical chord still opens after synthetic keys")
                for code in [tab, 12] {
                    for down in [true, false] {
                        let event = key(code, down: down, flags: flags)
                        event.setIntegerValueField(.eventSourceUserData, value: marker)
                        expect(engine.processForTesting(event) != nil, "synthetic keys also pass during a physical session")
                    }
                }
                expect(engine.processForTesting(key(tab, down: false, flags: flags)) == nil,
                       "synthetic key-up never clears a swallowed physical key")
                engine.endSession()
            }
        }

        // A modifier change ArfanMenu3 sent itself (SuperKey, a gesture's
        // chord) neither closes an open session nor opens one.
        engine.configure(modifier: .option, windows: true)
        expect(engine.processForTesting(key(tab, down: true, flags: option)) == nil, "a physical ⌥Tab opens")
        let syntheticRelease = CGEvent(keyboardEventSource: nil, virtualKey: 58, keyDown: false)!
        syntheticRelease.type = .flagsChanged
        syntheticRelease.flags = []
        syntheticRelease.setIntegerValueField(.eventSourceUserData, value: ShortcutSender.eventMarker)
        expect(engine.processForTesting(syntheticRelease) != nil, "a generated modifier change passes")
        expect(engine.processForTesting(key(tab, down: true, flags: option)) == nil, "and the open session still takes Tab")
        engine.endSession()

        // Command mode and Secure Input: ⌘Tab goes back to macOS while the tap is
        // blind, and whenever the Engine stops. (NativeCommandTab is inert here.)
        let commandEngine = AppSwitcherCenterEngine(startTap: { true }, accessibilityGranted: { true })
        commandEngine.configure(modifier: .command, windows: true)
        commandEngine.start()
        expect(commandEngine.isRunning && commandEngine.overridesCommandTabForTesting, "Command mode takes ⌘Tab when it starts")
        commandEngine.setSecureInput(true)
        expect(!commandEngine.overridesCommandTabForTesting, "Secure Input gives ⌘Tab back to macOS")
        commandEngine.setSecureInput(false)
        expect(commandEngine.overridesCommandTabForTesting, "and Command mode takes it again once Secure Input is off")
        commandEngine.configure(modifier: .option, windows: true)
        expect(!commandEngine.overridesCommandTabForTesting, "Option gives ⌘Tab back")
        commandEngine.setSecureInput(true)
        commandEngine.configure(modifier: .command, windows: true)
        expect(!commandEngine.overridesCommandTabForTesting, "switching to Command during Secure Input leaves ⌘Tab with macOS")
        commandEngine.setSecureInput(false)
        commandEngine.stop()
        expect(!commandEngine.isRunning && !commandEngine.overridesCommandTabForTesting, "stopping always gives ⌘Tab back")
        let guardArgument = NativeCommandTab.guardArgument
        expect(NativeCommandTab.guardedApp(arguments: ["ArfanMenu3", guardArgument, "4242"]) == 4242, "the ⌘Tab guard reads the app it watches")
        expect(NativeCommandTab.guardedApp(arguments: ["ArfanMenu3"]) == nil
               && NativeCommandTab.guardedApp(arguments: ["ArfanMenu3", guardArgument, "1"]) == nil
               && NativeCommandTab.guardedApp(arguments: ["ArfanMenu3", guardArgument, "x"]) == nil
               && NativeCommandTab.guardedApp(arguments: ["ArfanMenu3", "-NSDocumentRevisionsDebugMode", "YES"]) == nil,
               "a normal launch is never mistaken for the guard")

        // Failed starts tell apart missing access and a stale macOS listener grant.
        let denied = AppSwitcherCenterEngine(startTap: { false }, accessibilityGranted: { false })
        denied.start()
        expect(!denied.isRunning && denied.diagnostic == "Accessibility permission is required for the center switcher.", "missing access has a specific diagnostic")
        denied.stop(); denied.stop()
        expect(denied.diagnostic == nil, "stopping clears stale diagnostics, including repeated stops")
        let refused = AppSwitcherCenterEngine(startTap: { false }, accessibilityGranted: { true })
        refused.start()
        expect(!refused.isRunning && refused.diagnostic?.contains("could not start listening") == true
               && refused.diagnostic?.contains("Restart ArfanMenu3") == true
               && refused.diagnostic?.contains("Privacy & Security › Accessibility") == true
               && refused.diagnostic?.contains("add it again") == true, "a refused listener explains recovery despite granted access")

        // Secure Input's wording is pure; polling uses a fake reading and only
        // publishes actual changes, independent of the Mac running this test.
        expect(SecureInput.diagnostic(enabled: false, holder: "loginwindow") == nil
               && SecureInput.diagnostic(enabled: false, holder: nil) == nil, "disabled Secure Input has no warning")
        let loginWarning = SecureInput.diagnostic(enabled: true, holder: "loginwindow")!
        expect(loginWarning.contains("loginwindow") && loginWarning.contains("keyboard shortcuts") && loginWarning.contains("center switcher")
               && loginWarning.contains("⌃⌘Q") && loginWarning.contains("unlock"), "loginwindow warning names the cause and lock/unlock recovery")
        let namedWarning = SecureInput.diagnostic(enabled: true, holder: "Terminal")!
        expect(namedWarning.contains("Terminal") && namedWarning.contains("keyboard shortcuts") && namedWarning.contains("center switcher")
               && namedWarning.contains("password fields") && namedWarning.contains("quit"), "named app warning explains recovery")
        let fallback = SecureInput.diagnostic(enabled: true, holder: nil)
        expect(fallback != nil && fallback == SecureInput.diagnostic(enabled: true, holder: "")
               && fallback == SecureInput.diagnostic(enabled: true, holder: "  ")
               && fallback?.contains("the center switcher and keyboard shortcuts do nothing") == true
               && fallback?.contains("⌃⌘Q") == true, "missing or blank holder gets a clear fallback")
        expect(SecureInput.currentDiagnostic() == nil, "SELFTEST never reads live Secure Input")
        var secureReading: String? = loginWarning
        let permissions = PermissionCenter(secureInputRead: { secureReading })
        var publications = 0
        let subscription = permissions.$secureInputDiagnostic.dropFirst().sink { _ in publications += 1 }
        permissions.refresh(); permissions.refresh()
        expect(publications == 0 && permissions.secureInputDiagnostic == loginWarning, "unchanged polling never republishes")
        secureReading = namedWarning; permissions.refresh(); permissions.refresh()
        expect(publications == 1 && permissions.secureInputDiagnostic == namedWarning, "holder changes publish once even when Accessibility is unchanged")
        secureReading = nil; permissions.refresh(); permissions.refresh()
        expect(publications == 2 && permissions.secureInputDiagnostic == nil, "ending Secure Input clears the warning once")
        subscription.cancel()

        // App Model conflict checks and snapshot wiring, using only an isolated
        // defaults suite, library and injected listener (never a live tap).
        let suite = "ArfanMenu3CenterTest." + UUID().uuidString
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("build/" + suite)
        let testDefaults = UserDefaults(suiteName: suite)!
        defer { testDefaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let settings = AppSettings(defaults: testDefaults)
        settings.middleClickEnabled = false; settings.superKeyEnabled = false
        settings.dockClickEnabled = false; settings.dockMiddleClickNewWindowEnabled = false
        settings.windowCycleEnabled = false; settings.shortcutPanelHotkey = nil
        settings.launcherHotkey = nil; settings.screenshotHotkey = nil
        settings.gestures = settings.gestures.map { var g = $0; g.enabled = false; return g }
        let model = AppModel(settings: settings, shortcutLibrary: ShortcutLibrary(fileURL: folder.appendingPathComponent("library.json"), defaults: testDefaults),
                             permissions: permissions, centerSwitcherEngine: refused)
        for modifier in [AppSwitcherConfiguration.CenterModifier.option, .control, .command] {
            let flags = AppSwitcherCenterKeys.flag(modifier)
            settings.appSwitcher.centerModifier = modifier
            for showWindows in [false, true] {
                settings.appSwitcher.centerShowWindows = showWindows
                let expected = [KeyShortcut(keyCode: tab, modifiers: flags), KeyShortcut(keyCode: tab, modifiers: [flags, shift])]
                    + (showWindows ? [KeyShortcut(keyCode: grave, modifiers: flags), KeyShortcut(keyCode: grave, modifiers: [flags, shift])] : [])
                expect(AppSwitcherCenterKeys.reservedChords(modifier: modifier, windows: showWindows) == expected,
                       "\(modifier) reserves Tab both ways and grave only with windows")
                for enabled in [false, true] {
                    settings.appSwitcher.centerEnabled = enabled
                    for code in [tab, grave] {
                        for backwards in [false, true] {
                            let chord = KeyShortcut(keyCode: code, modifiers: backwards ? flags.union(shift) : flags)
                            let conflict: String? = enabled && (code == tab || showWindows) ? "This hotkey is used by the center switcher." : nil
                            expect(model.hotkeyConflict(chord) == conflict && model.panelHotkeyConflict(chord) == conflict,
                                   "both conflict checks respect centerEnabled=\(enabled), windows=\(showWindows), \(modifier), key=\(code)")
                            expect(model.hotkeyConflict(chord, includeSwitcher: false) == conflict,
                                   "excluding the edge switcher's own hotkey does not exclude center chords")
                        }
                    }
                    expect(model.hotkeyConflict(KeyShortcut(keyCode: tab, modifiers: [])) == nil
                           && model.panelHotkeyConflict(KeyShortcut(keyCode: 12, modifiers: flags)) == nil, "unreserved keys stay free")
                }
            }
        }
        settings.appSwitcher.centerEnabled = false // Deferred syncs must leave the feature off.
        expect(model.hotkeyConflict(nil) == nil && model.panelHotkeyConflict(nil) == nil, "clearing a hotkey never conflicts")
        secureReading = loginWarning; permissions.refresh()
        refused.start()
        let snapshot = StateSnapshot(model: model)
        expect(snapshot.diagnostics.secureInput == loginWarning && snapshot.diagnostics.centerSwitcher == refused.diagnostic,
               "State Snapshot reads both diagnostics from their owners")
        if let data = try? StateSnapshot.encoder().encode(snapshot),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let diagnostics = object["diagnostics"] as? [String: Any] {
            expect(diagnostics["secureInput"] as? String == loginWarning && diagnostics["centerSwitcher"] as? String == refused.diagnostic,
                   "both active diagnostic strings reach the JSON bridge")
            // Only the diagnostics: this live model's other fields hold dates that
            // ISO 8601 rounds to the second (the main self-test round-trips the rest).
            let decoded = try? BridgeRequest.decoder().decode(StateSnapshot.self, from: data)
            expect(decoded?.diagnostics == snapshot.diagnostics, "diagnostics survive snapshot round-trip")
        } else { expect(false, "snapshot diagnostics encode") }
        secureReading = nil; permissions.refresh(); refused.stop()
        let cleared = StateSnapshot(model: model)
        expect(cleared.diagnostics.secureInput == nil && cleared.diagnostics.centerSwitcher == nil, "snapshot clears resolved diagnostics")
        expect(SettingsBackup.excludedKeys.contains(NativeCommandTab.disabledDefaultsKey)
               && !SettingsBackup.keys.contains(NativeCommandTab.disabledDefaultsKey), "Command-Tab recovery state is registered and never backed up")

        // Order and selection
        let apps = [SwitcherApp(bundleID: "a", name: "Alpha", pid: 1, lastActivated: 0),
                    SwitcherApp(bundleID: "b", name: "Beta", pid: 2, lastActivated: 50),
                    SwitcherApp(bundleID: "c", name: "Gamma", pid: 3, lastActivated: 90),
                    SwitcherApp(bundleID: "p", name: "Pinned", pid: nil, pinned: true),
                    SwitcherApp(bundleID: "d", name: "Delta", pid: 4, lastActivated: 0),
                    SwitcherApp(bundleID: "e", name: "Epsilon", pid: 5, lastActivated: 0)]
        typealias O = AppSwitcherCenterOrder
        expect(O.frontIndex(apps, frontPID: 2) == 1 && O.frontIndex(apps, frontPID: 4) == 4,
               "Tab and ` start on the front app, wherever it sits in the row, not the app used last (Gamma)")
        expect(O.frontIndex(apps, frontPID: 99) == 0 && O.frontIndex([], frontPID: nil) == 0, "with the front app not in the row, the first")
        expect(AppSwitcherCenterOrder.step(4, by: 1, count: 5) == 0 && AppSwitcherCenterOrder.step(0, by: -1, count: 5) == 4
               && AppSwitcherCenterOrder.step(2, by: 1, count: 5) == 3 && AppSwitcherCenterOrder.step(0, by: 1, count: 0) == 0, "selection wraps both ways")
        expect(AppSwitcherCenterOrder.step(4, by: 1, count: 5, wraps: false) == 4 && AppSwitcherCenterOrder.step(0, by: -1, count: 5, wraps: false) == 0
               && AppSwitcherCenterOrder.step(3, by: 1, count: 5, wraps: false) == 4 && AppSwitcherCenterOrder.step(0, by: 1, count: 0, wraps: false) == 0,
               "Stop at the end: a held Tab stops at the last app, a held Shift-Tab at the first")

        // Windows
        typealias W = AppSwitcherCenterWindows
        let windows = [CenterWindow(token: "1", title: "Back", windowID: 11), CenterWindow(token: "2", title: "Min", minimized: true, windowID: 12),
                       CenterWindow(token: "3", title: "Focused", focused: true, windowID: 13), CenterWindow(token: "4", title: "Other Space", windowID: 14),
                       CenterWindow(token: "5", title: "Front", windowID: 15)]
        expect(W.initialWindow(windows, backwards: false) == 3 && W.initialWindow(windows, backwards: true) == 1,
               "` starts on the window after the focused one, in the Sort windows order")
        var lastFocused = windows; lastFocused[2].focused = false; lastFocused[4].focused = true
        expect(W.initialWindow(lastFocused, backwards: false) == 0, "and wraps to the first")
        let unfocused = windows.map { var w = $0; w.focused = false; return w }
        expect(W.initialWindow(unfocused, backwards: false) == 0 && W.initialWindow(unfocused, backwards: true) == 4
               && W.initialWindow([], backwards: false) == nil && W.initialWindow([windows[2]], backwards: false) == 0,
               "with none focused it starts at an end; one window stays on itself")
        expect(W.loadOrder(count: 4, selected: 2) == [2, 3, 0, 1] && W.loadOrder(count: 0, selected: 0).isEmpty && W.loadOrder(count: 3, selected: 5).isEmpty,
               "every app's windows are read from the highlighted app onward")
        // Walking every app's windows. Apps 1 and 3 have none (3 is a pin that is not open).
        let counts = [2, 0, 3, 0, 1]
        var read: [Int] = []
        func walk(_ app: Int, _ window: Int?, _ amount: Int, _ list: [Int] = counts) -> [Int]? {
            W.walk(from: (app, window), by: amount, appCount: list.count) { read.append($0); return list[$0] }.map { [$0.app, $0.window] }
        }
        expect(walk(0, 0, 1) == [0, 1], "` moves within an app first")
        expect(walk(0, 1, 1) == [2, 0], "then crosses into the next app with windows, skipping one with none")
        expect(walk(2, 2, 1) == [4, 0], "skipping a pinned app that is not open")
        expect(walk(4, 0, 1) == [0, 0], "and wraps from the last window to the first")
        expect(walk(2, 0, -1) == [0, 1], "Shift-` crosses back into the previous app's last window")
        expect(walk(0, 0, -1) == [4, 0], "and wraps from the first window to the last")
        expect(walk(1, nil, 1) == [2, 0] && walk(1, nil, -1) == [0, 1], "from an app with none, the next or previous app with windows")
        expect(walk(2, nil, 1) == [2, 0] && walk(2, nil, -1) == [2, 2], "with nothing highlighted, the app's first window (last going back)")
        expect(walk(0, 0, 1, [1]) == [0, 0] && walk(0, 0, -1, [0, 1, 0]) == [1, 0] && walk(2, nil, 1, [0, 1, 0]) == [1, 0],
               "a single window overall stays on itself")
        expect(walk(0, nil, 1, [0, 0]) == nil && walk(0, 0, 1, []) == nil, "no windows anywhere leaves nothing highlighted")
        read = []
        _ = walk(0, 1, 1)
        expect(read == [0, 1, 2], "the walk reads each app it passes in order, so an app not read yet is never skipped")
        expect(W.step(nil, by: 1, count: 3) == 0 && W.step(nil, by: -1, count: 3) == 2 && W.step(2, by: 1, count: 3) == 0 && W.step(1, by: 1, count: 0) == nil,
               "the window highlight starts at an end and wraps")
        let entry = CenterWindow(["id": "t", "title": "Doc", "focused": "true", "minimized": "false", "fullScreen": "true", "windowID": "42"])
        expect(entry == CenterWindow(token: "t", title: "Doc", focused: true, fullScreen: true, windowID: 42), "App Switcher's window list reads into tiles")
        expect(CenterWindow(["id": "t", "title": "Doc", "windowID": ""])?.windowID == nil && CenterWindow(["title": "x"]) == nil, "missing ids are tolerated, missing tokens are not")

        // Sizes and arrangement
        typealias L = AppSwitcherCenterLayout
        let screen = CGSize(width: 1440, height: 900)
        expect(L.iconSize(preferred: 96, count: 5, availableWidth: 1440) == 96, "a few apps keep the chosen size")
        let crowded = L.iconSize(preferred: 96, count: 20, availableWidth: 1440)
        var config = AppSwitcherConfiguration()
        expect(crowded < 96 && L.plan(config, count: 20, available: screen).size.width <= 1440, "many apps shrink to fit the screen")
        expect(L.iconSize(preferred: 96, count: 500, availableWidth: 800) == L.minimumIcon, "icons never shrink below the minimum")
        let previews = L.plan(config, count: 5, available: screen)
        expect(previews.windows == .previews(all: false) && !previews.showsEveryApp, "the defaults show the highlighted app's previews")
        expect(previews.size.height == 2 * L.inset + 120 + L.rowGap + L.labelHeight + L.rowGap + L.previewSize(width: 176).height,
               "the window strip has fixed room, so the panel never jumps")
        config.centerWindowSize = 320
        expect(L.plan(config, count: 5, available: screen).size.height > previews.size.height && L.previewSize(width: 320).width == 320, "Window size sets the previews' size")
        config.centerShowWindows = false
        expect(L.plan(config, count: 5, available: screen).windows == .none, "Show windows off leaves only the apps")
        config = AppSwitcherConfiguration(); config.centerWindowScope = .all
        expect(L.plan(config, count: 5, available: screen).windows == .previews(all: true) && L.plan(config, count: 5, available: screen).showsEveryApp,
               "every app's previews share one row")
        config.centerWindowStyle = .list
        let columns = L.plan(config, count: 5, available: screen)
        expect(columns.windows == .columns && columns.rows == L.columnRows && columns.column == L.preferredColumn && columns.size.width <= 1440,
               "every app's list sits in a column under each app")
        expect(L.plan(config, count: 30, available: screen).windows == .list, "columns too narrow fall back to the highlighted app's list")
        expect(L.plan(config, count: 5, available: CGSize(width: 1440, height: 300)).windows == .list, "too little height falls back too")
        let tight = L.plan(config, count: 8, available: CGSize(width: 1100, height: 900))
        expect(tight.windows == .columns && tight.column >= L.minimumColumn && tight.column < L.preferredColumn && tight.size.width <= 1100,
               "columns narrow to fit before giving up")
        config.centerWindowScope = .selected
        let list = L.plan(config, count: 5, available: screen)
        expect(list.windows == .list && list.rows == L.listRows, "Text list shows the highlighted app's windows under its name")
        expect(L.plan(config, count: 5, available: CGSize(width: 1440, height: 300)).rows >= 2, "a short screen still shows two rows")

        // Settings
        let defaults = AppSwitcherConfiguration()
        expect(defaults.centerEnabled && defaults.centerModifier == .option && defaults.centerIconSize == 96 && defaults.centerShowWindows
               && defaults.centerWindowStyle == .previews && defaults.centerWindowScope == .selected && defaults.centerWindowSize == 176 && defaults.centerCycleAllWindows && defaults.centerStopAtEnd
               && defaults.centerKeyActions == [CenterKeyAction(keyCode: 13, action: .quit), CenterKeyAction(keyCode: 4, action: .hide)],
               "on by default, stopping at the end, W quits and H hides, Option, 96 points, the highlighted app's window previews at 176 points")
        let legacy: [String: Any] = ["mode": "persistent", "edge": "right", "displayID": "main", "iconSize": 40, "spacing": 8, "margin": 8]
        let migrated = try? JSONDecoder().decode(AppSwitcherConfiguration.self, from: JSONSerialization.data(withJSONObject: legacy))
        expect(migrated?.centerEnabled == true && migrated?.centerModifier == .option && migrated?.centerIconSize == 96 && migrated?.centerShowWindows == true
               && migrated?.centerWindowStyle == .previews && migrated?.centerWindowScope == .selected && migrated?.centerWindowSize == 176 && migrated?.centerCycleAllWindows == true && migrated?.centerStopAtEnd == true
               && migrated?.centerKeyActions == AppSwitcherConfiguration.defaultCenterKeyActions, "saved switchers from before get the new defaults")
        var keyed = defaults
        keyed.centerKeyActions = [CenterKeyAction(keyCode: 13, action: .closeWindow), CenterKeyAction(keyCode: 49, action: .minimizeWindow), CenterKeyAction(keyCode: 51, action: .forceQuit)]
        expect(keyed.isValid && (try? JSONDecoder().decode(AppSwitcherConfiguration.self, from: JSONEncoder().encode(keyed))) == keyed, "keys and their actions round-trip")
        keyed.centerKeyActions = []
        expect(keyed.isValid && (try? JSONDecoder().decode(AppSwitcherConfiguration.self, from: JSONEncoder().encode(keyed)))?.centerKeyActions == [], "removing every key stays removed")
        for (codes, what) in [([13, 13], "the same key twice"), ([48], "Tab"), ([50], "`"), ([36], "Return"), ([53], "Escape"), ([124], "an arrow")] as [([CGKeyCode], String)] {
            keyed.centerKeyActions = codes.map { CenterKeyAction(keyCode: $0, action: .hide) }
            expect(!keyed.isValid, "a key action on \(what) is refused")
        }
        keyed.centerKeyActions = (0..<21).map { CenterKeyAction(keyCode: CGKeyCode($0), action: .hide) }
        expect(!keyed.isValid, "at most 20 key actions")
        var custom = defaults
        custom.centerEnabled = true; custom.centerModifier = .command; custom.centerIconSize = 128; custom.centerShowWindows = false
        custom.centerWindowStyle = .list; custom.centerWindowScope = .all; custom.centerWindowSize = 300; custom.centerCycleAllWindows = false; custom.centerStopAtEnd = true
        expect((try? JSONDecoder().decode(AppSwitcherConfiguration.self, from: JSONEncoder().encode(custom))) == custom, "center options round-trip")
        var valid = legacy; valid["centerEnabled"] = true; valid["centerModifier"] = "control"; valid["centerIconSize"] = 160
        valid["centerWindowStyle"] = "list"; valid["centerWindowScope"] = "all"; valid["centerWindowSize"] = 120; valid["centerCycleAllWindows"] = false; valid["centerStopAtEnd"] = true
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appSwitcher", "value": valid])) != nil, "the bridge accepts center options")
        for (key, value) in [("centerEnabled", 1 as Any), ("centerModifier", "shift" as Any), ("centerIconSize", 47), ("centerIconSize", 161), ("centerIconSize", 96.5), ("centerShowWindows", "yes"), ("centerWindowStyle", "icons"), ("centerWindowScope", "some"), ("centerWindowSize", 119), ("centerWindowSize", 321), ("centerWindowSize", "big"), ("centerCycleAllWindows", 1), ("centerStopAtEnd", "yes")] {
            var invalid = legacy; invalid[key] = value
            expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appSwitcher", "value": invalid])) == nil, "the bridge rejects invalid \(key)")
        }
        return failures
    }
}
#endif
