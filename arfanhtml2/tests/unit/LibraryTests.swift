import Foundation

func runTests() {
    do {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:root) }
        let manifest = root.appendingPathComponent("_library.yaml")
        func parse(_ fields: String, port: Int = 80) throws -> Library {
            let text = "library: # viewer\n" + fields + "\nserver:\n  port: \(port)\n  preview: demo\nextras:\n  - item\n"
            try text.write(to:manifest,atomically:true,encoding:.utf8)
            return try Library(folder:root)
        }
        let quoted = try parse("  meta:\n    name: ignored\n  name: \"Tools #1\" # title")
        precondition(quoted.name == "Tools #1")
        let apostrophe = try parse("  name: 'Sam''s tools'")
        precondition(apostrophe.name == "Sam's tools")
        for invalid in ["  name: 'missing", "  name: demo\n  name: other", "  meta:\n    name: nested"] {
            precondition((try? parse(invalid)) == nil)
        }
        let lib = try parse("  name: demo")
        precondition(lib.conflicts(with:quoted))
        let list = root.appendingPathComponent("local/libraries.json")
        try Library.save([lib, lib], to:list)
        let loaded = try Library.load(from:list)
        precondition(loaded == [lib])
        precondition(lib.allows(URL(string:"http://127.0.0.1/HTML/moves%20one.html")!))
        for path in ["/HTML/../private","/HTML/%252e%252e/private","/HTML/.secret","//example.com/HTML/a","/HTML/a?b"] {
            precondition(lib.resolve(path) == nil)
        }
        for raw in ["http://127.0.0.1:8124/HTML/x","file:///HTML/x","https://example.com/HTML/x","data:text/html,test","about:blank"] {
            precondition(!lib.allows(URL(string:raw)!))
        }
        for host in ["localhost", "foo.localhost.", "127.0.0.2", "127.1", "[::1]", "[::ffff:127.0.0.1]"] {
            precondition(!Library.canOpenExternally(URL(string:"http://\(host)/")!))
        }
        precondition(Library.canOpenExternally(URL(string:"https://example.com/")!))
        let item = #"{"id":"1","name":"Example","url":"/HTML/example/","about":"","group":"","tags":[],"links":[]}"#
        func catalog(_ rows: String, port: Int = 80) -> Data {
            Data("{\"schema_version\":1,\"server\":{\"preview\":\"demo\",\"port\":\(port)},\"rows\":[\(rows)]}".utf8)
        }
        let entries = try lib.decode(catalog(item))
        precondition(entries.first?.name == "Example" && entries.first?.icon == nil)
        let artwork = Data(#"<svg xmlns="http://www.w3.org/2000/svg"/>"#.utf8).base64EncodedString()
        let withIcon = item.replacingOccurrences(of:"{",with:"{\"icon\":\"\(artwork)\",")
        let illustrated = try lib.decode(catalog(withIcon))
        precondition(illustrated.first?.icon == artwork)
        for invalid in [catalog(item,port:81),catalog(item+","+item),catalog(item.replacingOccurrences(of:"/HTML/",with:"/other/"))] {
            precondition((try? lib.decode(invalid)) == nil)
        }
        let script = root.appendingPathComponent("serve.sh")
        try fm.createSymbolicLink(at:script,withDestinationURL:manifest)
        precondition((try? lib.launcher()) == nil)
        try fm.removeItem(at:script)
        try "".write(to:script,atomically:true,encoding:.utf8)
        precondition((try? lib.launcher()) == nil)
        try fm.setAttributes([.posixPermissions:0o700], ofItemAtPath:script.path)
        precondition((try? lib.launcher()) == "./serve.sh")
        try fm.removeItem(at:manifest)
        precondition((try? lib.launcher()) == nil)
        precondition(lib.storeID("a") == lib.storeID("a") && lib.storeID("a") != lib.storeID("b"))
        let folder = "/tmp/Example \"quoted\" folder"
        precondition(Rex.arguments(command:"./serve.sh",folder:folder).suffix(2) == ["./serve.sh",folder])
        precondition(Rex.problem(in:"error -1743").contains("Automation"))
        precondition(Rex.problem(in:"error -10814").contains("find Rex"))
        print("Passed manifest, catalog, URL, launcher, Rex and storage checks")
    } catch { print(error); exit(1) }
}
