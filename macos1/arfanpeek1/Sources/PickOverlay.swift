import AppKit

/// Sits over the page while picking. It takes the mouse and keyboard, so a pick never clicks the page,
/// and draws the highlight natively, so nothing is added to the DOM or the screenshot.
final class PickOverlay: NSView {
    enum Key { case up, down, choose, cancel }
    var active = false { didSet { rect = nil; pinned = false; window?.invalidateCursorRects(for:self); if !active { needsDisplay = true } } }
    var onMove: ((NSPoint) -> Void)?
    var onClick: ((NSPoint) -> Void)?
    var onKey: ((Key) -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    /// Keeps a highlight while a preview is open, without taking the mouse.
    func pin(_ rect: NSRect?, _ label: String) { pinned = rect != nil; highlight(rect, label) }
    private var pinned = false
    private var rect: NSRect?
    private var label = ""
    private var notice: String?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { active }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { active ? super.hitTest(point) : nil }
    override func resetCursorRects() { if active { addCursorRect(bounds, cursor:.crosshair) } }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:.zero, options:[.mouseMoved,.mouseEnteredAndExited,.activeAlways,.inVisibleRect], owner:self))
        super.updateTrackingAreas()
    }
    private func point(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from:nil) }
    /// The pointer now, or nil when it is outside the page.
    var pointer: NSPoint? {
        #if LIVE_TESTS
        return nil // Tests move a pointer of their own.
        #else
        guard let window else { return nil }
        let point = convert(window.mouseLocationOutsideOfEventStream, from:nil)
        return bounds.contains(point) ? point : nil
        #endif
    }
    override func mouseMoved(with event: NSEvent) { if active { onMove?(point(event)) } }
    override func mouseDragged(with event: NSEvent) { if active { onMove?(point(event)) } }
    override func mouseExited(with event: NSEvent) {}
    override func mouseEntered(with event: NSEvent) {}
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) { onKey?(.cancel) }
    override func mouseUp(with event: NSEvent) { if active { onClick?(point(event)) } }
    override func scrollWheel(with event: NSEvent) { onScroll?(event) }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126: onKey?(.up)
        case 125: onKey?(.down)
        case 36, 76: onKey?(.choose)
        case 53: onKey?(.cancel)
        default: break
        }
    }

    func highlight(_ rect: NSRect?, _ label: String) {
        guard rect != self.rect || label != self.label else { return }
        self.rect = rect; self.label = label; needsDisplay = true
    }
    /// A short message over the page, such as Copied.
    func flash(_ text: String) {
        notice = text; needsDisplay = true
        Task {
            try? await Task.sleep(for:.seconds(1.4))
            if notice == text { notice = nil; needsDisplay = true }
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        if active || pinned, let rect {
            let blue = NSColor(srgbRed:0.09, green:0.47, blue:0.98, alpha:1)
            blue.withAlphaComponent(0.15).setFill(); rect.fill(using:.sourceOver)
            blue.setStroke()
            let line = NSBezierPath(rect:rect.insetBy(dx:min(1,rect.width/2), dy:min(1,rect.height/2))); line.lineWidth = 2; line.stroke()
            let y = rect.minY >= 24 ? rect.minY - 22 : min(rect.maxY + 4, bounds.maxY - 22)
            tag(label, at:NSPoint(x:rect.minX, y:y), color:blue)
        }
        if let notice { tag(notice, at:NSPoint(x:bounds.midX, y:12), color:.black.withAlphaComponent(0.8), centered:true) }
    }
    private func tag(_ text: String, at point: NSPoint, color: NSColor, centered: Bool = false) {
        let string = NSAttributedString(string:text, attributes:[.font:NSFont.monospacedSystemFont(ofSize:11, weight:.medium), .foregroundColor:NSColor.white])
        let size = string.size()
        let frame = NSRect(x:max(2, min(point.x - (centered ? size.width/2 + 6 : 0), bounds.maxX - size.width - 14)), y:point.y, width:size.width + 12, height:18)
        color.setFill(); NSBezierPath(roundedRect:frame, xRadius:4, yRadius:4).fill()
        string.draw(at:NSPoint(x:frame.minX + 6, y:frame.minY + 2))
    }
}
