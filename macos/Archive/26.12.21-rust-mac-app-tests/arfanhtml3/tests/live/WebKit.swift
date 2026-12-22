import AppKit

@MainActor func checkTestPage(host: NSView, validURL: Bool) {
    guard ProcessInfo.processInfo.environment["ARFAN_TEST"] == "1" else { return }
    print("Loaded WebKit page at \(host.frame), parent: \(String(describing: host.superview?.bounds))")
    exit(validURL && host.frame.height == host.superview?.bounds.height ? 0 : 1)
}
