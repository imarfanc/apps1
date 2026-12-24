import AppKit

/// Relaunches ArfanMenu3.
///
/// A quit-then-open from inside the dying app races itself: `open` can find the
/// old instance still running and simply activate it. So hand the job to a
/// short-lived shell that waits for this process to actually exit first.
@MainActor
enum AppRestart {
    private static let reopenKey = "reopenRouteAfterRestart"

    /// `route` is the Window Page to come back to after the relaunch.
    static func run(reopening route: String? = nil) {
        if let route { UserDefaults.standard.set(route, forKey: reopenKey) }
        let bundle = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.1; done; open \(shellQuoted(bundle))"]
        do { try task.run() } catch { UserDefaults.standard.removeObject(forKey: reopenKey); return }
        NSApp.terminate(nil)
    }

    /// The route `run(reopening:)` saved, once: reading it clears it.
    static func takeReopenRoute() -> String? {
        let route = UserDefaults.standard.string(forKey: reopenKey)
        if route != nil { UserDefaults.standard.removeObject(forKey: reopenKey) }
        return route
    }

    /// Single quotes with the POSIX escape for an embedded quote, so a bundle
    /// path with a space or an apostrophe cannot break out of the command.
    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
