import Foundation

struct Entry: Codable, Sendable {
    struct Link: Codable, Sendable { let label, url: String }
    let id, name, url, about, group: String
    let icon: String? // Optional base64 SVG from the same validated catalog.
    let tags: [String]
    let links: [Link]
}
private struct Catalog: Decodable {
    struct Server: Decodable { let port: UInt16; let preview: String }
    let schema_version: Int, server: Server, rows: [Entry]
}
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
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
    static func validPath(_ encoded: String) -> Bool {
        guard encoded.hasPrefix("/HTML/"), let path = encoded.removingPercentEncoding,
              !path.contains("\\"), !path.contains("\0"),
              path.range(of:"%[a-fA-F0-9]{2}",options:.regularExpression) == nil else { return false }
        return !path.split(separator:"/").contains { $0.hasPrefix(".") }
    }
    func allows(_ url: URL) -> Bool {
        url.scheme == "http" && url.host == "127.0.0.1" && (url.port ?? 80) == Int(port) &&
        url.user == nil && url.password == nil && Self.validPath(url.path(percentEncoded:true))
    }
    func resolve(_ path: String) -> URL? {
        guard Self.validPath(path), !path.contains("?"), !path.contains("#"),
              let url = URL(string:origin + path), allows(url) else { return nil }
        return url
    }
    func decode(_ data: Data) throws -> [Entry] {
        let catalog = try JSONDecoder().decode(Catalog.self, from:data)
        let rows = catalog.rows
        guard catalog.schema_version == 1, catalog.server.port == port, catalog.server.preview == preview,
              Set(rows.map(\.id)).count == rows.count, Set(rows.map(\.url)).count == rows.count,
              rows.allSatisfy({ !$0.name.isEmpty && !$0.id.isEmpty && resolve($0.url) != nil &&
                  $0.links.allSatisfy { resolve($0.url) != nil } }) else { throw Problem("Invalid catalog entries.") }
        return rows
    }
    private func catalogSession(timeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = timeout
        return URLSession(configuration:configuration, delegate:NoRedirect(), delegateQueue:nil)
    }
    func serverStatus() async -> String {
        let session = catalogSession(timeout:3)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:URL(string:origin + "/catalog.json")!)
        request.httpMethod = "HEAD"
        do {
            let (_, response) = try await session.data(for:request)
            guard let http = response as? HTTPURLResponse, http.url == request.url else { return "Unavailable" }
            if http.statusCode == 405 || http.statusCode == 501 {
                _ = try await catalog()
                return "Running"
            }
            guard http.statusCode == 200, http.value(forHTTPHeaderField:"X-Preview") == preview,
                  http.mimeType == "application/json" else { return "Unavailable" }
            return "Running"
        } catch let error as URLError where error.code == .cannotConnectToHost {
            return "Stopped"
        } catch { return "Unavailable" }
    }
    func catalog() async throws -> [Entry] {
        let session = catalogSession(timeout:8)
        defer { session.invalidateAndCancel() }
        let endpoint = URL(string:origin + "/catalog.json")!
        let (bytes,response) = try await session.bytes(from:endpoint)
        let limit = 8 * 1024 * 1024
        guard let http = response as? HTTPURLResponse, http.url == endpoint, http.statusCode == 200,
              http.value(forHTTPHeaderField:"X-Preview") == preview, http.mimeType == "application/json",
              http.expectedContentLength <= limit else { throw Problem("Unexpected server on port \(port).") }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Problem("Catalog exceeds 8 MiB.") }
            data.append(byte)
        }
        return try decode(data)
    }
}
