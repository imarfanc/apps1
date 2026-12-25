import AppKit

func modifierEventsSelfTest() throws {
    func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        if !value() { throw LayoutError("Global modifiers: " + message) }
    }
    let output = RecordingOutput()
    let engine = KeyboardEngine(output: output) { _, _, _, _ in "a" }
    let state = ModifierEventState()
    var published: [CGEventFlags] = []
    engine.onModifiersChanged = { state.flags = $0; published.append($0) }
    func key(_ name: String) -> LayoutKey {
        let key = KeyCatalog.named[name]!
        return LayoutKey(code: key.code, modifier: key.modifier, isCharacter: key.isCharacter)
    }
    func event(_ type: CGEventType, own: Bool = false, menu: Bool = false, physical: CGEventFlags = []) -> (flags: CGEventFlags, finished: Bool) {
        state.process(type: type, keyCode: 0, original: physical, ownWindow: own, menuBar: menu)
    }
    engine.press(key("shift"))
    try check(published == [.maskShift], "latching Shift publishes a system modifier change")
    try check(event(.leftMouseDown).flags == .maskShift && engine.latch(.shift) == .once, "Finder mouse-down receives Shift")
    try check(event(.leftMouseDragged).flags == .maskShift, "Shift survives dragging")
    let up = event(.leftMouseUp)
    try check(up.flags == .maskShift && up.finished, "mouse-up still carries Shift before release")
    engine.finishExternalInput()
    try check(engine.latch(.shift) == .off && published.last == [], "external click releases a one-shot latch")
    engine.press(key("opt"))
    try check(event(.flagsChanged, physical: .maskShift).flags == [.maskAlternate, .maskShift], "physical modifiers combine with Option")
    try check(!event(.leftMouseDown, menu: true).finished && !event(.leftMouseUp, menu: true).finished,
              "opening Edit in the menu bar retains Option")
    try check(event(.mouseMoved).flags == .maskAlternate, "menu tracking receives Option for Copy as Pathname")
    try check(event(.leftMouseDown).flags == .maskAlternate && event(.leftMouseUp).finished, "choosing an alternate menu item consumes one-shot Option")
    engine.finishExternalInput()
    engine.press(key("cmd")); engine.press(key("cmd"))
    _ = event(.leftMouseDown); _ = event(.leftMouseUp)
    engine.finishExternalInput()
    try check(engine.latch(.command) == .locked && state.flags == .maskCommand, "locked modifiers survive repeated selection clicks")
    try check(event(.leftMouseDown, own: true).flags.isEmpty && !event(.leftMouseUp, own: true).finished,
              "keyboard clicks do not consume latches or acquire a synthetic Control-click")
    engine.reset()
    try check(state.flags.isEmpty && published.last == [], "hide/reset releases global modifiers")
    engine.press(key("shift"))
    try check(event(.keyDown).flags == .maskShift, "physical key-down receives sticky Shift")
    try check(event(.keyUp).finished, "physical key-up completes the one-shot")
    engine.finishExternalInput()
    try check(engine.latchedFlags.isEmpty, "physical typing releases one-shot Shift")
    engine.press(key("opt"))
    _ = event(.rightMouseDown)
    try check(!event(.rightMouseUp).finished && event(.mouseMoved).flags == .maskAlternate,
              "opening a context menu retains Option")
    engine.reset()
    state.reset()
    try check(!event(.leftMouseUp).finished && event(.mouseMoved).flags.isEmpty, "no modifier leaks after reset")
    try check(output.strokes.isEmpty, "modifier tests never send keyboard or mouse events")
}
