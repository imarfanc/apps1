import AppKit

/// The New Window window: an address field above the pages opened before.
@MainActor final class OpenWindow {
    let panel: WebPanel
    var window: NSWindow { panel.window }
    private let recents: Recents
    private let open: (URL) -> Void

    init(_ recents: Recents, choose: @escaping () -> Void, open: @escaping (URL) -> Void) {
        self.recents = recents; self.open = open
        panel = WebPanel("open", title:"New Window", size:NSSize(width:540,height:560), minimum:NSSize(width:360,height:320))
        window.center()
        panel.onAction = { [weak self] action, body in
            guard let self else { return }
            switch action {
            case "open": go(body["text"] as? String ?? "")
            case "remove": if let item = recents.items.first(where:{ $0.url == body["url"] as? String }) { recents.remove(item) }
            case "clear": recents.clear()
            case "choose": window.close(); choose()
            case "close": window.close()
            default: break
            }
        }
        recents.onChange = { [weak self] in self?.refresh() }
        refresh()
    }
    func show() {
        panel.whenDrawn { [weak self] in
            guard let self else { return }
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(panel.web)
            Task { _ = await self.panel.run("reset()") }
        }
    }
    private func refresh() {
        panel.render(["items":recents.items.map { item -> [String:Any] in
            let url = URL(string:item.url), isFile = url?.isFileURL == true
            let place = isFile ? ((url?.path ?? "") as NSString).abbreviatingWithTildeInPath : item.url
            var row: [String:Any] = ["url":item.url, "place":place, "file":isFile, "title":item.title.isEmpty ? (isFile ? url?.lastPathComponent : url?.host) ?? place : item.title]
            if let icon = item.icon { row["icon"] = "data:image/png;base64," + icon.base64EncodedString() }
            return row
        }])
    }
    private func go(_ text: String) {
        do {
            let url = try PageURL.parse(text)
            window.close()
            open(url)
        } catch {
            NSSound.beep()
            let reason = error.localizedDescription
            Task { _ = await panel.run("problem(text)", ["text":reason]) }
        }
    }
}
