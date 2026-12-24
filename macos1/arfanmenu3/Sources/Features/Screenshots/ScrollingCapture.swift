import AppKit
import ScreenCaptureKit

/// Scrolling capture: after the picker's S mode picks an area, this shoots
/// that area again and again while you scroll the content under it, and
/// `ScrollingStitcher` joins the pieces into one tall picture. Done (Return,
/// the bar's button, or the screenshot hotkey again) hands the picture to the
/// usual path: saved, copied and shown in the corner card.
///
/// The orange frame and the dim around it ignore the mouse, so scrolling
/// reaches the app underneath. The bar under the area takes the keyboard
/// without taking the focus from that app, like the picker. Every panel here
/// is ArfanMenu3's own, so none of them is ever in a piece.
@MainActor
final class ScrollingCapture {
    // ─── Settings ──────────────────────────────────────────────────────────────
    //
    // How often the area is shot while it is open, in seconds. Smaller keeps up
    // with faster scrolling but works harder.
    static let interval: TimeInterval = 0.08
    // The tallest a scrolling shot may get, in pixels: about 8,000 points on a
    // Retina display. Past it, the bar says so and Done keeps what is there.
    static let maximumHeight = 16_384
    // Points at the area's right edge left out when lining pieces up, where an
    // overlay scroll bar fades in and out as you scroll.
    static let ignoredRightEdge: CGFloat = 16
    // The frame's colour, also used by the picker's S mode.
    static let borderColor = NSColor.systemOrange
    // The width of the live preview beside the area, in points.
    static let stripWidth: CGFloat = 110

    let rect: CGRect
    let displayID: CGDirectDisplayID
    private let finish: (Screenshot?) -> Void
    private let fail: (String) -> Void

    private var frames: [NSPanel] = []
    private var bar: BarPanel?
    private var strip: NSPanel?
    private var stripImage: NSImageView?
    /// The strip hangs from the area's top edge and grows down to this height.
    private var stripTop: CGFloat = 0
    private var stripMaximumHeight: CGFloat = 0
    private var message: NSTextField?
    private var counter: NSTextField?
    private var timer: Timer?
    private var shot: (filter: SCContentFilter, configuration: SCStreamConfiguration, scale: CGFloat)?
    /// The pieces are joined here, off the main thread, one at a time.
    private let work = DispatchQueue(label: "io.github.imarfanc.arfanmenu3.scrolling-capture", qos: .userInitiated)
    private let box = StitcherBox()
    /// A shot is on its way or being joined: the timer skips a turn rather than queue one.
    private var shooting = false
    private(set) var ended = false

    /// `finish` gets the picture, or nil when cancelled; `fail` says why there is none.
    init(rect: CGRect, displayID: CGDirectDisplayID, finish: @escaping (Screenshot?) -> Void, fail: @escaping (String) -> Void) {
        self.rect = rect
        self.displayID = displayID
        self.finish = finish
        self.fail = fail
    }

    private var screen: NSScreen? { NSScreen.screens.first { $0.screenshotDisplayID == displayID } }

    func start() {
        guard let screen else { return end(problem: "That display is no longer connected.") }
        frames = NSScreen.screens.map { FramePanel(screen: $0, area: rect) }
        for frame in frames { frame.orderFrontRegardless() }
        showStrip(on: screen)
        showBar(on: screen)
        // Let the picker leave the screen, then list the windows to leave out:
        // only these panels, so ArfanMenu3's own windows can be shot too.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.prepare() }
    }

