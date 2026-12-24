import AppKit

/// Click-through black panels reduce apparent brightness without changing display settings.
final class DimScreenEngine: FeatureEngine {
    var diagnostic: String? { nil }
    private var panels: [NSPanel] = []
    private var observers: [NSObjectProtocol] = []
    private var wakeObserver: NSObjectProtocol?
    private var displayWatcher: DisplayWatcher?
    private var strength = 30
    private(set) var isRunning = false

    func configure(strength: Int) {
        self.strength = min(90, max(0, strength))
        panels.forEach { $0.alphaValue = CGFloat(self.strength) / 100 }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        rebuild()
        displayWatcher = MainActor.assumeIsolated { DisplayWatcher { [weak self] in self?.rebuild() } }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { [weak self] _ in self?.stop() })
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in self?.rebuild() }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        displayWatcher = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    private func rebuild() {
        guard isRunning else { return }
        panels.forEach { $0.orderOut(nil) }
        panels = NSScreen.screens.map { screen in
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.backgroundColor = .black
            panel.isOpaque = false
            panel.alphaValue = CGFloat(strength) / 100
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.isReleasedWhenClosed = false
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            return panel
        }
    }
}
