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
    static let defaultFolders = ["libraries1/library1", "libraries1pr/pr-library1"].map {
        URL.homeDirectory.appending(path:"Documents/GitHub/" + $0)
    }
    // The port is part of the localStorage origin. Keep it stable across launches,
    // but use a fresh, unguessable URL prefix for each process.
    private static let session = "/" + UUID().uuidString + "/"
    static let mount = session + "APPS/"
    static let sharedMount = session + "_shared/"
    var origin: String { "http://127.0.0.1:\(port)" }
    var message: [String:Any] { ["name": name, "port": Int(port), "folder": folder.path] }

    init(folder input: URL) throws {
        // Foundation may shorten /private/var to the symlink /var, which O_NOFOLLOW_ANY rejects.
        guard let path = realpath(input.path,nil) else { throw Problem("Cannot open the selected folder.") }
        defer { free(path) }
        let root = URL(fileURLWithPath:String(cString:path),isDirectory:true)
        guard let manifest = try? Manifest(root.appending(path:"_meta/_library.yaml")),
              let name = manifest["library.name"], !name.isEmpty,
              Self.directory(root.appending(path:"APPS")) else {
            throw Problem("Choose a folder with a version 2 _meta/_library.yaml and an APPS folder.")
        }
        folder = root
        self.name = name
        #if LIVE_TESTS
        // Do not contend with an installed copy serving the same folders.
        let originKey = "test:" + root.path
        #else
        let originKey = root.path
        #endif
        let digest = Array(SHA256.hash(data:Data(originKey.utf8)))
        port = 20000 + (UInt16(digest[0]) << 8 | UInt16(digest[1])) % 28000
    }

    static func directory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink == false
    }

    // Open the checked descriptor, not a path resolved in a separate operation.
    // O_NOFOLLOW_ANY rejects symlinks in every component, including parent folders.
    static func regularFile(_ url: URL, limit: Int = 32 << 20) throws -> FileHandle {
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY)
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size <= limit else {
            if fd >= 0 { close(fd) }
            throw Problem("Cannot read \(url.lastPathComponent).")
        }
        return FileHandle(fileDescriptor:fd, closeOnDealloc:true)
    }

    static func read(_ url: URL, limit: Int) throws -> Data {
        let file = try regularFile(url,limit:limit)
        let bytes = try file.read(upToCount:limit + 1) ?? Data()
        guard bytes.count <= limit else { throw Problem("File too large.") }
        return bytes
    }

    func conflicts(with other: Library) -> Bool {
        name == other.name || folder.path == other.folder.path
    }
    static var listFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("ArfanHtml2/folders-v2.json")
    }
    static func load(from listFile: URL = Library.listFile) throws -> [Library] {
        let files = FileManager.default
        let paths: [String]
        if files.fileExists(atPath:listFile.path) {
            paths = try JSONDecoder().decode([String].self, from: Data(contentsOf:listFile))
        } else {
            paths = defaultFolders.map(\.path)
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
    func storeID(_ id: String) -> UUID {
        let digest = SHA256.hash(data: Data((folder.path + "\0" + name + "\0" + id).utf8))
        return digest.withUnsafeBytes { UUID(uuid:$0.loadUnaligned(as:uuid_t.self)) }
    }
}