    private func prepare() {
        let panels = Set((frames + [bar, strip].compactMap { $0 }).map { CGWindowID($0.windowNumber) })
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, !self.ended else { return }
                    guard let content,
                          let shot = ScreenshotCapture.areaShot(rect: self.rect, displayID: self.displayID, in: content, leavingOut: panels) else {
                        return self.end(problem: error?.localizedDescription ?? "macOS did not list the screen's contents. Check Screen Recording permission.")
                    }
                    self.shot = shot
                    self.take()
                    self.timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated { self?.take() }
                    }
                }
            }
        }
    }

    /// Shoots the area once, unless the last shot is still on its way or being joined.
    private func take() {
        guard !shooting, !ended, let shot else { return }
        shooting = true
        SCScreenshotManager.captureImage(contentFilter: shot.filter, configuration: shot.configuration) { [weak self] image, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.received(image) }
            }
        }
    }

    /// Joins a piece on the work queue and reports back here.
    private func received(_ image: CGImage?) {
        guard !ended, let image, let shot else { shooting = false; return }
        let ignored = Int((Self.ignoredRightEdge * shot.scale).rounded())
        let stripRows = Int(stripMaximumHeight / Self.stripWidth * CGFloat(image.width))
        let box = box, maximumHeight = Self.maximumHeight
        work.async { [weak self] in
            var step: ScrollingStitcher.Step?
            if box.stitcher == nil {
                box.stitcher = ScrollingStitcher(first: image, maximumHeight: maximumHeight, ignoredRightColumns: ignored)
            } else {
                step = box.stitcher?.add(image) // In place: copying a tall picture each time would be slow.
            }
            guard let stitcher = box.stitcher else {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.shooting = false } }
                return
            }
            var grew = step == nil
            if case .added? = step { grew = true }
            let progress = Progress(height: stitcher.height, width: stitcher.width, pieces: stitcher.pieces, step: step,
                                    tail: grew ? stitcher.tail(rows: stripRows) : nil)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.shooting = false
                    self?.show(progress)
                }
            }
        }
    }

    // MARK: Ending

    /// Keeps the picture: Return, the Done button, or the hotkey again.
    func done() {
        guard !ended else { return }
        let box = box
        guard let picture = work.sync(execute: { box.stitcher?.image() }), let scale = shot?.scale else {
            return end(problem: "Nothing was captured yet. Wait a moment after picking the area, then scroll.")
        }
        close()
        finish(Screenshot(image: picture, scale: scale))
    }

    /// Throws it away: Escape or Cancel.
    func cancel() {
        guard !ended else { return }
        close()
        finish(nil)
    }

    private func end(problem: String) {
        close()
        fail(problem)
    }

    private func close() {
        ended = true
        timer?.invalidate()
        timer = nil
        for frame in frames { frame.orderOut(nil) }
        frames.removeAll()
        bar?.orderOut(nil)
        strip?.orderOut(nil)
        bar = nil
        strip = nil
    }

    // MARK: The bar and the strip

    /// What joining one piece left, for the bar and the strip.
    private struct Progress {
        var height: Int
        var width: Int
        var pieces: Int
        /// nil for the first piece.
        var step: ScrollingStitcher.Step?
        /// The newest rows, when the picture grew.
        var tail: CGImage?
    }

    private func show(_ progress: Progress) {
        guard !ended, let scale = shot?.scale else { return }
        let points = Int((CGFloat(progress.height) / scale).rounded())
        counter?.stringValue = "\(points.formatted()) pt · \(progress.pieces) piece\(progress.pieces == 1 ? "" : "s")"
        var note: String?
        switch progress.step {
        case .lost?: note = "Scroll back a little: that went too far, or up."
        case .full?:
            timer?.invalidate()
            note = "That's as tall as a shot can be. Click Done to keep it."
        case .unchanged?, .wrongSize?:
            return // Leave whatever the bar says.
        case .added?, nil: break
        }
        message?.stringValue = note ?? "Scroll slowly. Click Done or press Return at the end."
        message?.textColor = note == nil ? .white : Self.borderColor
        // The strip shows the picture from the top, growing down beside the
        // area, then the newest rows once it reaches its longest.
        if let tail = progress.tail, let strip, let stripImage {
            let height = min(stripMaximumHeight, (CGFloat(progress.height) * Self.stripWidth / CGFloat(progress.width)).rounded())
            strip.setFrame(NSRect(x: strip.frame.minX, y: stripTop - height, width: Self.stripWidth, height: height), display: true)
            stripImage.image = NSImage(cgImage: tail, size: NSSize(width: Self.stripWidth, height: Self.stripWidth * CGFloat(tail.height) / CGFloat(tail.width)))
        }
    }

    private func showStrip(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let x: CGFloat
        if rect.maxX + 12 + Self.stripWidth <= visible.maxX { x = rect.maxX + 12 }
        else if rect.minX - 12 - Self.stripWidth >= visible.minX { x = rect.minX - 12 - Self.stripWidth }
        else { return } // No room beside the area: no preview, rather than one over the content.
        stripTop = min(rect.maxY, visible.maxY)
        stripMaximumHeight = max(40, stripTop - visible.minY - 4)
        // Until the first piece arrives: the area's own shape at the strip's width.
        let height = min(stripMaximumHeight, (rect.height * Self.stripWidth / rect.width).rounded())
        let frame = NSRect(x: x, y: stripTop - height, width: Self.stripWidth, height: height)
        let panel = OverlayPanel(frame: frame, ignoresMouse: true)
        let view = NSImageView(frame: NSRect(origin: .zero, size: frame.size))
        view.imageScaling = .scaleProportionallyUpOrDown
        view.imageAlignment = .alignTop
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        view.layer?.cornerRadius = 6
        view.layer?.masksToBounds = true
        view.layer?.borderColor = Self.borderColor.cgColor
        view.layer?.borderWidth = 2
        view.autoresizingMask = [.width, .height]
        panel.contentView = view
        panel.orderFrontRegardless()
        strip = panel
        stripImage = view
    }

    /// Where the bar goes: under the area, else above it, else inside its bottom edge.
    static func barFrame(for area: CGRect, size: CGSize, in visible: CGRect) -> CGRect {
        let x = min(max(visible.minX + 4, area.midX - size.width / 2), visible.maxX - size.width - 4)
        let y: CGFloat
        if area.minY - 10 - size.height >= visible.minY + 4 { y = area.minY - 10 - size.height }
        else if area.maxY + 10 + size.height <= visible.maxY - 4 { y = area.maxY + 10 }
        else { y = max(visible.minY + 4, area.minY + 12) }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func showBar(on screen: NSScreen) {
        let message = NSTextField(labelWithString: "Getting ready…")
        message.textColor = .white
        message.font = .systemFont(ofSize: 12, weight: .medium)
        message.lineBreakMode = .byTruncatingTail
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let counter = NSTextField(labelWithString: "")
        counter.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        counter.textColor = Self.borderColor
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelPressed))
        cancel.keyEquivalent = "\u{1b}"
        cancel.controlSize = .small
        let done = NSButton(title: "Done", target: self, action: #selector(donePressed))
        done.keyEquivalent = "\r"
        done.controlSize = .small
        let row = NSStackView(views: [message, counter, cancel, done])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 10)
        row.translatesAutoresizingMaskIntoConstraints = false

        let size = CGSize(width: min(520, max(400, rect.width)), height: 40)
        let panel = BarPanel(frame: Self.barFrame(for: rect, size: size, in: screen.visibleFrame))
        panel.escape = { [weak self] in self?.cancel() }
        let ground = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        ground.material = .hudWindow
        ground.blendingMode = .behindWindow
        ground.state = .active
        ground.appearance = NSAppearance(named: .vibrantDark)
        ground.wantsLayer = true
        ground.layer?.cornerRadius = 10
        ground.layer?.masksToBounds = true
        ground.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: ground.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: ground.trailingAnchor),
            row.centerYAnchor.constraint(equalTo: ground.centerYAnchor),
        ])
        panel.contentView = ground
        panel.orderFrontRegardless()
        panel.makeKey()
        bar = panel
        self.message = message
        self.counter = counter
    }

    @objc private func donePressed() { done() }
    @objc private func cancelPressed() { cancel() }
}

