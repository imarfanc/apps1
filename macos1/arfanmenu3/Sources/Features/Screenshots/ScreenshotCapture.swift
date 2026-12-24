import AppKit
import ScreenCaptureKit

/// Takes a shot of a `ScreenshotTarget` with ScreenCaptureKit, at the
/// display's own pixels, with the pointer and ArfanMenu3's own windows left out.
enum ScreenshotCapture {
    /// Whether macOS lets ArfanMenu3 record the screen. macOS answers for the
    /// life of the process, so turning it on takes a restart.
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks once, which lists ArfanMenu3 under Screen Recording.
    @discardableResult
    static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Shoots `target`; `done` runs on the main thread.
    static func take(_ target: ScreenshotTarget, done: @escaping (Result<Screenshot, Error>) -> Void) {
        let finish: (Result<Screenshot, Error>) -> Void = { result in DispatchQueue.main.async { done(result) } }
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
            guard let content else {
                return finish(.failure(error ?? ScreenshotError.message("macOS did not list the screen's contents. Check Screen Recording permission.")))
            }
            let configuration = SCStreamConfiguration()
            configuration.showsCursor = false
            if #available(macOS 14.0, *) { configuration.captureResolution = .best }
            let filter: SCContentFilter
            let scale: CGFloat
            switch target {
            case .area(let rect, let displayID):
                // The picker is gone by now, so nothing of ArfanMenu3's needs leaving out:
                // its own windows can be shot like any other.
                guard let area = areaShot(rect: rect, displayID: displayID, in: content, leavingOut: []) else {
                    return finish(.failure(ScreenshotError.message("That display is no longer connected.")))
                }
                filter = area.filter
                scale = area.scale
                configuration.sourceRect = area.configuration.sourceRect
                configuration.width = area.configuration.width
                configuration.height = area.configuration.height
            case .window(let id):
                guard let window = content.windows.first(where: { $0.windowID == id }) else {
                    return finish(.failure(ScreenshotError.message("That window closed before it could be shot.")))
                }
                // CG's global frame has its origin at the main display's top left.
                let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
                let center = NSPoint(x: window.frame.midX, y: mainHeight - window.frame.midY)
                scale = NSScreen.screens.first { $0.frame.contains(center) }?.backingScaleFactor ?? 2
                filter = SCContentFilter(desktopIndependentWindow: window)
                configuration.width = max(1, Int((window.frame.width * scale).rounded()))
                configuration.height = max(1, Int((window.frame.height * scale).rounded()))
            }
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, error in
                if let image { finish(.success(Screenshot(image: image, scale: scale))) }
                else { finish(.failure(error ?? ScreenshotError.message("The screenshot failed."))) }
            }
        }
    }

    /// What shoots `rect` (global AppKit points) of the display `displayID`
    /// at the display's own pixels, leaving out the windows numbered in
    /// `leavingOut` (scrolling capture's own frame, bar and strip). Scrolling
    /// capture shoots the same area over and over with it.
    static func areaShot(rect: CGRect, displayID: CGDirectDisplayID, in content: SCShareableContent, leavingOut: Set<CGWindowID>)
        -> (filter: SCContentFilter, configuration: SCStreamConfiguration, scale: CGFloat)? {
        guard let display = content.displays.first(where: { $0.displayID == displayID }),
              let screen = NSScreen.screens.first(where: { $0.screenshotDisplayID == displayID }) else { return nil }
        let own = content.windows.filter { leavingOut.contains($0.windowID) }
        let scale = screen.backingScaleFactor
        let configuration = SCStreamConfiguration()
        configuration.showsCursor = false
        if #available(macOS 14.0, *) { configuration.captureResolution = .best }
        // The display's own points, from its top left.
        configuration.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        configuration.width = max(1, Int((rect.width * scale).rounded()))
        configuration.height = max(1, Int((rect.height * scale).rounded()))
        return (SCContentFilter(display: display, excludingWindows: own), configuration, scale)
    }

    /// The topmost ordinary window under `point` (global AppKit points),
    /// and its frame in the same space. ArfanMenu3's own ordinary windows
    /// count too; its panels (the picker itself among them) sit above the
    /// ordinary layer and are skipped with every other app's.
    static func window(at point: NSPoint) -> (id: CGWindowID, frame: CGRect)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: bounds), cg.width > 20, cg.height > 20 else { continue }
            let frame = CGRect(x: cg.minX, y: mainHeight - cg.maxY, width: cg.width, height: cg.height)
            if frame.contains(point) { return (id, frame) }
        }
        return nil
    }
}

extension NSScreen {
    /// The display this screen shows, as ScreenCaptureKit names it.
    var screenshotDisplayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
