import AppKit
import WebKit

private let fixture = """
<!doctype html><title>Fixture</title><link rel=icon href="icon.svg">
<style>body{margin:0;font:14px sans-serif}#card{position:absolute;left:40px;top:40px;width:300px;height:120px;background:#eee}
#save{position:absolute;left:20px;top:20px;width:120px;height:40px;background:rgb(255,0,0);border:0}
iframe{position:absolute;left:400px;top:40px;width:200px;height:120px;border:5px solid;padding:3px}
x-box{position:absolute;left:40px;top:200px;width:100px;height:40px}#far{position:absolute;top:3000px;left:40px;width:50px;height:50px;background:rgb(0,0,255)}
#tall{position:absolute;top:4000px;left:0;width:60px;height:5000px;background:lime}</style>
<div id=card><button id=save disabled><b>Sa</b><i>ve</i></button></div>
<ul style="position:absolute;top:260px"><li>one</li><li>two</li></ul>
<iframe srcdoc="<style>body{margin:0}</style><p id=inner style='margin:0;width:80px;height:30px'>in</p>"></iframe>
<x-box></x-box><div id=far></div><div id=tall></div><a id=next href="other.html">next</a>
<script>window.clicks=0;addEventListener('click',()=>clicks++,true);addEventListener('keydown',e=>{e.preventDefault();e.stopPropagation()},true);
document.querySelector('x-box').attachShadow({mode:'open'}).innerHTML='<span class=deep style="display:block;width:100px;height:40px">s</span>'</script>
"""

@MainActor func selfTest(_ app: Application) async {
    var failures = 0
    func check(_ ok: Bool, _ what: String) {
        print(ok ? "    ok    \(what)" : "    FAIL  \(what)")
        if !ok { failures += 1 }
    }
    func pause(_ ms: Int = 250) async { try? await Task.sleep(for:.milliseconds(ms)) }
    func until(_ done: () -> Bool) async { for _ in 0..<100 where !done() { await pause(50) } }
    /// Runs the real CLI against this app.
    func cli(_ arguments: String...) async -> (out: String, status: Int32) {
        let process = Process(), pipe = Pipe()
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/arfanpeek")
        process.arguments = arguments; process.standardOutput = pipe; process.standardError = pipe
        try! process.run()
        let data = await Task.detached { pipe.fileHandleForReading.readDataToEndOfFile() }.value
        process.waitUntilExit()
        return (String(decoding:data, as:UTF8.self).trimmingCharacters(in:.newlines), process.terminationStatus)
    }
    func color(_ path: String?) -> [Int] {
        guard let path, let image = NSBitmapImageRep(data:(try? Data(contentsOf:URL(fileURLWithPath:path))) ?? Data()),
              let c = image.colorAt(x:4, y:4)?.usingColorSpace(.sRGB) else { return [] }
        return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
    }
    /// Displays round colors a little, so compare loosely.
    func near(_ a: [Int], _ b: [Int]) -> Bool { a.count == 3 && zip(a, b).allSatisfy { abs($0 - $1) < 60 } }

    /// Keeps a picture of a window for looking at after the test.
    func shoot(_ panel: WebPanel, _ name: String) async throws {
        let image = try await panel.web.takeSnapshot(configuration:nil)
        try NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png, properties:[:])!.write(to:ControlSocket.home.appendingPathComponent(name + ".png"))
    }

    // Addresses
    func address(_ text: String) -> String { (try? PageURL.parse(text, in:"/tmp"))?.absoluteString ?? "error" }
    for (text, wanted) in [("localhost:8000","http://localhost:8000"),(":3000/a?b=1","http://localhost:3000/a?b=1"),("127.0.0.1:80","http://127.0.0.1:80"),
                           ("example.com/x","https://example.com/x"),("mac.local:9","http://mac.local:9"),("http://a.b","http://a.b"),
                           ("/no/such.html","error"),("missing.html","error"),("javascript://x","error"),("","error")] {
        check(address(text) == wanted, "address \(text) is \(address(text))")
    }

    let folder = ControlSocket.home.appendingPathComponent("a folder")
    try! FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
    let file = folder.appendingPathComponent("fixture.html")
    try! fixture.write(to:file, atomically:true, encoding:.utf8)
    try! "<title>Other</title>other".write(to:folder.appendingPathComponent("other.html"), atomically:true, encoding:.utf8)

    try! ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><rect width="10" height="10" fill="#0000ff"/></svg>"##
        .write(to:folder.appendingPathComponent("icon.svg"), atomically:true, encoding:.utf8)
    app.recents.clear()

    // CLI
    let opened = await cli("open", file.path, "--size", "800x600")
    check(opened.status == 0 && opened.out == "w1", "open prints the id: \(opened.out)")
    guard let page = app.pages.first else { print("no page"); exit(1) }
    let lights = [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton].compactMap(page.window.standardWindowButton)
    check(lights.count == 3 && lights.allSatisfy(\.isHidden) && page.window.hasShadow && page.window.styleMask.contains(.resizable), "a real window frame with shadow and resizing, and no buttons")
    check(page.window.titleVisibility == .hidden && page.web.frame == page.window.contentView!.bounds, "the title bar is hidden and the page fills the window")
    check(await cli("eval", "[innerWidth, innerHeight]").out == "[800,600]", "the page has the whole window")
    let root = page.window.contentView!
    func under(_ x: Double, _ y: Double) -> NSView? { root.superview!.hitTest(root.superview!.convert(page.web.convert(NSPoint(x:x,y:y), to:nil), from:nil)) }
