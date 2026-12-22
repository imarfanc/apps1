import Foundation

func runTests() {
    do {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:root) }
        func write(_ path: String, _ text: String) throws {
            let file = root.appending(path:path)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try text.write(to:file,atomically:true,encoding:.utf8)
        }
        try write("_library.yaml", "library:\n  name: demo\nserver:\n  port: 8123\n  preview: demo")
        precondition((try? Library(folder:root)) == nil)
        try write("APPS/first app/index.html", "Hello")
        func parse(_ fields: String, version: Int = 2) throws -> Library {
            try write("_meta/_library.yaml", "schema_version: \(version)\nlibrary: # viewer\n" + fields + "\nextras:\n  - item\n")
            return try Library(folder:root)
        }
        let quoted = try parse("  meta:\n    name: ignored\n  name: \"Tools #1\" # title")
        precondition(quoted.name == "Tools #1")
        let apostrophe = try parse("  name: 'Sam''s tools'")
        precondition(apostrophe.name == "Sam's tools")
        for invalid in ["  name: 'missing", "  name: demo\n  name: other", "  meta:\n    name: nested"] {
            precondition((try? parse(invalid)) == nil)
        }
        precondition((try? parse("  name: demo",version:1)) == nil)
        let lib = try parse("  name: demo")
        precondition(lib.conflicts(with:quoted))
        let list = root.appending(path:"local/folders.json")
        try Library.save([lib, lib], to:list)
        let loaded = try Library.load(from:list)
        precondition(loaded == [lib])
        try Library.save([],to:list)
        let removed = try Library.load(from:list)
        precondition(removed.isEmpty)
        let app = "schema_version: 2\napp:\n  name: Example\n  description: Sample page\ncatalog:\n  tags: [one, 'two']\n"
        try write("APPS/first app/_app.yaml", app)
        try write("APPS/first app/svgs/favicon.svg", "<svg/>")
        try write("APPS/group/_meta/_group.yaml", "schema_version: 2\ngroup:\n  name: Tests")
        try write("APPS/group/child/_app.yaml", app + """
        runtime:
          entry_point: start.html
          secondary_links:
            - label: Guide
              path: help.html
            - label: Missing
              path: ../index.html
        """)
        try write("APPS/group/child/start.html", "Start")
        try write("APPS/group/child/help.html", "Guide")
        try write("APPS/incomplete/_app.yaml", app)
        try write("APPS/escape/_app.yaml", app + "runtime:\n  entry_point: ../first app/index.html")
        try write("APPS/unlisted/file.js", "hidden")
        try fm.createSymbolicLink(at:root.appending(path:"APPS/first app/link.js"),withDestinationURL:root.appending(path:"_library.yaml"))
        try fm.createSymbolicLink(at:root.appending(path:"APPS/first app/dir"),withDestinationURL:root.appending(path:"APPS/unlisted"))
        let rows = try lib.catalog()
        precondition(rows.count == 2)
        let first = rows.first { $0.id == "first app" }!, child = rows.first { $0.group == "Tests" }!
        precondition(first.tags == ["one","two"] && first.icon == Data("<svg/>".utf8).base64EncodedString())
        precondition(child.url == "group/child/start.html" && child.links.count == 1 && child.links.first?.label == "Guide")
        try write("_shared/vendor/example.js", "test")
        try write("_shared/secret.yaml", "private")
        try write("_shared/index.html", "not an app")
        try write("APPS/first app/data/example.yaml", "test")
        try write("APPS/first app/other.yaml", "not data")
        try fm.createSymbolicLink(at:root.appending(path:"_shared/escape.js"),withDestinationURL:root.appending(path:"_library.yaml"))
        let site = LibrarySite(library:lib,appIDs:Set(rows.map(\.id)))
        let mount = Library.mount
        func read(_ path: String) -> Data? { try? site.asset(path)?.file.readToEnd() }
        let shared = Library.sharedMount
        precondition(read(shared+"vendor/example.js") == Data("test".utf8))
        for path in ["secret.yaml","index.html","escape.js","%2e%2e/secret.js","vendor/%252e%252e/test.js"] {
            precondition(site.asset(shared+path) == nil)
        }
        precondition(!lib.allows(URL(string:lib.origin + shared + "vendor/example.js")!))
        precondition(read(mount+"first%20app/data/example.yaml") == Data("test".utf8))
        precondition(site.asset(mount+"first%20app/other.yaml") == nil)
        precondition(LibrarySite.byteRange("bytes=0-1",size:100) == 0..<2)
        precondition(LibrarySite.byteRange("bytes=40-",size:100) == 40..<100)
        precondition(LibrarySite.byteRange("bytes=-20",size:100) == 80..<100)
        for range in ["bytes=100-", "bytes=2-1", "bytes=-0", "bytes=1-4,8-9"] {
            precondition(LibrarySite.byteRange(range,size:100) == nil)
        }
        let url = lib.resolve(first.url)!
        precondition(lib.allows(url) && read(url.path(percentEncoded:true) + "?v=1") == Data("Hello".utf8))
        precondition(read(mount + child.url) == Data("Start".utf8))
        for path in ["../private", "first%20app/%252e%252e/private", "first%20app/%2e%2e/private", "first%20app/.secret",
                     "first%20app/link.js", "first%20app/dir/file.js", "first%20app/_app.yaml", "unlisted/file.js", "group/_meta/icon.svg"] {
            precondition(site.asset(mount + path) == nil)
        }
        for raw in [lib.origin+"/HTML/x", "http://127.0.0.1:8124/"+mount, "file:///APPS/x", "https://example.com/APPS/x", "data:text/html,test", "about:blank"] {
            precondition(!lib.allows(URL(string:raw)!))
        }
        for host in ["localhost", "foo.localhost.", "127.0.0.2", "127.1", "[::1]", "[::ffff:127.0.0.1]"] {
            precondition(!Library.canOpenExternally(URL(string:"http://\(host)/")!))
        }
        precondition(Library.canOpenExternally(URL(string:"https://example.com/")!))
        precondition(lib.storeID("a") == lib.storeID("a") && lib.storeID("a") != lib.storeID("b"))
        try checkShoo(lib)
        print("Passed folder, group, manifest, asset, URL and storage checks")
    } catch { print(error); exit(1) }
}
