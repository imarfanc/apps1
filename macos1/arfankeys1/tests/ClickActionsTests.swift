import AppKit

func clickActionsSelfTest() throws {
    func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        if !value() { throw LayoutError("Click actions: " + message) }
    }
    func parse(_ key: String) throws -> KeyboardLayout {
        try LayoutParser.parse(Data("{\"rows\":[[\(key)]]}".utf8), id: "click-test")
    }
    func rejects(_ key: String) throws {
        do { _ = try parse(key) } catch is LayoutError { return }
        throw LayoutError("Click actions: accepted invalid action \(key)")
    }
    let layout = try parse(#"{"key":"a","rightClick":{"key":"z","mods":["cmd","shift"],"label":"Redo"},"middleClick":{"text":"hello"}}"#)
    let output = RecordingOutput()
    let engine = KeyboardEngine(output: output) { _, _, _, _ in "a" }
    let view = KeyboardView(engine: engine)
    view.layout = layout
    view.frame = NSRect(x: 0, y: 0, width: 116, height: 110)
    let point = NSPoint(x: 30, y: 30)
    var sounds = 0
    view.onPress = { _ in sounds += 1 }
    var fallbackCount = 0
    view.menuProvider = {
        fallbackCount += 1
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: nil, keyEquivalent: "")
        return menu
    }
    try check(view.secondaryClick(at: point, button: 1) == nil, "direct right action does not open a menu")
    try check(output.strokes.count == 2 && output.strokes[0].code == KeyCatalog.named["z"]?.code
              && output.strokes[0].down && !output.strokes[1].down
              && output.strokes[0].flags == CGEventFlags([.maskCommand, .maskShift]).rawValue,
              "right click sends only the alternate chord, down and up")
    engine.repeatHeld()
    try check(output.strokes.count == 2, "alternate action never remains held")
    _ = view.secondaryClick(at: point, button: 2)
    try check(output.typed == ["hello"] && sounds == 2 && fallbackCount == 0, "middle click types its action once")
    _ = view.secondaryClick(at: point, button: 3)
    try check(output.typed == ["hello"] && sounds == 2, "other mouse buttons are ignored")

    view.layout = try parse(#"{"key":"v","rightClick":{"menu":[{"key":"v","mods":["cmd"],"label":"Paste","symbol":"clipboard"},{"separator":true},{"text":"example","label":"Insert text"},{"open":"Example App","label":"Open app"}]}}"#)
    guard let menu = view.secondaryClick(at: point, button: 1) else { throw LayoutError("Click actions: missing custom menu") }
    try check(menu.items.map(\.title) == ["Paste  ⌘V", "", "Insert text", "Open app", "", "Keyboard"], "menu labels, separators and keyboard submenu")
    try check(menu.items[0].image != nil && menu.items[1].isSeparatorItem
              && menu.items.last?.submenu?.items.first?.title == "Settings…", "native menu icons and fallback controls")
    try check(output.strokes.count == 2 && output.typed == ["hello"], "opening or dismissing a menu does not type")
    menu.performActionForItem(at: 2)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    try check(output.typed == ["hello", "example"] && sounds == 3, "chosen menu action runs exactly once after tracking")
    menu.performActionForItem(at: 3)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    try check(output.opened == ["Example App"], "menu can open an app through the normal engine")
    let before = output.strokes.count
    _ = view.secondaryClick(at: point, button: 2)
    try check(output.strokes.count == before && output.typed.count == 2, "unassigned middle click does nothing")
    view.layout = try parse(#""a""#)
    try check(view.secondaryClick(at: point, button: 1)?.items.first?.title == "Settings…", "old layouts keep their right-click menu")
    try check(view.secondaryClick(at: .zero, button: 1) != nil, "right-click background keeps keyboard menu")

    // Left clicks still send the primary key, even with alternate actions configured.
    view.layout = layout
    engine.press(layout.keys[0]); engine.release()
    try check(output.strokes.suffix(2).allSatisfy { $0.code == KeyCatalog.named["a"]?.code }, "primary key is unchanged")
    // Starting an alternate action releases an already held primary key.
    engine.press(layout.keys[0])
    _ = view.secondaryClick(at: point, button: 2)
    try check(output.strokes.last?.down == false && output.typed.last == "hello", "alternate click releases a held primary key")

    try rejects(#"{"key":"a","rightClick":false}"#)
    try rejects(#"{"key":"a","rightClick":{"menu":[]}}"#)
    try rejects(#"{"key":"a","rightClick":{"menu":[{"separator":true}]}}"#)
    try rejects(#"{"key":"a","rightClick":{"menu":[{"separator":1}]}}"#)
    try rejects(#"{"key":"a","middleClick":{"menu":["b"]}}"#)
    try rejects(#"{"key":"a","rightClick":{"key":"b","middleClick":"c"}}"#)
    try rejects(#"{"key":"a","rightClick":{"key":"b","text":"c"}}"#)
    try rejects(#"{"key":"a","rightClick":{"gap":1}}"#)
    try rejects(#"{"key":"a","rightClick":{"menu":["b"],"key":"c"}}"#)
    try rejects(#"{"key":"a","middleClick":"unknown-key"}"#)
    try rejects(#"{"key":"a","rightClick":{"menu":["# + Array(repeating: #""a""#, count: 33).joined(separator: ",") + "]}}")
    try rejects(#"{"key":"a","rightClick":{"layout":"b","key":"c"}}"#)

    // Layout keys switch the keyboard, type nothing, and never repeat.
    let switcher = try parse(#"{"layout":"youtube1","label":"YouTube","rightClick":{"layout":"youtube2"}}"#)
    let switchOutput = RecordingOutput()
    let switchEngine = KeyboardEngine(output: switchOutput) { _, _, _, _ in "a" }
    var switched: [String] = []
    switchEngine.onSwitchLayout = { switched.append($0) }
    let switchView = KeyboardView(engine: switchEngine)
    switchView.layout = switcher
    switchView.frame = view.frame
    try check(switcher.keys[0].targetLayout == "youtube1" && switchEngine.legend(for: switcher.keys[0]).primary == "YouTube",
              "a layout key parses with its label")
    switchEngine.press(switcher.keys[0])
    switchEngine.repeatHeld()
    switchEngine.release()
    _ = switchView.secondaryClick(at: point, button: 1)
    try check(switched == ["youtube1", "youtube2"] && switchOutput.strokes.isEmpty && switchOutput.typed.isEmpty,
              "layout keys and their right-click switch layouts without typing")

    let linkOutput = RecordingOutput()
    let linkEngine = KeyboardEngine(output: linkOutput) { _, _, _, _ in "a" }
    let links = try parse(#"{"url":"https://example.com/a","open":"Google Chrome","label":"Example"},{"url":"https://example.com/b"},{"key":"l","times":3}"#)
    links.keys.forEach { linkEngine.press($0); linkEngine.release() }
    try check(linkOutput.opened == ["https://example.com/a in Google Chrome", "https://example.com/b"]
              && linkEngine.legend(for: links.keys[1]).primary == "example.com", "url keys open their page, in an app when named")
    try check(linkOutput.strokes.map(\.down) == [true, false, true, false, true, false] && linkOutput.strokes.allSatisfy { $0.code == 37 },
              "a times key sends that many taps")
    try rejects(#"{"url":"ftp://example.com"}"#)
    try rejects(#"{"key":"l","times":0}"#)
    try rejects(#"{"text":"hi","times":2}"#)
    let alternateLinks = try parse(#"{"key":"a","rightClick":{"url":"https://example.com/right"},"middleClick":{"url":"https://example.com/middle","open":"Google Chrome"}}"#)
    view.layout = alternateLinks
    _ = view.secondaryClick(at: point, button: 1)
    _ = view.secondaryClick(at: point, button: 2)
    try check(output.opened.suffix(2) == ["https://example.com/right", "https://example.com/middle in Google Chrome"],
              "alternate URL actions work with and without a browser")
    try rejects(#"{"key":"a","rightClick":{"url":"https://example.com","key":"b"}}"#)
    try rejects(#"{"url":"https:"}"#)
    try rejects(#"{"key":"a","times":true}"#)
    try rejects(#"{"key":"shift","times":3}"#)
    try rejects(#"{"key":"a","iconScale":true}"#)
    var typedInputs: [String] = []
    linkEngine.onInput = { if case .text(let text) = $0 { typedInputs.append(text) } }
    linkEngine.press(links.keys[2]); linkEngine.release()
    try check(typedInputs == ["a", "a", "a"], "every tap updates word prediction")

}
