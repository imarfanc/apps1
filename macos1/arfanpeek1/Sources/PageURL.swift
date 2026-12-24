import Foundation

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Turns what someone types into a page address. Built into both the app and the CLI.
enum PageURL {
    static func parse(_ typed: String, in folder: String = NSHomeDirectory()) throws -> URL {
        let text = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { throw Problem("Give a URL or an HTML file.") }
        if text.contains("://") {
            guard let url = URL(string:text), let scheme = url.scheme?.lowercased() else { throw Problem("\(text) is not a URL.") }
            if scheme == "file" { return try file(url.path) }
            guard ["http","https"].contains(scheme), url.host?.isEmpty == false else { throw Problem("Only http, https and file pages can be opened.") }
            return url
        }
        let expanded = (text as NSString).expandingTildeInPath
        let path = expanded.hasPrefix("/") ? expanded : folder + "/" + expanded
        let looksLikeFile = "/~.".contains(text.first!) || [".html",".htm",".xhtml",".svg"].contains { text.lowercased().hasSuffix($0) && !text.contains(":") }
        if looksLikeFile || FileManager.default.fileExists(atPath:path) { return try file(path) }
        // ":8000" is short for localhost:8000.
        let address = text.hasPrefix(":") ? "localhost" + text : text
        guard let host = URL(string:"http://" + address)?.host?.lowercased(), !host.isEmpty else { throw Problem("\(text) is not a URL or a file.") }
        // Development servers rarely have TLS: names without a dot, IP addresses and .local names use http.
        let local = !host.contains(".") || host.contains(":") || host.hasSuffix(".local") || host.hasSuffix(".localhost")
            || host.allSatisfy { $0.isNumber || $0 == "." }
        guard let url = URL(string:(local ? "http://" : "https://") + address) else { throw Problem("\(text) is not a URL.") }
        return url
    }

    private static func file(_ path: String) throws -> URL {
        var url = URL(fileURLWithPath:path).standardizedFileURL
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath:url.path, isDirectory:&isFolder) else { throw Problem("There is no file at \(url.path).") }
        if isFolder.boolValue {
            url.appendPathComponent("index.html")
            guard FileManager.default.fileExists(atPath:url.path) else { throw Problem("There is no index.html in \(path).") }
        }
        return url
    }
}