/// The stitcher, owned by the work queue and touched only there, which is
/// what makes handing it to that queue safe.
private final class StitcherBox: @unchecked Sendable {
    var stitcher: ScrollingStitcher?
}

// MARK: - Panels

/// A borderless panel above everything that never takes the focus.
private class OverlayPanel: NSPanel {
    init(frame: NSRect, ignoresMouse: Bool) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = ignoresMouse
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}

/// The bar: takes the keyboard (Return, Escape) without activating ArfanMenu3.
private final class BarPanel: OverlayPanel {
    var escape: (() -> Void)?
    init(frame: NSRect) {
        super.init(frame: frame, ignoresMouse: false)
        hasShadow = true
        becomesKeyOnlyIfNeeded = false
    }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { escape?() }
}

/// One display's dim, with a clear hole and an orange dashed frame around the
/// area. It ignores the mouse, so scrolling goes to the app underneath.
private final class FramePanel: OverlayPanel {
    init(screen: NSScreen, area: CGRect) {
        super.init(frame: screen.frame, ignoresMouse: true)
        let view = FrameView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.area = area.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        contentView = view
    }
}

private final class FrameView: NSView {
    var area: CGRect = .zero

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.28).setFill()
        bounds.fill()
        guard bounds.intersects(area) else { return }
        NSColor.clear.setFill()
        area.fill(using: .copy)
        ScrollingCapture.borderColor.setStroke()
        let border = NSBezierPath(rect: area.insetBy(dx: -1.5, dy: -1.5))
        border.lineWidth = 2
        border.setLineDash([6, 4], count: 2, phase: 0)
        border.stroke()
    }
}
