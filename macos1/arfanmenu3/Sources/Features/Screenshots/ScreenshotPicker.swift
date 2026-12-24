import AppKit

/// The capture picker: a dimmed layer over every display.
///
/// A drag picks an area, a click without a drag picks the whole display, and
/// Escape closes it without a shot. Keys change what happens:
///
/// - Space: pick a window instead (and back).
/// - S: scrolling capture, where a drag picks the area that scrolls and
///   `ScrollingCapture` takes over. With an area already chosen, S starts a
///   scrolling capture of that area at once.
/// - L: the last area shot, then the one before (as many as Settings keeps).
/// - P: precise. A drag leaves the area on screen with handles to move and
///   resize it; Return or Done shoots it. An area from L can be adjusted the
///   same way.
/// - T: timer. The shot is taken after a countdown set in Settings.
///
/// The panels are non-activating, like the App Launcher, so the app you were
/// in keeps the focus and its windows stay as they were.
@MainActor
final class ScreenshotPicker {
    enum Mode { case area, window, scroll }

    /// The smallest area scrolling capture accepts, in points: anything
    /// smaller is too short to line its pieces up.
    static let scrollingMinimumSize = CGSize(width: 40, height: 40)
    /// The smallest area a precise frame can be resized to, in points.
    static let minimumArea: CGFloat = 8

    private(set) var mode: Mode = .area
    /// P is on: a drag leaves an area to adjust instead of shooting it.
    private(set) var precise = false
    /// T is on: the shot waits for the countdown.
    private(set) var timed = false
    /// An area on screen waiting for Return or Done: from a precise drag, or from L.
    private(set) var chosen: CGRect?
    /// Which of the last areas `chosen` is, while L is going through them.
    private(set) var recentIndex: Int?
    /// One line for the help card, such as "No last area yet".
    private(set) var note: String?
    private var panels: [PickerPanel] = []
    /// Where a drag began and where the pointer is, in global AppKit points.
    private(set) var dragStart: NSPoint?
    private(set) var dragEnd: NSPoint?
    /// Moving or resizing `chosen`: which handle, where the pointer started, and the area then.
    private var edit: (handle: PickerGeometry.Handle, start: NSPoint, rect: CGRect)?
    /// The window under the pointer while picking a window.
    private(set) var hovered: (id: CGWindowID, frame: CGRect)?
    private let pick: (ScreenshotTarget, _ timed: Bool) -> Void
    private let scroll: (CGRect, CGDirectDisplayID) -> Void
    private let cancel: () -> Void
    /// The last areas shot, newest first.
    var recentAreas: () -> [ScreenshotRecentArea] = { [] }
    /// How many last areas Settings keeps (0 is off), and the timer's seconds.
    var options: () -> ScreenshotOptions = { ScreenshotOptions() }

    var isOpen: Bool { !panels.isEmpty }

    init(pick: @escaping (ScreenshotTarget, _ timed: Bool) -> Void, scroll: @escaping (CGRect, CGDirectDisplayID) -> Void,
         cancel: @escaping () -> Void) {
        self.pick = pick
        self.scroll = scroll
        self.cancel = cancel
    }

    func open() {
        guard panels.isEmpty else { return }
        mode = .area
        precise = false; timed = false
        clearChosen()
        hovered = nil
        panels = NSScreen.screens.map { screen in
            let panel = PickerPanel(screen: screen, picker: self)
            panel.orderFrontRegardless()
            return panel
        }
        let pointer = NSEvent.mouseLocation
        (panels.first { $0.frame.contains(pointer) } ?? panels.first)?.makeKey()
        NSCursor.crosshair.set()
    }

    func close() {
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        NSCursor.arrow.set()
    }

    private func clearChosen() {
        chosen = nil; recentIndex = nil; edit = nil
        dragStart = nil; dragEnd = nil
        note = nil
    }

    /// Space: between picking a window and picking an area.
    func switchMode() { set(mode == .window ? .area : .window) }

    /// S: scrolling capture of the chosen area, or between scrolling capture
    /// and picking an area.
    func switchScrolling() {
        if let chosen { return startScrolling(chosen) }
        set(mode == .scroll ? .area : .scroll)
    }

