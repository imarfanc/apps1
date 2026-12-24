import Darwin
import Foundation

/// The line between the arfanpeek command and the app: a Unix socket only this Mac user can open.
/// One line of JSON in, one line of JSON back. Built into both. Modelled on ArfanTerminal1's ControlSocket.
enum ControlSocket {
    /// Holds control.sock and shots/. Tests set ARFANPEEK_HOME to stay away from the real app.
    static var home: URL {
        if let given = ProcessInfo.processInfo.environment["ARFANPEEK_HOME"], !given.isEmpty { return URL(fileURLWithPath:given) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/ArfanPeek1")
    }
    static var path: String { home.appendingPathComponent("control.sock").path }

    /// Calls bind or connect with the socket's address.
    private static func with(_ path: String, _ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Bool {
        var address = sockaddr_un()
        let bytes = Array(path.utf8), size = socklen_t(MemoryLayout<sockaddr_un>.size)
        guard bytes.count < MemoryLayout.size(ofValue:address.sun_path) else { return false }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of:&address.sun_path) { $0.copyBytes(from:bytes) }
        return withUnsafePointer(to:&address) { $0.withMemoryRebound(to:sockaddr.self, capacity:1) { call($0, size) } } == 0
    }

    private static func options(_ socket: Int32, timeout: Int) {
        var wait = timeval(tv_sec:timeout, tv_usec:0), on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func write(_ socket: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let count = Darwin.write(socket, raw.baseAddress! + sent, raw.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }

    private static func readLine(_ socket: Int32) -> Data? {
        var line = Data(), buffer = [UInt8](repeating:0, count:65536)
        while true {
            let count = Darwin.read(socket, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            if let end = buffer[..<count].firstIndex(of:10) { return line + buffer[..<end] }
            line.append(contentsOf:buffer[..<count])
        }
    }

    /// nil when nothing is listening. An empty answer means the app stopped or took too long.
    static func send(_ request: Data, timeout: Int) -> Data? {
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { return nil }
        defer { close(socket) }
        options(socket, timeout:timeout)
        guard with(path, { connect(socket, $0, $1) }) else { return nil }
        guard write(socket, request + [10]) else { return Data() }
        return readLine(socket) ?? Data()
    }

    /// Listens until the app quits. False when another copy already listens or the socket can't be made.
    static func serve(_ handle: @escaping @MainActor @Sendable (Data) async -> Data) -> Bool {
        if send(Data(#"{"op":"ping"}"#.utf8), timeout:2) != nil { return false }
        try? FileManager.default.createDirectory(at:home, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        unlink(path)
        let listener = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { return false }
        let mask = umask(0o077)
        let bound = with(path) { bind(listener, $0, $1) }
        umask(mask)
        guard bound, listen(listener, 16) == 0 else { close(listener); return false }
        Thread.detachNewThread {
            while true {
                let client = accept(listener, nil, nil)
                if client < 0 { if errno == EINTR || errno == ECONNABORTED { continue }; return }
                DispatchQueue.global(qos:.userInitiated).async {
                    var user: uid_t = 0, group: gid_t = 0
                    options(client, timeout:10)
                    guard getpeereid(client, &user, &group) == 0, user == getuid(), let line = readLine(client) else { close(client); return }
                    Task {
                        _ = write(client, await handle(line) + [10])
                        close(client)
                    }
                }
            }
        }
        return true
    }
}
