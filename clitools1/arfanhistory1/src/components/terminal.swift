import Darwin

/// Signals arrive as bytes here, so waiting for a key also waits for them.
private nonisolated(unsafe) var signalPipe: [Int32] = [-1, -1]

/// Draws a panel below the cursor and always leaves the cursor where it was, so a shell can repaint from that spot.
final class Terminal {
    private let fd: Int32
    private var original = termios()
    private(set) var interrupted = false
    private(set) var resized = false

    init?() {
        fd = open("/dev/tty", O_RDWR | O_CLOEXEC)
        guard fd >= 0, tcgetattr(fd, &original) == 0, pipe(&signalPipe) == 0 else { return nil }
        for end in signalPipe { _ = fcntl(end, F_SETFL, O_NONBLOCK) }
        for number in [SIGWINCH, SIGINT, SIGTERM, SIGHUP] {
            signal(number) { number in
                var byte = UInt8(number)
                let saved = errno
                _ = write(signalPipe[1], &byte, 1)
                errno = saved
            }
        }
        var raw = original
        cfmakeraw(&raw)
        // Drain rather than flush, so keys typed while the panel opens are kept.
        guard tcsetattr(fd, TCSADRAIN, &raw) == 0 else { return nil }
    }

    var size: (rows: Int, columns: Int) {
        var size = winsize()
        guard ioctl(fd, TIOCGWINSZ, &size) == 0, size.ws_col > 0, size.ws_row > 0 else { return (24, 80) }
        return (Int(size.ws_row), Int(size.ws_col))
    }

    func draw(_ lines: [String]) {
        // One write per frame, with wrapping off so an unexpected character width can't push the panel down.
        var frame = "\u{1B}[?2026h\u{1B}[?25l\u{1B}[?7l"
        // Index moves down in the same column and scrolls at the bottom, which makes room without losing the spot.
        frame += String(repeating: "\u{1B}D", count: lines.count) + "\u{1B}[\(lines.count)A"
        frame += "\u{1B}7\r\u{1B}[1B\u{1B}[J" + lines.joined(separator: "\r\u{1B}[1B")
        frame += "\u{1B}8\u{1B}[?7h\u{1B}[?2026l"
        send(frame)
    }

    /// Hands the terminal back. The panel can stay on screen for a program about to draw over it.
    func close(keepingPanel: Bool = false) {
        if !keepingPanel { send("\u{1B}7\r\u{1B}[1B\u{1B}[J\u{1B}8\u{1B}[0m\u{1B}[?25h") }
        tcsetattr(fd, TCSADRAIN, &original)
    }

    var hasInput: Bool { wait(0) }

    /// Reads one byte. Nil on timeout, a signal or a closed terminal.
    func byte(_ timeout: Int?) -> UInt8? {
        guard wait(timeout) else { return nil }
        var byte: UInt8 = 0
        if read(fd, &byte, 1) == 1 { return byte }
        interrupted = true
        return nil
    }

    func takeResize() -> Bool {
        defer { resized = false }
        return resized
    }

    /// True when a key is waiting. Uses select because poll does not work on /dev/tty in macOS.
    private func wait(_ timeout: Int?) -> Bool {
        while true {
            var set = fd_set()
            withUnsafeMutableBytes(of: &set) { bits in
                for fd in [Int(fd), Int(signalPipe[0])] { bits[fd / 8] |= 1 << (fd % 8) }
            }
            var limit = timeval(tv_sec: 0, tv_usec: Int32((timeout ?? 0) * 1000))
            let ready = timeout == nil ? select(max(fd, signalPipe[0]) + 1, &set, nil, nil, nil)
                : select(max(fd, signalPipe[0]) + 1, &set, nil, nil, &limit)
            if ready < 0 {
                if errno == EINTR { continue }
                interrupted = true
                return false
            }
            if ready == 0 { return false }
            var number: UInt8 = 0
            var signalled = false
            while read(signalPipe[0], &number, 1) == 1 {
                signalled = true
                if Int32(number) == SIGWINCH { resized = true } else { interrupted = true }
            }
            // Mid-key, finish the key first. The caller sees the flags after it.
            if signalled {
                if timeout == nil || interrupted { return false }
                continue
            }
            return true
        }
    }

    private func send(_ text: String) {
        var bytes = Array(text.utf8)[...]
        while !bytes.isEmpty {
            let count = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if count > 0 { bytes = bytes.dropFirst(count) } else if errno != EINTR { return }
        }
    }
}
