import Darwin

/// One command from zsh history. `id` is its zsh event number.
struct Entry {
    let id: Int
    let raw: [UInt8]
    let folded: [UInt8]
    /// When it ran, in seconds since 1970. Nil when zsh doesn't really know.
    var time: Int? = nil
    /// How many times it is in the history.
    var copies = 1
}

/// Lowercased UTF-8, so filtering ignores case.
func fold(_ bytes: [UInt8]) -> [UInt8] {
    if bytes.allSatisfy({ $0 < 0x80 }) {
        return bytes.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 0x20 : $0 }
    }
    return Array(String(decoding: bytes, as: UTF8.self).lowercased().utf8)
}

/// Reads the output of `fc -l -t %s`, after a first line about the shell.
/// zsh gives a command saved without a time the moment it loaded the history file. The first line holds when the shell
/// started, when loading was surely over, and the number of the first command run after that. A loaded command with a
/// time between the two is not known to be real and is left out. Without the third value, every command counts as loaded.
func parseTimes(_ text: ArraySlice<UInt8>) -> [Int: Int] {
    var times: [Int: Int] = [:]
    var loading: ClosedRange<Int>?
    var firstLive = Int.max
    for line in text.split(separator: 0x0A) {
        var rest = line
        func number() -> Int? {
            rest = rest.drop { $0 == 0x20 }
            let digits = rest.prefix { $0 >= 0x30 && $0 <= 0x39 }
            rest = rest.dropFirst(digits.count)
            // A star marks a command from another shell.
            if rest.first == 0x2A { rest = rest.dropFirst() }
            guard !digits.isEmpty, digits.count < 16, rest.isEmpty || rest.first == 0x20 else { return nil }
            return digits.reduce(0) { $0 * 10 + Int($1 - 0x30) }
        }
        guard let first = number(), let second = number() else {
            if loading == nil { return [:] }
            continue
        }
        if let loading {
            if second > 0, first >= firstLive || !loading.contains(second) { times[first] = second }
        } else {
            guard first <= second else { return [:] }
            loading = first...second
            if let live = number(), live > 0 { firstLive = live }
        }
    }
    return times
}

/// A short age such as 5m, 3h or 2mo. Nil when the time is unknown or in the future.
func age(_ time: Int?, now: Int) -> String? {
    guard let time, time <= now else { return nil }
    let seconds = now - time
    let days = seconds / 86400
    if seconds < 60 { return "\(seconds)s" }
    if seconds < 3600 { return "\(seconds / 60)m" }
    if days < 1 { return "\(seconds / 3600)h" }
    if days < 30 { return "\(days)d" }
    if days < 365 { return "\(min(11, days / 30))mo" }
    return "\(days / 365)y"
}

/// The plugin sends NUL-terminated records: times, the text at the prompt, then event number and command pairs in any
/// order. Returns nil when that shape is broken.
func parseInput(_ input: [UInt8]) -> (query: String, entries: [Entry])? {
    guard input.last == 0 else { return nil }
    let records = input.dropLast().split(separator: 0, omittingEmptySubsequences: false)
    guard records.count >= 2, records.count % 2 == 0 else { return nil }
    let times = parseTimes(records[0])
    var pairs: [(id: Int, raw: [UInt8])] = []
    pairs.reserveCapacity(records.count / 2)
    for index in stride(from: 2, to: records.count, by: 2) {
        guard let id = Int(String(decoding: records[index], as: UTF8.self)) else { return nil }
        pairs.append((id, Array(records[index + 1])))
    }
    pairs.sort { $0.id > $1.id }
    // Newest first, so the first copy of a repeated command is the one to keep.
    var seen = [[UInt8]: Int](minimumCapacity: pairs.count)
    var entries: [Entry] = []
    for pair in pairs where !pair.raw.allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0A }) {
        if let first = seen[pair.raw] {
            entries[first].copies += 1
        } else {
            seen[pair.raw] = entries.count
            entries.append(Entry(id: pair.id, raw: pair.raw, folded: fold(pair.raw), time: times[pair.id]))
        }
    }
    return (String(decoding: records[1], as: UTF8.self), entries)
}

func queryTerms(_ query: String) -> [String] {
    query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
}

/// Indexes of the entries that contain every term, in the order given.
func filter(_ entries: [Entry], _ query: String) -> [Int] {
    let terms = queryTerms(query).map { Array($0.utf8) }
    if terms.isEmpty { return Array(entries.indices) }
    return entries.indices.filter { index in
        entries[index].folded.withUnsafeBytes { text in
            terms.allSatisfy { memmem(text.baseAddress, text.count, $0, $0.count) != nil }
        }
    }
}
