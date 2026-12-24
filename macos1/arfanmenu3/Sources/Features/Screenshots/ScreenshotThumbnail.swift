import AppKit

/// The shot just taken, as a card in a bottom corner of the display under the
/// pointer, as macOS shows its own: it slides in from the edge and leaves the
/// same way. A click opens it in the editor, a drag carries the file out, Copy
/// and Save (stacked in its bottom-right corner, shown with ✕ while the pointer
/// is on it) do just that, and ✕ closes it, keeping the shot,
/// throwing it away, or asking, as Settings says. It goes by itself after the
/// time Settings gives, unless the pointer is on it; a time of 0 keeps it until
/// it is closed; a small ring in the bottom-right corner counts those seconds
/// down while the pointer is away. Leaving by itself, ✕ keep and a drag all `settle` the shot,
/// which saves it if it is not saved yet (ScreenshotManager decides).
@MainActor
final class ScreenshotThumbnail {
    /// From the display's visible edges to the card's.
    static let margin: CGFloat = 20

    private var panel: NSPanel?
    private var view: ThumbnailView?
    private var timer: Timer?
    private var restingFrame = NSRect.zero
    private var hiddenFrame = NSRect.zero
    private var options = ScreenshotOptions()
    private(set) var file: URL?
    private(set) var shot: Screenshot?

    /// A click on the card: open the shot in the editor.
    var open: ((Screenshot, URL?) -> Void)?
    /// ✕ chose to throw the shot away: its file to the Trash, or, not saved
    /// yet, just forgotten.
    var discard: ((Screenshot, URL?) -> Void)?
    /// The card left on its own, ✕ kept the shot, or it was dragged out.
    var settle: (() -> Void)?
    /// Copy on the card.
    var copy: ((Screenshot, URL?) -> Void)?
    /// Save on the card.
    var save: (() -> Void)?
    /// The file a drag carries, saving the shot first if it isn't yet.
    var fileForDrag: (() -> URL?)?

    var isVisible: Bool { panel?.isVisible == true }

    /// The card's size for a shot of `pointSize`: the shot's shape, no larger
    /// than `limit` nor than the shot itself, and never too small to click.
    static func size(for pointSize: NSSize, limit: NSSize) -> NSSize {
        let fit = min(limit.width / pointSize.width, limit.height / pointSize.height, 1)
        return NSSize(width: max(60, (pointSize.width * fit).rounded()), height: max(44, (pointSize.height * fit).rounded()))
    }

    /// Where a card of `size` rests in `visible` on `side`, and where it slides
    /// in from: just past that side's edge.
    static func frames(size: NSSize, in visible: NSRect, side: ScreenshotOptions.CardSide) -> (resting: NSRect, hidden: NSRect) {
        let x = side == .left ? visible.minX + margin : visible.maxX - size.width - margin
        let resting = NSRect(x: x, y: visible.minY + margin, width: size.width, height: size.height)
        let travel = size.width + margin * 2
        return (resting, resting.offsetBy(dx: side == .left ? -travel : travel, dy: 0))
    }

