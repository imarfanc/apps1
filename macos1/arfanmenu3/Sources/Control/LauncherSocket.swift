import Foundation
import Darwin

struct ControlError: Error, Codable {
    let code: String
    let message: String
    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }

    static func response(_ error: Error) -> Data {
        let failure = error as? ControlError ?? ControlError("invalidRequest", "Invalid control request or plan.")
        return try! JSONEncoder().encode(failure)
    }
}

/// One JSON request and response per connection, each terminated by EOF.
struct LauncherRequest: Codable {
    enum Command: String, Codable {
        // Keep the original v1 wire names for inspect and batch plans.
        case inspect, preview, apply
        case pin = "launcher pin", unpin = "launcher unpin", hide = "launcher hide", unhide = "launcher unhide"
        case move = "launcher move", sort = "launcher sort", assign = "launcher assign", unassign = "launcher unassign"
        case openSettings = "settings open"
        case addAction = "palette add-action", addDivider = "palette add-divider", addSpacer = "palette add-spacer"
        case removeItem = "palette remove"
        case palette = "palette inspect", enable = "palette enable", disable = "palette disable"
        case clipboard = "clipboard inspect", list = "clipboard list", get = "clipboard get", copy = "clipboard copy"
        case pinItem = "clipboard pin", unpinItem = "clipboard unpin", trash = "clipboard trash", restore = "clipboard restore"
        case screenshots = "screenshots inspect", take = "screenshots take", reveal = "screenshots reveal"

        var argumentCount: Int {
            switch self {
            case .inspect, .preview, .apply, .sort, .palette, .clipboard, .list, .screenshots: return 0
            case .move, .assign, .removeItem: return 2
            case .addAction: return 4
            default: return 1
            }
        }
    }
    static let settingsRoutes = ["settings": "settings", "app-palette": "appPalette", "app-switcher": "appSwitcher",
                                 "quick-panel": "quickPanel", "screenshots": "screenshots", "clipboard": "clipboard"]
    let version: Int
    let command: Command
    let plan: Data?
    var arguments: [String]?

    func validate() throws {
        guard version == 1 else { throw ControlError("version", "Unsupported protocol version.") }
        let args = arguments ?? []
        let validValues: Bool
        switch command {
        case .openSettings: validValues = args.count == 1 && Self.settingsRoutes[args[0]] != nil
        case .take: validValues = args == ["--interactive"]
        case .reveal: validValues = args == ["last"] || args == ["folder"]
        default: validValues = args.allSatisfy { !$0.isEmpty && $0.count <= 1024 && !$0.hasPrefix("--") }
        }
        guard args.count == command.argumentCount, validValues,
              plan == nil || command == .preview || command == .apply else {
            throw ControlError("invalidRequest", "Invalid command arguments.")
        }
    }
}

enum LauncherSocket {
    static let maximumPlan = 1024 * 1024
    static let maximumRequest = 2 * maximumPlan
    static let maximumResponse = 16 * maximumPlan

    #if SELFTEST
    static let testID = UUID(uuidString: ProcessInfo.processInfo.environment["LAUNCHER_TEST_ID"] ?? "") ?? UUID()
    #endif

    static let directory: String = {
        #if SELFTEST
        return "/private/tmp/arfanmenu3-test-\(getuid())-\(testID.uuidString)"
        #else
        return "/private/tmp/arfanmenu3-\(getuid())"
        #endif
    }()

    static func checkDirectory() throws {
        var info = stat()
        guard lstat(directory, &info) == 0, info.st_uid == getuid(),
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o777 == 0o700 else {
            throw ControlError("unavailable", "Missing or unsafe socket directory. Start ArfanMenu3 first.")
        }
    }

    static var path: String { directory + "/launcher.sock" }

    static func address(_ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var value = sockaddr_un()
        value.sun_family = sa_family_t(AF_UNIX)
        value.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: value.sun_path) else { throw ioError }
        withUnsafeMutableBytes(of: &value.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &value) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static let ioError = ControlError("transport", "Launcher socket failed or timed out. Inspect again before retrying.")

    static func configure(_ fd: Int32) throws {
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        var yes: Int32 = 1
        guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout.size(ofValue: yes))) == 0,
              setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 else { throw ioError }
    }

    static func verifyPeer(_ fd: Int32) throws {
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            throw ControlError("unauthorized", "Socket peer must have the same user ID.")
        }
    }

    static func receive(_ fd: Int32, limit: Int) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        let deadline = DispatchTime.now() + 5
        while DispatchTime.now() < deadline {
            let count = recv(fd, &buffer, buffer.count, 0)
            if count == 0 { return data }
            if count < 0 && errno == EINTR { continue }
            guard count > 0, data.count + count <= limit else { throw ioError }
            data.append(buffer, count: count)
        }
        throw ioError
    }

    static func write(_ data: Data, to fd: Int32) throws {
        let deadline = DispatchTime.now() + 5
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                guard DispatchTime.now() < deadline else { throw ioError }
                let n = send(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw ioError }
                offset += n
            }
        }
        guard shutdown(fd, SHUT_WR) == 0 else { throw ioError }
    }
}
