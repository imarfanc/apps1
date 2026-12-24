import AppKit

/// The picker's timer (T): a large number counting down where the shot will
/// be taken, then the shot. Escape, or the screenshot hotkey again, cancels.
/// The panel is gone before the shot, so it is never in it.
@MainActor
final class ScreenshotCountdown {
    private var panel: CountdownPanel?
    private var label: NSTextField?
    private var timer: Timer?
    private var remaining = 0
    private var done: (() -> Void)?

    var isRunning: Bool { panel != nil }

    /// Counts `seconds` down over the middle of `rect` (global points) on
    /// `screen`, then calls `done`.
    func start(seconds: Int, around rect: CGRect?, on screen: NSScreen, done: @escaping () -> Void) {
        cancel()
        remaining = max(1, seconds)
        self.done = done
        let size = NSSize(width: 150, height: 150)
        let center = rect.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        let visible = screen.visibleFrame
        let origin = CGPoint(x: min(max(visible.minX + 8, center.x - size.width / 2), visible.maxX - size.width - 8),
                             y: min(max(visible.minY + 8, center.y - size.height / 2), visible.maxY - size.height - 8))
        let panel = CountdownPanel(contentRect: NSRect(origin: origin, size: size))
        panel.escape = { [weak self] in self?.cancel() }

        let ground = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        ground.material = .hudWindow
        ground.blendingMode = .behindWindow
        ground.state = .active
        ground.appearance = NSAppearance(named: .vibrantDark)
        ground.wantsLayer = true
        ground.layer?.cornerRadius = 28
        ground.layer?.masksToBounds = true
        let number = NSTextField(labelWithString: "\(remaining)")
        number.font = .monospacedDigitSystemFont(ofSize: 72, weight: .bold)
        number.textColor = .white
        number.alignment = .center
        number.frame = NSRect(x: 0, y: 40, width: size.width, height: 90)
        let note = NSTextField(labelWithString: "Esc cancels")
        note.font = .systemFont(ofSize: 12, weight: .medium)
        note.textColor = NSColor.white.withAlphaComponent(0.7)
        note.alignment = .center
        note.frame = NSRect(x: 0, y: 18, width: size.width, height: 18)
        ground.addSubview(number)
        ground.addSubview(note)
        panel.contentView = ground
        panel.orderFrontRegardless()
        panel.makeKey()
        self.panel = panel
        label = number
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        remaining -= 1
        guard remaining <= 0 else {
            label?.stringValue = "\(remaining)"
            return
        }
        let done = done
        close()
        done?()
    }

    /// Stops without a shot.
    func cancel() { close() }

    private func close() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        label = nil
        done = nil
    }
}

/// Takes Escape without activating ArfanMenu3, like the picker.
private final class CountdownPanel: NSPanel {
    var escape: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { escape?() } else { super.keyDown(with: event) }
    }
}
