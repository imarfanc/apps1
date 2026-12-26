import Darwin

/// Deletes commands from a zsh history file. Every other byte stays as it was, times and all.
enum HistoryFile {
    enum Failure: Error { case busy, unusable }

    /// The command stored in one record: lines joined, the time prefix gone and zsh's own byte escapes undone.
    static func command(_ record: ArraySlice<UInt8>) -> [UInt8] {
        var text = record
        if text.last == 0x0A { text = text.dropLast() }
        let colon: UInt8 = 0x3A, backslash: UInt8 = 0x5C, space: UInt8 = 0x20
        if text.first == colon {
            // ": time:duration;command"
            guard let end = text.firstIndex(of: 0x3B) else { return [] }
            text = text[(end + 1)...]
        } else if text.first == backslash, text.dropFirst().first == colon {
            text = text.dropFirst()
        }
        // zsh adds a space after a final backslash, so that it doesn't join the next line.
        if text.last == space, text.last(where: { $0 != space }) == backslash { text = text.dropLast() }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.count)
        var index = text.startIndex
        while index < text.endIndex {
            let byte = text[index]
            let next = index + 1 < text.endIndex ? text[index + 1] : nil
            if byte == backslash, next == 0x0A {
                bytes.append(0x0A)
                index += 2
            } else if byte == 0x83, let next {
                bytes.append(next ^ 0x20)
                index += 2
            } else {
                bytes.append(byte)
                index += 1
            }
        }
        return bytes
    }

    /// Splits a file into records. A line ending in a backslash continues on the next one.
    static func records(_ bytes: [UInt8]) -> [ArraySlice<UInt8>] {
        var records: [ArraySlice<UInt8>] = []
        var start = 0
        for index in bytes.indices where bytes[index] == 0x0A && (index == start || bytes[index - 1] != 0x5C) {
            records.append(bytes[start...index])
            start = index + 1
        }
        if start < bytes.count { records.append(bytes[start...]) }
        return records
    }

    static func removing(_ command: [UInt8], from bytes: [UInt8]) -> (kept: [UInt8], removed: Int, left: Int) {
        var kept: [UInt8] = []
        kept.reserveCapacity(bytes.count)
        var removed = 0, left = 0
        for record in records(bytes) {
            if self.command(record) == command {
                removed += 1
            } else {
                kept += record
                left += 1
            }
        }
        return (kept, removed, left)
    }

    /// Rewrites the file without the command, and adds the commands from `extra` if that file exists.
    /// Returns how many copies the file held, and how many commands it holds now.
    static func delete(_ command: [UInt8], from path: String, adding extra: String?) throws(Failure) -> (removed: Int, left: Int) {
        let lock = path + ".LOCK"
        try acquire(lock)
        defer { unlink(lock) }

        // Follow links, so a history file kept elsewhere stays there.
        let resolved = realpath(path, nil)
        defer { free(resolved) }
        let target = resolved.map { String(cString: $0) } ?? path
        let fd = open(target, O_RDWR | O_CLOEXEC | O_NONBLOCK)
        if fd < 0, errno != ENOENT { throw .unusable }
        defer { if fd >= 0 { close(fd) } }
        var original: [UInt8] = []
        if fd >= 0 {
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw .unusable }
            // For shells using hist_fcntl_lock.
            var region = flock(l_start: 0, l_len: 0, l_pid: 0, l_type: Int16(F_WRLCK), l_whence: Int16(SEEK_SET))
            if fcntl(fd, F_SETLK, &region) != 0, errno == EAGAIN || errno == EACCES { throw .busy }
            guard let bytes = readAll(fd) else { throw .unusable }
            original = bytes
        }
        var (kept, removed, left) = removing(command, from: original)
        if let extra, let bytes = contents(extra) {
            let (added, _, count) = removing(command, from: bytes)
            left += count
            if !added.isEmpty, let last = kept.last, last != 0x0A { kept.append(0x0A) }
            kept += added
        }
        if kept == original { return (removed, left) }

        // Written in full beside the file and then swapped in, so a crash leaves the old file or the new one.
        var draft = Array((target + ".XXXXXX").utf8CString)
        let output = mkstemp(&draft)
        guard output >= 0 else { throw .unusable }
        defer { close(output) }
        // Permissions, owner and attributes carry over. Without them, better to leave the file alone.
        let isReady = (fd < 0 || fcopyfile(fd, output, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0)
            && writeAll(output, kept) && fsync(output) == 0
        guard isReady, rename(draft, target) == 0 else {
            unlink(draft)
            throw .unusable
        }
        return (removed, left)
    }

    /// The same lock zsh takes: a link beside the file. It is never broken here, only waited for.
    private static func acquire(_ lock: String) throws(Failure) {
        var host = [CChar](repeating: 0, count: 256)
        gethostname(&host, 255)
        let owner = "/pid-\(getpid())/host-" + String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        for attempt in 0..<40 {
            if attempt > 0 { usleep(50_000) }
            if symlink(owner, lock) == 0 { return }
            if errno != EEXIST { throw .unusable }
        }
        throw .busy
    }

    static func contents(_ path: String) -> [UInt8]? {
        let fd = open(path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        return readAll(fd)
    }
}

func readAll(_ fd: Int32) -> [UInt8]? {
    var bytes: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 1 << 16)
    while true {
        let count = read(fd, &chunk, chunk.count)
        if count > 0 { bytes += chunk[..<count] } else if count == 0 { return bytes } else if errno != EINTR { return nil }
    }
}

func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
    var rest = bytes[...]
    while !rest.isEmpty {
        let count = rest.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        if count > 0 { rest = rest.dropFirst(count) } else if errno != EINTR { return false }
    }
    return true
}
