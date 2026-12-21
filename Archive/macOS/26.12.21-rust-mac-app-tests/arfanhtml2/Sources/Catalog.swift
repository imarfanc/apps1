import CryptoKit
import Foundation

struct Shortcut: Decodable, Equatable {
    let path, label, url: String
}

struct HtmlApp: Decodable, Equatable {
    let id, folder, page, url, name, about, color, group, icon, space, section: String
    let tags: [String]
    let links: [Shortcut]

    // Assigned only after validating the server. Never accept a library from a row.
    enum CodingKeys: String, CodingKey {
        case id, folder, page, url, name, about, color, group, icon, space, section, tags, links
    }
    fileprivate(set) var source: PreviewServer = .python

    var storeID: UUID {
        let bytes = Array(SHA256.hash(data: Data((source == .python ? id : source.rawValue + "\0" + id).utf8)))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    func destination(_ shortcut: String? = nil) -> URL? {
        if let shortcut, !shortcut.isEmpty {
            guard let link = links.first(where: { $0.path == shortcut }) else { return nil }
            return source.resolve(link.url)
        }
        return source.resolve(url)
    }

    func link(at address: URL) -> Shortcut? {
        guard source.isPage(address) else { return nil }
        return links.first { source.resolve($0.url)?.path == address.path }
    }

    /// Finder is the only consumer of the server's file metadata. It never supplies a web address.
    func finderFile(in root: URL) -> URL? {
        let file = root.appendingPathComponent(folder).appendingPathComponent(page).standardizedFileURL
        guard file.path.hasPrefix(root.appendingPathComponent("HTML").path + "/"),
              file.resolvingSymlinksInPath().path == file.path else { return nil }
        return file
    }

    var message: [String: Any] { ["id": id, "name": name, "about": about, "color": color, "group": group,
        "icon": icon, "space": space, "tags": tags, "section": section,
        "links": links.map { ["path": $0.path, "label": $0.label] }] }
}

struct Catalog: Decodable {
    struct Server: Decodable { let port: Int; let preview: String }
    let schema_version: Int
    let name, mode: String
    let server: Server
    private(set) var rows: [HtmlApp]

    static func decode(_ data: Data, from source: PreviewServer) throws -> Catalog {
        guard var catalog = try? JSONDecoder().decode(Catalog.self, from: data),
              catalog.schema_version == 1, catalog.server.port == source.port,
              catalog.server.preview == source.identity, !catalog.name.isEmpty,
              ["folder", "tag", "space", "none"].contains(catalog.mode),
              Set(catalog.rows.map(\.id)).count == catalog.rows.count,
              Set(catalog.rows.map(\.url)).count == catalog.rows.count else { throw PreviewServer.Failure.invalid }
        for index in catalog.rows.indices { catalog.rows[index].source = source }
        guard catalog.rows.allSatisfy({ app in
                  app.icon.utf8.count <= 256 * 1024 && !app.id.isEmpty && !app.name.isEmpty && app.destination() != nil &&
                  app.links.allSatisfy { !$0.path.isEmpty && source.resolve($0.url) != nil }
              }) else { throw PreviewServer.Failure.invalid }
        return catalog
    }

    func owner(of address: URL) -> HtmlApp? {
        guard address.port == server.port, rows.first?.source.isPage(address) == true else { return nil }
        return rows.first { $0.destination()?.path == address.path || $0.link(at: address) != nil }
    }
}
