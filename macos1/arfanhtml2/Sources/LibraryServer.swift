import Foundation
import Network

/// One listener per library. Only publish a library after our own bind succeeds.
@MainActor final class LibraryServer {
    private let listener: NWListener
    private var connections = [ObjectIdentifier:NWConnection]()
    private(set) var ready = false
    var appIDs = Set<String>()

    init(_ library: Library, callbackOnly: SpeechApp? = nil, update: @escaping @MainActor (String?) -> Void) throws {
        let port = callbackOnly?.port ?? library.port
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host:.ipv4(.loopback),port:NWEndpoint.Port(rawValue:port)!)
        listener = try NWListener(using:options)
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready: self.ready = true; update(nil)
                case .failed(let error), .waiting(let error):
                    self.stop(); update("Port \(port): \(error.localizedDescription)")
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self, self.ready, self.connections.count < 32 else { connection.cancel(); return }
                let key = ObjectIdentifier(connection)
                self.connections[key] = connection
                connection.stateUpdateHandler = { [weak self] state in
                    if case .cancelled = state {
                        Task { @MainActor in self?.connections[key] = nil }
                    }
                }
                LibrarySite(library:library,appIDs:self.appIDs,callbackOnly:callbackOnly).accept(connection)
            }
        }
        listener.start(queue:.main)
    }

    func stop() {
        ready = false
        listener.cancel()
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
    }
}

/// Immutable catalog snapshot. File reads and HTTP handling stay off the UI thread.
struct LibrarySite: Sendable {
    let library: Library
    let appIDs: Set<String>
    var callbackOnly: SpeechApp?
    private static let types = ["html":"text/html; charset=utf-8", "css":"text/css; charset=utf-8",
        "js":"text/javascript; charset=utf-8", "mjs":"text/javascript; charset=utf-8", "json":"application/json",
        "md":"text/markdown; charset=utf-8", "txt":"text/plain; charset=utf-8", "csv":"text/csv",
        "svg":"image/svg+xml", "png":"image/png", "jpg":"image/jpeg", "jpeg":"image/jpeg", "webp":"image/webp",
        "gif":"image/gif", "ico":"image/x-icon", "woff2":"font/woff2", "woff":"font/woff", "wav":"audio/wav",
        "yaml":"application/yaml", "yml":"application/yaml", "mp3":"audio/mpeg", "mp4":"video/mp4", "wasm":"application/wasm"]

    struct Asset {
        let type: String
        let file: FileHandle
        let size: Int
    }

    func asset(_ target: String) -> Asset? {
        let target = String(target.prefix { $0 != "?" })
        if let callbackOnly {
            guard target == SpeechApp.callback,
                  let file = try? Library.regularFile(callbackOnly.callbackFile(library),limit:16384),
                  let size = try? file.seekToEnd(), (try? file.seek(toOffset:0)) != nil else { return nil }
            return Asset(type:"text/html; charset=utf-8",file:file,size:Int(size))
        }
        let path: String
        if let shared = Library.relativePath(target,under:Library.sharedMount) {
            // Shared assets are subresources only. Never expose build tools, tests or manifests.
            guard !shared.hasPrefix("tests/"), ["js","mjs","css","woff","woff2","svg","png","webp","jpg","jpeg","gif","ico","wasm"]
                .contains((shared as NSString).pathExtension.lowercased()) else { return nil }
            path = "_shared/" + shared
        } else {
            guard let app = Library.relativePath(target) else { return nil }
            let parts = app.split(separator:"/")
            guard let first = parts.first, let filename = parts.last else { return nil }
            let depth = appIDs.contains(String(first)) ? 1 : 2
            guard parts.count > depth, appIDs.contains(parts.prefix(depth).joined(separator:"/")) else { return nil }
            let ext = (app as NSString).pathExtension.lowercased()
            if ["yaml","yml"].contains(ext) {
                guard parts[depth] == "data", !filename.hasPrefix("_") else { return nil }
            }
            path = "APPS/" + app
        }
        let url = library.folder.appending(path:path,directoryHint:.notDirectory)
        guard let type = Self.types[url.pathExtension.lowercased()] else { return nil }
        let media = type.hasPrefix("video/") || type.hasPrefix("audio/")
        guard let file = try? Library.regularFile(url,limit:media ? .max : 32 << 20),
              let size = try? file.seekToEnd(), (try? file.seek(toOffset:0)) != nil else { return nil }
        return Asset(type:type,file:file,size:Int(size))
    }

