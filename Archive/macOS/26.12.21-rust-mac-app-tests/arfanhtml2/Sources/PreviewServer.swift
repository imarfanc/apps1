import Foundation

extension PreviewServer {
    var base: URL { URL(string: "http://127.0.0.1:\(port)/")! }
    // Rust's protocol identifier differs from its display name.
    var identity: String { self == .python ? libraryName : "htmls1" }
    var endpoint: URL { base.appendingPathComponent("catalog.json") }

    enum Failure: LocalizedError {
        case offline, occupied, invalid, unavailable
        var errorDescription: String? {
            switch self {
            case .offline: return "Start the selected library in Rex and press ⌘R."
            case .occupied: return "Another service answered on the selected port. Check the server in Rex and press ⌘R."
            case .invalid: return "The catalog is missing or invalid. Check the selected server in Rex and press ⌘R."
            case .unavailable: return "Couldn’t reach the selected catalog. Check the server in Rex and press ⌘R."
            }
        }
    }

    func isPage(_ address: URL) -> Bool {
        guard address.scheme == base.scheme, address.host == base.host, address.port == base.port,
              address.user == nil, address.password == nil,
              let path = address.path(percentEncoded: true).removingPercentEncoding,
              path.hasPrefix("/HTML/"), path.range(of: "%[0-9A-Fa-f]{2}", options: .regularExpression) == nil, !path.contains("\\"), !path.contains("\0"),
              !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { return false }
        return true
    }

    func resolve(_ path: String) -> URL? {
        guard path.hasPrefix("/HTML/"), !path.contains("?"), !path.contains("#"),
              let decoded = path.removingPercentEncoding, !decoded.contains("\\"),
              !decoded.split(separator: "/").contains(where: { $0.hasPrefix(".") }),
              let address = URL(string: path, relativeTo: base)?.absoluteURL, isPage(address) else { return nil }
        return address
    }

    private final class LocalOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func catalog() async throws -> Catalog {
        let session = URLSession(configuration: .ephemeral, delegate: LocalOnly(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let request = URLRequest(url: endpoint,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let data: Data, response: URLResponse
        do {
            let (bytes, reply) = try await session.bytes(for: request)
            let limit = 8 * 1024 * 1024
            guard reply.expectedContentLength <= limit else { throw Failure.invalid }
            var buffer = Data()
            for try await byte in bytes {
                guard buffer.count < limit else { throw Failure.invalid }
                buffer.append(byte)
            }
            (data, response) = (buffer, reply)
        } catch let failure as Failure { throw failure }
        catch let error as URLError where error.code == .cannotConnectToHost { throw Failure.offline }
        catch { throw Failure.unavailable }
        return try checkedCatalog(data, response: response)
    }

    func checkedCatalog(_ data: Data, response: URLResponse) throws -> Catalog {
        guard let http = response as? HTTPURLResponse, http.url == endpoint,
              http.value(forHTTPHeaderField: "X-Preview") == identity else { throw Failure.occupied }
        guard http.statusCode == 200, http.mimeType == "application/json" else { throw Failure.invalid }
        return try Catalog.decode(data, from: self)
    }

    // The only process started on behalf of the library, after a native confirmation.
    func launch() async throws -> Catalog {
        // The server may have started while the confirmation was open.
        do { return try await catalog() } catch Failure.offline {}
        let script = root.appendingPathComponent(scriptName)
        guard self != .rust || FileManager.default.isExecutableFile(atPath: script.path),
              script.resolvingSymlinksInPath().path == script.path,
              (try? script.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
            throw NSError(domain: libraryName, code: 1, userInfo: [NSLocalizedDescriptionKey:
                "Rex needs a local \(scriptName) in \(folder). Check access to your Documents folder."])
        }
        if let error = Rex.run(serverCommand, in: root) {
            throw NSError(domain: libraryName, code: 2, userInfo: [NSLocalizedDescriptionKey: error])
        }
        for _ in 0..<(self == .rust ? 240 : 24) {
            try await Task.sleep(nanoseconds: 250_000_000)
            do { return try await catalog() } catch Failure.offline { continue }
        }
        throw Failure.unavailable
    }
}
