import AppKit

/// Says when the displays really changed: one added, removed, renamed, moved
/// or resized, or its usable area changed (the Dock, the menu bar).
///
/// macOS posts `didChangeScreenParametersNotification` for more than that. While
/// it fades a display's brightness range, as HDR content comes and goes, it
/// posts one for every step, about 60 a second, with nothing moved.
@MainActor
final class DisplayWatcher {
    struct Display: Equatable {
        var id: UInt32
        var name: String
        var frame: CGRect
        var visibleFrame: CGRect
        var scale: CGFloat
    }

    private let read: @MainActor () -> [Display]
    private let changed: @MainActor () -> Void
    private var last: [Display]
    private var observer: NSObjectProtocol?

    static var current: [Display] {
        NSScreen.screens.map { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return Display(id: number?.uint32Value ?? 0, name: screen.localizedName, frame: screen.frame,
                           visibleFrame: screen.visibleFrame, scale: screen.backingScaleFactor)
        }
    }

    /// Calls `changed` on the main thread until `stop`, or until this is released.
    init(read: @escaping @MainActor () -> [Display] = { DisplayWatcher.current }, changed: @escaping @MainActor () -> Void) {
        self.read = read
        self.changed = changed
        last = read()
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    private func check() {
        let now = read()
        guard now != last else { return }
        last = now
        changed()
    }
}
