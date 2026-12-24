import AppKit

/// One mark drawn on a shot, in the shot's pixels (origin at the bottom left).
enum ScreenshotMark: Equatable {
    case pen([CGPoint])
    case arrow(from: CGPoint, to: CGPoint)
    case box(CGRect)
    /// `at` is the text's top left.
    case text(at: CGPoint, String)
}

/// The colours a mark can be: the five in the editor's toolbar. Fixed sRGB
/// values, so a mark looks the same in light and dark mode and in the file.
enum ScreenshotInk: Int, CaseIterable {
    case red, yellow, green, blue, black
    var color: NSColor {
        switch self {
        case .red: NSColor(srgbRed: 1, green: 0.231, blue: 0.188, alpha: 1)
        case .yellow: NSColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)
        case .green: NSColor(srgbRed: 0.204, green: 0.78, blue: 0.349, alpha: 1)
        case .blue: NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)
        case .black: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }
    var title: String {
        switch self {
        case .red: "Red"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .black: "Black"
        }
    }
    /// A round swatch for the toolbar.
    var swatch: NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            NSColor.white.withAlphaComponent(0.35).setStroke()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            ring.lineWidth = 1
            ring.stroke()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = title
        return image
    }
}

/// One mark and the colour it was drawn in.
struct InkedMark: Equatable {
    var mark: ScreenshotMark
    var ink: ScreenshotInk = .red
}

/// What a drag on the shot does. Crop sits apart from the four marks, first
/// in the toolbar.
enum ScreenshotTool: Int, CaseIterable {
    case pen, arrow, box, text, crop
    static let marks: [ScreenshotTool] = [.pen, .arrow, .box, .text]
    var symbol: String {
        switch self {
        case .pen: "pencil"
        case .arrow: "arrow.up.right"
        case .box: "rectangle"
        case .text: "textformat"
        case .crop: "crop"
        }
    }
    var title: String {
        switch self {
        case .pen: "Pen"
        case .arrow: "Arrow"
        case .box: "Box"
        case .text: "Text"
        case .crop: "Crop"
        }
    }
}

/// How marks become strokes: the same drawing on screen and in the file.
enum ScreenshotMarkRenderer {
    /// Line width and text size in points; a shot's pixels per point scales
    /// them, so a mark looks the same on a Retina shot as on another.
    static let lineWidth: CGFloat = 4
    static let textSize: CGFloat = 22

