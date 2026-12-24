import AppKit

/// A manual color adjustment; no location or schedule needed.
final class WarmScreenEngine: FeatureEngine {
    struct Table {
        var red: [CGGammaValue]
        var green: [CGGammaValue]
        var blue: [CGGammaValue]
        var warmed: Table { warmed(strength: 100) }
        func warmed(strength: Int) -> Table {
            let amount = Float(min(100, max(0, strength))) / 100
            return Table(red: red, green: green.map { $0 * (1 - 0.12 * amount) }, blue: blue.map { $0 * (1 - 0.32 * amount) })
        }
    }
    /// The table a display had before warming, and the mode it was read in.
    private struct Original {
        var mode: Int32
        var table: Table
    }
    /// How long wake and display changes must go quiet before the tables are written. A display that is
    /// waking or changing mode is still being brought up by the display coprocessor; writing its gamma
    /// table in that window coincided with WindowServer watchdog panics on an HDR 120 Hz display.
    static let settleDelay: TimeInterval = 2
    var strength = 100 { didSet { if strength != oldValue { apply() } } }
    /// Off leaves a display running in HDR at its original colors. The gamma table of an HDR
    /// mode is the display coprocessor's, and rewriting it is what this app did on every wake
    /// while the Mac was panicking on an HDR TV, so the user chooses.
    var includesHDR = false { didSet { if includesHDR != oldValue { apply() } } }
    private var originals: [CGDirectDisplayID: Original] = [:]
    private var pendingApply: DispatchWorkItem?
    private var wakeObserver: NSObjectProtocol?
    private var observers: [NSObjectProtocol] = []
    private(set) var isRunning = false
    private(set) var diagnostic: String?

    func start() {
        guard !isRunning else { return }
        isRunning = true
        apply()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in self?.scheduleApply() }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in self?.scheduleApply() })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { [weak self] _ in self?.stop() })
    }

    func stop() {
        guard isRunning else { return }
        pendingApply?.cancel()
        pendingApply = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        for (display, original) in originals { _ = write(original.table, to: display) }
        originals.removeAll()
        isRunning = false
        diagnostic = nil
    }

    /// Coalesces a burst of wake and screen-change notifications into one write once the displays settle.
    private func scheduleApply() {
        pendingApply?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingApply = nil
            self?.apply()
        }
        pendingApply = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
    }

    private func apply() {
        guard isRunning else { return }
        diagnostic = nil
        let screens = NSScreen.screens.compactMap { screen -> (NSScreen, CGDirectDisplayID)? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return (screen, number.uint32Value)
        }
        let present = Set(screens.map { $0.1 })
        originals = originals.filter { present.contains($0.key) }
        // A table read in another mode no longer fits; let ColorSync put every display back, then read afresh.
        let changed = originals.filter { $0.value.mode != Self.mode(of: $0.key) }.map { $0.key }
        if !changed.isEmpty {
            CGDisplayRestoreColorSyncSettings()
            changed.forEach { originals[$0] = nil }
        }
        for (screen, display) in screens {
            guard CGDisplayIsAsleep(display) == 0 else { continue }
            if !includesHDR, CGDisplayIsBuiltin(display) == 0, screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1 {
                // Give back a table written while the switch was on.
                if let original = originals.removeValue(forKey: display) { _ = write(original.table, to: display) }
                diagnostic = "Warm Screen is leaving an HDR display at its original colors. Turn on Warm HDR displays to warm it."
                continue
            }
            if originals[display] == nil {
                let capacity = CGDisplayGammaTableCapacity(display)
                guard capacity > 0 else { diagnostic = "A display does not support color adjustment."; continue }
                var red = [CGGammaValue](repeating: 0, count: Int(capacity))
                var green = red, blue = red
                var count: UInt32 = 0
                guard CGGetDisplayTransferByTable(display, capacity, &red, &green, &blue, &count) == .success, count > 0 else {
                    diagnostic = "Could not read a display's colors."; continue
                }
                let table = Table(red: Array(red.prefix(Int(count))), green: Array(green.prefix(Int(count))), blue: Array(blue.prefix(Int(count))))
                originals[display] = Original(mode: Self.mode(of: display), table: table)
            }
            if let original = originals[display], !write(original.table.warmed(strength: strength), to: display) {
                diagnostic = "A display could not apply Warm Screen."
            }
        }
    }

    private static func mode(of display: CGDirectDisplayID) -> Int32 {
        CGDisplayCopyDisplayMode(display)?.ioDisplayModeID ?? 0
    }

    private func write(_ table: Table, to display: CGDirectDisplayID) -> Bool {
        CGSetDisplayTransferByTable(display, UInt32(table.red.count), table.red, table.green, table.blue) == .success
    }
}