    private func set(_ mode: Mode) {
        self.mode = mode
        clearChosen()
        hovered = mode == .window ? ScreenshotCapture.window(at: NSEvent.mouseLocation) : nil
        redraw()
    }

    /// L: the last area, then the one before, round and round.
    func nextRecentArea() {
        let limit = options().recentAreas
        let screens = Set(NSScreen.screens.map(\.screenshotDisplayID))
        let areas = recentAreas().prefix(limit).filter { screens.contains($0.displayID) }
        guard !areas.isEmpty else {
            note = limit == 0 ? "Last areas are turned off in Settings › Screenshots." : "No last area yet: shoot an area first."
            return redraw()
        }
        if mode == .window { mode = .area }
        let index = recentIndex.map { ($0 + 1) % areas.count } ?? 0
        clearChosen()
        recentIndex = index
        chosen = areas[index].rect
        redraw()
    }

    // MARK: Events from the panels

    func keyDown(_ event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 53:                                    // Escape: drop the chosen area, else close
            if chosen != nil || dragStart != nil { clearChosen(); redraw() } else { dismiss() }
        case 49: switchMode()                       // Space
        case 1: switchScrolling()                   // S
        case 37: nextRecentArea()                   // L
        case 35: precise.toggle(); note = nil; redraw()  // P
        case 17:                                    // T
            timed.toggle(); note = nil; redraw()
        case 36, 76: if chosen != nil { commit() }  // Return, Enter
        case 123: nudge(dx: -step, dy: 0)           // ←
        case 124: nudge(dx: step, dy: 0)            // →
        case 125: nudge(dx: 0, dy: -step)           // ↓
        case 126: nudge(dx: 0, dy: step)            // ↑
        default: break
        }
    }

    private func nudge(dx: CGFloat, dy: CGFloat) {
        guard let chosen, let screen = screen(for: chosen) else { return }
        self.chosen = PickerGeometry.apply(.move, to: chosen, dx: dx, dy: dy, within: screen.frame, minimum: Self.minimumArea)
        redraw()
    }

    /// Closes without a shot.
    func dismiss() {
        close()
        cancel()
    }

    func mouseMoved() {
        if mode == .window { hovered = ScreenshotCapture.window(at: NSEvent.mouseLocation) }
        // The hint follows the pointer to the display it is on.
        redraw()
    }

    /// What the pointer looks like at `point`: a hand over the chosen area,
    /// arrows on its edges, a crosshair everywhere else.
    func cursor(at point: NSPoint) -> NSCursor {
        guard let chosen else { return .crosshair }
        if doneButton?.contains(point) == true { return .pointingHand }
        switch PickerGeometry.handle(at: point, in: chosen) {
        case .move?: return .openHand
        case .left?, .right?: return .resizeLeftRight
        case .top?, .bottom?: return .resizeUpDown
        default: return .crosshair
        }
    }

    func mouseDown() {
        let point = NSEvent.mouseLocation
        if mode == .window {
            guard let hovered = ScreenshotCapture.window(at: point) else { return }
            close()
            pick(.window(id: hovered.id), timed)
            return
        }
        if let chosen {
            if doneButton?.contains(point) == true { return commit() }
            if let handle = PickerGeometry.handle(at: point, in: chosen) {
                edit = (handle, point, chosen)
                recentIndex = nil
                return
            }
            clearChosen()
        }
        note = nil
        dragStart = point
        dragEnd = point
        redraw()
    }

    func mouseDragged() {
        let point = NSEvent.mouseLocation
        if let edit, let screen = screen(for: edit.rect) {
            chosen = PickerGeometry.apply(edit.handle, to: edit.rect, dx: point.x - edit.start.x, dy: point.y - edit.start.y,
                                          within: screen.frame, minimum: Self.minimumArea)
            return redraw()
        }
        guard mode != .window, dragStart != nil else { return }
        dragEnd = point
        redraw()
    }

    func mouseUp() {
        if edit != nil { edit = nil; return redraw() }
        guard mode != .window, let start = dragStart else { return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(start) }) ?? NSScreen.main else { return }
        let rect = (selection ?? .zero).intersection(screen.frame).integral
        let isClick = rect.width < 4 || rect.height < 4
        if precise, !isClick {
            // Leave it on screen to adjust.
            dragStart = nil; dragEnd = nil
            chosen = rect
            return redraw()
        }
        if mode == .scroll {
            guard !isClick else { dragStart = nil; dragEnd = nil; return redraw() }
            return startScrolling(rect)
        }
        // A click, not a drag, takes the whole display.
        close()
        pick(.area(rect: isClick ? screen.frame : rect, displayID: screen.screenshotDisplayID), timed)
    }

    /// Shoots the chosen area, or starts scrolling it in scrolling capture.
    func commit() {
        guard let chosen, let screen = screen(for: chosen) else { return }
        let rect = chosen.intersection(screen.frame).integral
        if mode == .scroll { return startScrolling(rect) }
        close()
        pick(.area(rect: rect, displayID: screen.screenshotDisplayID), timed)
    }

    private func startScrolling(_ rect: CGRect) {
        guard let screen = screen(for: rect) else { return }
        guard rect.width >= Self.scrollingMinimumSize.width, rect.height >= Self.scrollingMinimumSize.height else {
            note = "That area is too small to scroll through."
            // Drop a too-small drag, so the help card (and this note) shows again.
            dragStart = nil; dragEnd = nil
            return redraw()
        }
        close()
        scroll(rect.intersection(screen.frame).integral, screen.screenshotDisplayID)
    }

    /// The dragged area, kept on the display the drag began on.
    var selection: CGRect? {
        guard let start = dragStart, let end = dragEnd else { return nil }
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(start) }) else { return rect }
        return rect.intersection(screen.frame)
    }

    /// The Done button under the chosen area, in global points.
    var doneButton: CGRect? {
        guard let chosen, let screen = screen(for: chosen) else { return nil }
        return PickerGeometry.doneButton(for: chosen, size: PickerGeometry.doneSize, in: screen.frame)
    }

    /// What the help card says now.
    var hint: PickerHint {
        PickerHint.make(mode: mode, chosen: chosen != nil, precise: precise,
                        timerSeconds: timed ? options().timerSeconds : nil, note: note)
    }

    /// The display holding most of `rect`.
    private func screen(for rect: CGRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            let one = a.frame.intersection(rect), two = b.frame.intersection(rect)
            return one.width * one.height < two.width * two.height
        }
    }

    private func redraw() { for panel in panels { panel.contentView?.needsDisplay = true } }
}

