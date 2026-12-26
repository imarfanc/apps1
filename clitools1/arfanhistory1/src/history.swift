import Darwin

/// One command from zsh history. `id` is its zsh event number.
struct Entry {
    let id: Int
    let raw: [UInt8]
    let folded: [UInt8]
}

/// Lowercased UTF-8, so filtering ignores case.
func fold(_ bytes: [UInt8]) -> [UInt8] {
    if bytes.allSatisfy({ $0 < 0x80 }) {
        return bytes.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 0x20 : $0 }
    }
    return Array(String(decoding: bytes, as: UTF8.self).lowercased().utf8)
}

/// The plugin sends NUL-terminated records: the text at the prompt, then event number and command pairs in any order.
/// Returns nil when that shape is broken.
func parseInput(_ input: [UInt8]) -> (query: String, entries: [Entry])? {
    guard input.last == 0 else { return nil }
    let records = input.dropLast().split(separator: 0, omittingEmptySubsequences: false)
    guard records.count % 2 == 1 else { return nil }
    var pairs: [(id: Int, raw: [UInt8])] = []
    pairs.reserveCapacity(records.count / 2)
    for index in stride(from: 1, to: records.count, by: 2) {
        guard let id = Int(String(decoding: records[index], as: UTF8.self)) else { return nil }
        pairs.append((id, Array(records[index + 1])))
    }
    pairs.sort { $0.id > $1.id }
    // Newest first, so the first copy of a repeated command is the one to keep.
    var seen = Set<[UInt8]>(minimumCapacity: pairs.count)
    var entries: [Entry] = []
    for pair in pairs where !pair.raw.allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0A }) {
        if seen.insert(pair.raw).inserted {
            entries.append(Entry(id: pair.id, raw: pair.raw, folded: fold(pair.raw)))
        }
    }
    return (String(decoding: records[0], as: UTF8.self), entries)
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
