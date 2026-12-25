import Foundation
import Darwin

final class LauncherServer {
    private let source: DispatchSourceRead

    /// The lock stays held through cleanup, including when a second copy starts.
    init(handle: @escaping @MainActor (LauncherRequest) throws -> Data) throws {
        let directory = LauncherSocket.directory
        guard mkdir(directory, 0o700) == 0 || errno == EEXIST else { throw LauncherSocket.ioError }
        try LauncherSocket.checkDirectory()
        let lock = open(directory + "/lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_EXLOCK | O_NONBLOCK, 0o600)
        guard lock >= 0 else { throw ControlError("busy", "Cannot lock launcher socket.") }
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        let path = LauncherSocket.path
        do {
            guard listener >= 0, fcntl(listener, F_SETFD, FD_CLOEXEC) == 0,
                  fcntl(listener, F_SETFL, O_NONBLOCK) == 0 else { throw LauncherSocket.ioError }
            var info = stat()
            if lstat(path, &info) == 0 {
                guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == getuid(),
                      unlink(path) == 0 else { throw LauncherSocket.ioError }
            }
            guard try LauncherSocket.address({ bind(listener, $0, $1) }) == 0,
                  chmod(path, 0o600) == 0, listen(listener, 8) == 0 else { throw LauncherSocket.ioError }
        } catch {
            if listener >= 0 { close(listener) }
            close(lock)
            throw error
        }

        // Serialize bounded socket I/O off the UI thread. Only the model work needs MainActor.
        source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: DispatchQueue(label: "launcher.control"))
        source.setCancelHandler {
            close(listener)
            unlink(path)
            close(lock)
        }
        source.setEventHandler {
            let fd = accept(listener, nil, nil)
            guard fd >= 0 else { return }
            defer { close(fd) }
            do {
                guard fcntl(fd, F_SETFL, 0) == 0 else { return }
                try LauncherSocket.configure(fd)
                try LauncherSocket.verifyPeer(fd)
                let input = try LauncherSocket.receive(fd, limit: LauncherSocket.maximumRequest)
                let request = try JSONDecoder().decode(LauncherRequest.self, from: input)
                let output = try DispatchQueue.main.sync { try handle(request) }
                try LauncherSocket.write(output, to: fd)
            } catch {
                try? LauncherSocket.write(ControlError.response(error), to: fd)
            }
        }
        source.resume()
    }

    deinit { source.cancel() }
}
