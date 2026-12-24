import AppKit
import ScreenCaptureKit

/// One window tile in the center switcher, from App Switcher's own window list
/// (`AppSwitcherEngine.windows`). `token` brings that exact window forward.
struct CenterWindow: Equatable {
    var token: String
    var title: String
    var focused = false
    var minimized = false
    var fullScreen = false
    var windowID: CGWindowID?

    init(token: String, title: String, focused: Bool = false, minimized: Bool = false, fullScreen: Bool = false, windowID: CGWindowID? = nil) {
        self.token = token; self.title = title; self.focused = focused
        self.minimized = minimized; self.fullScreen = fullScreen; self.windowID = windowID
    }

    init?(_ entry: [String: String]) {
        guard let token = entry["id"], let title = entry["title"] else { return nil }
        self.init(token: token, title: title, focused: entry["focused"] == "true", minimized: entry["minimized"] == "true",
                  fullScreen: entry["fullScreen"] == "true", windowID: entry["windowID"].flatMap { CGWindowID($0) })
    }
}

enum AppSwitcherCenterWindows {
    /// ` from a closed panel starts on the window after the focused one, in
    /// Window order › Sort windows, as window cycling does; wrapping.
    static func initialWindow(_ windows: [CenterWindow], backwards: Bool) -> Int? {
        WindowOrderManager.cycleIndex(count: windows.count, focusedIndex: windows.firstIndex(where: \.focused), backwards: backwards)
    }

    /// The highlight along the window row; from none, the first (or last going back).
    static func step(_ index: Int?, by amount: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let index else { return amount >= 0 ? 0 : count - 1 }
        return AppSwitcherCenterOrder.step(index, by: amount, count: count)
    }

    /// One step through every app's windows: the apps in row order, each app's
    /// windows in order, from one app's last window into the next app with
    /// any, wrapping at the ends. With no window highlighted it starts on the
    /// app's first window (last going back). `count` gives an app's window
    /// count, reading it if need be. Nil when no app has a window.
    static func walk(from current: (app: Int, window: Int?), by amount: Int, appCount: Int,
                     count: (Int) -> Int) -> (app: Int, window: Int)? {
        guard appCount > 0, (0..<appCount).contains(current.app) else { return nil }
        let forward = amount >= 0
        if let window = current.window {
            let next = window + (forward ? 1 : -1)
            if next >= 0, next < count(current.app) { return (current.app, next) }
        } else {
            let here = count(current.app)
            if here > 0 { return (current.app, forward ? 0 : here - 1) }
        }
        for offset in 1...appCount {
            let app = ((current.app + (forward ? offset : -offset)) % appCount + appCount) % appCount
            let windows = count(app)
            if windows > 0 { return (app, forward ? 0 : windows - 1) }
        }
        return nil
    }

    /// Every app's windows are read one app at a time, the highlighted app
    /// first, then onward along the row, wrapping.
    static func loadOrder(count: Int, selected: Int) -> [Int] {
        guard count > 0, (0..<count).contains(selected) else { return [] }
        return (0..<count).map { (selected + $0) % count }
    }

    /// Small pictures of these windows, each handed to `done` on the main thread
    /// as it arrives. Only when Screen Recording is already allowed: this never
    /// asks for it. A window that cannot be shot (minimized, closed) is skipped.
    static func thumbnails(_ ids: [CGWindowID], maxSize: CGSize, done: @escaping (CGWindowID, CGImage) -> Void) {
        guard !ids.isEmpty, ScreenshotCapture.hasPermission else { return }
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) { content, _ in
            guard let content else { return }
            for id in ids {
                guard let window = content.windows.first(where: { $0.windowID == id }), window.frame.width > 0, window.frame.height > 0 else { continue }
                let scale = min(maxSize.width / window.frame.width, maxSize.height / window.frame.height, 1) * 2
                let configuration = SCStreamConfiguration()
                configuration.showsCursor = false
                configuration.width = max(1, Int(window.frame.width * scale))
                configuration.height = max(1, Int(window.frame.height * scale))
                SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: configuration) { image, _ in
                    guard let image else { return }
                    DispatchQueue.main.async { done(id, image) }
                }
            }
        }
    }
}