/// The geometry of a chosen area's handles and Done button. Pure, so the
/// self-test can check it without a screen.
enum PickerGeometry {
    enum Handle: CaseIterable { case move, top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight }

    /// How close to an edge, in points, still grabs it.
    static let grab: CGFloat = 8
    static let doneSize = CGSize(width: 78, height: 28)

    /// The handle at `point` for `rect` (AppKit points: y grows upward), or nil outside it.
    static func handle(at point: CGPoint, in rect: CGRect) -> Handle? {
        guard rect.insetBy(dx: -grab, dy: -grab).contains(point) else { return nil }
        let left = abs(point.x - rect.minX) <= grab, right = abs(point.x - rect.maxX) <= grab
        let top = abs(point.y - rect.maxY) <= grab, bottom = abs(point.y - rect.minY) <= grab
        switch (left, right, top, bottom) {
        case (true, _, true, _): return .topLeft
        case (_, true, true, _): return .topRight
        case (true, _, _, true): return .bottomLeft
        case (_, true, _, true): return .bottomRight
        case (true, _, _, _): return .left
        case (_, true, _, _): return .right
        case (_, _, true, _): return .top
        case (_, _, _, true): return .bottom
        default: return rect.contains(point) ? .move : nil
        }
    }

    /// `rect` after dragging `handle` by (dx, dy), kept inside `bounds` and
    /// at least `minimum` points each way.
    static func apply(_ handle: Handle, to rect: CGRect, dx: CGFloat, dy: CGFloat, within bounds: CGRect, minimum: CGFloat) -> CGRect {
        if handle == .move {
            let x = min(max(rect.minX + dx, bounds.minX), bounds.maxX - rect.width)
            let y = min(max(rect.minY + dy, bounds.minY), bounds.maxY - rect.height)
            return CGRect(x: x, y: y, width: rect.width, height: rect.height)
        }
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        if [.left, .topLeft, .bottomLeft].contains(handle) { minX = min(max(bounds.minX, minX + dx), maxX - minimum) }
        if [.right, .topRight, .bottomRight].contains(handle) { maxX = max(min(bounds.maxX, maxX + dx), minX + minimum) }
        if [.bottom, .bottomLeft, .bottomRight].contains(handle) { minY = min(max(bounds.minY, minY + dy), maxY - minimum) }
        if [.top, .topLeft, .topRight].contains(handle) { maxY = max(min(bounds.maxY, maxY + dy), minY + minimum) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Where Done sits: under the area's right end, or inside its bottom when
    /// there is no room below.
    static func doneButton(for rect: CGRect, size: CGSize, in bounds: CGRect) -> CGRect {
        let x = min(max(bounds.minX + 4, rect.maxX - size.width), bounds.maxX - size.width - 4)
        let below = rect.minY - 10 - size.height
        let y = below >= bounds.minY + 4 ? below : rect.minY + 10
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}

/// One display's layer of the picker.
private final class PickerPanel: NSPanel {
    init(screen: NSScreen, picker: ScreenshotPicker) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setFrame(screen.frame, display: false)
        contentView = PickerView(picker: picker)
    }

    override var canBecomeKey: Bool { true }
}

private final class PickerView: NSView {
    private weak var picker: ScreenshotPicker?

    init(picker: ScreenshotPicker) {
        self.picker = picker
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    private func updateCursor() { (picker?.cursor(at: NSEvent.mouseLocation) ?? .crosshair).set() }
    override func cursorUpdate(with event: NSEvent) { updateCursor() }
    override func mouseEntered(with event: NSEvent) { window?.makeKey(); updateCursor() }
    override func mouseMoved(with event: NSEvent) { updateCursor(); picker?.mouseMoved() }
    override func mouseDown(with event: NSEvent) { picker?.mouseDown(); updateCursor() }
    override func mouseDragged(with event: NSEvent) { picker?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { picker?.mouseUp(); updateCursor() }
    /// A right click closes the picker, as Escape does.
    override func rightMouseDown(with event: NSEvent) { picker?.dismiss() }
    override func keyDown(with event: NSEvent) { picker?.keyDown(event) }

    /// Global AppKit points to this view's.
    private func local(_ rect: CGRect) -> CGRect {
        guard let origin = window?.frame.origin else { return rect }
        return rect.offsetBy(dx: -origin.x, dy: -origin.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let picker else { return }
        let dim = NSColor.black.withAlphaComponent(0.28)
        switch picker.mode {
        case .area, .scroll:
            let scrolling = picker.mode == .scroll
            dim.setFill()
            bounds.fill()
            if let chosen = picker.chosen {
                drawArea(local(chosen), size: chosen.size, scrolling: scrolling, handles: true)
                if let index = picker.recentIndex {
                    let count = min(picker.options().recentAreas, picker.recentAreas().count)
                    drawLabel("Last area \(index + 1) of \(count)", above: local(chosen))
                }
                if let done = picker.doneButton { drawDone(local(done), title: scrolling ? "Start" : picker.timed ? "Timer" : "Done") }
                drawHint(picker.hint)
            } else if let selection = picker.selection, selection.width > 0, selection.height > 0 {
                drawArea(local(selection), size: selection.size, scrolling: scrolling, handles: false)
            } else {
                drawHint(picker.hint)
            }
        case .window:
            if let hovered = picker.hovered, bounds.intersects(local(hovered.frame)) {
                let rect = local(hovered.frame)
                NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
            }
            drawHint(picker.hint)
        }
    }

    /// An area cut out of the dim, with its border, its size and, for a
    /// chosen area, the eight handles that resize it.
    private func drawArea(_ rect: CGRect, size: CGSize, scrolling: Bool, handles: Bool) {
        guard bounds.intersects(rect) else { return }
        NSColor.clear.setFill()
        rect.fill(using: .copy)
        (scrolling ? ScrollingCapture.borderColor : NSColor.white).setStroke()
        let border = NSBezierPath(rect: rect.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1
        if scrolling { border.setLineDash([6, 4], count: 2, phase: 0) }
        border.stroke()
        drawLabel("\(Int(size.width)) × \(Int(size.height))", below: rect, alignLeft: handles)
        guard handles else { return }
        let points = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                      CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY),
                      CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)]
        for point in points {
            let knob = NSRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: knob).fill()
            NSColor.black.withAlphaComponent(0.45).setStroke()
            NSBezierPath(ovalIn: knob).stroke()
        }
    }

    private func drawDone(_ rect: CGRect, title: String) {
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
        let text = NSAttributedString(string: title + " ⏎", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white])
        text.draw(at: NSPoint(x: rect.midX - text.size().width / 2, y: rect.midY - text.size().height / 2))
    }

    private func drawLabel(_ text: String, below rect: CGRect, alignLeft: Bool = false) {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attributes)
        var origin = NSPoint(x: alignLeft ? rect.minX + 6 : rect.maxX - size.width - 10, y: rect.minY - size.height - 10)
        if origin.y < bounds.minY + 4 { origin.y = rect.minY + 6 }
        origin.x = max(bounds.minX + 4, origin.x)
        drawPill(text, at: origin, attributes: attributes, size: size)
    }