    static func textAttributes(scale: CGFloat, ink: ScreenshotInk = .red) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: textSize * scale, weight: .bold), .foregroundColor: ink.color]
    }

    /// Draws `marks` into `context`, which is set up in the shot's pixels.
    static func draw(_ marks: [InkedMark], in context: CGContext, scale: CGFloat) {
        context.saveGState()
        context.setLineWidth(lineWidth * scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for inked in marks {
            context.setStrokeColor(inked.ink.color.cgColor)
            switch inked.mark {
            case .pen(let points):
                guard let first = points.first else { continue }
                context.beginPath()
                context.move(to: first)
                for point in points.dropFirst() { context.addLine(to: point) }
                if points.count == 1 { context.addLine(to: first) }
                context.strokePath()
            case .arrow(let from, let to):
                guard let path = arrowPath(from: from, to: to, scale: scale) else { continue }
                // Filled, then stroked thinly in the same colour with round
                // joins, which rounds every corner off.
                context.setFillColor(inked.ink.color.cgColor)
                context.addPath(path)
                context.setLineWidth(lineWidth * scale * 0.5)
                context.drawPath(using: .fillStroke)
                context.setLineWidth(lineWidth * scale)
            case .box(let rect):
                context.stroke(rect)
            case .text(let at, let text):
                let string = NSAttributedString(string: text, attributes: textAttributes(scale: scale, ink: inked.ink))
                let size = string.size()
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                string.draw(at: CGPoint(x: at.x, y: at.y - size.height))
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        context.restoreGState()
    }

    /// The arrow as one closed shape, in the shot's pixels: a thin rounded
    /// tail that widens towards a broad head with swept-back wings, after the
    /// classic red pointer arrow. Nil for an arrow of no length. Short arrows
    /// shrink the head so it never swallows the shaft.
    static func arrowPath(from: CGPoint, to: CGPoint, scale: CGFloat) -> CGPath? {
        let length = hypot(to.x - from.x, to.y - from.y)
        guard length > 0 else { return nil }
        let width = lineWidth * scale
        // The head: how long, how wide, and how far its wings sweep back.
        let head = min(width * 6, length * 0.5)
        let halfHead = head * 0.62
        let sweep = head * 0.18
        // The shaft: a point-ish tail (still rounded by the stroke) to a neck
        // a bit narrower than half the head.
        let tail = width * 0.25
        let neck = min(width * 1.1, halfHead * 0.45)
        let ux = (to.x - from.x) / length, uy = (to.y - from.y) / length
        let nx = -uy, ny = ux
        func at(_ along: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: from.x + ux * along + nx * side, y: from.y + uy * along + ny * side)
        }
        // The stroke adds half its width all round; pull the tip back by that so it ends where you let go.
        let tip = length - width * 0.25
        let base = tip - head
        let path = CGMutablePath()
        path.addLines(between: [
            at(0, tail), at(base + sweep * 0.5, neck), at(base, halfHead), at(tip, 0),
            at(base, -halfHead), at(base + sweep * 0.5, -neck), at(0, -tail),
        ])
        path.closeSubpath()
        return path
    }

    /// The shot with `marks` drawn on it, cut to `crop` when there is one.
    static func render(_ shot: Screenshot, marks: [InkedMark], crop: CGRect?) -> Screenshot? {
        let width = shot.image.width, height = shot.image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: shot.image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(shot.image, in: CGRect(x: 0, y: 0, width: width, height: height))
        draw(marks, in: context, scale: shot.scale)
        guard var image = context.makeImage() else { return nil }
        if let crop {
            // CGImage crops from its top left.
            let flipped = CGRect(x: crop.minX, y: CGFloat(height) - crop.maxY, width: crop.width, height: crop.height).integral
            if let cut = image.cropping(to: flipped) { image = cut }
        }
        return Screenshot(image: image, scale: shot.scale)
    }
}

/// The editor a click on the thumbnail opens: the shot with a crop, a pen, an
/// arrow, a box and text in five colours. The edited shot goes to the
/// clipboard (with a soft tick) or to a new file beside the first; nothing
/// changes the shot already saved, except Trash, which moves it to the Trash.
/// Escape or ✕ closes it.
@MainActor
final class ScreenshotEditor: NSObject, NSWindowDelegate {
    private var panel: EditorPanel?
    private var canvas: EditorCanvas?
    private var tools: NSSegmentedControl?
    private var cropTool: NSSegmentedControl?
    private var inks: NSSegmentedControl?
    private var note: NSTextField?
    private var shot: Screenshot?
    private var file: URL?
    /// The folder a Save writes to when the shot has no file yet.
    var folder: () -> URL = { ScreenshotFiles.desktop }
    /// The format a Save writes, and the name pattern when the shot has no file yet.
    var options: () -> ScreenshotOptions = { ScreenshotOptions() }
    /// Trash: move the shot's file to the Trash, or forget a shot not saved yet
    /// (the manager does it, as the card's ✕ does).
    var discard: ((Screenshot, URL?) -> Void)?
    /// Save wrote the first file for a shot that had none.
    var didSaveFirst: ((URL) -> Void)?
    /// Copy put the edited shot on the clipboard.
    var didCopy: ((Screenshot) -> Void)?
    /// The editor closed (Escape, ✕, or Trash).
    var didClose: (() -> Void)?
    /// For a shot not saved yet: the name it will be saved under, without extension.
    private var pendingBase: String?
    private var info: NSTextField?
    private var infoWork: DispatchWorkItem?
    private var infoGeneration = 0
    /// The colour marks start in; the last one picked, until the app quits.
    private static var lastInk: ScreenshotInk = .red

    var isOpen: Bool { panel?.isVisible == true }

    /// Whether the editor has this very shot open.
    func isShowing(_ shot: Screenshot) -> Bool { isOpen && self.shot?.image === shot.image }

    /// The shot open here was saved by the manager (a new shot settled it):
    /// a later Save writes the edits beside that file.
    func didSaveElsewhere(_ file: URL) {
        guard isOpen, self.file == nil, pendingBase != nil else { return }
        self.file = file
        pendingBase = nil
        updateInfo()
    }

    /// Opens `shot`. `file` is where it is saved; for a shot not saved yet it
    /// is nil and `pendingBase` names the file Save will write.
    func open(_ shot: Screenshot, file: URL?, pendingBase: String? = nil) {
        close(notify: false)
        self.shot = shot
        self.file = file
        self.pendingBase = file == nil ? pendingBase : nil
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let panel = EditorPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.delegate = self
        panel.escape = { [weak self] in self?.close() }
        panel.undo = { [weak self] in self?.canvas?.undo() }
        panel.trash = { [weak self] in self?.trashShot() }

        // The toolbar sits on the close button's row, just right of it, so
        // where macOS puts that button decides the toolbar's height.
        panel.layoutIfNeeded()
        let height = panel.frame.height
        var closeCenter: CGFloat = 16, closeRight: CGFloat = 26
        if let close = panel.standardWindowButton(.closeButton), let holder = close.superview {
            let frame = holder.convert(close.frame, to: nil)
            closeCenter = height - frame.midY
            closeRight = frame.maxX
        }
        let padding: CGFloat = 12, footer: CGFloat = 24
        let toolbarHeight = (closeCenter * 2 + 6).rounded()
        let room = NSSize(width: visible.width * 0.8 - padding * 2, height: visible.height * 0.8 - toolbarHeight - footer - padding)
        let fit = min(room.width / shot.pointSize.width, room.height / shot.pointSize.height, 1)
        let imageSize = NSSize(width: (shot.pointSize.width * fit).rounded(), height: (shot.pointSize.height * fit).rounded())
        let size = NSSize(width: max(Self.minimumWidth, imageSize.width + padding * 2), height: imageSize.height + toolbarHeight + footer)
        panel.setContentSize(size)

        let ground = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        ground.material = .hudWindow
        ground.blendingMode = .behindWindow
        ground.state = .active
        ground.autoresizingMask = [.width, .height]
        panel.contentView = ground

        let canvas = EditorCanvas(shot: shot)
        canvas.frame = NSRect(x: (size.width - imageSize.width) / 2, y: footer, width: imageSize.width, height: imageSize.height)
        canvas.changed = { [weak self] in
            self?.note?.stringValue = ""
            self?.updateInfo()
        }
        canvas.ink = Self.lastInk
        ground.addSubview(canvas)

        // Crop first, on its own; then the four marks; then the colours.
        let cropTool = NSSegmentedControl(images: [Self.symbol(ScreenshotTool.crop.symbol, ScreenshotTool.crop.title)],
                                          trackingMode: .selectOne, target: self, action: #selector(cropChosen))
        cropTool.setToolTip(ScreenshotTool.crop.title, forSegment: 0)
        let tools = NSSegmentedControl(images: ScreenshotTool.marks.map { Self.symbol($0.symbol, $0.title) },
                                       trackingMode: .selectOne, target: self, action: #selector(toolChanged))
        for (index, tool) in ScreenshotTool.marks.enumerated() { tools.setToolTip(tool.title, forSegment: index) }
        tools.selectedSegment = ScreenshotTool.marks.firstIndex(of: .arrow) ?? 1
        canvas.tool = .arrow
        let inks = NSSegmentedControl(images: ScreenshotInk.allCases.map(\.swatch), trackingMode: .selectOne, target: self, action: #selector(inkChanged))
        for ink in ScreenshotInk.allCases { inks.setToolTip(ink.title, forSegment: ink.rawValue) }
        inks.selectedSegment = Self.lastInk.rawValue
        let undo = button(symbol: "arrow.uturn.backward", tip: "Undo (⌘Z)", action: #selector(undoMark))
        let note = NSTextField(labelWithString: "")
        note.textColor = .secondaryLabelColor
        note.lineBreakMode = .byTruncatingMiddle
        note.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        note.setContentHuggingPriority(.init(2), for: .horizontal)
        let trash = button(symbol: "trash", tip: file == nil ? "Throw the shot away (⌘⌫)" : "Move the shot to the Trash (⌘⌫)", action: #selector(trashShot))
        trash.contentTintColor = .systemRed
        let reveal = button(symbol: "folder", tip: "Show the saved shot in Finder", action: #selector(revealShot))
        let copy = textButton("Copy", action: #selector(copyShot))
        copy.keyEquivalent = "c"; copy.keyEquivalentModifierMask = .command
        copy.bezelColor = .controlAccentColor
        let save = textButton("Save", action: #selector(saveShot))
        save.keyEquivalent = "s"; save.keyEquivalentModifierMask = .command
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [cropTool, tools, inks, undo, note, spacer, trash, reveal, save, copy])
        bar.orientation = .horizontal
        bar.distribution = .fill
        bar.alignment = .centerY
        bar.spacing = 8
        bar.setCustomSpacing(14, after: undo)
        bar.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: closeRight + 14),
            bar.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -padding),
            bar.centerYAnchor.constraint(equalTo: ground.topAnchor, constant: closeCenter),
        ])

        // Under the picture: the file's name, its size in pixels and on disk.
        let info = NSTextField(labelWithString: "")
        info.font = .systemFont(ofSize: 11.5)
        info.textColor = .secondaryLabelColor
        info.alignment = .center
        info.lineBreakMode = .byTruncatingMiddle
        info.frame = NSRect(x: padding, y: 4, width: size.width - padding * 2, height: 16)
        info.autoresizingMask = [.width]
        ground.addSubview(info)
        self.info = info

        self.panel = panel
        self.canvas = canvas
        self.tools = tools
        self.cropTool = cropTool
        self.inks = inks
        self.note = note
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(canvas)
        updateInfo()
    }

    /// The info line: name, pixels (after the crop) and the file's size, in
    /// the Format from Settings. The size is worked out off the main thread a
    /// moment after the last change, since encoding a large shot takes time.
    private func updateInfo() {
        guard let shot, let canvas, let info else { return }
        let options = options()
        let name = file?.lastPathComponent ?? ((pendingBase ?? ScreenshotFiles.baseName(options.fileName, at: Date())) + "." + options.format.fileExtension)
        let crop = canvas.crop
        let pixels = crop.map { (Int($0.width), Int($0.height)) } ?? (shot.image.width, shot.image.height)
        let status = file == nil ? " · not saved yet" : ""
        let head = "\(name) · \(pixels.0) × \(pixels.1) px"
        info.stringValue = head + status
        infoWork?.cancel()
        infoGeneration += 1
        let generation = infoGeneration
        let marks = canvas.marks
        let box = InfoBox(shot: shot)
        let work = DispatchWorkItem { [weak self] in
            let edited = marks.isEmpty && crop == nil ? Optional(box.shot) : ScreenshotMarkRenderer.render(box.shot, marks: marks, crop: crop)
            let bytes = edited.flatMap { ScreenshotFiles.encode($0, as: options.format)?.count }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, generation == self.infoGeneration, let bytes else { return }
                    self.info?.stringValue = head + " · " + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) + status
                }
            }
        }
        infoWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// Wide enough for the whole toolbar.
    static let minimumWidth: CGFloat = 690

    private static func symbol(_ name: String, _ title: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: title) ?? NSImage()
    }

    func close() { close(notify: true) }

    private func close(notify: Bool) {
        let wasOpen = panel != nil
        canvas?.commitText()
        panel?.delegate = nil
        panel?.orderOut(nil)
        forget()
        if wasOpen && notify { didClose?() }
    }

    func windowWillClose(_ notification: Notification) {
        forget()
        didClose?()
    }

    private func forget() {
        infoWork?.cancel(); infoWork = nil
        panel = nil; canvas = nil; tools = nil; cropTool = nil; inks = nil; note = nil; info = nil
        shot = nil; file = nil; savedFile = nil; pendingBase = nil
    }

    private func button(symbol: String, tip: String, action: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip) ?? NSImage(), target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.toolTip = tip
        return button
    }

    private func textButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    @objc private func toolChanged(_ sender: NSSegmentedControl) {
        canvas?.commitText()
        cropTool?.selectedSegment = -1
        canvas?.tool = ScreenshotTool.marks.indices.contains(sender.selectedSegment) ? ScreenshotTool.marks[sender.selectedSegment] : .arrow
    }

    @objc private func cropChosen(_ sender: NSSegmentedControl) {
        canvas?.commitText()
        sender.selectedSegment = 0
        tools?.selectedSegment = -1
        canvas?.tool = .crop
    }

    @objc private func inkChanged(_ sender: NSSegmentedControl) {
        let ink = ScreenshotInk(rawValue: sender.selectedSegment) ?? .red
        Self.lastInk = ink
        canvas?.ink = ink
    }

    @objc private func undoMark() { canvas?.undo() }

    private func edited() -> Screenshot? {
        guard let shot, let canvas else { return nil }
        canvas.commitText()
        return ScreenshotMarkRenderer.render(shot, marks: canvas.marks, crop: canvas.crop)
    }

    @objc private func copyShot() {
        guard let result = edited() else { return }
        ScreenshotFiles.copy(result, file: nil)
        note?.stringValue = "Copied"
        if options().plays(.copy) { ScreenshotSound.play(.copy) }
        didCopy?(result)
    }

    /// Trash: the shot's file goes to the Trash (Finder's Put Back restores
    /// it), or a shot not saved yet is thrown away, and the editor closes. A
    /// copy made with Save stays.
    @objc private func trashShot() {
        guard let shot else { return }
        let file = file
        // Forgotten first, so closing doesn't save what is being thrown away.
        discard?(shot, file)
        close()
    }

    @objc private func saveShot() {
        guard let result = edited() else { return }
        let options = options()
        let folder = file?.deletingLastPathComponent() ?? folder()
        // A shot not saved yet is saved under its own name; one already saved
        // gets its edits in a new file beside it.
        let first = file == nil
        let base = first ? (pendingBase ?? ScreenshotFiles.baseName(options.fileName, at: Date()))
            : (file?.deletingPathExtension().lastPathComponent ?? "Screenshot") + " edited"
        do {
            let saved = try ScreenshotFiles.save(result, in: folder, base: base, format: options.format)
            note?.stringValue = "Saved " + saved.lastPathComponent
            savedFile = saved
            if options.plays(.save) { ScreenshotSound.play(.save) }
            if first {
                file = saved
                pendingBase = nil
                didSaveFirst?(saved)
                updateInfo()
            }
        } catch {
            note?.stringValue = error.localizedDescription
        }
    }

    /// The last file Save wrote, which Reveal shows first.
    private var savedFile: URL?

    @objc private func revealShot() {
        guard let target = savedFile ?? file else { note?.stringValue = "Not saved yet"; return }
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}

/// The editor's panel: it takes the keyboard without bringing ArfanMenu3
/// forward, and Escape closes it, since no button holds Escape here.
private final class EditorPanel: NSPanel {
    var escape: (() -> Void)?
    var undo: (() -> Void)?
    var trash: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53, !(firstResponder is NSText) {
            escape?()
            return
        }
        if event.type == .keyDown, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, !(firstResponder is NSText) {
            if event.charactersIgnoringModifiers == "z" { undo?(); return }
            // ⌘⌫, as in Finder.
            if event.keyCode == 51 { trash?(); return }
        }
        super.sendEvent(event)
    }
}

