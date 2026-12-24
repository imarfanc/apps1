#if SELFTEST
import AppKit

/// The shared action model against settings saved before it existed, and function
/// keys through the real tap handler. Installs no tap and posts no input.
@MainActor
enum FunctionKeysSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) {
            if !value() { failures.append("Function keys: " + message) }
        }
        savedSettingsKeepTheirActions(expect)
        keysThroughTheTap(expect)
        topRow(expect)
        systemSettings(expect)
        settingsAndConflicts(expect, &failures)
        return failures
    }

    private typealias Expect = (@autoclosure () -> Bool, String) -> Void

    private static let id = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!

    private static func savedSettingsKeepTheirActions(_ expect: Expect) {
        func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T? { try? JSONDecoder().decode(type, from: Data(json.utf8)) }
        let chord = #""keyCode":40,"modifiers":1048576"#
        let script = id.uuidString

        expect(decode(HotCornerDefinition.self, #"{"position":"topLeft","keyboardShortcut":{\#(chord)},"enabled":true}"#)?.action == .keyboard(KeyShortcut(keyCode: 40, modifiers: .maskCommand)), "a saved corner chord still sends it")
        expect(decode(HotCornerDefinition.self, #"{"position":"topLeft","scriptShortcutID":"\#(script)"}"#)?.action == .script(id), "a saved corner script still runs it")
        expect(decode(HotCornerDefinition.self, #"{"position":"topLeft","builtInAction":"launcher","enabled":true}"#)?.action == .builtIn(.launcher), "a saved corner built-in still runs it")
        expect(decode(HotCornerDefinition.self, #"{"position":"topLeft","enabled":false,"builtInAction":"launcher"}"#)?.isConfigured == false, "a saved off corner stays off")

        let gesture = decode(GestureDefinition.self, #"{"fingerCount":3,"direction":"up","enabled":true,"shortcut":{\#(chord)},"scriptShortcutID":"\#(script)"}"#)
        expect(gesture?.action == .script(id) && gesture?.sentShortcut == nil && gesture?.shortcut != nil, "a saved gesture script wins and keeps its chord")
        expect(decode(GestureDefinition.self, #"{"fingerCount":3,"direction":"up","enabled":true,"shortcut":{\#(chord)},"builtInAction":"quickPanel"}"#)?.action == .builtIn(.quickPanel), "a saved gesture built-in wins over its chord")
        expect(decode(GestureDefinition.self, #"{"fingerCount":3,"direction":"up","enabled":true,"shortcut":{\#(chord)}}"#)?.sentShortcut != nil, "a saved gesture chord is still sent")
        var unfinished = GestureDefaults.all[2]
        unfinished.openTarget = OpenTarget(kind: .website, destination: "")
        expect(unfinished.action == nil && unfinished.sentShortcut == nil, "an unfinished website runs nothing, not the kept chord")

        let entry = #""id":"\#(script)","title":"T""#
        expect(decode(MenuBarEntry.self, #"{\#(entry),"kind":"website","destination":"https://example.com"}"#)?.action == .open(URL(string: "https://example.com")!), "a saved menu website still opens")
        expect(decode(MenuBarEntry.self, #"{\#(entry),"kind":"file","destination":"/tmp"}"#)?.action == .open(URL(fileURLWithPath: "/tmp")), "a saved menu path still opens")
        expect(decode(MenuBarEntry.self, #"{\#(entry),"kind":"action","builtInAction":"appSwitcher"}"#)?.action == .builtIn(.appSwitcher), "a saved menu built-in still runs")
        expect(decode(MenuBarEntry.self, #"{\#(entry),"kind":"action","shortcutID":"\#(script)"}"#)?.action == .script(id), "a saved menu script still runs")
        expect(decode(MenuBarEntry.self, #"{\#(entry),"kind":"action"}"#)?.action == nil, "a saved empty menu entry stays empty")
        expect(decode(MenuBarEntry.self, #"{\#(entry),"kind":"separator"}"#)?.action == nil, "a saved separator runs nothing")

        var both = MenuBarEntry(id: id, title: "T", kind: .action, builtInAction: .launcher, shortcutID: nil)
        both.keyboardShortcut = KeyShortcut(keyCode: 40, modifiers: .maskCommand)
        expect(!both.isValid, "a menu entry cannot hold two actions")
        both.builtInAction = nil
        expect(both.isValid && both.action == both.keyboardShortcut.map(AssignedAction.keyboard), "a menu entry can send a chord")

        let shortcut = KeyShortcut(keyCode: 96, modifiers: .maskCommand)
        expect((try? JSONDecoder().decode(KeyShortcut.self, from: JSONEncoder().encode(shortcut))) == shortcut, "a chord survives carrying its display name")
        expect(shortcut.displayName == "⌘F5", "function keys have names")
    }

    private static func keysThroughTheTap(_ expect: Expect) {
        let source = CGEventSource(stateID: .privateState)
        // Function keys always carry the Fn flag, pressed or not.
        func key(_ code: CGKeyCode, up: Bool = false, flags: CGEventFlags = .maskSecondaryFn, repeating: Bool = false) -> CGEvent {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: !up)!
            event.flags = flags
            event.setIntegerValueField(.keyboardEventAutorepeat, value: repeating ? 1 : 0)
            return event
        }
        let library = [ScriptShortcut.new()]
        var bindings = FunctionKeyBinding.defaults
        bindings[4].builtInAction = .launcher // F5
        bindings[4].enabled = true
        bindings[6].scriptShortcutID = UUID() // F7, a deleted script
        bindings[6].enabled = true
        bindings[7].builtInAction = .launcher // F8, switched off
        let engine = ShortcutEngine()
        engine.configure(shortcuts: library, panelHotkey: nil, functionKeys: bindings)

        expect(engine.processForTesting(key(97)) != nil, "an unassigned key passes through")
        expect(engine.processForTesting(key(97, up: true)) != nil, "an unassigned key's release passes through")
        expect(engine.processForTesting(key(98)) != nil, "a key whose script was deleted passes through")
        expect(engine.processForTesting(key(100)) != nil, "a key that is off passes through, whatever it holds")
        expect(engine.processForTesting(key(96, flags: [.maskSecondaryFn, .maskCommand])) != nil, "a chord on an assigned key passes through")
        expect(engine.processForTesting(key(96)) == nil, "an assigned key does not reach the front app")
        expect(engine.processForTesting(key(96, repeating: true)) == nil, "its autorepeat does not either")
        expect(engine.processForTesting(key(96, up: true)) == nil, "nor its release")
        expect(engine.processForTesting(key(96, up: true)) != nil, "a release with no press owed passes through")
        expect(engine.processForTesting(key(96, flags: [])) == nil, "the key matches with or without the Fn flag")
        _ = engine.processForTesting(key(96, up: true))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) // The presses above run their action on the next pass.

        // A saved hotkey on the bare key keeps it, whichever comes first.
        var held = ScriptShortcut.new()
        held.hotkey = KeyShortcut(keyCode: 96, modifiers: [])
        var ran: [UUID] = [], assigned: [AssignedAction] = []
        engine.runHandler = { ran.append($0) }
        engine.assignedHandler = { assigned.append($0) }
        engine.configure(shortcuts: [held], panelHotkey: nil, functionKeys: bindings)
        _ = engine.processForTesting(key(96))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        expect(ran == [held.id] && assigned.isEmpty, "a saved hotkey on the bare key is not stolen")
    }

    private static func topRow(_ expect: Expect) {
        func media(_ keyType: Int, down: Bool = true, repeating: Bool = false, flags: NSEvent.ModifierFlags = []) -> CGEvent {
            let data1 = keyType << 16 | (down ? 0x0A : 0x0B) << 8 | (repeating ? 1 : 0)
            return NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                      context: nil, subtype: 8, data1: data1, data2: -1)!.cgEvent!
        }
        expect(FunctionKeyTopRow.press(subtype: 8, data1: 0 << 16 | 0x0A00) == .init(number: 12, isDown: true, isRepeat: false), "sound up is F12")
        expect(FunctionKeyTopRow.press(subtype: 8, data1: 3 << 16 | 0x0B01) == .init(number: 1, isDown: false, isRepeat: true), "brightness down is F1")
        expect(FunctionKeyTopRow.press(subtype: 7, data1: 0 << 16 | 0x0A00) == nil, "another subtype is not a key")
        expect(FunctionKeyTopRow.press(subtype: 8, data1: 6 << 16 | 0x0A00) == nil, "the power key is no function key")
        expect(FunctionKeyTopRow.press(from: media(16))?.number == 8, "play is read back from a real event")

        var bindings = FunctionKeyBinding.defaults
        bindings[11].builtInAction = .launcher // F12
        bindings[11].enabled = true
        let engine = ShortcutEngine()
        engine.functionKeysAreStandard = { false }
        engine.configure(shortcuts: [], panelHotkey: nil, functionKeys: bindings, captureTopRow: false)
        expect(engine.processTopRowForTesting(media(0)) != nil, "sound keys stay themselves until asked for")

        engine.configure(shortcuts: [], panelHotkey: nil, functionKeys: bindings, captureTopRow: true)
        expect(engine.processTopRowForTesting(media(1)) != nil, "a key with no action stays itself")
        expect(engine.processTopRowForTesting(media(0, flags: .option)) != nil, "a chord on the key stays itself")
        expect(engine.processTopRowForTesting(media(0)) == nil, "an assigned key's press is taken")
        expect(engine.processTopRowForTesting(media(0, repeating: true)) == nil, "its repeat is taken")
        expect(engine.processTopRowForTesting(media(0, down: false)) == nil, "its release is taken")
        expect(engine.processTopRowForTesting(media(0, down: false)) != nil, "a release with no press owed passes")

        engine.functionKeysAreStandard = { true }
        expect(engine.processTopRowForTesting(media(0)) != nil, "with standard function keys, Fn plus the key is still sound")
    }

    private static func systemSettings(_ expect: Expect) {
        func hotKey(_ enabled: Int, _ keyCode: Int, _ modifiers: Int) -> [String: Any] {
            ["enabled": NSNumber(value: enabled), "value": ["parameters": [NSNumber(value: 65535), NSNumber(value: keyCode), NSNumber(value: modifiers)]]]
        }
        expect(SystemFunctionKeys.read(standard: true, symbolicHotKeys: nil).shortcuts == [11: "Show Desktop"], "Show Desktop is on F11 until changed")
        expect(SystemFunctionKeys.read(standard: true, symbolicHotKeys: ["36": hotKey(0, 103, 8_388_608)]).shortcuts.isEmpty, "turned off, it is not reported")
        expect(SystemFunctionKeys.read(standard: true, symbolicHotKeys: ["36": hotKey(1, 103, 8_388_608)]).shortcuts[11] == "Show Desktop", "the Fn flag still counts as the bare key")
        let moved = SystemFunctionKeys.read(standard: false, symbolicHotKeys: ["36": hotKey(1, 96, 0), "99": hotKey(1, 111, 0), "98": hotKey(1, 109, 1_048_576), "97": hotKey(1, 40, 0)])
        expect(moved.shortcuts == [5: "Show Desktop", 12: "a keyboard shortcut"] && !moved.standard, "only bare function keys are reported")
    }

    private static func settingsAndConflicts(_ expect: Expect, _ failures: inout [String]) {
        let suite = "FunctionKeysTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let settings = AppSettings(defaults: defaults)
        expect(settings.functionKeys.map(\.number) == Array(1...12) && settings.functionKeys.allSatisfy { $0.action == nil && !$0.enabled }, "every key starts off with no action")
        let number = #""number":5,"builtInAction":"launcher""#
        expect((try? JSONDecoder().decode(FunctionKeyBinding.self, from: Data("{\(number)}".utf8)))?.activeAction == .builtIn(.launcher), "a key saved before the switch stays on")
        let off = try? JSONDecoder().decode(FunctionKeyBinding.self, from: Data(#"{\#(number),"enabled":false}"#.utf8))
        expect(off?.activeAction == nil && off?.action != nil, "a key saved off stays off and keeps its action")
        expect(!settings.functionKeysCaptureTopRow, "the brightness and sound keys start as themselves")
        let library = ShortcutLibrary(fileURL: folder.appendingPathComponent("library.json"), defaults: defaults)
        let model = AppModel(settings: settings, shortcutLibrary: library)

        var bindings = settings.functionKeys
        bindings[4].builtInAction = .launcher
        bindings[4].enabled = true
        expect(model.setFunctionKeys(bindings) == nil && settings.functionKeys[4].action == .builtIn(.launcher), "a free key takes an action")
        expect(AppSettings(defaults: defaults).functionKeys == settings.functionKeys, "actions persist")
        expect(model.hotkeyConflict(KeyShortcut(keyCode: 96, modifiers: [])) != nil, "a bare hotkey on an assigned key is refused")
        expect(model.hotkeyConflict(KeyShortcut(keyCode: 96, modifiers: .maskCommand)) == nil, "a chord on an assigned key is free")

        // A saved hotkey on the bare key: imported libraries can hold one.
        settings.launcherHotkey = KeyShortcut(keyCode: 97, modifiers: [])
        var clash = settings.functionKeys
        clash[5].builtInAction = .quickPanel
        expect(model.setFunctionKeys(clash) == nil && settings.functionKeys[5].action != nil, "a key that is off can hold an action a hotkey would block")
        clash[5].enabled = true
        let refused = model.setFunctionKeys(clash)
        expect(refused?.contains("F6") == true && settings.functionKeys[5].activeAction == nil, "a key a hotkey holds refuses to turn on and says why")
        settings.launcherHotkey = KeyShortcut(keyCode: 96, modifiers: .maskCommand)
        expect(model.functionKeyChords(settings.functionKeys[4]) == "⌘F5 still runs the App Launcher.", "a chord on the same key is named")
        settings.launcherHotkey = nil

        var broken = settings.functionKeys
        broken[0].number = 13
        expect(FunctionKeyBinding.normalized(broken).map(\.number) == Array(1...12), "a bad number never takes a key's place")
        do {
            let good = try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings.functionKeys))
            expect((try? BridgeRequest.decode(type: "functionKeys.set", payload: ["definitions": good])) != nil, "bindings cross the bridge")
            let bad = try JSONSerialization.jsonObject(with: JSONEncoder().encode(broken))
            expect((try? BridgeRequest.decode(type: "functionKeys.set", payload: ["definitions": bad])) == nil, "the bridge refuses a bad number")
            let twice = try JSONSerialization.jsonObject(with: JSONEncoder().encode([settings.functionKeys[0], settings.functionKeys[0]]))
            expect((try? BridgeRequest.decode(type: "functionKeys.set", payload: ["definitions": twice])) == nil, "the bridge refuses a key twice")
            var long = HotCornerDefaults.all[0]
            long.openTarget = OpenTarget(kind: .website, destination: String(repeating: "x", count: OpenTarget.maximumLength + 1))
            let corner = try JSONSerialization.jsonObject(with: JSONEncoder().encode([long]))
            expect((try? BridgeRequest.decode(type: "hotCorners.set", payload: ["definitions": corner])) == nil, "the bridge refuses an overlong target")
        } catch { failures.append("Function keys: \(error)") }

        let snapshot = StateSnapshot(model: model)
        expect(snapshot.builtInActions.map(\.id) == BuiltInAction.allCases.map(\.rawValue), "the snapshot lists every built-in action")
        expect(snapshot.functionKeys.keys.count == 12 && snapshot.functionKeys.keys[4].builtInAction == "launcher", "the snapshot carries every key")
    }
}
#endif
