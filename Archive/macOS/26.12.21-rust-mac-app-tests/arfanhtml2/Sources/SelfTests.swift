import AppKit

/// `--selftest`: checks the server contract and a hidden window without starting Rex.
@MainActor enum SelfTests {
    static func run() -> Int32 {
        var failures = 0
        func check(_ ok: Bool, _ what: String) { if !ok { print("✗ \(what)"); failures += 1 } else { print("✓ \(what)") } }
        let sample = """
        {"schema_version":1,"name":"html-library1","mode":"tag","server":{"port":8123,"preview":"html-library1"},"rows":[
          {"id":"HTML/game1","folder":"HTML/game1","page":"index.html","url":"/HTML/game1/","name":"Chess",
           "about":"Play","color":"info","group":"Games","icon":"","space":"main1","section":"","tags":["board"],
           "links":[{"label":"Moves","path":"moves one.html","url":"/HTML/game1/moves%20one.html"}]},
          {"id":"HTML/loose.html","folder":"HTML","page":"loose.html","url":"/HTML/loose.html","name":"Loose",
           "about":"","color":"neutral","group":"","icon":"","space":"","section":"Standalone HTML","tags":[],"links":[]}]}
        """
        guard let catalog = try? Catalog.decode(Data(sample.utf8), from: .python), let chess = catalog.rows.first,
              let address = chess.destination(), let moves = chess.destination("moves one.html") else {
            check(false, "decode catalog"); return 1
        }
        func response(_ status: Int, _ identity: String, _ mime: String = "application/json") -> Catalog? {
            let http = HTTPURLResponse(url: PreviewServer.python.endpoint, statusCode: status, httpVersion: nil,
                headerFields: ["X-Preview": identity, "Content-Type": mime])!
            return try? PreviewServer.python.checkedCatalog(Data(sample.utf8), response: http)
        }
        check(response(200, "html-library1") != nil, "a verified JSON response supplies the catalog")
        check(response(200, "other") == nil && response(302, "html-library1") == nil &&
              response(200, "html-library1", "text/html") == nil, "rejects another server, redirects and non-JSON responses")
        check(PreviewServer.python.folder == "~/Documents/github1/html-library1" && PreviewServer.python.openKey == "openApp", "Python library in Documents/github1 keeps the original app selection")
        check(response(200, "htmls1") == nil, "header and catalog identity must agree")
        let original = sample.replacingOccurrences(of: "html-library1", with: "htmls1")
        check((try? Catalog.decode(Data(original.utf8), from: .python)) == nil, "reject the old Python identity")
        let rustSample = original.replacingOccurrences(of: "8123", with: "8124")
        let rustData = Data(rustSample.replacingOccurrences(of: #""name":"htmls1""#, with: #""name":"html-library2pr""#).utf8)
        check((try? Catalog.decode(Data(rustSample.utf8), from: .rust)) != nil, "Rust display names do not define the protocol")
        guard let rust = try? Catalog.decode(rustData, from: .rust), let other = rust.rows.first else {
            check(false, "decode Rust catalog"); return 1
        }
        check((try? Catalog.decode(rustData, from: .python)) == nil, "reject a catalog for the other port")
        check(other.destination()?.port == 8124 && other.storeID != chess.storeID, "isolate matching IDs")
        check(rust.owner(of: moves) == nil && other.link(at: moves) == nil, "ignore other library shortcuts")
        check(Viewer.way(address, source: .rust, mainFrame: true, clicked: true) == .nowhere, "block cross-library navigation")
        check(response(200, "htmls-library1") == nil, "reject the retired Python header")
        check(PreviewServer.python.rawValue == "htmls-library1" && PreviewServer.rust.rawValue == "htmls-library2pr" &&
              PreviewServer.rust.openKey == "openApp.htmls-library2pr", "stable preferences and WebKit storage IDs")
        let rustServer = PreviewServer.rust
        check(rustServer.scriptName == "serve.sh" && rustServer.folder == "~/Documents/github1/html-library2pr" &&
              Rex.arguments(command: rustServer.serverCommand, folder: rustServer.root.path).suffix(2) == ["./serve.sh", rustServer.root.path],
              "Rex runs the checked Rust launcher in the library root")
        check(catalog.mode == "tag" && chess.tags == ["board"] && chess.group == "Games", "sidebar metadata comes from the catalog")
        check(address.absoluteString == "http://127.0.0.1:8123/HTML/game1/", "the canonical directory keeps its slash")
        check(moves.absoluteString == "http://127.0.0.1:8123/HTML/game1/moves%20one.html", "the server supplies the encoded secondary link")
        check(catalog.owner(of: moves)?.id == chess.id && chess.destination("other.html") == nil, "only listed shortcuts open from the sidebar")
        check(catalog.rows.last?.storeID != chess.storeID && chess.storeID == catalog.rows.first?.storeID, "each app has stable separate WebKit storage")
        for invalid in ["https://example.com/", "//example.com/HTML/", "/game1/", "/HTML/%2e%2e/private", "/HTML/%252e%252e/private", "/HTML/game1/../outside", "/HTML/.hidden", "/HTML/bad?x"] {
            let bad = sample.replacingOccurrences(of: "/HTML/game1/", with: invalid)
            check((try? Catalog.decode(Data(bad.utf8), from: .python)) == nil, "rejects untrusted catalog address \(invalid)")
        }
        check((try? Catalog.decode(Data(sample.replacingOccurrences(of: "8123", with: "9999").utf8), from: .python)) == nil, "the server cannot change its port")
        check(Rex.arguments(command: PreviewServer.python.serverCommand, folder: PreviewServer.python.root.path).suffix(2) == [PreviewServer.python.serverCommand, PreviewServer.python.root.path], "Rex receives separate fixed arguments")
        let site = URL(string: "https://arfanc.com/")!, file = URL(fileURLWithPath: "/etc/hosts")
        check(Viewer.way(address, source: .python, mainFrame: true, clicked: true) == .here, "the server page opens here")
        check(Viewer.way(site, source: .python, mainFrame: true, clicked: true) == .outside && Viewer.way(site, source: .python, mainFrame: false, clicked: false) == .nowhere, "external clicks open outside, public frames are blocked")
        for raw in ["data:text/plain,test", "about:blank", "blob:https://example.org/id", "https://example.org/"] {
            check(Viewer.way(URL(string: raw)!, source: .python, mainFrame: true, clicked: false) == .nowhere, "block automatic navigation to \(raw)")
        }
        check(Viewer.way(file, source: .python, mainFrame: true, clicked: true) == .nowhere, "a page can't open files on this Mac")
        check(Bundle.main.url(forResource: "sidebar", withExtension: "html", subdirectory: "Web") != nil, "the sidebar's page is in the app")

        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        for library in PreviewServer.allCases {
            let url = URL(string: "HTML/game1/?q=a%20b#moves", relativeTo: library.base)!.absoluteURL
            check(AppDelegate.copy(url, to: clipboard) && clipboard.string(forType: .string) == url.absoluteString,
                  "copy query and fragment on port \(library.port)")
        }
        let viewer = Viewer()
        let pane = viewer.view
        pane.setFrameSize(NSSize(width: 600, height: 430))
        check(viewer.web.frame == pane.bounds, "the app fills the right pane after resizing")
        return failures == 0 ? 0 : 1
    }
}