check(!page.window.isMovable && under(400, 8)?.isDescendant(of:page.web) == true, "the window can't be dragged; the page gets the mouse right up to the top (\(under(400, 8).map { String(describing:type(of:$0)) } ?? "nothing"))")
    let got = await cli("get", "#save", "--json")
    let save = try? JSONDecoder().decode(Element.self, from:Data(got.out.utf8))
    check(save?.selector == "#save" && save?.width == 120 && save?.x == 60, "get by selector")
    check(save?.html == #"<button id="save" disabled=""><b>Sa</b><i>ve</i></button>"#, "outer HTML is untouched")
    check(near(color(save?.screenshot), [255,0,0]), "screenshot shows the element \(color(save?.screenshot))")
    let size = save?.screenshot.flatMap { NSImage(contentsOfFile:$0)?.representations.first }
    check(size.map { $0.pixelsWide == Int(120 * page.window.backingScaleFactor) } == true, "screenshot is only the element")
    func selector(_ arguments: String...) async -> String {
        let process = arguments.count == 2 ? await cli("get", arguments[0], arguments[1], "--json") : await cli("get", arguments[0], "--json")
        return (try? JSONDecoder().decode(Element.self, from:Data(process.out.utf8)).selector) ?? process.out
    }
    check(await selector("--at", "70,75") == "#save", "get at a point, over a disabled button")
    check(await selector("--at", "415,55") == "iframe >>> #inner", "point inside an iframe")
    check(await selector("iframe >>> #inner") == "iframe >>> #inner", "selector into an iframe")
    check(await selector("--at", "50,210") == "x-box >>> span.deep", "point inside a shadow root")
    check(await selector("li:last-child") == "li:nth-of-type(2)", "selector for a plain list item")
    let far = try? await page.describe(["selector":"#far"])
    check(near(color(far?.screenshot), [0,0,255]), "off-screen element is captured \(color(far?.screenshot))")
    check(await cli("eval", "scrollY").out == "0", "scroll is put back")
    let tall = try? await page.describe(["selector":"#tall"])
    check(near(color(tall?.screenshot), [0,255,0]) && tall?.screenshotNote != nil, "tall element is captured and noted as cut")
    check(await cli("get", "li").status == 1, "ambiguous selector is refused")
    check(await cli("eval", "document.title;").out == "Fixture", "eval an expression")
    check(await cli("eval", "const a = await Promise.resolve(2); return {a}").out == #"{"a":2}"#, "eval statements with await")
    check(await cli("eval", "nope()").status == 1, "eval error")
    check(await cli("get", "li", "--nope").status == 2, "bad option")
    check(await cli("open", ":1", "--timeout", "10").status == 1, "failed load is reported")
    check(await cli("shot").status == 1, "several windows need --window")
    check(await cli("close", "-w", "w2").status == 0 && app.pages.count == 1, "close")

    // Recents
    await until { app.recents.items.first?.icon != nil }
    check(app.recents.items.map(\.title) == ["Fixture"], "a loaded page is listed under recents, a failed one is not")
    let icon = app.recents.items.first?.icon.flatMap(NSBitmapImageRep.init(data:))?.colorAt(x:32, y:32)
    check(icon.map { $0.blueComponent > 0.8 && $0.redComponent < 0.3 } == true, "with its favicon")
    check(Recents().items == app.recents.items, "recents are saved")
    for number in 0..<40 { app.recents.add(URL(string:"http://localhost/\(number)")!, title:"") }
    app.recents.add(URL(string:"http://localhost/39")!, title:"Again"); app.recents.add(URL(string:"http://me:secret@localhost/")!, title:"No")
    check(app.recents.items.count == Recents.limit && app.recents.items[0].title == "Again" && app.recents.items[1].url == "http://localhost/38", "newest first, once each, up to the limit, no passwords")
    app.recents.clear()
    app.recents.add(folder.appendingPathComponent("gone.html"), title:"Gone"); app.recents.add(file, title:"Fixture")
    app.recents.update(file, title:"", icon:save?.screenshot.flatMap { try? Data(contentsOf:URL(fileURLWithPath:$0)) })
    app.askForPage()
    let opener = app.opener
    await until { opener.window.isVisible }; await pause()
    let titles = await opener.panel.run("return rows().map(r => r.querySelector('strong').textContent).join()") as? String
    check(opener.window.isVisible && titles == "Fixture,Gone", "New Window lists recents")
    check(await opener.panel.run("return rows().map(r => !!r.querySelector('img')?.naturalWidth).join()") as? String == "true,false", "with favicons, or a drawn icon")
    check(await opener.panel.run("return document.activeElement.id") as? String == "address", "the address field has the keyboard")
    await pause(100)
    try? await shoot(opener.panel, "open")
    func press(_ code: UInt16, _ text: String) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.sendEvent(NSEvent.keyEvent(with:type, location:.zero, modifierFlags:[], timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:opener.window.windowNumber, context:nil, characters:text, charactersIgnoringModifiers:text, isARepeat:false, keyCode:code)!)
        }
    }
    await opener.panel.run("send('open', {text: items[1].url})"); await pause()
    check(await opener.panel.run("return $('problem').hidden ? '' : $('problem').textContent") as? String == "There is no file at \(folder.path)/gone.html.", "the reason is shown")
    check(opener.window.isVisible && app.pages.count == 1, "a missing file is explained and opens nothing")
    press(125, "\u{F701}"); await pause(); press(125, "\u{F701}"); await pause(100); press(51, "\u{7F}")
    await until { app.recents.items.count == 1 }
    check(app.recents.items.map(\.title) == ["Fixture"], "down arrow goes to the list; Delete removes the selected page")
    press(36, "\r")
    await until { app.pages.count == 2 && app.pages.last?.loading == false }
    check(app.pages.count == 2 && !opener.window.isVisible && app.pages.last?.web.title == "Fixture", "a recent opens in a new window")
    if app.pages.count == 2 { app.pages.last?.window.close() }

    // Presets
    let area = NSRect(x:100, y:50, width:1000, height:800), least = NSSize(width:200,height:150)
    let parsed = PresetFiles.parse("""
        # note
        presets:   # list
          - name: "Right: half" # note
            x: right
            y: 25%
            width: 50%
            height: 400
          - name: Huge
            x: center
            y: bottom
            width: 9000
            height: 1
          - name: Bad
            x: up
            y: top
            width: 1
            height: 1
          - name: Short
            x: left
          - name: Odd
            colour: red
        """, file:"t.yaml")
    check(parsed.presets.map(\.name) == ["Right: half","Huge"], "good presets are read")
    check(parsed.problems == ["t.yaml line 13: x of Bad can't be up","t.yaml line 18: Short has no y","t.yaml line 21: colour is not a preset value"], "bad presets are explained: \(parsed.problems)")
    check(parsed.presets.map { $0.frame(in:area, minimum:least) } == [NSRect(x:600,y:250,width:500,height:400), NSRect(x:100,y:50,width:1000,height:150)], "presets give size and place, inside the screen")
    let defaults = ["Left reference panel", "Right reference panel", "Reading window", "Video, 16:9",
                    "Compact phone preview", "Landscape tablet preview", "Desktop, centered",
                    "Tablet, centered", "Phone, right edge"]
    let presets = await cli("preset")
    check(presets.status == 0 && presets.out.components(separatedBy:.newlines) == defaults, "the app lists all nine defaults")
    let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "Presets" }!
    func menuTitles() -> [String] {
        app.menuNeedsUpdate(menu)
        return menu.items.filter { !$0.isSeparatorItem }.map(\.title)
    }
    check(menuTitles() == defaults + ["Next Preset", "Edit Presets…"], "Presets menu lists all defaults")
    check(menu.item(withTitle:"Next Preset")?.keyEquivalent == PageWindow.nextPresetKey
          && menu.item(withTitle:"Next Preset")?.keyEquivalentModifierMask == [.command,.option],
          "Next Preset advertises Command Option Right Arrow")
    let shortcut = NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:[.command,.option,.function],
                                   timestamp:0, windowNumber:page.window.windowNumber, context:nil,
                                   characters:PageWindow.nextPresetKey, charactersIgnoringModifiers:PageWindow.nextPresetKey,
                                   isARepeat:false, keyCode:124)!
    let initialFrame = page.window.frame
    let cyclePresets = PresetFiles.load().flatMap(\.presets)
    for preset in cyclePresets + cyclePresets.prefix(1) {
        let expected = preset.frame(in:page.window.screen!.visibleFrame, minimum:page.window.minSize)
        check(page.window.performKeyEquivalent(with:shortcut) && page.lastPreset == preset.id
              && page.window.frame == expected, "shortcut applies \(preset.name) in menu order")
    }
    page.window.setFrame(initialFrame, display:true)
    let video = PresetFiles.load().flatMap(\.presets).first { $0.name == "Video, 16:9" }
    check(video?.frame(in:NSRect(x:100,y:50,width:1200,height:450), minimum:least)
          == NSRect(x:300,y:50,width:800,height:450), "video stays centered and 16:9 on a short screen")

    let legacy = PresetFiles.folder.appendingPathComponent("1-halves.yaml")
    let layouts = PresetFiles.folder.appendingPathComponent("1-layouts.yaml")
    let original = try! Data(contentsOf:Bundle.main.url(forResource:"legacy-halves", withExtension:"yaml")!)
    try! original.write(to:legacy)
    try! FileManager.default.removeItem(at:layouts)
    try! PresetFiles.prepare()
    check(menuTitles() == defaults + ["Next Preset", "Edit Presets…"] && (try? Data(contentsOf:legacy)) == original,
          "upgrade replaces pristine stock entries in the menu and preserves the file")
    let edited = String(decoding:original, as:UTF8.self).replacingOccurrences(of:"Left half", with:"My reference")
    try! edited.write(to:legacy, atomically:true, encoding:.utf8)
    try! PresetFiles.prepare()
    check(menuTitles().contains("My reference") && menuTitles().contains("Left reference panel")
          && (try? String(contentsOf:legacy, encoding:.utf8)) == edited,
          "an edited legacy file stays visible alongside the new layouts")
    try! FileManager.default.removeItem(at:layouts)
    try! PresetFiles.prepare()
    check(!FileManager.default.fileExists(atPath:layouts.path), "upgrade respects removal of the new layout file")
    try! FileManager.default.copyItem(at:Bundle.main.url(forResource:"presets", withExtension:nil)!.appendingPathComponent("1-layouts.yaml"), to:layouts)
    let usual = page.window.frame, screen = page.window.screen!.visibleFrame
    check(await cli("preset", "right reference panel").status == 0 && abs(page.window.frame.maxX - screen.maxX) <= 1 && abs(page.window.frame.width - max(page.window.minSize.width, screen.width * 0.3)) <= 1 && abs(page.window.frame.height - screen.height) <= 1, "a preset moves and resizes the window")
    check(await cli("preset", "nope").status == 1, "unknown preset")
    page.window.setFrame(usual, display:true)

    // Agent layout commands use the same isolated app, socket, and preset files.
    func object(_ text: String) -> [String:Any] {
        (try? JSONSerialization.jsonObject(with:Data(text.utf8))) as? [String:Any] ?? [:]
    }
    let layout = await cli("layout", "inspect", "--json")
    app.menuNeedsUpdate(menu)
    let menuPresets = menu.items.compactMap { $0.representedObject as? Preset }
    let readingIndex = menuPresets.firstIndex { $0.name == "Reading window" }!
    let inspected = object(layout.out)
    let window = (inspected["windows"] as? [[String:Any]])?.first
    guard let revision = inspected["revision"] as? String else {
        check(false, "layout inspection returned a revision: \(layout.out)")
        exit(1)
    }
    check(layout.status == 0 && window?["id"] as? String == page.id && window?["frame"] != nil
          && window?["visibleFrame"] != nil && inspected["mode"] as? String == "copy"
          && (inspected["presets"] as? [[String:Any]])?.compactMap { $0["name"] as? String } == menuPresets.map(\.name),
          "layout inspection returns geometry, mode, and preset order")
    check(!layout.out.contains("Fixture") && !layout.out.contains("file:") && !layout.out.contains(".yaml"),
          "layout inspection omits page details and preset filenames")

    let planURL = ControlSocket.home.appendingPathComponent("layout-plan.json")
    func writePlan(_ changes: [[String:Any]]) {
        try! JSONSerialization.data(withJSONObject:["expectedRevision":revision, "changes":changes]).write(to:planURL)
    }
    let modeChange = ["op":"mode", "mode":"preview"]
    let presetChange: [String:Any] = ["op":"preset", "window":page.id, "preset":readingIndex]
    let layoutBefore = page.window.frame
    writePlan([modeChange, ["op":"preset", "window":page.id, "preset":true]])
    let rejected = await cli("layout", "apply", planURL.path)
    check(rejected.status == 1 && object(rejected.out)["changeIndex"] as? Int == 1
          && !app.previewFirst && page.window.frame == layoutBefore,
          "a bad later change rejects the whole plan")
    writePlan([modeChange, presetChange])
    let dry = await cli("layout", "apply", planURL.path, "--dry-run")
    let preview = object(dry.out)
    check(dry.status == 0 && preview["dryRun"] as? Bool == true && preview["revision"] as? String == revision
          && (preview["changes"] as? [[String:Any]])?.count == 2 && !app.previewFirst && page.window.frame == layoutBefore,
          "dry run reports both changes and leaves mode and geometry intact")
    try! edited.replacingOccurrences(of:"50%", with:"51%").write(to:legacy, atomically:true, encoding:.utf8)
    let changedPreset = await cli("layout", "apply", planURL.path)
    check(changedPreset.status == 1 && object(changedPreset.out)["code"] as? String == "stale",
          "editing a preset geometry invalidates the revision even when its name is unchanged")
    try! edited.write(to:legacy, atomically:true, encoding:.utf8)
    let committed = await cli("layout", "apply", planURL.path)
    let applied = object(committed.out)
    let livePresets = PresetFiles.load().flatMap(\.presets)
    check(committed.status == 0 && applied["previousRevision"] as? String == revision
          && applied["revision"] as? String != revision && app.previewFirst
          && page.lastPreset == livePresets[readingIndex].id && page.window.frame == app.presetFrame(livePresets[readingIndex], for:page),
          "layout apply changes mode and geometry using native placement")
    let stale = await cli("layout", "apply", planURL.path)
    check(stale.status == 1 && object(stale.out)["code"] as? String == "stale", "layout apply refuses stale revisions")
    app.apply(livePresets.last!, to:page)
    let next = await cli("layout", "next", "--window", page.id)
    check(next.status == 0 && (object(next.out)["changes"] as? [[String:Any]])?.first?["preset"] as? Int == 0
          && page.lastPreset == livePresets[0].id, "layout next uses native wraparound")
    check((try? String(contentsOf:legacy, encoding:.utf8)) == edited, "layout commands preserve the edited preset file")
    app.previewFirst = false
    page.window.setFrame(layoutBefore, display:true)

    check(await cli("eval", "window.mark = 1").out == "1", "mark the page")
    let hard = await cli("reload", "--hard")
    check(hard.status == 0, "hard reload")
    check(await cli("eval", "typeof mark").out == "undefined", "hard reload really loads the page again")

    // Where the Picked Element window goes
    do {
        let screen = NSRect(x:0,y:0,width:2000,height:1200), size = NSSize(width:500,height:700), least = NSSize(width:380,height:450), none = NSRect.null
        func place(_ page: NSRect, _ element: NSRect = none) -> NSRect { Beside.place(size, minimum:least, page:page, element:element, in:screen) }
        check(place(NSRect(x:100,y:300,width:1100,height:760)) == NSRect(x:1212,y:360,width:500,height:700), "right of the page, level with its top")
        check(place(NSRect(x:200,y:300,width:1360,height:760)) == NSRect(x:1572,y:360,width:428,height:700), "narrower when that is enough to fit on the right")
        check(place(NSRect(x:900,y:0,width:1100,height:500)) == NSRect(x:388,y:0,width:500,height:700), "left when the right is full, and never below the screen")
        check(place(NSRect(x:0,y:600,width:2000,height:600)) == NSRect(x:0,y:0,width:500,height:588), "below when both sides are full")
        check(place(NSRect(x:0,y:0,width:2000,height:600)) == NSRect(x:0,y:612,width:500,height:588), "above when only that is free")
        let full = place(screen), clear = place(screen, NSRect(x:1800,y:1000,width:100,height:100))
        check(full == NSRect(x:1620,y:750,width:380,height:450) && clear == NSRect(x:1620,y:0,width:380,height:450), "over a full-screen page: smallest, in a corner, off the picked element")
        check(place(NSRect(x:300,y:0,width:1700,height:1200)).minX == 0, "with no room anywhere, the corner that hides least")
    }

    // Picking, with real events sent through the window.
    func at(_ x: Double, _ y: Double) -> NSPoint { page.overlay.convert(NSPoint(x:x,y:y), to:nil) }
    func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) {
        let event = NSEvent.mouseEvent(with:type, location:at(x,y), modifierFlags:[], timestamp:ProcessInfo.processInfo.systemUptime,
            windowNumber:page.window.windowNumber, context:nil, eventNumber:0, clickCount:1, pressure:1)!
        if type == .mouseMoved { page.overlay.mouseMoved(with:event) } else { page.window.sendEvent(event) }
    }
    func click(_ x: Double, _ y: Double) { mouse(.leftMouseDown, x, y); mouse(.leftMouseUp, x, y) }
    func key(_ code: UInt16, _ text: String = "", _ flags: NSEvent.ModifierFlags = [], in window: NSWindow? = nil) -> Bool {
        let window = window ?? page.window
        let event = NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:flags, timestamp:ProcessInfo.processInfo.systemUptime,
            windowNumber:window.windowNumber, context:nil, characters:text, charactersIgnoringModifiers:text, isARepeat:false, keyCode:code)!
        if !flags.isEmpty { return window.performKeyEquivalent(with:event) || NSApp.mainMenu!.performKeyEquivalent(with:event) }
        NSApp.sendEvent(event); return true
    }
    func copied() -> String { app.clipboard.board.string(forType:.string) ?? "" }
    func onlyText() -> Bool {
        let types = app.clipboard.board.types ?? []
        return types.contains(.string) && [NSPasteboard.PasteboardType.png, .tiff, .rtfd, .rtf, .fileURL].allSatisfy { !types.contains($0) }
    }
    func has(_ selector: String) -> Bool { copied().contains("\nSelector: \(selector)\n") }

    app.show(page); await pause(500)
    guard page.window.isKeyWindow else { print("    FAIL  the test window could not become key; keep the Mac unlocked and try again"); exit(1) }
    let handled = key(8, "C", [.command,.shift])
    check(handled && page.pick != nil, "⇧⌘C starts picking (handled \(handled), key window \(NSApp.keyWindow === page.window))")
    // The real pointer must stay outside the test window; park every reading on the synthetic one.
    mouse(.mouseMoved, 112, 80); await pause()
    click(112, 80); await until { page.pick == nil }
    check(has("b"), "click copies the element under the pointer: \(copied().split(separator:"\n").dropFirst().first ?? "")")
    check(copied().hasPrefix("URL: file://") && copied().contains("Outer HTML:\n<b>Sa</b>"), "copied text has the URL and HTML")
    check(onlyText() && copied().contains("Screenshot: /"), "without the preview only text is copied, with the screenshot's path")
    let clicks = await cli("eval", "clicks").out
    check(clicks == "0", "the page never saw the click (\(clicks))")

    page.startPick(); mouse(.mouseMoved, 112, 80); await pause()
    _ = key(126); _ = key(126); await pause()
    click(114, 81); await until { page.pick == nil }
    check(has("#card"), "up arrow twice selects the grandparent, and a small pointer move keeps it (app active \(NSApp.isActive), page key \(page.window.isKeyWindow))")
    page.startPick(); mouse(.mouseMoved, 112, 80); await pause()
    _ = key(126); _ = key(126); _ = key(125); await pause()
    _ = key(36); await until { page.pick == nil }
    check(has("#save"), "down arrow goes back; Return copies")
    page.startPick()
    check(under(10, 14) === page.overlay && under(400, 6) === page.overlay, "picking reaches the top edge")
    page.finish(.cancelled)
    app.clipboard.board.clearContents()
    page.startPick(); _ = key(53); await pause()
    check(page.pick == nil && !page.overlay.active && copied().isEmpty, "Escape cancels")

    // Preview
    check(await cli("mode", "preview").out == "preview", "mode preview")
    page.startPick(); mouse(.mouseMoved, 112, 80); await pause(); click(112, 80)
    await until { page.preview?.window.isKeyWindow == true }
    check(page.preview?.window.isVisible == true && copied().isEmpty, "preview shows before anything is copied")
    if let shown = page.preview {
        let preview = shown.window
        func press(_ action: String) async { await shown.panel.run("document.querySelector(`[data-action=${action}]`).click()", ["action":action]) }
        check(preview.frame.intersection(page.window.frame).isEmpty && preview.screen?.visibleFrame.contains(preview.frame) == true, "the preview is beside the page, on screen")
        await press("parent"); await until { shown.element.selector == "#save" }
        check(shown.element.selector == "#save", "Parent button goes to the parent")
        _ = key(126, in:preview); _ = key(126, in:preview); await until { shown.element.tag == "body" }
        check(shown.element.tag == "body", "two quick up arrows go two levels up")
        _ = key(125, in:preview); await until { shown.element.selector == "#card" }
        check(shown.element.selector == "#card" && copied().isEmpty, "down arrow goes back down")
        await pause()
        check(await shown.panel.run("return $('code').textContent") as? String == shown.element.html, "the preview shows the HTML")
        for _ in 0..<40 where await shown.panel.run("return document.querySelectorAll('#code span').length") as? Int == 0 { await pause(50) }
        check(await shown.panel.run("return new Set([...document.querySelectorAll('#code span')].map(s => getComputedStyle(s).color)).size") as? Int ?? 0 > 2, "colored by Shiki")
        check(await shown.panel.run("return $('image').naturalWidth") as? Int ?? 0 > 0, "and the screenshot")
        try? await shoot(shown.panel, "preview")
        _ = key(125, in:preview); _ = key(36, "\r", in:preview) // Copy right after an arrow.
        await until { page.pick == nil }
    }
    check(has("#save") && page.preview == nil && onlyText(), "Return copies the text of the element the arrows chose, and only that")

    /// Picks with the preview and presses one of its buttons.
    func pick(then action: String) async {
        app.clipboard.board.clearContents()
        page.startPick(preview:true); mouse(.mouseMoved, 112, 80); await pause(); click(112, 80)
        await until { page.preview?.window.isKeyWindow == true }
        await page.preview?.panel.run("document.querySelector(`[data-action=${action}]`).click()", ["action":action])
        await until { page.preview == nil }
        await pause(100)
    }
    let board = app.clipboard.board
    await pick(then:"image")
    check(board.data(forType:.png) != nil && board.string(forType:.string) == nil && page.pick == nil, "Copy Image copies only the picture")
    await pick(then:"text")
    check(has("b") && onlyText(), "Copy Text copies only the text")
    await pick(then:"both")
    check(board.data(forType:.png) != nil && board.string(forType:.string) == nil, "Copy Both starts with the picture alone")
    await until { board.string(forType:.string) != nil }
    let rich = board.data(forType:.rtfd).flatMap { NSAttributedString(rtfd:$0, documentAttributes:nil) }
    check(has("b") && board.data(forType:.png) == nil && board.data(forType:.tiff) == nil, "then the text, with no separate picture to hide it")
    check(rich?.containsAttachments(in:NSRange(location:0, length:rich!.length)) == true && rich?.string.contains("Selector: b") == true, "with both inside its rich text")
    await pick(then:"both")
    board.clearContents(); board.setString("newer", forType:.string); await pause(1500)
    check(copied() == "newer", "Copy Both never replaces something copied in between")
    await pick(then:"again")
    check(page.pick != nil && page.overlay.active, "Pick Again picks again")
    page.finish(.cancelled)
    await pick(then:"cancel")
    check(page.pick == nil && copied().isEmpty, "Cancel copies nothing")

    app.clipboard.board.clearContents()
    async let waiting = cli("pick", "--copy", "--timeout", "10")
    await until { page.pick != nil }
    mouse(.mouseMoved, 112, 80); await pause(); click(112, 80)
    let picked = await waiting
    check(picked.status == 0 && picked.out.contains("Selector: b") && page.preview == nil, "CLI pick returns the click, --copy skips the preview")
    check(await cli("pick", "--timeout", "0.3").status == 4 && page.pick == nil, "CLI pick times out")

    // Another page is another window; the inspector opens.
    _ = await cli("eval", "document.querySelector('#next').click()")
    await until { app.pages.count == 2 && app.pages.last?.loading == false }
    check(app.pages.count == 2 && app.pages.last?.web.title == "Other" && page.web.title == "Fixture", "a link opens a new window")
    check(!app.recents.items.contains { $0.url.hasSuffix("other.html") }, "followed links are not listed as recents")
    app.show(page); await pause()
    check(key(46, "m", [.command]), "⌘M is handled")
    await until { page.window.isMiniaturized }
    check(page.window.isMiniaturized, "⌘M minimizes")
    app.show(page); await until { page.window.isKeyWindow }
    if let other = app.pages.last?.window {
        other.makeKeyAndOrderFront(nil); await pause()
        _ = key(13, "w", [.command], in:other)
        await until { app.pages.count == 1 }
        check(app.pages.count == 1 && app.pages.first === page, "⌘W closes only its window (\(app.pages.count) open, app active \(NSApp.isActive), key window \(NSApp.keyWindow?.title ?? "none"))")
    }
    app.show(page); await until { page.window.isKeyWindow }
    let before = NSApp.windows.count
    check(key(34, "i", [.command,.shift]), "⇧⌘I is handled")
    await until { NSApp.windows.count > before }
    let inspector = NSApp.windows.first { $0.title.hasPrefix("Web Inspector") }
    check(inspector != nil, "Web Inspector opens (app active \(NSApp.isActive))")
    print(failures == 0 ? "    All checks passed" : "    \(failures) failed")
    exit(failures == 0 ? 0 : 1)
}
