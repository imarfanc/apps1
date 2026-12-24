import AppKit

/// When ArfanMenu3 shows in the Dock and ⌘Tab.
enum DockIconMode: String, Codable, CaseIterable, Identifiable {
    /// A menu bar app has no Dock icon, but a window without one cannot be
    /// reached from ⌘Tab or the Dock. So the icon follows the Web Windows:
    /// present while any is on screen, gone once the last one closes.
    case whileWindowOpen
    /// The menu bar stays the only way in, which is what some people want
    /// from a utility.
    case never
    /// A regular app that happens to live in the menu bar too.
    case always

    var id: String { rawValue }
    var title: String {
        switch self {
        case .whileWindowOpen: "While a window is open"
        case .never: "Never"
        case .always: "Always"
        }
    }

    func policy(anyWindowVisible: Bool) -> NSApplication.ActivationPolicy {
        switch self {
        case .whileWindowOpen: anyWindowVisible ? .regular : .accessory
        case .never: .accessory
        case .always: .regular
        }
    }
}

/// Keeps the activation policy in step with the `DockIconMode` and the windows.
@MainActor
final class DockPresence {
    var mode: DockIconMode = .whileWindowOpen { didSet { updateSoon() } }
    private var anyVisible: (() -> Bool)?

    func observe(_ anyVisible: @escaping () -> Bool) {
        self.anyVisible = anyVisible
    }

    /// Close and key notifications cover a window that is actually closed or
    /// raised; a Web Window that is hidden with `orderOut` instead reports
    /// through `refresh()`.
    func watch(_ window: NSWindow) {
        for name in [NSWindow.willCloseNotification, NSWindow.didBecomeKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateSoon() }
            }
        }
        updateSoon()
    }

    /// Re-count the windows and set the policy to match.
    func refresh() { updateSoon() }

    /// `willClose` arrives before the window is actually off screen, so let the
    /// run loop settle before counting.
    private func updateSoon() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let anyVisible = self.anyVisible else { return }
            let policy = self.mode.policy(anyWindowVisible: anyVisible())
            guard NSApp.activationPolicy() != policy else { return }
            NSApp.setActivationPolicy(policy)
        }
    }
}
