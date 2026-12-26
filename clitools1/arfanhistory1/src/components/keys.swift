enum Key: Equatable {
    case up, down, pageUp, pageDown, oldest, newest
    case enter, tab, cancel, backspace, deleteWord, clear
    case delete
    case text(String)
    /// Pasted text, kept apart so that it can never answer a question.
    case pasted(String)
    case ignored
}

/// Turns terminal bytes into keys. It takes no byte beyond the key it returns, so anything typed after Enter stays
/// in the terminal for the next program to read.
struct KeyReader {
    /// The next byte, or nil if none arrives in time. No timeout means wait.
    let byte: (_ timeout: Int?) -> UInt8?
    var pasting = false

    init(byte: @escaping (_ timeout: Int?) -> UInt8?) { self.byte = byte }

    /// Nil means the terminal is gone, or a signal needs attention.
    mutating func next() -> Key? {
        guard let first = byte(nil) else { return nil }
        if first == 0x1B { return escape() }
        if pasting {
            if first < 0x20 { return .pasted(" ") }
            if case .text(let text) = utf8(first) { return .pasted(text) }
            return .ignored
        }
        switch first {
        case 0x0D, 0x0A: return .enter
        case 0x09: return .tab
        case 0x03, 0x07: return .cancel
        case 0x04: return .delete
        case 0x08, 0x7F: return .backspace
        case 0x10: return .up
        case 0x0E: return .down
        case 0x15: return .clear
        case 0x17: return .deleteWord
        case 0..<0x20: return .ignored
        case 0x20..<0x80: return .text(String(UnicodeScalar(first)))
        default: return utf8(first)
        }
    }

    private func utf8(_ first: UInt8) -> Key {
        let length = first >= 0xF5 ? 1 : first >= 0xF0 ? 4 : first >= 0xE0 ? 3 : first >= 0xC0 ? 2 : 1
        var bytes = [first]
        while bytes.count < length, let more = byte(50) { bytes.append(more) }
        let text = String(decoding: bytes, as: UTF8.self)
        return text.contains("\u{FFFD}") ? .ignored : .text(text)
    }

    private mutating func escape() -> Key {
        // A lone Esc and the start of an arrow key look the same until more bytes do or don't follow.
        guard let kind = byte(50) else { return pasting ? .ignored : .cancel }
        if kind == 0x1B { return .cancel }
        if kind == 0x7F { return .deleteWord }
        guard kind == 0x5B || kind == 0x4F else { return .ignored }
        var parameters = ""
        while let next = byte(50) {
            if next < 0x40 {
                parameters.unicodeScalars.append(UnicodeScalar(next))
                continue
            }
            switch (next, parameters) {
            case (0x41, _): return .up
            case (0x42, _): return .down
            case (0x48, _), (0x7E, "1"), (0x7E, "7"): return .oldest
            case (0x46, _), (0x7E, "4"), (0x7E, "8"): return .newest
            case (0x7E, "5"): return .pageUp
            case (0x7E, "6"): return .pageDown
            case (0x7E, "200"): pasting = true; return .ignored
            case (0x7E, "201"): pasting = false; return .ignored
            default: return .ignored
            }
        }
        return .ignored
    }
}
