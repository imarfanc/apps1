import AppKit

@main struct Startup {
    @MainActor static func main() {
        #if LIVE_TESTS
        if CommandLine.arguments.contains("--selftest") { runTests(); return }
        if CommandLine.arguments.contains("--ui-test") { prepareNetworkTest() }
        #endif
        let app = NSApplication.shared
        let delegate = Application()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
