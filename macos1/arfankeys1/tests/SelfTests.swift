import AppKit

func smartPunctuationSelfTest() throws {
    func check(_ value: Bool, _ message: String) throws {
        if !value { throw LayoutError("Smart punctuation: " + message) }
    }
    let keys = try LayoutParser.parse(Data(#"{"rows":[["space",".","a"]]}"#.utf8), id: "punctuation").keys
    let (space, period, letter) = (keys[0], keys[1], keys[2])
    let output = RecordingOutput()
    let engine = KeyboardEngine(output: output) { code, _, _, _ in code == 47 ? "." : "a" }
    func tap(_ key: LayoutKey) { engine.press(key); engine.release() }
    func sent() -> [CGKeyCode] { defer { output.strokes = [] }; return output.strokes.filter(\.down).map(\.code) }
    var inputs: [KeyInput] = []
    engine.onInput = { inputs.append($0) }

    tap(space); _ = sent(); inputs = []
    tap(period)
    try check(sent() == [51, 47, 49] && inputs == [.deleteBackward, .text("."), .text(" ")], "a period after a typed space takes its place")
    engine.insert("word ", deleting: 0); _ = sent()
    tap(period)
    try check(sent() == [51, 47, 49], "a picked suggestion's space moves too")
    tap(letter); tap(period)
    try check(sent() == [0, 47], "a period after a letter is typed as it is")
    tap(space); engine.noteExternalInput(); _ = sent()
    tap(period)
    try check(sent() == [47], "a physical key or click in between leaves the space alone")
    engine.textBeforeCursor = { "word" }
    tap(space); _ = sent()
    tap(period)
    try check(sent() == [47], "no space before the cursor, nothing to move")
    engine.textBeforeCursor = { "word " }
    engine.smartPunctuation = false
    tap(space); _ = sent()
    tap(period)
    try check(sent() == [47], "the setting turns it off")
}

func selfTest() throws {
    try smartPunctuationSelfTest()
    try dataBackupSelfTest()
    try clickActionsSelfTest()
    try modifierEventsSelfTest()
    try learningSelfTest()
    func check(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !value() { throw NSError(domain: "SelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    func unwrap<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw NSError(domain: "SelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        return value
    }
    func parse(_ json: String) throws -> KeyboardLayout { try LayoutParser.parse(Data(json.utf8), id: "test") }
    func rejects(_ json: String, _ expected: String) throws {
        do { _ = try parse(json) } catch let error as LayoutError {
            try check(error.description.contains(expected), "Expected “\(expected)” in “\(error.description)”")
            return
        }
        try check(false, "Accepted a bad layout: \(json)")
    }

    // Bundled layouts: every file loads, fills its rows, and no two keys overlap.
    let bundled = Bundle.main.resourceURL?.appendingPathComponent("Layouts", isDirectory: true)
    let store = LayoutStore(bundledFolder: bundled, userFolder: nil)
    try check(store.problems.isEmpty, "Bundled layout problems: \(store.problems)")
    try check(store.layouts.first?.id == LayoutStore.defaultID, "Default layout leads the list")
    try check(store.layouts.count >= 5, "Bundled layouts found")
    for layout in store.layouts {
        for (index, key) in layout.keys.enumerated() {
            try check(key.frame.minX >= -0.001 && key.frame.maxX <= layout.size.width + 0.001
                      && key.frame.maxY <= layout.size.height + 0.001, "\(layout.id): key \(index) inside the layout")
            for other in layout.keys[(index + 1)...] {
                try check(!key.frame.insetBy(dx: 0.001, dy: 0.001).intersects(other.frame), "\(layout.id): keys overlap")
            }
        }
        let area = layout.keys.reduce(0) { $0 + $1.frame.width * $1.frame.height }
        // shortcuts3 deliberately leaves gaps around its arrow cluster and shortcut icons.
        // Keep the fill check over the remaining area.
        let reservedArea: CGFloat = layout.id == "shortcuts3" ? 9 : 0
        try check(area > (layout.size.width * layout.size.height - reservedArea) * 0.9, "\(layout.id): rows are filled")
    }
    let shortcuts3 = try unwrap(store.layout(id: "shortcuts3"), "shortcuts3 exists")
    func s3(_ name: String, _ match: (LayoutKey) -> Bool) throws -> CGRect {
        try unwrap(shortcuts3.keys.first(where: match), "shortcuts3 has \(name)").frame
    }
    let volume = try s3("volume") { $0.control == .volume }, mute = try s3("mute") { $0.control == .mute }
    let fn = try s3("Fn") { $0.modifier == .fn }, ropt = try s3("right Option") { $0.modifier == .option && $0.code == 61 }
    let up = try s3("up") { $0.code == 126 }, down = try s3("down") { $0.code == 125 }
    try check(!shortcuts3.keys.contains { $0.code == 60 }, "shortcuts3 removes right Shift")
    try check(volume.minY == 0 && volume.maxY == mute.minY && abs(volume.minX - mute.minX) < 0.001
              && abs(volume.maxX - shortcuts3.size.width) < 0.001 && abs(mute.maxX - shortcuts3.size.width) < 0.001,
              "Volume fills the four rows above Mute at the right edge")
    try check(abs(fn.minX - ropt.maxX) < 0.001 && fn.minY == ropt.minY, "Fn sits beside right Option")
    try check(abs(up.minX - down.minX) < 0.001, "Up sits above Down")
    let volumeSlider = SystemVolumeSlider()
    try check(volumeSlider.minValue == 0 && volumeSlider.maxValue == 100
              && volumeSlider.numberOfTickMarks == 11 && volumeSlider.allowsTickMarkValuesOnly,
              "Volume slider snaps at every ten percent")
    let youtube2 = try unwrap(store.layout(id: "youtube2"), "youtube2 exists")
    try check(Set(youtube2.keys.compactMap(\.control)) == [.volume, .mute, .youtubeSpeed]
              && !youtube2.keys.contains { [125, 126].contains($0.code) && $0.label?.hasPrefix("Volume") == true },
              "youtube2 trades its volume and speed keys for sliders")
    try check(youtube2.keys.filter { $0.times == 3 }.map(\.code) == [38, 37] && youtube2.keys.filter { $0.url != nil }.count == 3,
              "youtube2 has ±30 s and three YouTube links")
    let ytVolume = try unwrap(youtube2.keys.first { $0.control == .volume }, "youtube2 has volume")
    let ytMute = try unwrap(youtube2.keys.first { $0.control == .mute }, "youtube2 has mute")
    try check(ytVolume.frame.minY == 0 && ytVolume.frame.maxY == ytMute.frame.minY && ytVolume.frame.minX == ytMute.frame.minX
              && abs(ytVolume.frame.maxX - youtube2.size.width) < 0.001, "youtube2 volume runs down the right from the top, above Mute")
    try check(youtube2.keys.first { $0.label == "Play / Pause" }?.iconScale == 1.8, "youtube2 has a big play button")
    // Each direction: 5 s on click, 10 s (J or L) on middle-click, 30 s to 5 min from the menu.
    for (name, five, ten) in [("Forward", CGKeyCode(124), CGKeyCode(37)), ("Back", 123, 38)] {
        let key = try unwrap(youtube2.keys.first { $0.label == "\(name) 5s" && $0.rightClick != nil }, "youtube2 has the \(name) key")
        guard case .key(let middle)? = key.middleClick, case .menu(let skips)? = key.rightClick else {
            throw NSError(domain: "SelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name) key clicks"])
        }
        let seconds = skips.compactMap { $0.map { ($0.code == ten ? 10 : $0.code == five ? 5 : 0) * $0.times } }
        try check(key.code == five && middle.code == ten && seconds == [30, 45, 60, 90, 120, 300],
                  "\(name) steps 5 s, 10 s on middle-click, 30 s to 5 min from its menu")
    }
    let keyboard = try unwrap(youtube2.keys.first { $0.targetLayout == "shortcuts2-full" }, "youtube2 has the keyboard key")
    guard case .key(let quick)? = keyboard.middleClick, case .menu(let boards)? = keyboard.rightClick else {
        throw NSError(domain: "SelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "keyboard key clicks"])
    }
    try check(quick.targetLayout == "shortcuts3" && boards.map { $0?.targetLayout } == ["shortcuts3", "shortcuts2-full"],
              "The keyboard key's middle-click goes to shortcuts3 and its menu offers both keyboards")
    try check(YouTubeSpeedControl.speeds == [0.7, 0.9, 1, 1.35, 1.7, 2]
              && YouTubeSpeedControl().slider.numberOfTickMarks == 6
              && YouTubeSpeedControl.format(1) == "1×" && YouTubeSpeedControl.format(1.35) == "1.35×",
              "Speed slider snaps to six speeds")
    // Complete requests out of order without contacting Chrome or changing playback.
    var speedReplies: [(Result<String, ChromeYouTube.Failure>) -> Void] = []
    let speedControl = YouTubeSpeedControl { _, reply in speedReplies.append(reply) }
    speedControl.slider.doubleValue = 3
    _ = speedControl.slider.sendAction(speedControl.slider.action, to: speedControl.slider.target)
    speedControl.slider.doubleValue = 4
    _ = speedControl.slider.sendAction(speedControl.slider.action, to: speedControl.slider.target)
    try check(speedReplies.count == 2, "speed changes send requests")
    speedReplies[1](.success("1.7"))
    speedReplies[0](.success("1.35"))
    try check(speedControl.slider.doubleValue == 4 && speedControl.toolTip == "YouTube speed: 1.7×",
              "an old Chrome reply cannot overwrite the latest speed")
    let ansi = try unwrap(store.layout(id: "mac-ansi"), "mac-ansi exists")
    try check(ansi.keys.count == 78 && ansi.size == CGSize(width: 14.5, height: 5.75), "mac-ansi shape")
    try check(store.layout(id: "gone")?.id == LayoutStore.defaultID, "A missing layout falls back to the default")
    let full = try unwrap(store.layout(id: "mac-full"), "mac-full exists")
    let enter = try unwrap(full.keys.first { $0.code == 76 }, "mac-full has a number pad Enter")
    try check(full.keys.count == 108 && enter.frame.height == 2 && abs(enter.frame.maxX - full.size.width) < 0.001
              && enter.frame.maxY == full.size.height, "mac-full shape, with a two-row Enter")
    let shortcuts = try unwrap(store.layout(id: "shortcuts1"), "shortcuts1 exists")
    try check(shortcuts.keys[5].chord == [.maskCommand, .maskShift] && shortcuts.keys[5].code == 9
              && shortcuts.keys[5].label == "Paste App" && shortcuts.keys[5].hint == "⇧⌘V", "A shortcut key keeps its chord as a hint")
    try check(shortcuts.keys[10].app == "Google Chrome" && !shortcuts.keys.contains { KeyCatalog.functionKeys.contains($0.code ?? 0) },
              "shortcuts1 opens Chrome and has no function keys")
    let iconLayout = try unwrap(store.layouts.first { $0.id == "shortcuts2" }, "Icon layout exists")
    let iconKeys = Array(iconLayout.keys.suffix(11))
    let iconView = KeyboardView(engine: KeyboardEngine(output: RecordingOutput()) { _, _, _, _ in nil })
    for original in shortcuts.keys.prefix(11) {
        let iconKey = try unwrap(iconKeys.first { $0.code == original.code && $0.chord == original.chord && $0.app == original.app },
                                  "Icon row keeps \(original.label ?? "shortcut")")
        try check(iconKey.frame.minY == 5, "Bottom icon row preserves shortcut actions")
        let icon = try unwrap(iconView.legendIcon(for: iconKey), "Icon loads for \(iconKey.label ?? "key")")
        try check(icon.tiffRepresentation != nil, "Icon rasterizes for \(iconKey.label ?? "key")")
    }
    let copyKey = try unwrap(iconKeys.first { $0.label == "Copy" }, "Copy key exists")
    try check(copyKey.svg != nil && copyKey.symbol == nil, "Copy uses an actual SVG")
    try check(iconKeys.allSatisfy(\.iconOnly), "The bottom row opts into icon-only rendering")
    try check(iconView.tooltipText(for: copyKey) == "Copy\n⌘C\nMiddle-click: Cut", "The layout's custom tooltip loads")
    try check(iconView.tooltipText(for: LayoutKey(label: "Undo", symbol: "arrow.uturn.backward", hint: "⌘Z")) == "Undo\n⌘Z",
              "An icon without a custom tooltip uses its action and shortcut")
    try check(iconView.tooltipText(for: LayoutKey(symbol: "doc", tooltip: "")) == nil, "Empty tooltip disables one key")
    typealias Row = TooltipContent.Row
    try check(iconView.tooltipContent(for: copyKey) == TooltipContent(text: "", key: LayoutKey(), describe: { _ in "" }).with(
                title: "Copy", rows: [Row(trigger: "Click", shortcut: "⌘C"), Row(trigger: "Middle-click", action: "Cut", shortcut: "⌘X")]),
              "The tooltip table fills in the middle-click shortcut from the key")
    let undoKey = try unwrap(iconKeys.first { $0.label == "Undo" }, "Undo key exists")
    try check(iconView.tooltipContent(for: undoKey)?.rows == [Row(trigger: "Click", shortcut: "⌘Z"),
                                                              Row(trigger: "Right-click", action: "Redo", shortcut: "⇧⌘Z")],
              "Right-click rows show the alternate's chord")
    try check(iconView.tooltipContent(for: undoKey)?.inlineShortcut == nil
              && iconView.tooltipContent(for: LayoutKey(label: "Save", symbol: "doc", hint: "⌘S"))?.inlineShortcut?.shortcut == "⌘S",
              "A lone shortcut sits beside the title")
    let remoteTip = TooltipContent(text: "Slower playback\n⇧,  (<)\nMiddle-click: back 5 seconds", key: LayoutKey(), describe: { _ in "" })
    try check(remoteTip.title == "Slower playback" && remoteTip.details.isEmpty
              && remoteTip.rows == [Row(trigger: "Click", shortcut: "⇧,", note: "<"), Row(trigger: "Middle-click", action: "Back 5 seconds")],
              "Shortcut lines and click lines become rows; notes split off")
    let described = TooltipContent(text: "Back to the keyboard\nSwitches layout\nk", key: LayoutKey(), describe: { _ in "" })
    try check(described.details == ["Switches layout"] && described.rows == [Row(trigger: "Click", shortcut: "K")],
              "Plain sentences stay description; one-letter shortcuts show as keycaps")
    iconView.tooltipDelay = 0
    iconView.layout = iconLayout
    iconView.frame = NSRect(x: 0, y: 0, width: 799, height: KeyboardView.height(for: iconLayout, width: 799))
    let hoverPoint = NSPoint(x: 8 + copyKey.frame.midX * 54, y: 2 + copyKey.frame.midY * 54)
    iconView.hover(at: hoverPoint)
    iconView.showHoveredTooltip()
    try check(iconView.tooltipIndex != nil, "Hover reveals an icon tooltip")
    iconView.showIconTooltips = false
    iconView.showHoveredTooltip()
    try check(iconView.tooltipIndex == nil && iconView.tooltipText(for: copyKey) == nil, "Disabling tooltips clears the bubble and pending display")
    iconView.showIconTooltips = true
    iconView.hover(at: .zero)
    iconView.showHoveredTooltip()
    try check(iconView.tooltipIndex == nil, "Leaving a key clears its tooltip")
    for label in ["Paste", "Save"] {
        let index = try unwrap(iconKeys.firstIndex { $0.label == label }, "\(label) key exists")
        let left = iconKeys[index].frame, right = iconKeys[index + 1].frame
        try check(right.minX > left.maxX + 0.5, "A half-key gap follows Paste and Save")
        let middle = NSPoint(x: 8 + (left.maxX + right.minX) / 2 * 54, y: 2 + left.midY * 54)
        try check(iconView.keyIndex(at: middle) == nil, "A layout gap cannot send a shortcut")
    }
    let swatch = LayoutKey(svg: ##"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path fill="#ff0000" d="M0 0h12v24H0z"/><path fill="currentColor" d="M12 0h12v24H12z"/></svg>"##)
    func pixel(_ key: LayoutKey, _ color: NSColor, _ x: Int) throws -> NSColor {
        let image = try unwrap(iconView.legendIcon(for: key, color: color), "SVG swatch loads")
        let data = try unwrap(image.tiffRepresentation, "SVG swatch rasterizes")
        let bitmap = try unwrap(NSBitmapImageRep(data: data), "SVG swatch bitmap")
        return try unwrap(bitmap.colorAt(x: x * bitmap.pixelsWide / 24, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.deviceRGB), "SVG swatch pixel")
    }
    let red = try pixel(swatch, .white, 6)
    let white = try pixel(swatch, .white, 18)
    let black = try pixel(swatch, .black, 18)
    // AppKit's SVG TIFF uses calibrated RGB; profile conversion can add some green
    // to authored red. Verify its hue survives rather than assuming device RGB bytes.
    try check(red.redComponent > 0.85 && red.greenComponent < 0.25 && red.blueComponent < 0.25,
              "Authored SVG colors survive rendering")
    try check(white.redComponent > 0.95 && black.redComponent < 0.05, "currentColor follows the requested theme color")
    var template = swatch
    template.tintIcon = true
    let tinted = try pixel(template, .white, 6)
    try check(tinted.greenComponent > 0.95, "Explicit template tint remains available")
    try check(iconView.legendIcon(for: LayoutKey(label: "Fallback", symbol: "no.such.symbol")) == nil,
              "Unknown symbol falls back to the label")

    // Exporting a layout: a copy of its file under a new name, which loads like any other.
    let exports = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanKeys1-tests-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: exports) }
    try store.export(ansi, to: exports.appendingPathComponent("My \"Own\" Keys.json"))
    let personal = LayoutStore(bundledFolder: bundled, userFolder: exports)
    let copy = try unwrap(personal.layouts.first { $0.id == "My \"Own\" Keys" }, "The exported layout loads")
    try check(personal.problems.isEmpty && copy.name == "My \"Own\" Keys" && copy.keys.count == ansi.keys.count
              && personal.layouts.count == store.layouts.count + 1, "An export is a renamed copy")

    // The layout format.
    let tintedKey = try parse(##"{"rows":[[{"key":"up","backgroundTint":"#78A6C8"}]]}"##)
    let keyTint = try unwrap(tintedKey.keys[0].backgroundTint?.usingColorSpace(.sRGB), "Keycap tint parses")
    try check(abs(keyTint.redComponent - 120.0 / 255) < 0.001 && abs(keyTint.blueComponent - 200.0 / 255) < 0.001,
              "Keycap tint preserves its RGB components")
    try rejects(#"{"rows":[[{"key":"up","backgroundTint":"blue"}]]}"#, "#RRGGBB")
    try rejects(#"{"rows":[[{"key":"up","backgroundTint":42}]]}"#, "#RRGGBB")
    let sample = try parse(#"{"name":"S","rows":[["a",{"gap":1},{"key":"b","w":2}],[{"stack":[null,"left"]},{"text":"hi","label":"Hi"},{"key":"c","mods":["cmd"]},{"code":50}]]}"#)
    try check(sample.name == "S" && sample.keys.count == 6 && sample.size == CGSize(width: 4, height: 2), "Sample shape")
    try check(sample.keys[1].frame == CGRect(x: 2, y: 0, width: 2, height: 1), "A gap moves the next key")
    try check(sample.keys[2].frame == CGRect(x: 0, y: 1.5, width: 1, height: 0.5), "null leaves a stack slot empty")
    try check(sample.keys[3].text == "hi" && sample.keys[3].label == "Hi" && sample.keys[3].code == nil, "Text key")
    try check(sample.keys[4].chord == .maskCommand && sample.keys[4].label == "⌘C" && sample.keys[4].hint == nil
              && !sample.keys[4].isCharacter, "Chord key")
    try check(sample.keys[5].code == 50 && sample.keys[5].isCharacter, "Key by code")
    let spanning = try parse(#"{"rows":[{"h":1.5,"keys":[{"key":"a","h":3}]},["b"],["c"]]}"#)
    try check(spanning.keys[0].frame.height == 3.5, "\"h\" spans whole rows of any height")
    try rejects(#"{"rows":[[{"key":"a","iconScale":9}]]}"#, "\"iconScale\" must be a number from 0.5 to 3")
    let short = try parse(#"{"rows":[["a","b"],["c"]]}"#)
    try check(short.keys[2].frame.width == 2, "A short row stretches to fit")
    try rejects(#"{"rows":[[{"control":"brightness"}]]}"#, "\"control\" must be one of \"volume\", \"mute\", \"youtube-speed\"")
    try rejects(#"{"rows":[[{"control":"volume","key":"a"}]]}"#, "a control takes only")
    try rejects("[]", "one { } object")
    try rejects(#"{"rows":[]}"#, "at least one row")
    try rejects(#"{"rows":[["a","nope"]]}"#, "row 1, key 2: unknown key \"nope\"")
    try rejects(#"{"rows":[[{"key":"a","w":0}]]}"#, "\"w\" must be a number above 0")
    try rejects(#"{"rows":[[{"key":"a","w":true}]]}"#, "\"w\" must be a number above 0")
    try rejects(#"{"rows":[[{"key":"a","mods":["hyper"]}]]}"#, "unknown modifier")
    try rejects(#"{"rows":[[{"gap":1}]]}"#, "no keys")
    try rejects(#"{"rows":[[{"text":"x","mods":["cmd"]}]]}"#, "\"mods\" needs")
    try rejects(#"{"rows":[[{"key":"c","symbol":42}]]}"#, "nonempty string")
    try rejects(#"{"rows":[[{"key":"c","symbol":"doc","svg":"<svg/>"}]]}"#, "choose either")
    let styled = try parse(#"{"rows":[{"iconOnly":true,"keys":[{"key":"c","symbol":"doc"},{"key":"v","symbol":"clipboard","iconOnly":false}]}]}"#)
    try check(styled.keys[0].iconOnly && !styled.keys[1].iconOnly, "Key style overrides the row default")
    try rejects(#"{"rows":[{"iconOnly":1,"keys":["a"]}]}"#, "true or false")
    try rejects(#"{"rows":[[{"key":"c","tintIcon":"yes"}]]}"#, "true or false")
    try rejects(#"{"rows":[[{"key":"c","tooltip":true}]]}"#, "must be a string")
    let tall = try parse(#"{"rows":[["a",{"key":"b","h":2}],["c",{"gap":1}],[{"open":"/Applications/Nope.app"},{"open":"X","label":"Go"}]]}"#)
    try check(tall.keys[1].frame == CGRect(x: 1, y: 0, width: 1, height: 2) && tall.size.height == 3, "A key can span rows")
    try check(tall.keys[3].app == "/Applications/Nope.app" && tall.keys[3].label == nil && tall.keys[4].label == "Go", "App keys")

    // Typing: sticky modifiers, fn, Caps Lock, text and chord keys.
    let output = RecordingOutput()
    let engine = KeyboardEngine(output: output) { code, shift, _, caps in
        guard let name = KeyCatalog.name(for: code) else { return nil }
        return shift ? KeyCatalog.shiftedUS[name] ?? name.uppercased() : caps ? name.uppercased() : name
    }
    func key(_ name: String) -> LayoutKey {
        let known = KeyCatalog.named[name]!
        return LayoutKey(code: known.code, label: known.label, modifier: known.modifier, isCharacter: known.isCharacter)
    }
    func tap(_ name: String) { engine.press(key(name)); engine.release() }
    func flags(_ index: Int) -> CGEventFlags { CGEventFlags(rawValue: output.strokes[index].flags) }

    tap("a")
    try check(output.strokes == [KeyStroke(code: 0, down: true, flags: 0), KeyStroke(code: 0, down: false, flags: 0)], "Plain key down and up")
    try check(engine.legend(for: key("a")) == Legend(primary: "a") && engine.legend(for: key("1")) == Legend(primary: "1", secondary: "!"), "Plain labels")
    output.strokes = []
    tap("shift")
    try check(engine.latch(.shift) == .once && output.strokes.isEmpty, "Shift latches without typing")
    try check(engine.legend(for: key("a")) == Legend(primary: "A") && engine.legend(for: key("1")) == Legend(primary: "!", secondary: "1"), "Shifted labels")
    tap("a"); tap("a")
    try check(flags(0) == .maskShift && flags(1) == .maskShift && flags(2).isEmpty && engine.latch(.shift) == .off, "Shift holds for one key")
    output.strokes = []
    tap("cmd"); tap("cmd")
    try check(engine.latch(.command) == .locked, "A second tap locks")
    tap("c"); tap("v")
    try check(flags(0) == .maskCommand && flags(2) == .maskCommand, "A locked modifier stays on")
    tap("cmd")
    try check(engine.latch(.command) == .off, "A third tap lets go")
    output.strokes = []
    tap("fn"); tap("left"); tap("left")
    try check(output.strokes[0].code == 115 && flags(0) == .maskSecondaryFn, "fn turns ← into Home")
    try check(output.strokes[2].code == 123 && flags(2) == [.maskNumericPad, .maskSecondaryFn], "Arrows carry a real keyboard's flags")
    output.strokes = []
    tap("caps")
    try check(output.capsLock && engine.latch(.capsLock) == .locked && output.strokes.isEmpty, "Caps Lock switches on")
    tap("a")
    try check(flags(0) == .maskAlphaShift && engine.legend(for: key("a")) == Legend(primary: "A"), "Caps Lock types capitals")
    tap("caps")
    output.strokes = []
    output.heldFlags = .maskAlternate
    tap("a")
    try check(flags(0) == .maskAlternate, "Modifiers held on the physical keyboard apply")
    output.heldFlags = []
    output.strokes = []
    engine.press(key("a")); engine.repeatHeld(); engine.press(key("s")); engine.release()
    try check(output.strokes.map(\.code) == [0, 0, 0, 1, 1] && output.strokes[1].repeating && !output.strokes[2].down, "Repeat, and a new key lets the old one go")
    output.strokes = []
    tap("shift")
    engine.press(sample.keys[3]); engine.release()
    try check(output.typed == ["hi"] && output.strokes.isEmpty && engine.latch(.shift) == .off, "A text key types its text")
    engine.press(sample.keys[4]); engine.release()
    try check(output.strokes.first?.code == 8 && flags(0) == .maskCommand, "A chord key sends its modifiers")
    tap("opt"); tap("opt"); engine.reset()
    try check(engine.latch(.option) == .off, "Hiding the keyboard drops latched modifiers")
    engine.press(tall.keys[3]); engine.release()
    try check(output.opened == ["/Applications/Nope.app"], "An app key opens its app")
    try check(engine.legend(for: tall.keys[3]) == Legend(primary: "Nope") && engine.legend(for: shortcuts.keys[5]) == Legend(primary: "Paste App", secondary: "⇧⌘V"),
              "Labels for app and shortcut keys")

    // Word suggestions: the tracker follows what the keys type.
    let tracker = WordTracker()
    tracker.isSecure = { false }
    tracker.complete = { word in ["Test", "Testing", "Testing", "Tests", "taste"].filter { _ in word.lowercased().hasPrefix("t") } }
    var inputs: [KeyInput] = []
    engine.onInput = { inputs.append($0); tracker.handle($0) }
    tap("shift"); tap("t"); tap("e"); tap("s"); tap("t")
    try check(tracker.word == "Test" && tracker.suggestions(limit: 2) == ["Testing", "Tests"], "The typed word and its completions")
    try check(tracker.replacement(for: "Testing") == (0, "ing ") && tracker.replacement(for: "taste") == (4, "taste "), "Finishing or replacing a word")
    tap("delete")
    try check(tracker.word == "Tes" && inputs.last == .deleteBackward, "Delete shortens the word")
    tap("'"); tap("s")
    try check(tracker.word == "Tes's", "An apostrophe stays inside a word")
    tap("space")
    try check(tracker.word.isEmpty && inputs.last == .text(" ") && tracker.suggestions(limit: 3).isEmpty, "Space ends the word")
    tap("a"); tap("cmd"); tap("a")
    try check(tracker.word.isEmpty && inputs.last == .other, "A shortcut ends the word")
    tap("a"); tap("left")
    try check(tracker.word.isEmpty, "Moving the cursor ends the word")
    engine.onInput = nil
    output.strokes = []; output.typed = []
    engine.insert("ing ", deleting: 2)
    try check(output.strokes.map(\.code) == [51, 51, 51, 51] && output.typed == ["ing "], "A picked suggestion backspaces, then types")

    // With an AI provider on, the tracker also keeps the sentences before the word. Otherwise it never does.
    tracker.typed("Hello there, fr")
    try check(tracker.word == "fr" && tracker.context.isEmpty, "No context is kept without a provider")
    tracker.reset()
    tracker.keepsContext = true
    tracker.typed("Hello there, fr")
    try check(tracker.context == "Hello there, " && tracker.word == "fr", "Context and word")
    tracker.accept("friend")
    try check(tracker.context == "Hello there, friend " && tracker.word.isEmpty, "A picked suggestion joins the context")
    tracker.deleteBackward()
    try check(tracker.context == "Hello there, " && tracker.word == "friend", "Deleting a space returns to the word before it")
    tracker.typed(" ok\r")
    try check(tracker.context.isEmpty && tracker.word.isEmpty, "Return forgets the text")
    tracker.typed(String(repeating: "word ", count: 100))
    try check(tracker.context.count <= WordTracker.contextLimit && tracker.context.hasPrefix("word "), "Context is capped at a word boundary")
    tracker.isSecure = { true }
    tracker.typed("secret")
    try check(tracker.context.isEmpty && tracker.word.isEmpty, "Nothing is followed in a password field")
    tracker.isSecure = { false }
    tracker.typed("kept ")
    tracker.keepsContext = false
    try check(tracker.context.isEmpty, "Turning the provider off drops the context")

    // AI providers: each request and reply, checked against the documented shapes. No network.
    let asked = PredictionQuery(context: "I was charged twice for my ", word: "Or", candidates: ["Order", "Original", "Orange"])
    func body(_ provider: PredictionProvider) throws -> ([String: Any], URLRequest) {
        let request = try PredictionService.request(provider, query: asked, key: "KEY")
        return (try unwrap(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any], "\(provider) body"), request)
    }
    func reply(_ provider: PredictionProvider, _ json: String, status: Int = 200) throws -> [String] {
        try PredictionService.parse(provider, query: asked, status: status, data: Data(json.utf8))
    }
    let (haiku, haikuRequest) = try body(.haiku)
    let config = try unwrap(haiku["output_config"] as? [String: Any], "output_config")
    try check(haikuRequest.url?.absoluteString == "https://api.anthropic.com/v1/messages" && haikuRequest.value(forHTTPHeaderField: "x-api-key") == "KEY"
              && haikuRequest.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01" && haiku["model"] as? String == "claude-haiku-5-5"
              && (haiku["thinking"] as? [String: String]) == ["type": "disabled"] && config["effort"] as? String == "low"
              && (config["format"] as? [String: Any])?["type"] as? String == "json_schema" && haiku["temperature"] == nil,
              "Haiku request")
    let message = try unwrap((haiku["messages"] as? [[String: String]])?.first, "Haiku message")
    try check(message["role"] == "user" && message["content"] == #"{"text":"I was charged twice for my ","word":"Or"}"#, "Haiku prompt")
    try check(try reply(.haiku, #"{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":""},{"type":"text","text":"{\"suggestions\":[\"order\",\"Order\",\"original purchase\",\"refund\",\"Or\",\"orders\"]}"}]}"#)
              == ["Order", "Orders"], "Haiku reply: by block type, in the writer's capitals, completions only")
    try check(try reply(.haiku, #"{"stop_reason":"refusal","content":[]}"#).isEmpty, "A declined request shows nothing")
    do { _ = try reply(.haiku, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#, status: 401); try check(false, "401 must throw") } catch let error as PredictionError {
        try check(error.isAuth && error.message.contains("Anthropic"), "A refused key is reported as one")
    }
    do { _ = try reply(.openai, #"{"error":{"message":"slow down"}}"#, status: 429); try check(false, "429 must throw") } catch let error as PredictionError {
        try check(!error.isAuth && error.retryAfter == 30, "A rate limit backs off")
    }
    let (jev, jevRequest) = try body(.jev)
    let jevQuestion = try unwrap((jev["questions"] as? [String: [String: Any]])?["word"], "Jev question")
    try check(jevRequest.url?.absoluteString == "https://api.typesafe.ai/v1/systemone" && jevRequest.value(forHTTPHeaderField: "Authorization") == "Bearer KEY"
              && jev["model"] as? String == "jev-latest" && jev["state"] as? String == "I was charged twice for my Or"
              && jevQuestion["type"] as? String == "choice" && (jevQuestion["criteria"] as? [String: String])?.keys.sorted() == ["Orange", "Order", "Original"],
              "Jev request")
    try check(try reply(.jev, #"{"model":"jev-1.13.0","answers":{"word":{"type":"choice","choice":"Original","confidence":0.8,"probabilities":{"Original":0.7,"Order":0.25,"Orange":0.05}}}}"#)
              == ["Original", "Order", "Orange"], "Jev reply reorders the spelling suggestions")
    let (decisions, decisionsRequest) = try body(.openai)
    let question = try unwrap((decisions["questions"] as? [[String: Any]])?.first, "Decisions question")
    try check(decisionsRequest.url?.absoluteString == "https://api.openai.com/v1/decisions" && decisions["model"] as? String == "gpt-6-luna"
              && decisions["input"] as? String == "I was charged twice for my Or" && question["type"] as? String == "choice" && question["name"] as? String == "word"
              && (question["choices"] as? [[String: String]])?.map { $0["value"] } == ["Order", "Original", "Orange"], "Decisions request")
    try check(try reply(.openai, #"{"answers":[{"type":"choice","name":"word","choice":"Order","confidence":0.9,"probabilities":[{"value":"Orange","probability":0.02},{"value":"Order","probability":0.9}]}]}"#)
              == ["Order", "Orange", "Original"], "Decisions reply; an unscored word goes last")
    try check(try reply(.openai, #"{"answers":[{"type":"refusal","name":"word"}]}"#).isEmpty, "A Decisions refusal changes nothing")
    try check(PredictionService.words(in: "Sure! [\"one\", \"two\"]") == ["one", "two"] && PredictionService.words(in: "1. one\n2. two") == ["one", "two"],
              "A sloppy reply still yields words")
    let next = PredictionQuery(context: "See you ", word: "", candidates: [])
    try check(PredictionService.clean(["tomorrow", " at the office ", "on the other side of town", "tomorrow"], for: next) == ["tomorrow", "at the office"],
              "Next-word suggestions: short and unique")
    try check(PredictionService.clean(["so", "much", "You too", "doing?"], for: PredictionQuery(context: "Thank you so ", word: "", candidates: [])) == ["much", "doing"],
              "A next word that repeats one just typed is dropped, and so is trailing punctuation")
    try check(PredictionService.onDevicePrompt(for: asked) == "Text: \"I was charged twice for my Or\"\nUnfinished word: \"Or\"\nNext:"
              && PredictionService.onDevicePrompt(for: next) == "Text: \"See you \"\nNext:", "Apple Intelligence prompt matches its examples")
    let held = try Regex(PredictionService.completionPattern(for: "don"))
    try check(["done", "don't", "don’t"].allSatisfy { (try? held.wholeMatch(in: $0)) != nil }
              && ["Done", "do", "abandon", "don t"].allSatisfy { (try? held.wholeMatch(in: $0)) == nil },
              "Apple Intelligence can be held to the typed letters")

    // The predictor: waits for a pause, drops late answers, remembers, and stops on a refused key.
    func settle(_ limit: TimeInterval = 2, _ done: () -> Bool) {
        let end = Date(timeIntervalSinceNow: limit)
        while !done(), Date() < end { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01)) }
    }
    final class Calls { var queries: [PredictionQuery] = []; var shown: [[String]] = []; var fail: PredictionError? }
    let calls = Calls()
    let predictor = Predictor()
    predictor.delay = 0.02
    predictor.fetch = { _, query, _ in
        calls.queries.append(query)
        if let fail = calls.fail { throw fail }
        return PredictionReply(words: [query.word + "!"], tokensIn: 100, tokensOut: 7)
    }
    predictor.totals = [.haiku: PredictionUsage(sent: 10, answered: 9, tokensIn: 1000, tokensOut: 70)]
    final class Saved { var times = 0 }
    let saved = Saved()
    predictor.onUsage = { saved.times += 1 }
    predictor.onSuggestions = { _, result in calls.shown.append(result) }
    predictor.update(asked)
    settle(0.2) { !calls.shown.isEmpty }
    try check(calls.queries.isEmpty && predictor.status == nil, "Off means nothing is asked")
    predictor.provider = .haiku
    predictor.update(asked)
    try check(predictor.status?.contains("API key") == true && calls.queries.isEmpty, "No key, no request")
    predictor.key = { _ in "KEY" }
    predictor.update(PredictionQuery(context: "", word: "a", candidates: []))
    predictor.update(asked)
    settle { !calls.shown.isEmpty }
    try check(calls.queries == [asked] && calls.shown == [["Or!"]] && predictor.cached(asked) == ["Or!"] && predictor.status == nil,
              "Only the text typed last is asked about")
    predictor.update(asked)
    settle(0.2) { calls.queries.count > 1 }
    try check(calls.queries.count == 1, "A known answer is not asked for twice")
    calls.fail = PredictionError(message: "Anthropic did not accept the API key.", isAuth: true)
    predictor.update(next)
    settle { predictor.status != nil }
    predictor.update(PredictionQuery(context: "x ", word: "y", candidates: []))
    settle(0.2) { calls.queries.count > 2 }
    try check(calls.queries.count == 2 && predictor.status?.contains("API key") == true, "A refused key stops further requests")
    predictor.forget()
    calls.fail = nil
    predictor.provider = .jev
    predictor.update(PredictionQuery(context: "", word: "Or", candidates: ["Order", "Orange"]))
    predictor.update(PredictionQuery(context: "my ", word: "Or", candidates: ["Order"]))
    settle(0.2) { calls.queries.count > 2 }
    try check(calls.queries.count == 2, "A ranking provider needs context and a choice")
    // The next word from a ranking provider: it chooses among common words, and its best few are kept.
    let following = PredictionQuery(context: "the moon is taking a lot ", word: "", candidates: ["of", "more", "to", "moon"], picksFew: true)
    let nextBody = try unwrap(JSONSerialization.jsonObject(with: try PredictionService.request(.jev, query: following, key: "KEY").httpBody ?? Data()) as? [String: Any], "Jev next-word body")
    let nextQuestion = try unwrap((nextBody["questions"] as? [String: [String: Any]])?["word"], "Jev next-word question")
    try check((nextQuestion["instructions"] as? String)?.contains("type next") == true && (nextQuestion["criteria"] as? [String: String])?.count == 4
              && nextBody["state"] as? String == "the moon is taking a lot ", "A next-word question offers the common words")
    let nextReply = try PredictionService.parse(.jev, query: following, status: 200, data: Data(#"{"answers":{"word":{"type":"choice","choice":"of","probabilities":{"of":0.8,"more":0.1,"to":0.05}}}}"#.utf8))
    try check(nextReply == ["of", "more", "to"], "Only the next words the provider rates are kept")
    let wide = try PredictionService.parse(.openai, query: PredictionQuery(context: "the wolf began to ", word: "how", candidates: ["however", "howe", "howl", "howk"], picksFew: true),
                                           status: 200, data: Data(#"{"answers":[{"type":"choice","name":"word","probabilities":[{"value":"howl","probability":0.9},{"value":"however","probability":0.08},{"value":"howe","probability":0.01},{"value":"howk","probability":0.01}]}]}"#.utf8))
    try check(wide == ["howl", "however"], "From a wide net, words rated far below the best are left out")
    predictor.forget()
    predictor.update(following)
    settle { calls.queries.count > 2 }
    try check(calls.queries.last == following && predictor.sent == 3 && predictor.answered == 2 && predictor.activity == .answered && predictor.lastLatency != nil,
              "A ranking provider is asked for the next word, and requests are counted")
    // Usage, per provider: this session's, and the running total that outlives it.
    try check(predictor.session[.haiku] == PredictionUsage(sent: 2, answered: 1, tokensIn: 100, tokensOut: 7)
              && predictor.session[.jev] == PredictionUsage(sent: 1, answered: 1, tokensIn: 100, tokensOut: 7), "This session's usage is counted per provider")
    try check(predictor.totals[.haiku] == PredictionUsage(sent: 12, answered: 10, tokensIn: 1100, tokensOut: 77)
              && predictor.totals[.jev]?.sent == 1 && saved.times == 5, "The running total adds to what was saved, and asks to be saved again")
    try check(PredictionService.tokens(in: Data(#"{"usage":{"input_tokens":412,"output_tokens":9}}"#.utf8)) == (412, 9)
              && PredictionService.tokens(in: Data(#"{"usage":{"prompt_tokens":50,"completion_tokens":3}}"#.utf8)) == (50, 3)
              && PredictionService.tokens(in: Data("{}".utf8)) == (0, 0), "Token counts are read from a reply, under either naming")
    predictor.predictsNextWord = false
    predictor.update(PredictionQuery(context: "another text ", word: "", candidates: ["of", "more", "to", "moon"]))
    settle(0.2) { calls.queries.count > 3 }
    try check(calls.queries.count == 3, "Next-word prediction can be switched off")

    // Testing a key: one real request, straight away, whose result is reported and clears a refusal.
    final class Tested { var result: Result<TimeInterval, PredictionError>? }
    let tested = Tested()
    calls.fail = PredictionError(message: "Typesafe did not accept the API key.", isAuth: true)
    predictor.test { tested.result = $0 }
    settle { tested.result != nil }
    if case .failure(let problem)? = tested.result { try check(problem.isAuth && predictor.keyRefused && predictor.activity == .failed, "A failed test says why") } else {
        try check(false, "A refused key must fail the test")
    }
    calls.fail = nil
    tested.result = nil
    predictor.test { tested.result = $0 }
    settle { tested.result != nil }
    if case .success? = tested.result { try check(!predictor.keyRefused && predictor.status == nil && predictor.activity == .answered, "A passing test clears the refusal") } else {
        try check(false, "A working key must pass the test")
    }
    try check(calls.queries.last?.candidates == ["sunny", "sugar", "sure"], "The test gives a ranking provider something to rank")
    try check(KeyStore.mask("sk-ant-api03-ABCDEFGHIJKLMNOP-wXyZ") == "sk-ant…wXyZ" && KeyStore.mask("abcdefgh") == "ab…gh" && KeyStore.mask("abc") == "…",
              "Only the ends of a key are shown")
    try check(PredictionProvider.allCases.filter(\.needsKey) == [.haiku, .jev, .openai] && PredictionProvider.allCases.filter(\.ranksOnly) == [.jev, .openai],
              "Which providers need a key, and which only rank")

    // Key sounds: short, audible, never clipping, and different for different keys.
    for kind in KeySoundKind.allCases {
        let samples = KeySound.samples(for: kind)
        let peak = samples.map(abs).max() ?? 0
        try check(samples.count == 3087 && peak > 0.2 && peak <= 1 && abs(samples[samples.count - 1]) < 0.01, "\(kind) sound")
    }
    try check(KeySound.samples(for: .key) != KeySound.samples(for: .space) && KeySound.samples(for: .key) == KeySound.samples(for: .key),
              "Sounds differ by key and repeat exactly")
    try check(KeySoundKind.kind(for: key("shift")) == .modifier && KeySoundKind.kind(for: key("space")) == .space
              && KeySoundKind.kind(for: key("delete")) == .delete && KeySoundKind.kind(for: key("a")) == .key, "Which sound a key makes")

    // Shortcut.
    try check(Hotkey.standard.isValid && Hotkey.standard.displayName() == "⌃⌥⌘K", "Default shortcut")
    try check(Hotkey.standard.carbonModifiers == 0x1900, "Carbon modifiers")
    try check(!Hotkey(keyCode: 0, flags: []).isValid && Hotkey(keyCode: 122, flags: []).isValid, "Only an F-key may stand alone")
    try check(!Hotkey(keyCode: 56, flags: [.command]).isValid, "A modifier is not a shortcut")
    try check(Hotkey(keyCode: 49, flags: [.option, .capsLock]).displayName() == "⌥Space", "Shortcut name")

    // Settings, in a throwaway defaults domain.
    let suite = "io.github.imarfanc.arfankeys1.tests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = Settings(defaults: defaults)
    try check(settings.keySounds && settings.showSuggestions && settings.aiProvider == .off, "Sounds and suggestions start on, AI off")
    try check(settings.predictNextWord && settings.spellingWithAI && settings.verifiedProviders.isEmpty, "Next word and spelling start on, no key proven")
    try check(settings.predictCurrentWord && settings.readFocusedText, "Per-letter prediction and reading the text start on")
    try check(!settings.splitAISuggestions, "AI suggestions start on the same line as the others")
    try check(settings.hotkey == .standard && settings.hotCorners.isEmpty && settings.showAtLaunch
              && settings.opacity == 1 && settings.appearance == .dark && settings.layoutID == "mac-ansi", "Defaults")
    final class Counter { var value = 0 }
    let changes = Counter()
    let observer = NotificationCenter.default.addObserver(forName: Settings.didChange, object: settings, queue: nil) { _ in changes.value += 1 }
    defer { NotificationCenter.default.removeObserver(observer) }
    settings.hotkey = nil
    settings.hotCorners = [.topLeft, .bottomRight]
    settings.opacity = 0.05
    settings.hotkey = Hotkey(keyCode: 0, flags: [.command, .shift])
    let reopened = Settings(defaults: defaults)
    try check(changes.value == 4 && reopened.hotCorners == [.topLeft, .bottomRight] && reopened.opacity == 0.3
              && reopened.hotkey == Hotkey(keyCode: 0, flags: [.command, .shift]), "Settings persist and announce changes")
    reopened.usageTotals = [.jev: PredictionUsage(sent: 28, answered: 26, tokensIn: 9000, tokensOut: 60)]
    try check(changes.value == 4 && Settings(defaults: defaults).usageTotals == [.jev: PredictionUsage(sent: 28, answered: 26, tokensIn: 9000, tokensOut: 60)],
              "Usage totals persist, quietly")
    reopened.hotkey = nil
    try check(Settings(defaults: defaults).hotkey == nil, "A cleared shortcut stays cleared")

    for id in ["mac-full", "mac-compact", "shortcuts1", "mac-full"] { settings.layoutID = id }
    for size in [120, 80, 60, 120] { settings.recordSize(size) }
    let recentSettings = Settings(defaults: defaults)
    try check(recentSettings.recentLayoutIDs == ["mac-full", "shortcuts1", "mac-compact"]
              && recentSettings.recentSizes == [120, 60], "Recent choices persist, newest first without duplicates")
    let choices = NSMenu()
    KeyboardMenus.addChoices(to: choices, layouts: store.layouts, settings: recentSettings, currentSize: 120,
                             target: NSApp, layoutAction: #selector(NSApplication.hide(_:)), sizeAction: #selector(NSApplication.hide(_:)))
    let directLayouts = choices.items.compactMap { $0.representedObject as? String }
    let directSizes = choices.items.compactMap { $0.representedObject as? Int }
    let all = choices.items.compactMap(\.submenu)
    try check(directLayouts == recentSettings.recentLayoutIDs && directSizes == [120, 60] && all.count == 2,
              "Menus show three recent layouts and two recent sizes")
    try check(choices.items.filter { $0.submenu != nil }.allSatisfy { $0.title == "All" }
              && all.allSatisfy { $0.title == "All" }, "Both submenus are named All")
    let groupedLayouts = all[0].items.compactMap(\.submenu).flatMap(\.items)
    try check(all[0].items.map(\.title) == ["Keyboards", "Shortcuts", "YouTube"], "All groups bundled layouts alphabetically")
    try check(Set(groupedLayouts.compactMap { $0.representedObject as? String }) == Set(store.layouts.map(\.id))
              && groupedLayouts.count == store.layouts.count, "All contains every layout exactly once, including recent layouts")
    try check(Set(all[1].items.compactMap { $0.representedObject as? Int }) == Set(Settings.sizePresets)
              && all[1].items.count == Settings.sizePresets.count && all[1].items.contains { $0.title == "Reset to 100%" },
              "All contains every size including recent sizes and reset")
    try check(all[1].items.compactMap { $0.representedObject as? Int } == Settings.sizePresets.sorted(),
              "All sizes are numeric ascending regardless of recent order")
    try check(choices.items.filter { $0.representedObject != nil }.allSatisfy {
        $0.target === NSApp && $0.action == #selector(NSApplication.hide(_:))
    } && choices.items.filter { $0.state == .on }.count == 2
      && (groupedLayouts + all[1].items).filter { $0.state == .on }.count == 2,
              "Recent and All choices preserve actions and current selections")

    let categorized = try parse(#"{"category":"  Work  ","rows":[["a"]]}"#)
    let uncategorized = try parse(#"{"rows":[["a"]]}"#)
    try check(categorized.category == "Work" && uncategorized.category == nil,
              "Category metadata is optional and trims surrounding spaces")
    try check(LayoutCatalog.groups([categorized, uncategorized]).map(\.name) == ["Other", "Work"],
              "Old layouts remain available under Other")
    try rejects(#"{"category":42,"rows":[["a"]]}"#, "category")
    try rejects(#"{"category":"  ","rows":[["a"]]}"#, "category")
    var duplicate = categorized
    duplicate.id = "another"
    try check(LayoutCatalog.groups([categorized, duplicate])[0].layouts.map(\.id) == ["another", "test"],
              "Duplicate layout names retain distinct ids and deterministic order")

    // Future rules run only against synthetic context, never observe real apps.
    let chrome = LayoutApplicationCondition.frontmost(bundleID: "com.google.Chrome")
    let finder = LayoutApplicationCondition.running(bundleID: "com.apple.finder")
    let context = LayoutApplicationContext(frontmostBundleID: "com.google.Chrome", runningBundleIDs: ["com.apple.finder"])
    let available: Set<String> = ["manual", "browser", "files", "combined"]
    let rules = [LayoutSelectionRule(layoutID: "browser", conditions: [chrome]),
                 LayoutSelectionRule(layoutID: "files", conditions: [finder]),
                 LayoutSelectionRule(layoutID: "combined", conditions: [chrome, finder], priority: 1)]
    func resolved(_ rules: [LayoutSelectionRule], _ context: LayoutApplicationContext = context) -> String {
        LayoutSelectionResolver.resolve(manualID: "manual", availableIDs: available, rules: rules, context: context)
    }
    try check(resolved(rules) == "combined" && resolved(Array(rules.prefix(2))) == "browser",
              "Future rules support combined conditions, priority and stable ties")
    try check(resolved(rules, LayoutApplicationContext(frontmostBundleID: nil, runningBundleIDs: ["com.apple.finder"])) == "files",
              "Running-app conditions do not require a frontmost app")
    try check(resolved(rules, LayoutApplicationContext(frontmostBundleID: "com.google.Chrome.helper")) == "manual",
              "Rules match exact bundle ids and preserve manual fallback on no match")
    try check(resolved([LayoutSelectionRule(layoutID: "gone", conditions: [chrome]),
                        LayoutSelectionRule(layoutID: "browser", conditions: [chrome], enabled: false),
                        LayoutSelectionRule(layoutID: "files", conditions: [])]) == "manual",
              "Missing, disabled and empty rules cannot override manual selection")

    // Settings reveal uses a fake store and never touches a real credential.
    try check(settings.showIconTooltips, "Icon tooltips default on")
    try check(settings.tooltipDelay == 0.35 && Settings.tooltipDelays.contains(settings.tooltipDelay), "Tooltip delay defaults to 0.35 s")
    settings.showIconTooltips = false
    try check(!Settings(defaults: defaults).showIconTooltips, "Tooltip preference persists")
    settings.aiProvider = .jev
    let reads = Counter()
    let fakeKey = "DEMO-ONLY-not-a-real-key-0123456789"
    let fakeStore = KeyStore(read: { _ in reads.value += 1; return fakeKey }, has: { _ in true }, write: { _, _ in true })
    let preferences = SettingsWindowController(settings: settings, store: store, translator: KeyTranslator(), keys: fakeStore)
    preferences.select(pane: 1)
    func refreshPreferences() { preferences.refresh(trusted: true, hotkeyRefused: false, predictionStatus: nil, usage: .init()) }
    refreshPreferences()
    refreshPreferences()
    try check(reads.value == 0 && preferences.revealedKeyField.stringValue.isEmpty, "Opening and refreshing Settings never reads secret data")
    preferences.viewKeyButton.performClick(nil)
    refreshPreferences()
    try check(reads.value == 1 && preferences.revealedKeyField.stringValue == fakeKey && preferences.viewKeyButton.title == "Hide Key",
              "View Key explicitly loads the key once")
    preferences.viewKeyButton.performClick(nil)
    try check(preferences.revealedKeyField.stringValue.isEmpty && reads.value == 1, "Hide Key clears the revealed field")
    preferences.toggleKeyVisibility()
    preferences.select(pane: 0)
    try check(preferences.revealedKeyField.stringValue.isEmpty, "Changing panes hides the saved key")
    preferences.iconTooltips.performClick(nil)
    try check(settings.showIconTooltips, "The General toggle enables icon tooltips")
    preferences.select(pane: 1)
    refreshPreferences()
    try check(preferences.ownLine.isEnabled && preferences.ownLine.state == .off, "The own-line option is offered with a provider")
    preferences.ownLine.performClick(nil)
    try check(Settings(defaults: defaults).splitAISuggestions, "Showing AI suggestions on their own line persists")
    preferences.toggleKeyVisibility()
    preferences.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
    try check(preferences.revealedKeyField.stringValue.isEmpty, "Leaving Settings hides the key")
    preferences.toggleKeyVisibility()
    settings.aiProvider = .off
    refreshPreferences()
    try check(preferences.revealedKeyField.stringValue.isEmpty && !preferences.viewKeyButton.isEnabled && reads.value == 1,
              "Changing provider hides the old key; providers without keys cannot reveal one")
    try check(!preferences.ownLine.isEnabled && preferences.ownLine.state == .on, "Without a provider the own-line option waits, keeping its choice")
    settings.splitAISuggestions = false

    settings.aiProvider = .jev
    let testPreferences = SettingsWindowController(settings: settings, store: store, translator: KeyTranslator(), keys: fakeStore)
    let tests = Counter()
    var loadedForPrediction: String?
    testPreferences.onKeyLoaded = { _, key in loadedForPrediction = key }
    testPreferences.onTest = { completion in tests.value += 1; completion(.success(0.01)) }
    testPreferences.onRefresh = { testPreferences.refresh(trusted: true, hotkeyRefused: false, predictionStatus: nil, usage: .init()) }
    testPreferences.onRefresh?()
    try check(reads.value == 1 && loadedForPrediction == nil, "a fresh Settings window still avoids a secret read")
    testPreferences.testProvider()
    try check(reads.value == 2 && tests.value == 1 && loadedForPrediction == fakeKey, "Test explicitly loads and shares the key with the predictor")
    testPreferences.testProvider()
    testPreferences.toggleKeyVisibility()
    try check(reads.value == 2 && tests.value == 2, "Test and View Key reuse the explicit-read cache")
    testPreferences.onRefresh = nil

    // Hot corners.
    let screens = [NSRect(x: 0, y: 0, width: 1000, height: 800), NSRect(x: 1000, y: 0, width: 500, height: 400)]
    try check(HotCornerMonitor.corner(at: NSPoint(x: 1, y: 799), screens: screens) == .topLeft
              && HotCornerMonitor.corner(at: NSPoint(x: 1499, y: 1), screens: screens) == .bottomRight
              && HotCornerMonitor.corner(at: NSPoint(x: 1002, y: 399), screens: screens) == .topLeft
              && HotCornerMonitor.corner(at: NSPoint(x: 500, y: 799), screens: screens) == nil, "Corners of each screen")
    let corners = HotCornerMonitor()
    var fired: [ScreenCorner] = []
    corners.handler = { fired.append($0) }
    corners.delay = 0.5
    corners.corners = [.topLeft]
    defer { corners.corners = [] }
    let inCorner = NSPoint(x: 0, y: 800), away = NSPoint(x: 400, y: 400)
    corners.poll(point: inCorner, screens: screens, buttonsDown: false, now: 10)
    corners.poll(point: inCorner, screens: screens, buttonsDown: false, now: 10.4)
    try check(fired.isEmpty, "A corner waits for its delay")
    corners.poll(point: inCorner, screens: screens, buttonsDown: false, now: 10.6)
    corners.poll(point: inCorner, screens: screens, buttonsDown: false, now: 12)
    try check(fired == [.topLeft], "A corner fires once per visit")
    corners.poll(point: away, screens: screens, buttonsDown: false, now: 13)
    corners.poll(point: inCorner, screens: screens, buttonsDown: true, now: 14)
    corners.poll(point: inCorner, screens: screens, buttonsDown: true, now: 15)
    corners.poll(point: NSPoint(x: 1000, y: 0), screens: screens, buttonsDown: false, now: 16)
    corners.poll(point: NSPoint(x: 1000, y: 0), screens: screens, buttonsDown: false, now: 17)
    try check(fired == [.topLeft], "Drags and unchosen corners do nothing")

    // The panel: never key, and its header buttons take clicks under the title bar.
    let panel = KeyboardPanelController(engine: engine, remembersFrame: false)
    panel.keyboardView.makeControl = { control in
        if control == .youtubeSpeed { return YouTubeSpeedControl { _, reply in reply(.success("1")) } }
        return control.makeView()
    }
    panel.setLayout(ansi)
    panel.panel.layoutIfNeeded()
    try check(!panel.panel.canBecomeKey && panel.panel.styleMask.contains(.nonactivatingPanel), "The panel never takes focus")
    let expected = NSSize(width: 14.5 * 54 + 16, height: 28 + 5.75 * 54 + 10)
    try check(abs(panel.panel.frame.width - expected.width) < 1 && abs(panel.panel.frame.height - expected.height) < 2, "The panel opens at its natural size")
    let frame = try unwrap(panel.panel.contentView?.superview, "Panel frame view")
    for button in [panel.closeButton, panel.menuButton] {
        let centre = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        try check(frame.hitTest(centre) === button, "Header buttons are clickable")
    }
    let before = panel.panel.frame
    panel.setLayout(try unwrap(store.layout(id: "numpad"), "numpad exists"))
    let after = panel.panel.frame
    try check(abs(after.width - (4 * 54 + 16)) < 1 && abs(after.maxY - before.maxY) < 1 && abs(after.minX - before.minX) < 1,
              "Switching layouts keeps the key size and the top left corner")
    panel.setShowsSuggestions(true)
    try check(abs(panel.panel.frame.height - after.height - SuggestionBar.height) < 1 && abs(panel.panel.frame.maxY - after.maxY) < 1,
              "The suggestion strip adds its own height")
    panel.panel.layoutIfNeeded()
    try check(abs(panel.keyboardView.frame.height - (after.height - 28)) < 1 && !panel.suggestionBar.isHidden, "The keys keep their size")
    panel.setShowsSuggestions(false)
    try check(abs(panel.panel.frame.height - after.height) < 1, "Hiding the strip gives the height back")
    let remote = try unwrap(store.layouts.first { $0.id == "youtube2" }, "youtube2 exists")
    try check(!remote.showsSuggestions && after.height > 0, "youtube2 leaves the suggestion strip out")
    panel.setShowsSuggestions(true)
    panel.setLayout(remote)
    try check(!panel.showsSuggestions && panel.suggestionBar.isHidden && abs(panel.panel.frame.maxY - after.maxY) < 1,
              "A layout without suggestions hides the strip, keeping the top left corner")
    panel.setLayout(try unwrap(store.layout(id: "numpad"), "numpad exists"))
    try check(panel.showsSuggestions && abs(panel.panel.frame.height - after.height - SuggestionBar.height) < 1,
              "Switching back brings the strip and its height back")
    panel.setShowsSuggestions(false)
    try rejects(#"{"suggestions":"no","rows":[["a"]]}"#, "\"suggestions\" must be true or false")
    for percent in Settings.sizePresets {
        panel.resize(to: percent)
        try check(panel.currentSizePreset == percent && abs(panel.panel.frame.width - (4 * 54 * CGFloat(percent) / 100 + 16).rounded()) < 1,
                  "Preset \(percent)% sets the actual key size")
    }
    var stretched = panel.panel.frame
    stretched.size.height += 40
    panel.panel.setFrame(stretched, display: false)
    try check(panel.currentSizePreset == nil, "Manual stretch does not claim a preset")
    panel.resize(to: 100)
    try check(panel.currentSizePreset == 100, "Reset restores both dimensions")

    // The strip: the provider's words first, the spelling service's after, or the provider's alone.
    panel.tracker.isSecure = { false }
    panel.tracker.complete = { _ in ["lots", "lotion", "lottery"] }
    panel.words = WordList(common: Bundle.main.resourceURL?.appendingPathComponent("Words/english.txt"), dictionary: nil)
    panel.tracker.keepsContext = true
    panel.predictor.delay = 0.01
    panel.predictor.key = { _ in "KEY" }
    panel.predictor.fetch = { provider, query, _ in
        PredictionReply(words: provider.ranksOnly ? Array(query.candidates.reversed().prefix(query.picksFew ? 6 : 99)) : ["lot of", "lots"])
    }
    panel.setShowsSuggestions(true)
    panel.predictor.provider = .haiku
    panel.updateBadge()
    try check(panel.suggestionBar.badge?.name == "Haiku" && panel.suggestionBar.badge?.activity == .idle, "The badge names the provider")
    panel.tracker.typed("a lot")
    try check(panel.suggestionBar.suggestions == ["lot", "lots", "lotion", "lottery"] && panel.suggestionBar.smartCount == 0
              && panel.suggestionBar.literalCount == 1, "The typed word comes first, then the spelling words, at once")
    settle { panel.suggestionBar.smartCount > 0 }
    try check(panel.suggestionBar.suggestions == ["lot", "lot of", "lots", "lotion", "lottery"] && panel.suggestionBar.smartCount == 2
              && panel.suggestionBar.badge?.activity == .answered, "The provider's words lead, and the badge turns green")
    panel.showsSpelling = false
    try check(panel.suggestionBar.suggestions.prefix(3) == ["lot", "lot of", "lots"] && !panel.suggestionBar.suggestions.contains("lottery"), "Spelling can be left out while local vocabulary still works")
    panel.predictor.provider = .jev
    panel.showsSpelling = true
    panel.tracker.reset()
    panel.tracker.typed("a lot")
    settle { panel.suggestionBar.smartCount > 0 }
    try check(panel.suggestionBar.suggestions == ["lot"] + Array(panel.candidateSnapshot.reversed().prefix(6)) && panel.suggestionBar.smartCount > 0, "A ranking provider ranks the wider candidate pool")

    // Spelling off with a ranking provider: the spelling service is not asked at all, and the choice is among the app's own words.
    final class Asked { var spelling = 0 }
    let spellingAsked = Asked()
    panel.tracker.complete = { _ in spellingAsked.spelling += 1; return ["lots", "lotion", "lottery"] }
    let ownWords = WordList(common: Bundle.main.resourceURL?.appendingPathComponent("Words/english.txt"), dictionary: nil)
    try check(!ownWords.isEmpty && ownWords.candidates(for: "How", limit: 5) == ["However", "How's"] && ownWords.candidates(for: "", limit: 5).isEmpty,
              "The app's own words: by prefix, likeliest first, in the typist's capitals, without the word itself")
    if FileManager.default.fileExists(atPath: "/usr/share/dict/words") {
        let rare = WordList.shared.candidates(for: "howl", limit: 5)
        try check(rare.count > 1 && rare.allSatisfy { $0.hasPrefix("howl") && $0 != "howl" }, "The system dictionary fills in rarer words")
    }
    panel.words = ownWords
    panel.showsSpelling = false
    panel.tracker.reset()
    spellingAsked.spelling = 0
    panel.tracker.typed("see how")
    try check(panel.suggestionBar.suggestions == ["how", "however", "how's"], "Local completions appear before the provider answers")
    settle { panel.suggestionBar.smartCount > 0 }
    try check(panel.suggestionBar.suggestions == ["how", "how's", "however"] && panel.suggestionBar.smartCount == 2 && spellingAsked.spelling == 0,
              "With spelling off a ranking provider picks from the app's own words")
    panel.predictor.predictsCurrentWord = false
    let sentBefore = panel.predictor.sent
    panel.tracker.typed("l")
    settle(0.2) { panel.predictor.sent > sentBefore }
    try check(panel.predictor.sent == sentBefore && panel.suggestionBar.suggestions == ["howl"], "Predicting the word being typed can be switched off")
    panel.predictor.predictsCurrentWord = true
    panel.showsSpelling = true

    // Reading the text before the cursor: it replaces what keystrokes pieced together, unless it disagrees with them.
    panel.wake = { _ in }
    panel.focusedText = { "the moon is taking a lot" }
    panel.tracker.reset()
    panel.readsFocusedText = true
    settle { panel.tracker.word == "lot" }
    try check(panel.tracker.context == "the moon is taking a " && panel.tracker.word == "lot", "The sentence is read from the app in front")
    panel.readsFocusedText = false
    panel.tracker.typed("s")
    panel.tracker.adopt("")
    panel.tracker.adopt("the moon is taking a lot")
    try check(panel.tracker.word == "lots", "A read that is behind the typing, or empty, changes nothing")
    panel.tracker.adopt("An earlier sentence. The moon is taking a lots")
    try check(panel.tracker.context == "An earlier sentence. The moon is taking a " && panel.tracker.word == "lots", "A read that agrees is taken")
    panel.tracker.isSecure = { true }
    panel.tracker.adopt("hunter2 lots")
    panel.tracker.isSecure = { false }
    try check(panel.tracker.context.hasPrefix("An earlier"), "Nothing is read into a password field's place")
    panel.tracker.reset()
    panel.tracker.typed("a lot")
    settle { panel.suggestionBar.smartCount > 0 }
    panel.tracker.typed(" ")
    settle { panel.suggestionBar.smartCount > 0 }
    try check(Array(panel.suggestionBar.suggestions.prefix(6)) == Array(panel.candidateSnapshot.reversed().prefix(6)) && panel.suggestionBar.smartCount == 6,
              "A ranking provider offers next words")

    // Two rows: the provider's words on top, ending at the badge, the local ones below, next to the keys.
    let bar = panel.suggestionBar
    panel.setLayout(ansi)
    let oneRow = panel.panel.frame, oneRowWords = bar.suggestions
    panel.splitsSmartSuggestions = true
    panel.panel.layoutIfNeeded()
    try check(abs(panel.panel.frame.height - oneRow.height - SuggestionBar.height) < 1 && abs(panel.panel.frame.maxY - oneRow.maxY) < 1
              && abs(bar.frame.height - 2 * SuggestionBar.height) < 1 && abs(panel.keyboardView.frame.height - (oneRow.height - 28 - SuggestionBar.height)) < 1,
              "A second row adds one row's height, keeping the keys' size and the top left corner")
    try check(bar.splitsRows && Array(bar.suggestions.prefix(6)) == Array(oneRowWords.prefix(6)) && bar.smartCount == 6
              && bar.suggestions.count > oneRowWords.count, "The provider's words are the same, and the local row gets room of its own")
    let top = bar.pills.filter { $0.rect.maxY <= SuggestionBar.height }, bottom = bar.pills.filter { $0.rect.minY >= SuggestionBar.height }
    try check(!top.isEmpty && !bottom.isEmpty && top.count + bottom.count == bar.pills.count
              && top.allSatisfy { $0.index < bar.smartCount } && bottom.allSatisfy { $0.index >= bar.smartCount },
              "AI suggestions get the top row and local ones the row below")
    let pick = bar.onPick
    var picked: [String] = []
    bar.onPick = { picked.append($0) }
    for pill in [top[0], bottom[0]] {
        let point = bar.convert(NSPoint(x: pill.rect.midX, y: pill.rect.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try unwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                      windowNumber: panel.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                                   "A synthetic click")
            type == .leftMouseDown ? bar.mouseDown(with: event) : bar.mouseUp(with: event)
        }
    }
    bar.onPick = pick
    try check(picked == [bar.suggestions[top[0].index], bar.suggestions[bottom[0].index]], "A suggestion on either row is picked by a click")
    panel.tracker.reset()
    panel.tracker.typed("zzq")
    panel.panel.layoutIfNeeded()
    try check(bar.suggestions.first == "zzq" && bar.smartCount == 0 && abs(bar.frame.height - 2 * SuggestionBar.height) < 1,
              "An empty AI row keeps its height while the provider is asked")
    panel.setShowsSuggestions(false)
    try check(abs(panel.panel.frame.height - (oneRow.height - SuggestionBar.height)) < 1 && bar.isHidden, "Hiding suggestions takes both rows away")
    panel.setShowsSuggestions(true)
    try check(abs(panel.panel.frame.height - oneRow.height - SuggestionBar.height) < 1 && !bar.isHidden, "Showing them brings both rows back")
    panel.setLayout(remote)
    try check(!panel.showsSuggestions && bar.isHidden, "A layout without suggestions leaves both rows out")
    panel.setLayout(ansi)
    panel.splitsSmartSuggestions = false
    try check(abs(panel.panel.frame.height - oneRow.height) < 1 && abs(panel.panel.frame.maxY - oneRow.maxY) < 1 && !bar.splitsRows,
              "One row again gives the second row's height back")
    panel.predictor.provider = .off
    panel.updateBadge()
    panel.showsSpelling = false
    panel.tracker.reset()
    panel.tracker.typed("lot")
    try check(panel.suggestionBar.badge == nil && panel.suggestionBar.suggestions == ["lot", "lots", "lotion", "lottery"], "Without a provider the spelling service always shows")
    panel.setShowsSuggestions(false)

    print("SELFTEST OK: bundled layouts, layout format and its errors, export, sticky modifiers, fn, Caps Lock, repeat, text, chord and app keys, word suggestions, AI provider requests and replies, key sounds, shortcut, settings, hot corners, panel; nothing typed, opened, played or sent, no other app read, isolated settings only, Keychain untouched.")
}