    func show(_ shot: Screenshot, file: URL?, options: ScreenshotOptions) {
        self.shot = shot
        self.file = file
        self.options = options
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = Self.size(for: shot.pointSize, limit: options.cardSize.maximum)
        (restingFrame, hiddenFrame) = Self.frames(size: size, in: visible, side: options.cardSide)

        let panel = panel ?? build()
        view?.image = NSImage(cgImage: shot.image, size: shot.pointSize)
        view?.file = file
        view?.isSaved = file != nil
        // ✕ sits in the corner away from the screen's edge.
        view?.closeOnRight = options.cardSide == .left
        panel.setFrame(hiddenFrame, display: false)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.32
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.25, 0.4, 1)
            panel.animator().setFrame(restingFrame, display: true)
        }
        scheduleLeave()
    }

    /// Slides the card out and forgets the shot.
    func close(animated: Bool = true) {
        timer?.invalidate(); timer = nil
        view?.countDown(until: nil, total: 0)
        guard let panel, panel.isVisible else { return }
        guard animated else { panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(hiddenFrame, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak panel] in
            Task { @MainActor in panel?.orderOut(nil) }
        })
    }

    private func scheduleLeave() {
        timer?.invalidate(); timer = nil
        guard options.cardSeconds > 0 else { view?.countDown(until: nil, total: 0); return }
        view?.countDown(until: Date().addingTimeInterval(TimeInterval(options.cardSeconds)), total: TimeInterval(options.cardSeconds))
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(options.cardSeconds), repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.view?.isHovered == true { self.scheduleLeave() } else { self.leave() }
            }
        }
    }

    /// The shot was saved while the card shows (Save, or a drag).
    func didSave(_ file: URL) {
        self.file = file
        view?.file = file
        view?.isSaved = true
    }

    /// Closes the card and keeps the shot.
    private func leave() {
        close()
        settle?()
    }

    /// ✕: what Settings chose.
    private func closeClicked() {
        guard let shot else { close(); return }
        switch options.closeAction {
        case .keep: leave()
        case .trash: trash(shot, file)
        case .ask: view?.askHowToClose(saved: file != nil)
        }
    }

    private func trash(_ shot: Screenshot, _ file: URL?) {
        close()
        discard?(shot, file)
    }

    private func build() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = ThumbnailView()
        view.clicked = { [weak self] in
            guard let self, let shot = self.shot else { return }
            let file = self.file
            self.close(animated: false)
            self.open?(shot, file)
        }
        view.closeClicked = { [weak self] in self?.closeClicked() }
        view.keepChosen = { [weak self] in self?.leave() }
        view.trashChosen = { [weak self] in
            guard let self, let shot = self.shot else { self?.close(); return }
            self.trash(shot, self.file)
        }
        view.copyClicked = { [weak self] in
            guard let self, let shot = self.shot else { return }
            self.copy?(shot, self.file)
        }
        view.saveClicked = { [weak self] in
            guard let self else { return }
            self.save?()
            self.close()
        }
        view.fileForDrag = { [weak self] in self?.fileForDrag?() }
        view.draggedOut = { [weak self] in self?.leave() }
        view.hoverEnded = { [weak self] in self?.scheduleLeave() }
        panel.contentView = view
        self.panel = panel
        self.view = view
        return panel
    }
}

/// The card: the shot with rounded corners, ✕ while the pointer is on it,
/// Copy and Save along its bottom, a click to open, and a drag that carries
/// the file.
private final class ThumbnailView: NSView, NSDraggingSource {
    var image: NSImage? { didSet { imageLayer.contents = image } }
    var file: URL?
    /// Saved already: no Save button.
    var isSaved = false { didSet { updateHover() } }
    var copyClicked: (() -> Void)?
    var saveClicked: (() -> Void)?
    var fileForDrag: (() -> URL?)?
    /// ✕ in the top-right corner rather than the top-left.
    var closeOnRight = false { didSet { needsLayout = true } }
    var clicked: (() -> Void)?
    var closeClicked: (() -> Void)?
    var keepChosen: (() -> Void)?
    var trashChosen: (() -> Void)?
    var draggedOut: (() -> Void)?
    var hoverEnded: (() -> Void)?
    private(set) var isHovered = false
    private let imageLayer = CALayer()
    private let closeButton = NSButton()
    private let copyButton = CardButton(title: "Copy", prominent: true)
    private let saveButton = CardButton(title: "Save", prominent: false)
    private let countdown = CardCountdown()
    private var downPoint: NSPoint?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        imageLayer.contentsGravity = .resizeAspectFill
        layer?.addSublayer(imageLayer)
        closeButton.bezelStyle = .circular
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")
        closeButton.symbolConfiguration = .init(pointSize: 18, weight: .semibold).applying(.init(paletteColors: [.white, NSColor.black.withAlphaComponent(0.55)]))
        closeButton.target = self
        closeButton.action = #selector(closePressed)
        closeButton.isHidden = true
        closeButton.toolTip = "Close"
        addSubview(closeButton)
        copyButton.target = self
        copyButton.action = #selector(copyPressed)
        copyButton.toolTip = "Copy the shot"
        saveButton.target = self
        saveButton.action = #selector(savePressed)
        saveButton.toolTip = "Save the shot as a file"
        addSubview(copyButton)
        addSubview(saveButton)
        addSubview(countdown)
        updateHover()
    }

    /// ✕, Copy and Save show only while the pointer is on the card; the
    /// countdown only while it is away (the card waits while you're on it).
    private func updateHover() {
        closeButton.isHidden = !isHovered
        copyButton.isHidden = !isHovered
        saveButton.isHidden = !isHovered || isSaved
        countdown.isHidden = isHovered || !countdown.isCounting
        needsLayout = true
    }

    /// Shows the seconds left until `deadline` (nil hides it).
    func countDown(until deadline: Date?, total: TimeInterval) {
        countdown.start(until: deadline, total: total)
        updateHover()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        imageLayer.frame = bounds
        closeButton.frame = NSRect(x: closeOnRight ? bounds.maxX - 30 : 6, y: bounds.maxY - 30, width: 24, height: 24)
        // Copy above Save, in the bottom-right corner; the countdown in the same corner.
        let width: CGFloat = 58, height: CGFloat = 22, gap: CGFloat = 5, inset: CGFloat = 7
        var y = inset
        for button in [saveButton, copyButton] where !button.isHidden {
            button.frame = NSRect(x: bounds.maxX - inset - width, y: y, width: width, height: height)
            y += height + gap
        }
        countdown.frame = NSRect(x: bounds.maxX - inset - 24, y: inset, width: 24, height: 24)
    }

    @objc private func copyPressed() { copyClicked?() }
    @objc private func savePressed() { saveClicked?() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; updateHover() }
    override func mouseExited(with event: NSEvent) { isHovered = false; updateHover(); hoverEnded?() }

    @objc private func closePressed() { closeClicked?() }

    /// The menu ✕ shows when Settings says Ask each time. Escape or a click
    /// elsewhere leaves the card as it was.
    func askHowToClose(saved: Bool) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let keep = NSMenuItem(title: saved ? "Keep File" : "Save", action: #selector(keepPressed), keyEquivalent: "")
        keep.image = NSImage(systemSymbolName: saved ? "checkmark.circle" : "square.and.arrow.down", accessibilityDescription: nil)
        let trash = NSMenuItem(title: saved ? "Move to Trash" : "Don't Save", action: #selector(trashPressed), keyEquivalent: "")
        trash.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        for item in [keep, trash] { item.target = self; menu.addItem(item) }
        menu.popUp(positioning: nil, at: NSPoint(x: closeButton.frame.minX, y: closeButton.frame.minY), in: self)
    }

    @objc private func keepPressed() { keepChosen?() }
    @objc private func trashPressed() { trashChosen?() }

    override func mouseDown(with event: NSEvent) { downPoint = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downPoint else { return }
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        downPoint = nil
        // A shot not saved yet is saved now, so there is a file to carry.
        guard let file = file ?? fileForDrag?() else { return }
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard downPoint != nil else { return }
        downPoint = nil
        clicked?()
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // Dropped somewhere: the card has done its job, and the file stays.
        if operation != [] { draggedOut?() }
    }
}

