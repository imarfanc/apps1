import AppKit

/// Stands in for macOS in the self-tests and the layout renderer: records, never types.
final class RecordingOutput: KeyOutput {
    var strokes: [KeyStroke] = []
    var typed: [String] = []
    var opened: [String] = []
    var capsLock = false
    var heldFlags: CGEventFlags = []
    func post(_ stroke: KeyStroke) { strokes.append(stroke) }
    func type(_ text: String) { typed.append(text) }
    func open(app: String) { opened.append(app) }
    func open(url: URL, in app: String?) { opened.append(url.absoluteString + (app.map { " in \($0)" } ?? "")) }
}

/// Draws a layout file to a PNG, to check a new layout without opening the app.
func renderLayout(file: String, to path: String, width: CGFloat, light: Bool = false, tooltip: String? = nil) throws {
    let url = URL(fileURLWithPath: file)
    let layout = try LayoutParser.parse(try Data(contentsOf: url), id: url.deletingPathExtension().lastPathComponent)
    let translator = KeyTranslator()
    let engine = KeyboardEngine(output: RecordingOutput()) { translator.string(for: $0, shift: $1, option: $2, caps: $3) }
    let view = KeyboardView(engine: engine)
    view.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
    view.layout = layout
    view.frame = NSRect(x: 0, y: 0, width: width, height: KeyboardView.height(for: layout, width: width))
    if let tooltip, let key = layout.keys.first(where: { $0.label == tooltip }) {
        let unit = (width - 16) / layout.size.width
        view.hover(at: NSPoint(x: 8 + key.frame.midX * unit, y: 2 + key.frame.midY * unit))
        view.showHoveredTooltip()
    }
    let scale: CGFloat = 2
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale),
                                        pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext else { throw LayoutError("could not create the image") }
    // Retina pixels, and the view's top-left origin.
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: view.bounds.height)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    // The panel's dark material is not there off screen; a flat backdrop stands in.
    NSColor(white: light ? 0.96 : 0.13, alpha: 1).setFill()
    view.bounds.fill()
    view.draw(view.bounds)
    // Native controls, like the volume slider, are subviews that draw() leaves out.
    for subview in view.subviews {
        guard let rep = subview.bitmapImageRepForCachingDisplay(in: subview.bounds) else { continue }
        subview.cacheDisplay(in: subview.bounds, to: rep)
        rep.draw(in: subview.frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw LayoutError("could not encode the image") }
    try png.write(to: URL(fileURLWithPath: path))
    print("\(layout.name): \(layout.keys.count) keys, \(layout.size.width) × \(layout.size.height) units → \(path)")
}

/// Visual QA with an explicitly fake key and isolated preferences; never reads the Keychain.
func renderSettings(to path: String, general: Bool, light: Bool, advanced: Bool = false) throws {
    let suite = "io.github.imarfanc.arfankeys1.preview." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = Settings(defaults: defaults)
    settings.aiProvider = .jev
    let store = LayoutStore(bundledFolder: Bundle.main.resourceURL?.appendingPathComponent("Layouts"), userFolder: nil)
    let fake = KeyStore(read: { _ in "DEMO-ONLY-not-a-real-api-key-0123456789-abcdefghijklmnopqrstuvwxyz-0123456789" },
                        has: { _ in true }, write: { _, _ in false })
    let vocabulary = LearnedVocabulary(url: nil)
    if advanced {
        let buffer = LearningBuffer()
        buffer.commit = { vocabulary.record($0, after: $1) }
        for _ in 0..<3 { buffer.reset(); buffer.typed("we use ArfanKeys for typing ") }
        buffer.reset(); buffer.typed("a major upgrade ")
    }
    let controller = SettingsWindowController(settings: settings, store: store, translator: KeyTranslator(), keys: fake, vocabulary: vocabulary)
    controller.window.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
    controller.select(pane: advanced ? 3 : general ? 0 : 1)
    controller.refresh(trusted: true, hotkeyRefused: false, predictionStatus: nil, usage: .init())
    NSApp.setActivationPolicy(.accessory)
    controller.show()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
    controller.window.layoutIfNeeded()
    controller.window.displayIfNeeded()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
    // Modern AppKit controls are composited; cacheDisplay omits those layers.
    // Capture only this demo window, never another app or a real saved key.
    defer { controller.window.orderOut(nil) }
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-l", String(controller.window.windowNumber), path]
    try capture.run()
    capture.waitUntilExit()
    guard capture.terminationStatus == 0 else { throw LayoutError("could not capture the demo settings window") }
    print("Settings preview (fake key only) → \(path)")
}

/// Synthetic prediction preview: no real typing, event monitoring, AX reads, or provider requests.
/// `split` shows a demo Jev on its own row, answering from the local candidates.
func renderPredictionExample(to path: String, split: Bool = false) throws {
    let store = LayoutStore(bundledFolder: Bundle.main.resourceURL?.appendingPathComponent("Layouts"), userFolder: nil)
    guard let layout = store.layouts.first(where: { $0.id == "shortcuts2" }) else {
        throw LayoutError("could not find the icon layout")
    }
    let translator = KeyTranslator()
    let engine = KeyboardEngine(output: RecordingOutput()) { translator.string(for: $0, shift: $1, option: $2, caps: $3) }
    let controller = KeyboardPanelController(engine: engine, remembersFrame: false)
    controller.tracker.isSecure = { false }
    controller.tracker.keepsContext = true
    controller.setShowsSuggestions(true)
    controller.setLayout(layout)
    controller.setTrusted(true)
    controller.panel.appearance = NSAppearance(named: .darkAqua)
    if split {
        controller.predictor.delay = 0
        controller.predictor.key = { _ in "DEMO" }
        controller.predictor.fetch = { _, query, _ in PredictionReply(words: Array(query.candidates.suffix(4).reversed())) }
        controller.predictor.provider = .jev
        controller.updateBadge()
        controller.splitsSmartSuggestions = true
    }
    controller.tracker.typed("i want to do a major ")
    if split { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3)) }
    NSApp.setActivationPolicy(.accessory)
    // Bypass show(), which starts monitoring physical input in the real app.
    controller.panel.orderFrontRegardless()
    defer { controller.panel.orderOut(nil) }
    controller.panel.layoutIfNeeded()
    controller.panel.displayIfNeeded()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-l", String(controller.panel.windowNumber), path]
    try capture.run()
    capture.waitUntilExit()
    guard capture.terminationStatus == 0 else { throw LayoutError("could not capture the prediction preview") }
    print("After 'i want to do a major ': \(controller.suggestionBar.suggestions.joined(separator: ", ")) → \(path)")
}
