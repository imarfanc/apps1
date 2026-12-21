import Foundation
import CryptoKit

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Library: Equatable, Sendable {
    let folder: URL
    let name: String
    let port: UInt16
    let preview: String
    var origin: String { "http://127.0.0.1:\(port)" }
    var message: [String:Any] { ["name": name, "port": Int(port), "folder": folder.path] }

    // Read only the simple mapping/scalar subset used by the local library manifests.
    // Never take executable commands or launcher paths from a manifest.
    init(folder input: URL) throws {
        let root = input.standardizedFileURL.resolvingSymlinksInPath()
        let file = root.appendingPathComponent("_library.yaml")
        let info = try file.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? .max) < 65536 else {
            throw Problem("Choose a library with a regular _library.yaml file.")
        }
        var section = "", fields = [String:String]()
        var childIndent: Int?
        for line in try String(contentsOf:file, encoding:.utf8).components(separatedBy:.newlines) {
            let trimmed = line.trimmingCharacters(in:.whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = line.prefix(while: { $0.isWhitespace }).count
            if indent == 0 { section = ""; childIndent = nil }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colon].trimmingCharacters(in:.whitespaces)
            let raw = trimmed[trimmed.index(after:colon)...].trimmingCharacters(in:.whitespaces)
            if indent == 0 {
                if raw.isEmpty || raw.hasPrefix("#") { section = key }
                continue
            }
            guard section == "library" || section == "server" else { continue }
            if childIndent == nil { childIndent = indent }
            guard indent == childIndent else { continue }
            let field = section + "." + key
            guard ["library.name","server.port","server.preview"].contains(field) else { continue }
            let value = try Self.scalar(raw)
            guard fields.updateValue(value, forKey:field) == nil else { throw Problem("Duplicate manifest field: \(field)") }
        }
        guard let name = fields["library.name"], !name.isEmpty,
              let port = UInt16(fields["server.port"] ?? ""), port > 0,
              let preview = fields["server.preview"], !preview.isEmpty, preview.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw Problem("Expected library.name, server.port and server.preview in _library.yaml.")
        }
        self.folder = root; self.name = name; self.port = port; self.preview = preview
    }

    private static func scalar(_ text: String) throws -> String {
        guard let quote = text.first, quote == "\"" || quote == "'" else {
            return String(text.prefix { $0 != "\t" }).components(separatedBy:" #")[0].trimmingCharacters(in:.whitespaces)
        }
        var rest = text.dropFirst(), value = ""
        while let char = rest.popFirst() {
            if char == quote {
                if quote == "'", rest.first == quote { rest.removeFirst(); value.append(quote); continue }
                let tail = rest.trimmingCharacters(in:.whitespaces)
                if tail.isEmpty || tail.hasPrefix("#") { return value }
                break
            }
            if quote == "\"", char == "\\" {
                guard let escaped = rest.popFirst(), escaped == quote || escaped == "\\" else { break }
                value.append(escaped)
            } else { value.append(char) }
        }
        throw Problem("Invalid quoted manifest value.")
    }

    func conflicts(with other: Library) -> Bool {
        name == other.name || folder.path == other.folder.path || port == other.port
    }
    static var listFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("ArfanHtml2/libraries.json")
    }
    static func load(from listFile: URL = Library.listFile) throws -> [Library] {
        // Preserve the existing list on first launch after the app rename.
        let files = FileManager.default
        if listFile == Library.listFile, !files.fileExists(atPath:listFile.path) {
            let previous = URL.applicationSupportDirectory.appendingPathComponent("ArfanHtml5/libraries.json")
            if files.fileExists(atPath:previous.path) {
                try files.createDirectory(at:listFile.deletingLastPathComponent(), withIntermediateDirectories:true)
                try files.copyItem(at:previous, to:listFile)
            }
        }
        let paths: [String]
        if files.fileExists(atPath:listFile.path) {
            paths = try JSONDecoder().decode([String].self, from: Data(contentsOf:listFile))
        } else {
            paths = ["html-library1","html-library2pr"].map { NSHomeDirectory() + "/Documents/github1/" + $0 }
        }
        var libraries = [Library]()
        for path in paths where path.hasPrefix("/") {
            guard let lib = try? Library(folder: URL(fileURLWithPath:path)), lib.folder.path == path,
                  !libraries.contains(where: lib.conflicts) else { continue }
            libraries.append(lib)
        }
        return libraries
    }
    static func save(_ libraries: [Library], to listFile: URL = Library.listFile) throws {
        try FileManager.default.createDirectory(at: listFile.deletingLastPathComponent(), withIntermediateDirectories:true)
        try JSONEncoder().encode(libraries.map { $0.folder.path }).write(to:listFile, options:.atomic)
    }
    func launcher() throws -> String {
        guard try Library(folder:folder) == self else { throw Problem("Library changed. Re-add it before starting.") }
        for (name,command) in [("serve.py","uv run serve.py"),("serve.sh","./serve.sh")] {
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath:url.path) else { continue }
            let values = try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, url.resolvingSymlinksInPath().path == url.path else {
                throw Problem("Launcher must be a regular file in this library.")
            }
            if name == "serve.sh", !FileManager.default.isExecutableFile(atPath:url.path) {
                throw Problem("serve.sh is not executable. Check its permissions in the library folder.")
            }
            return command
        }
        throw Problem("No serve.py or serve.sh in this folder.")
    }
    func storeID(_ id: String) -> UUID {
        let digest = SHA256.hash(data: Data((folder.path + "\0" + name + "\0" + id).utf8))
        return digest.withUnsafeBytes { UUID(uuid:$0.loadUnaligned(as:uuid_t.self)) }
    }
}