    private func drawLabel(_ text: String, above rect: CGRect) {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5, weight: .semibold), .foregroundColor: NSColor.systemYellow]
        let size = (text as NSString).size(withAttributes: attributes)
        var origin = NSPoint(x: max(bounds.minX + 4, rect.minX + 6), y: rect.maxY + 10)
        if origin.y + size.height > bounds.maxY - 4 { origin.y = rect.maxY - size.height - 8 }
        drawPill(text, at: origin, attributes: attributes, size: size)
    }

    private func drawPill(_ text: String, at origin: NSPoint, attributes: [NSAttributedString.Key: Any], size: CGSize) {
        let pill = NSRect(x: origin.x - 6, y: origin.y - 2, width: size.width + 12, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }

    /// The help card at the bottom of the display the pointer is on: what to
    /// do in large type, a line in yellow for P and T when they are on (or
    /// an orange note), then the keys as small key caps with what each does.
    private func drawHint(_ hint: PickerHint) {
        guard let window, window.frame.contains(NSEvent.mouseLocation) else { return }
        let title = NSAttributedString(string: hint.title, attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: hint.accent ? ScrollingCapture.borderColor : NSColor.white])
        let lines: [NSAttributedString] = [
            hint.detail.map { NSAttributedString(string: $0, attributes: [
                .font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor.white.withAlphaComponent(0.78)]) },
            hint.status.map { NSAttributedString(string: $0, attributes: [
                .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold), .foregroundColor: NSColor.systemYellow]) },
            hint.note.map { NSAttributedString(string: $0, attributes: [
                .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold), .foregroundColor: ScrollingCapture.borderColor]) },
        ].compactMap { $0 }
        let keyFont = NSFont.systemFont(ofSize: 11.5, weight: .bold)
        let actionAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor.white.withAlphaComponent(0.9)]
        let keys = hint.keys.map { item in
            (cap: NSAttributedString(string: item.key, attributes: [.font: keyFont, .foregroundColor: NSColor.systemYellow]),
             action: NSAttributedString(string: item.action, attributes: actionAttributes))
        }
        // Each key: a cap padded 6 points a side, 5 points of space, its action; 16 points between keys.
        let capHeight: CGFloat = 20
        let keyWidths = keys.map { $0.cap.size().width + 12 + 5 + $0.action.size().width }
        let keysWidth = keyWidths.reduce(0, +) + CGFloat(max(0, keys.count - 1)) * 16
        let contentWidth = ([title.size().width, keysWidth] + lines.map { $0.size().width }).max() ?? 0
        let contentHeight = title.size().height + lines.reduce(0) { $0 + $1.size().height + 5 } + 8 + capHeight
        let card = NSRect(x: bounds.midX - contentWidth / 2 - 22, y: bounds.minY + 48, width: contentWidth + 44, height: contentHeight + 26)
        NSColor.black.withAlphaComponent(0.74).setFill()
        NSBezierPath(roundedRect: card, xRadius: 14, yRadius: 14).fill()
        NSColor.white.withAlphaComponent(0.12).setStroke()
        NSBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14).stroke()

        // Top to bottom, each line centred.
        var y = card.maxY - 13 - title.size().height
        title.draw(at: NSPoint(x: bounds.midX - title.size().width / 2, y: y))
        for line in lines {
            y -= 5 + line.size().height
            line.draw(at: NSPoint(x: bounds.midX - line.size().width / 2, y: y))
        }
        y -= 8 + capHeight
        var x = bounds.midX - keysWidth / 2
        for (index, key) in keys.enumerated() {
            let capWidth = key.cap.size().width + 12
            let cap = NSRect(x: x, y: y, width: capWidth, height: capHeight)
            NSColor.white.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: cap, xRadius: 5, yRadius: 5).fill()
            NSColor.white.withAlphaComponent(0.28).setStroke()
            NSBezierPath(roundedRect: cap.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5).stroke()
            key.cap.draw(at: NSPoint(x: cap.minX + 6, y: cap.midY - key.cap.size().height / 2))
            key.action.draw(at: NSPoint(x: cap.maxX + 5, y: cap.midY - key.action.size().height / 2))
            x += keyWidths[index] + 16
        }
    }
}

