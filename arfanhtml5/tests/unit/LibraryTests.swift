import Foundation

func runTests() {
    do {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let manifest = root.appendingPathComponent("_library.yaml")
        try "library:\n  name: demo\nserver:\n  port: 80\n  preview: demo\n".write(to:manifest,atomically:true,encoding:.utf8)
        let lib = try Library(folder:root)
        precondition(lib.allows(URL(string:"http://127.0.0.1/HTML/moves%20one.html")!))
        for path in ["/HTML/../private","/HTML/%252e%252e/private","/HTML/.secret","//example.com/HTML/a","/HTML/a?b"] {
            precondition(lib.resolve(path) == nil)
        }
        for raw in ["http://127.0.0.1:8124/HTML/x","file:///HTML/x","https://example.com/HTML/x","data:text/html,test","about:blank"] {
            precondition(!lib.allows(URL(string:raw)!))
        }
        let script = root.appendingPathComponent("serve.sh")
        try FileManager.default.createSymbolicLink(at:script,withDestinationURL:manifest)
        precondition((try? lib.launcher()) == nil)
        try FileManager.default.removeItem(at:script)
        try "".write(to:script,atomically:true,encoding:.utf8)
        precondition((try? lib.launcher()) == "./serve.sh")
        try FileManager.default.removeItem(at:manifest)
        precondition((try? lib.launcher()) == nil)
        precondition(lib.storeID("a") == lib.storeID("a") && lib.storeID("a") != lib.storeID("b"))
        print("Passed manifest, URL, launcher and storage checks")
    } catch { print(error); exit(1) }
}