/// A small pill button on the card, readable over any shot: white text on a
/// dark glass pill, or on the accent colour for the main one.
private final class CardButton: NSButton {
    private let prominent: Bool

    init(title: String, prominent: Bool) {
        self.prominent = prominent
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.backgroundColor = (prominent ? NSColor.controlAccentColor : NSColor.black.withAlphaComponent(0.62)).cgColor
        layer?.borderWidth = prominent ? 0 : 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white,
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func updateLayer() {
        super.updateLayer()
        layer?.backgroundColor = (prominent ? NSColor.controlAccentColor : NSColor.black.withAlphaComponent(0.62)).cgColor
    }
}

/// The card's countdown: the seconds left, in a dark circle with a white ring
/// that empties as they run out.
private final class CardCountdown: NSView {
    private var deadline: Date?
    private var total: TimeInterval = 1
    private var ticker: Timer?
    var isCounting: Bool { deadline != nil }

    func start(until deadline: Date?, total: TimeInterval) {
        self.deadline = deadline
        self.total = max(total, 0.1)
        ticker?.invalidate(); ticker = nil
        if deadline != nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.needsDisplay = true }
            }
        }
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let deadline else { return }
        let left = max(0, deadline.timeIntervalSinceNow)
        let circle = bounds.insetBy(dx: 1, dy: 1)
        NSColor.black.withAlphaComponent(0.62).setFill()
        NSBezierPath(ovalIn: circle).fill()
        // The ring: full at the start, empty at the end, running clockwise from the top.
        let ring = NSBezierPath()
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        ring.appendArc(withCenter: center, radius: circle.width / 2 - 2, startAngle: 90, endAngle: 90 - 360 * CGFloat(left / total), clockwise: true)
        ring.lineWidth = 2
        ring.lineCapStyle = .round
        NSColor.white.setStroke()
        ring.stroke()
        let text = NSAttributedString(string: String(Int(left.rounded(.up))), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: NSColor.white,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }

    override func removeFromSuperview() {
        ticker?.invalidate(); ticker = nil
        super.removeFromSuperview()
    }
}
