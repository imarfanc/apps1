import WebKit

@MainActor var checkingPrivate = false
@MainActor weak var privatePage: WKWebView?

/// This fixture is optional: the public project builds and tests without the private checkout.
@MainActor func checkPrivateLibrary(_ sidebar: WKWebView) async {
    let button = "document.querySelector('#library button[title=pr-library1]')"
    guard (try? await sidebar.evaluateJavaScript("!!" + button) as? Bool) == true else { return }
    checkingPrivate = true
    _ = try? await sidebar.evaluateJavaScript(button + ".click()")
    for _ in 0..<60 {
        try? await Task.sleep(for:.milliseconds(50))
        if (try? await sidebar.evaluateJavaScript("!!document.querySelector('[data-library=pr-library1] .app')") as? Bool) == true { break }
    }
    let script = "Array.from(document.querySelectorAll('[data-library=pr-library1] .app'),b=>b.dataset.app)"
    guard let ids = try? await sidebar.evaluateJavaScript(script) as? [String], !ids.isEmpty else {
        print("No private library entries"); exit(1)
    }
    // Only the test build reads optional, library-specific checks. Run them in the
    // same isolated page as the app, never in the privileged sidebar or Settings.
    let fixture = Library.defaultFolders[1].appending(path:"tests/webkit.js")
    let test = (try? Library.read(fixture,limit:65536)).map { String(decoding:$0,as:UTF8.self) }
        ?? "return document.body.innerText.trim() ? 'ok' : 'empty page';"
    var shortcuts = 0
    func waitForPage() async -> WKWebView? {
        for _ in 0..<60 where privatePage == nil { try? await Task.sleep(for:.milliseconds(50)) }
        return privatePage
    }
    var failures = [String]()
    for id in ids {
        privatePage = nil
        let click = "Array.from(document.querySelectorAll('.app')).find(b=>b.dataset.app===id).click()"
        _ = try? await sidebar.callAsyncJavaScript(click,arguments:["id":id],in:nil,contentWorld:.page)
        guard let view = await waitForPage() else { print("Did not load: \(id)"); failures.append(id); continue }
        do {
            let status = try await view.callAsyncJavaScript(test,arguments:["id":id],in:nil,contentWorld:.page) as? String
            if status == "follow" {
                privatePage = nil
                let target = try await view.evaluateJavaScript("document.querySelector('#inventory a').pathname") as? String
                _ = try await view.evaluateJavaScript("document.querySelector('#inventory a').click()")
                guard let next = await waitForPage(), next !== view, next.url?.path == target else {
                    print("Sibling app did not open in a new view"); failures.append(id); continue
                }
            } else if status != "ok" {
                print("\(id): \(status ?? "missing result")"); failures.append(id)
            }
            let count = try await sidebar.evaluateJavaScript("document.querySelectorAll('.link').length") as? Int ?? 0
            for index in 0..<count {
                privatePage = nil
                _ = try await sidebar.evaluateJavaScript("document.querySelectorAll('.link')[\(index)].click()")
                guard let next = await waitForPage(), next.url != view.url,
                      try await next.evaluateJavaScript("!!document.body.innerText.trim()") as? Bool == true else {
                    print("Shortcut failed: \(id)"); exit(1)
                }
                shortcuts += 1
            }
        } catch { print("\(id): script failed"); failures.append(id) }
    }
    print("Loaded \(shortcuts) secondary pages")
    print("Private library: \(ids.count-failures.count)/\(ids.count) apps passed WebKit checks")
    if !failures.isEmpty { exit(1) }
}
