import Foundation

struct Entry: Codable, Sendable {
    struct Link: Codable, Sendable { let label, url: String }
    let id, name, url, about, group: String
    let icon: String? // Optional base64 SVG from the same validated catalog.
    let tags: [String]
    let links: [Link]
}
extension Library {
    // Only user-activated, non-loopback HTTP(S) links may leave the viewer.
    static func canOpenExternally(_ url: URL) -> Bool {
        guard ["https", "http"].contains(url.scheme), let host = url.host(percentEncoded:false) else { return false }
        let name = host.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:"[]."))
        guard !name.isEmpty, name != "localhost", !name.hasSuffix(".localhost") else { return false }
        var v4 = in_addr()
        if inet_aton(name, &v4) != 0 { return UInt32(bigEndian:v4.s_addr) >> 24 != 127 }
        var v6 = in6_addr()
        let address = String(name.prefix { $0 != "%" })
        if inet_pton(AF_INET6, address, &v6) == 1 {
            let bytes = withUnsafeBytes(of:v6) { Array($0) }
            if bytes == Array(repeating:0,count:15) + [1] { return false }
            if bytes.prefix(10).allSatisfy({$0 == 0}),
               bytes[10] == bytes[11], [0,255].contains(bytes[10]), bytes[12] == 127 { return false }
        }
        return true
    }
    static func safePath(_ path: String) -> Bool {
        !path.contains("\\") && !path.contains("\0") && !path.contains("%") &&
        !path.split(separator:"/",omittingEmptySubsequences:false).contains {
            $0.isEmpty || $0.hasPrefix(".") || $0.lowercased() == "_meta"
        }
    }
    static func relativePath(_ target: String, under mount: String = Library.mount) -> String? {
        guard target.hasPrefix(mount), let path = target.dropFirst(mount.count).removingPercentEncoding,
              safePath(path) else { return nil }
        return path
    }
    func allows(_ url: URL) -> Bool {
        url.scheme == "http" && url.host == "127.0.0.1" && url.port == Int(port) &&
        url.user == nil && url.password == nil && Self.relativePath(url.path(percentEncoded:true)) != nil
    }
    func resolve(_ path: String) -> URL? {
        guard Self.safePath(path), let base = URL(string:origin + Self.mount) else { return nil }
        let url = base.appending(path:path, directoryHint:.notDirectory)
        return allows(url) ? url : nil
    }

    func catalog() throws -> [Entry] {
        guard try Library(folder:folder) == self else { throw Problem("Library changed. Re-add the folder.") }
        let root = folder.appending(path:"APPS")
        func children(_ dir: URL) throws -> [URL] {
            try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],
                                                       options:.skipsHiddenFiles).filter {
                Self.safePath($0.lastPathComponent) && Self.directory($0)
            }
        }
        var rows = [Entry]()
        for dir in try children(root) {
            try Task.checkCancellation()
            let id = dir.lastPathComponent
            if let group = try? Manifest(dir.appending(path:"_meta/_group.yaml")), let name = group["group.name"] {
                for app in (try? children(dir)) ?? [] {
                    if let row = entry(app, id:id + "/" + app.lastPathComponent, group:name) { rows.append(row) }
                }
            } else if let row = entry(dir, id:id, group:"") { rows.append(row) }
        }
        return rows.sorted {
            if $0.group != $1.group { return $0.group.localizedStandardCompare($1.group) == .orderedAscending }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func entry(_ dir: URL, id: String, group: String) -> Entry? {
        func page(_ path: String) -> String? {
            guard Self.safePath(path), path.lowercased().hasSuffix(".html"),
                  (try? Self.regularFile(dir.appending(path:path))) != nil else { return nil }
            return id + "/" + path
        }
        guard let meta = try? Manifest(dir.appending(path:"_app.yaml")),
              let name = meta["app.name"], !name.isEmpty, (meta["runtime.runs"] ?? "frame") == "frame",
              let path = page(meta["runtime.entry_point"] ?? "index.html") else { return nil }
        let icon = meta["appearance.favicon"] ?? "svgs/favicon.svg"
        var artwork: String?
        if Self.safePath(icon), icon.lowercased().hasSuffix(".svg") {
            artwork = try? Self.read(dir.appending(path:icon),limit:49152).base64EncodedString()
        }
        let links = meta.links.compactMap { link in page(link.path).map { Entry.Link(label:link.label,url:$0) } }
        return Entry(id:id,name:name,url:path,about:meta["app.description"] ?? "",group:group,
                     icon:artwork,tags:meta.tags,links:links)
    }
}