    // Single byte ranges, including open-ended and suffix requests from WebKit media players.
    static func byteRange(_ header: String, size: Int) -> Range<Int>? {
        guard size > 0, header.hasPrefix("bytes=") else { return nil }
        let bounds = header.dropFirst(6).split(separator:"-",omittingEmptySubsequences:false)
        guard bounds.count == 2 else { return nil }
        if bounds[0].isEmpty {
            guard let count = Int(bounds[1]), count > 0 else { return nil }
            return max(0,size-count)..<size
        }
        guard let start = Int(bounds[0]), start >= 0, start < size else { return nil }
        if bounds[1].isEmpty { return start..<size }
        guard let end = Int(bounds[1]), end >= start else { return nil }
        return start..<(min(size-1,end)+1)
    }

    func accept(_ connection: NWConnection) {
        let queue = DispatchQueue.global(qos:.userInitiated)
        connection.start(queue:queue)
        let timeout = Task { [weak connection] in
            do { try await Task.sleep(for:.seconds(10)); connection?.cancel() } catch {}
        }
        receive(connection, Data(), timeout:timeout)
    }

    private func receive(_ connection: NWConnection, _ previous: Data, timeout:Task<Void,Never>) {
        connection.receive(minimumIncompleteLength:1, maximumLength:16384 - previous.count) { data, _, done, error in
            guard let data, !data.isEmpty, error == nil else { connection.cancel(); return }
            let request = previous + data
            if request.range(of:Data("\r\n\r\n".utf8)) != nil {
                timeout.cancel()
                let headers = String(decoding:request,as:UTF8.self).components(separatedBy:"\r\n")
                respond(connection, headers)
            } else if done || request.count >= 16384 {
                connection.cancel()
            } else {
                receive(connection, request, timeout:timeout)
            }
        }
    }

    private func respond(_ connection: NWConnection, _ headers: [String]) {
        let fields = headers[0].split(separator:" ")
        let head = fields.first == "HEAD"
        func send(_ status: String, file: FileHandle? = nil, length: Int = 0, extra: [String] = []) {
            let lines = ["HTTP/1.1 \(status)", "Content-Length: \(length)", "Cache-Control: no-store",
                         "Connection: close", "X-Content-Type-Options: nosniff", "Referrer-Policy: no-referrer",
                         "Cross-Origin-Resource-Policy: same-origin"] + extra + ["", ""]
            let header = Data(lines.joined(separator:"\r\n").utf8)
            connection.send(content:header,completion:.contentProcessed { error in
                guard error == nil, !head, let file else { connection.cancel(); return }
                Self.stream(file,remaining:length,to:connection)
            })
        }
        let host = callbackOnly.map { "localhost:\($0.port)" } ?? "127.0.0.1:\(library.port)"
        let hosts = headers.filter { $0.lowercased().hasPrefix("host:") }
        guard fields.count == 3, hosts.count == 1,
              hosts[0].dropFirst(5).trimmingCharacters(in:.whitespaces) == host else {
            return send("400 Bad Request")
        }
        guard head || fields[0] == "GET" else { return send("405 Method Not Allowed") }
        guard let asset = asset(String(fields[1])) else { return send("404 Not Found") }
        var extra = ["Content-Type: \(asset.type)", "Accept-Ranges: bytes"]
        if !head, let range = headers.first(where:{ $0.lowercased().hasPrefix("range:") }) {
            guard let bytes = Self.byteRange(range.dropFirst(6).trimmingCharacters(in:.whitespaces),size:asset.size),
                  (try? asset.file.seek(toOffset:UInt64(bytes.lowerBound))) != nil else {
                return send("416 Range Not Satisfiable",extra:["Content-Range: bytes */\(asset.size)"])
            }
            extra.append("Content-Range: bytes \(bytes.lowerBound)-\(bytes.upperBound-1)/\(asset.size)")
            send("206 Partial Content",file:asset.file,length:bytes.count,extra:extra)
        } else { send("200 OK",file:asset.file,length:asset.size,extra:extra) }
    }

    private static func stream(_ file: FileHandle, remaining: Int, to connection: NWConnection) {
        guard remaining > 0, let bytes = try? file.read(upToCount:min(remaining,256 << 10)),
              !bytes.isEmpty else { connection.cancel(); return }
        connection.send(content:bytes,completion:.contentProcessed { error in
            guard error == nil else { connection.cancel(); return }
            stream(file,remaining:remaining-bytes.count,to:connection)
        })
    }
}