/// What the picker's help card says. Kept apart from drawing so the
/// self-test, and the preview's copy, can read it.
struct PickerHint: Equatable {
    struct Key: Equatable {
        var key: String
        var action: String
    }

    var title: String
    var detail: String?
    var keys: [Key]
    /// The title in scrolling capture's orange.
    var accent = false
    /// What P and T are set to, in yellow, when either is on.
    var status: String?
    /// Something to say once, in orange, such as "No last area yet".
    var note: String?

    static func `for`(_ mode: ScreenshotPicker.Mode) -> PickerHint { make(mode: mode) }

    static func make(mode: ScreenshotPicker.Mode, chosen: Bool = false, precise: Bool = false, timerSeconds: Int? = nil, note: String? = nil) -> PickerHint {
        var hint: PickerHint
        if chosen {
            let scrolling = mode == .scroll
            hint = PickerHint(title: "Drag the area or its edges to adjust it",
                              detail: scrolling ? "Then press Return or click Start, and scroll." : "Then press Return or click Done.",
                              keys: [Key(key: "⏎", action: scrolling ? "start" : "shoot"), Key(key: "L", action: "last area")]
                                  + (scrolling ? [] : [Key(key: "S", action: "scroll it")])
                                  + [Key(key: "← ↑ ↓ →", action: "move"), Key(key: "Esc", action: "start over")],
                              accent: scrolling)
        } else {
            switch mode {
            case .area:
                hint = PickerHint(title: "Drag to pick an area, or click for the whole display",
                                  keys: [Key(key: "Space", action: "window"), Key(key: "S", action: "scrolling"), Key(key: "L", action: "last area"),
                                         Key(key: "P", action: "precise"), Key(key: "T", action: "timer"), Key(key: "Esc", action: "cancel")])
            case .window:
                hint = PickerHint(title: "Click a window to shoot it",
                                  keys: [Key(key: "Space", action: "area"), Key(key: "S", action: "scrolling"), Key(key: "L", action: "last area"),
                                         Key(key: "T", action: "timer"), Key(key: "Esc", action: "cancel")])
            case .scroll:
                hint = PickerHint(title: "Scrolling capture: drag over the part that scrolls",
                                  detail: "Then scroll it slowly, and press Return or click Done at the end.",
                                  keys: [Key(key: "S", action: "area"), Key(key: "Space", action: "window"), Key(key: "L", action: "last area"),
                                         Key(key: "P", action: "precise"), Key(key: "Esc", action: "cancel")],
                                  accent: true)
            }
        }
        var flags: [String] = []
        if precise { flags.append("Precise: adjust before shooting") }
        if let timerSeconds, mode != .scroll { flags.append("Timer: \(timerSeconds) s") }
        hint.status = flags.isEmpty ? nil : flags.joined(separator: "  ·  ")
        hint.note = note
        return hint
    }
}
