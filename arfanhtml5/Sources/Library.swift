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
        for line in try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let parts = trimmed.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { throw Problem("Invalid library manifest.") }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            var value = parts[1].components(separatedBy: " #")[0].trimmingCharacters(in: .whitespaces)
            if line.first?.isWhitespace != true { section = value.isEmpty ? key : ""; continue }
            let field = section + "." + key
            guard ["library.name","server.port","server.preview"].contains(field) else { continue }
            if value.count >= 2, let quote = value.first, quote == "\"" || quote == "'", value.last == quote {
                value = String(value.dropFirst().dropLast())
            }
            guard fields.updateValue(value, forKey: field) == nil else { throw Problem("Duplicate manifest field: \(field)") }
        }
        guard let name = fields["library.name"], !name.isEmpty,
              let port = UInt16(fields["server.port"] ?? ""), port > 0,
              let preview = fields["server.preview"], !preview.isEmpty, preview.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw Problem("Expected library.name, server.port and server.preview in _library.yaml.")
        }
        self.folder = root; self.name = name; self.port = port; self.preview = preview
    }

    func conflicts(with other: Library) -> Bool {
        name == other.name || folder.path == other.folder.path || port == other.port
    }
    static var listFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("ArfanHtml5/libraries.json")
    }
    static func load() throws -> [Library] {
        let paths: [String]
        if FileManager.default.fileExists(atPath:listFile.path) {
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
    static func save(_ libraries: [Library]) throws {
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
            return command
        }
        throw Problem("No serve.py or serve.sh in this folder.")
    }
    func storeID(_ id: String) -> UUID {
        let digest = SHA256.hash(data: Data((folder.path + "\0" + name + "\0" + id).utf8))
        return digest.withUnsafeBytes { UUID(uuid:$0.loadUnaligned(as:uuid_t.self)) }
    }
}
