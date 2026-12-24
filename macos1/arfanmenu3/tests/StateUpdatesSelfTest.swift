#if SELFTEST
import AppKit
import WebKit

/// Display changes that are only a brightness fade are ignored, and updates
/// sent to a hidden page do not pile up in memory.
@MainActor
enum StateUpdatesSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: Bool, _ message: String) { if !value { failures.append("state updates: \(message)") } }

        var displays = [DisplayWatcher.Display(id: 1, name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                               visibleFrame: CGRect(x: 0, y: 60, width: 1512, height: 890), scale: 2)]
        var changes = 0
        let watcher = DisplayWatcher(read: { displays }, changed: { changes += 1 })
        func post() { NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil) }
        for _ in 0..<60 { post() }
        expect(changes == 0, "a brightness fade is not a display change")
        displays[0].visibleFrame.origin.y = 0; post()
        expect(changes == 1, "a moved Dock is a display change")
        displays.append(displays[0]); displays[1].id = 2; post(); post()
        expect(changes == 2, "an added display is one change")
        watcher.stop(); displays.removeLast(); post()
        expect(changes == 2, "a stopped watcher stays quiet")

        let content = WebContent(page: "quick")
        var refreshes = 0
        content.refreshState = { refreshes += 1; content.needsState = false }
        content.willShow()
        expect(refreshes == 0, "a page that is up to date is left alone")
        content.needsState = true; content.willShow(); content.willShow()
        expect(refreshes == 1, "a page that missed updates gets one as it opens")

        WebContent.webFolderForTesting = WebSelfTest.webRoot
        defer { WebContent.webFolderForTesting = nil }
        content.loadIfNeeded()
        func count() -> Int { WebSelfTest.evaluate("window.updatesSeen || 0", in: content.webView) { failures.append("state updates: \($0)") } as? Int ?? 0 }
        WebSelfTest.wait { !content.webView.isLoading && content.webView.url != nil }
        _ = WebSelfTest.evaluate("window.updatesSeen = 0; window.lastText = ''; window.menu3 = { dispatch(m) { window.updatesSeen++; window.lastText = m.payload.text.slice(0, 9); } }; 0",
                                 in: content.webView) { failures.append("state updates: \($0)") }
        let payload = ["text": "\"`${1}\\</" + String(repeating: "abcdefgh", count: 32_000)]
        let before = footprint()
        for _ in 0..<300 {
            // The running app's event loop frees temporary objects between
            // updates; the self-test is one long call, so it does that here.
            autoreleasepool {
                content.dispatch(event: "selftest", payload: payload)
                RunLoop.current.run(until: Date().addingTimeInterval(0.004))
            }
        }
        WebSelfTest.wait { count() >= 300 }
        let seen = count()
        expect(seen == 300, "every update reaches the page (\(seen) of 300)")
        let text = WebSelfTest.evaluate("window.lastText", in: content.webView) { failures.append("state updates: \($0)") } as? String
        expect(text == "\"`${1}\\</", "text arrives unchanged")
        let grown = footprint() - before
        print("state updates: 300 updates of 250 KB to a hidden page grew memory by \(grown) MB")
        // 1 to 2 MB when sent as an argument, 27 to 30 MB when sent as script text.
        expect(grown < 12, "updates to a hidden page do not pile up (\(grown) MB)")
        return failures
    }

    /// This process's memory as Activity Monitor counts it, in MB.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Int(info.phys_footprint / 1_048_576)
    }
}
#endif