/// The shot and its marks. Points from the view become the shot's pixels.
private final class EditorCanvas: NSView, NSTextFieldDelegate {
    let shot: Screenshot
    var tool: ScreenshotTool = .arrow { didSet { window?.invalidateCursorRects(for: self); needsDisplay = true } }
    /// The colour new marks take; text being typed changes with it.
    var ink: ScreenshotInk = .red { didSet { field?.textColor = ink.color } }
    private(set) var marks: [InkedMark] = []
    private(set) var crop: CGRect?
    /// The mark a drag is making, and a crop drag's corners.
    private var drawing: ScreenshotMark?
    private var cropDrag: (CGPoint, CGPoint)?
    /// Changing a crop already made: which edges move (or all of them, to
    /// move it), from where, and what it was.
    private struct CropGrab { var left = false, right = false, bottom = false, top = false; var start: CGPoint; var original: CGRect
        var moves: Bool { !left && !right && !bottom && !top } }
    private var cropGrab: CropGrab?
    private var field: NSTextField?
    private var fieldAt: CGPoint = .zero
    private var history: [([InkedMark], CGRect?)] = []
    var changed: (() -> Void)?

    init(shot: Screenshot) {
        self.shot = shot
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// View points per shot pixel.
    private var ratio: CGFloat { bounds.width / CGFloat(shot.image.width) }
    private func pixel(_ point: NSPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), bounds.width) / ratio, y: min(max(point.y, 0), bounds.height) / ratio)
    }

    private func remember() {
        history.append((marks, crop))
        changed?()
    }

    func undo() {
        commitText()
        guard let last = history.popLast() else { return }
        marks = last.0
        crop = last.1
        needsDisplay = true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: tool == .text ? .iBeam : .crosshair)
        // Over a crop: arrows on its edges, a hand inside.
        guard tool == .crop, let crop else { return }
        let rect = viewRect(crop), grip = Self.grip
        addCursorRect(rect.insetBy(dx: grip, dy: grip), cursor: .openHand)
        addCursorRect(NSRect(x: rect.minX - grip, y: rect.minY + grip, width: grip * 2, height: rect.height - grip * 2), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: rect.maxX - grip, y: rect.minY + grip, width: grip * 2, height: rect.height - grip * 2), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: rect.minX + grip, y: rect.minY - grip, width: rect.width - grip * 2, height: grip * 2), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: rect.minX + grip, y: rect.maxY - grip, width: rect.width - grip * 2, height: grip * 2), cursor: .resizeUpDown)
    }

    /// How close to a crop's edge, in view points, a press grabs that edge.
    static let grip: CGFloat = 7

    /// A rect in the shot's pixels, in this view's points.
    private func viewRect(_ rect: CGRect) -> NSRect {
        NSRect(x: rect.minX * ratio, y: rect.minY * ratio, width: rect.width * ratio, height: rect.height * ratio)
    }

    /// What a press at `point` (view points) grabs of the crop: edges, the
    /// middle (to move it), or nothing (outside: a new crop).
    private func grab(at point: NSPoint) -> CropGrab? {
        guard let crop else { return nil }
        let rect = viewRect(crop), grip = Self.grip
        guard rect.insetBy(dx: -grip, dy: -grip).contains(point) else { return nil }
        var grab = CropGrab(start: pixel(point), original: crop)
        grab.left = abs(point.x - rect.minX) <= grip
        grab.right = !grab.left && abs(point.x - rect.maxX) <= grip
        grab.bottom = abs(point.y - rect.minY) <= grip
        grab.top = !grab.bottom && abs(point.y - rect.maxY) <= grip
        return grab
    }

    override func mouseDown(with event: NSEvent) {
        commitText()
        let point = convert(event.locationInWindow, from: nil)
        let at = pixel(point)
        switch tool {
        case .pen: drawing = .pen([at])
        case .arrow: drawing = .arrow(from: at, to: at)
        case .box: drawing = .box(CGRect(origin: at, size: .zero))
        case .crop:
            if let grab = grab(at: point) {
                remember()
                cropGrab = grab
                if grab.moves { NSCursor.closedHand.set() }
            } else {
                cropDrag = (at, at)
            }
        case .text: beginText(at: point)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let at = pixel(convert(event.locationInWindow, from: nil))
        switch drawing {
        case .pen(let points)?: drawing = .pen(points + [at])
        case .arrow(let from, _)?: drawing = .arrow(from: from, to: at)
        case .box(let rect)?:
            let origin = rect.origin
            drawing = .box(CGRect(x: origin.x, y: origin.y, width: at.x - origin.x, height: at.y - origin.y))
        default: break
        }
        if let start = cropDrag?.0 { cropDrag = (start, at) }
        if let grab = cropGrab { crop = moved(grab, to: at) }
        needsDisplay = true
    }

    /// The crop after dragging `grab` to `at`: inside the shot, and never
    /// smaller than a few points.
    private func moved(_ grab: CropGrab, to at: CGPoint) -> CGRect {
        let dx = at.x - grab.start.x, dy = at.y - grab.start.y
        let width = CGFloat(shot.image.width), height = CGFloat(shot.image.height)
        let smallest = 12 * shot.scale
        var r = grab.original
        if grab.moves {
            r.origin.x = min(max(0, r.minX + dx), width - r.width)
            r.origin.y = min(max(0, r.minY + dy), height - r.height)
            return r.integral
        }
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        if grab.left { minX = min(max(0, minX + dx), maxX - smallest) }
        if grab.right { maxX = max(min(width, maxX + dx), minX + smallest) }
        if grab.bottom { minY = min(max(0, minY + dy), maxY - smallest) }
        if grab.top { maxY = max(min(height, maxY + dy), minY + smallest) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).integral
    }

    override func mouseUp(with event: NSEvent) {
        // A click with no drag makes no arrow or box.
        let minimum = 6 * shot.scale
        if let mark = drawing {
            var keep = true
            switch mark {
            case .arrow(let from, let to): keep = hypot(to.x - from.x, to.y - from.y) >= minimum
            case .box(let rect): keep = abs(rect.width) >= minimum && abs(rect.height) >= minimum
            default: break
            }
            if keep {
                remember()
                if case .box(let rect) = mark { marks.append(InkedMark(mark: .box(rect.standardized), ink: ink)) } else { marks.append(InkedMark(mark: mark, ink: ink)) }
            }
        }
        if let (a, b) = cropDrag {
            let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            remember()
            // A click clears the crop.
            crop = rect.width >= minimum && rect.height >= minimum ? rect.integral : nil
        }
        if cropGrab != nil {
            cropGrab = nil
            changed?()
        }
        drawing = nil
        cropDrag = nil
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    // MARK: Text

    private func beginText(at point: NSPoint) {
        let size = ScreenshotMarkRenderer.textSize * shot.scale * ratio
        let field = NSTextField(string: "")
        field.font = .systemFont(ofSize: size, weight: .bold)
        field.textColor = ink.color
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = "Text"
        field.delegate = self
        field.frame = NSRect(x: point.x, y: point.y - size * 1.3, width: max(120, bounds.width - point.x), height: size * 1.3)
        addSubview(field)
        window?.makeFirstResponder(field)
        self.field = field
        fieldAt = pixel(point)
    }

    /// Turns the text being typed into a mark.
    func commitText() {
        guard let field else { return }
        self.field = nil
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.delegate = nil
        field.removeFromSuperview()
        if !text.isEmpty {
            remember()
            marks.append(InkedMark(mark: .text(at: fieldAt, text), ink: ink))
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) || selector == #selector(NSResponder.cancelOperation(_:)) {
            commitText()
            return true
        }
        return false
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        context.draw(shot.image, in: bounds)
        context.saveGState()
        context.scaleBy(x: ratio, y: ratio)
        ScreenshotMarkRenderer.draw(marks + (drawing.map { [InkedMark(mark: $0, ink: ink)] } ?? []), in: context, scale: shot.scale)
        context.restoreGState()
        var shownCrop = crop
        if let (a, b) = cropDrag {
            shownCrop = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        }
        if let shownCrop {
            let rect = CGRect(x: shownCrop.minX * ratio, y: shownCrop.minY * ratio, width: shownCrop.width * ratio, height: shownCrop.height * ratio)
            let outside = NSBezierPath(rect: bounds)
            outside.append(NSBezierPath(rect: rect).reversed)
            NSColor.black.withAlphaComponent(0.55).setFill()
            outside.fill()
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: rect)
            border.lineWidth = 1
            border.setLineDash([5, 3], count: 2, phase: 0)
            border.stroke()
            // Handles on a finished crop, while Crop is the tool: drag them to resize.
            if cropDrag == nil, tool == .crop {
                for x in [rect.minX, rect.midX, rect.maxX] {
                    for y in [rect.minY, rect.midY, rect.maxY] where !(x == rect.midX && y == rect.midY) {
                        let knob = NSBezierPath(ovalIn: NSRect(x: x - 4.5, y: y - 4.5, width: 9, height: 9))
                        NSColor.white.setFill()
                        knob.fill()
                        NSColor.black.withAlphaComponent(0.45).setStroke()
                        knob.lineWidth = 1
                        knob.stroke()
                    }
                }
            }
        }
    }
}

/// The shot, handed to the info line's background work. A CGImage is safe to
/// read from any thread, and nothing changes it.
private final class InfoBox: @unchecked Sendable {
    let shot: Screenshot
    init(shot: Screenshot) { self.shot = shot }
}
