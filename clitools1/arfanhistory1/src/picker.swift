enum Outcome: Equatable {
    case open
    case cancelled
    case picked(Int)
}

/// What the panel shows and how keys change it. No terminal access, so tests can drive it directly.
struct Picker {
    static let maxRows = 8

    let entries: [Entry]
    let color: Bool
    private(set) var query: String
    /// Indexes into `entries`, newest first.
    private(set) var matches: [Int]
    private(set) var selected = 0
    private var offset = 0
    /// List rows on screen. Fixed by the history and terminal size, so the panel doesn't jump while filtering.
    private(set) var rows = 1

    init(entries: [Entry], query: String, color: Bool = true) {
        self.entries = entries
        self.query = query
        self.color = color
        matches = filter(entries, query)
    }

    mutating func resize(terminalRows: Int) {
        rows = max(1, min(Self.maxRows, entries.count, terminalRows - 4))
        scroll()
    }

    mutating func handle(_ key: Key) -> Outcome {
        switch key {
        case .up: move(1)
        case .down: move(-1)
        case .pageUp: move(rows)
        case .pageDown: move(-rows)
        case .oldest: move(matches.count)
        case .newest: move(-matches.count)
        case .enter:
            if !matches.isEmpty { return .picked(entries[matches[selected]].id) }
        case .cancel: return .cancelled
        case .backspace: if !query.isEmpty { search(String(query.dropLast())) }
        case .clear: search("")
        case .deleteWord:
            var rest = query[...]
            while rest.last?.isWhitespace == true { rest.removeLast() }
            while let last = rest.last, !last.isWhitespace { rest.removeLast() }
            search(String(rest))
        case .text(let text): search(query + text)
        case .ignored: break
        }
        return .open
    }

    private mutating func move(_ distance: Int) {
        selected = max(0, min(matches.count - 1, selected + distance))
        scroll()
    }

    private mutating func search(_ text: String) {
        query = text
        matches = filter(entries, text)
        selected = 0
        offset = 0
    }

    private mutating func scroll() {
        offset = max(0, min(offset, matches.count - rows))
        offset = max(min(offset, selected), selected - rows + 1)
    }

    // MARK: Drawing

    /// The panel's lines, oldest at the top and the filter last. None is wider than `width`.
    func lines(width: Int) -> [String] {
        let terms = queryTerms(query).map(Array.init)
        let newest = entries.first?.id ?? 0
        let numbers = width >= 32 ? max(3, String(newest - (entries.last?.id ?? 0) + 1).count) : 0
        var lines: [String] = []
        for row in (0..<rows).reversed() {
            let position = offset + row
            guard position < matches.count else {
                let empty = matches.isEmpty && row == 0
                lines.append(empty ? dim(clip("   no matches", width)) : "")
                continue
            }
            let entry = entries[matches[position]]
            let isSelected = position == selected
            var line = " "
            if numbers > 0 {
                let back = String(newest - entry.id + 1)
                line += dim(String(repeating: " ", count: numbers - back.count) + back) + " "
            }
            let room = width - (numbers > 0 ? numbers + 2 : 1) - 2
            line += isSelected ? accent("▌") + "\u{1B}[7m " : "  "
            line += command(entry.raw, terms: terms, room: room, selected: isSelected)
            lines.append(line + "\u{1B}[0m")
        }
        return lines + [filterLine(width: width)]
    }

    private func command(_ raw: [UInt8], terms: [[Character]], room: Int, selected: Bool) -> String {
        guard room > 0 else { return "" }
        let cells = fit(displayCells(String(decoding: raw.prefix(room * 16), as: UTF8.self)), room)
        let folded = cells.map { Character($0.text.lowercased()) }
        var marked = Set<Int>()
        for term in terms where term.count <= folded.count {
            for start in 0...(folded.count - term.count) where folded[start..<(start + term.count)].elementsEqual(term) {
                marked.formUnion(start..<(start + term.count))
            }
        }
        var line = ""
        for (index, cell) in cells.enumerated() {
            if marked.contains(index), !marked.contains(index - 1) { line += "\u{1B}[1;4m" }
            line += cell.text
            if marked.contains(index), !marked.contains(index + 1) { line += "\u{1B}[22;24m" }
        }
        if selected { line += String(repeating: " ", count: room - cells.reduce(0) { $0 + $1.width }) }
        return line
    }

    private func filterLine(width: Int) -> String {
        // Room for the largest count, so the line stays still while filtering.
        let total = String(entries.count), count = String(matches.count)
        var status = String(repeating: " ", count: total.count - count.count) + count + "/" + total
        for hint in ["  ⏎ edit", "  esc cancel"] where status.count + hint.count + 24 <= width { status += hint }
        if status.count + 12 > width { status = "" }
        // " / ", the cursor block and a space before the status.
        let room = max(0, width - status.count - 6)
        var cells = displayCells(query)
        var used = cells.reduce(0) { $0 + $1.width }
        if room == 0 {
            cells = []
            used = 0
        } else if used > room {
            while used > room - 1, !cells.isEmpty { used -= cells.removeFirst().width }
            cells.insert(Cell(text: "…", width: 1), at: 0)
            used += 1
        }
        let gap = String(repeating: " ", count: max(0, width - used - status.count - 5))
        return " " + accent("/") + " " + cells.map(\.text).joined() + "\u{1B}[7m \u{1B}[0m" + gap + dim(status)
    }

    private func dim(_ text: String) -> String { "\u{1B}[2m\(text)\u{1B}[0m" }
    private func accent(_ text: String) -> String { color ? "\u{1B}[36m\(text)\u{1B}[0m" : text }
    private func clip(_ text: String, _ width: Int) -> String { String(text.prefix(width)) }
}
