enum Outcome: Equatable {
    case open
    case cancelled
    case picked(Int)
}

/// What the panel shows and how keys change it. No terminal access, so tests can drive it directly.
struct Picker {
    let entries: [Entry]
    let config: Config
    let theme: Theme
    /// The moment the panel opened, so ages don't tick while it is open.
    let now: Int
    /// Digits in the largest number, so the column never changes width.
    private let numberWidth: Int
    private(set) var query: String
    /// Indexes into `entries`, newest first.
    private(set) var matches: [Int]
    private(set) var selected = 0
    private var offset = 0
    /// List rows on screen. It opens to fit the matches, grows when there are more, and never shrinks while filtering.
    private(set) var rows = 1
    private var limit = 1
    private var showsHeader = true

    init(entries: [Entry], query: String, config: Config = Config(), level: ColorLevel = .full, now: Int = 0) {
        self.entries = entries
        self.query = query
        self.config = config
        self.now = now
        theme = Theme(config.color ? level : .none, config)
        numberWidth = max(2, String((entries.first?.id ?? 0) - (entries.last?.id ?? 0) + 1).count)
        matches = filter(entries, query)
    }

    /// Leaves room for the header, the filter line and 3 lines of what was on screen. The header goes first when short.
    mutating func resize(terminalRows: Int) {
        showsHeader = terminalRows >= 6
        limit = max(1, min(config.height, terminalRows - (showsHeader ? 5 : 4)))
        rows = min(rows, limit)
        grow()
    }

    private mutating func grow() {
        rows = max(rows, min(limit, matches.count))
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
        grow()
    }

    private mutating func scroll() {
        offset = max(0, min(offset, matches.count - rows))
        offset = max(min(offset, selected), selected - rows + 1)
    }

    // MARK: Drawing

    /// The panel's lines, oldest at the top and the filter last. None is wider than `width`.
    func lines(width: Int) -> [String] {
        let terms = queryTerms(query).map(Array.init)
        // Commands come first: a column shows only while it leaves them 20 columns, and numbers give way before ages.
        var room = width - 2
        let ages = config.ages && room - 5 >= 20
        if ages { room -= 5 }
        let numbers = config.numbers && ages == config.ages && room - numberWidth - (ages ? 2 : 1) >= 20
        if numbers { room -= numberWidth + (ages ? 2 : 1) }
        var lines = showsHeader ? [header(width: width)] : []
        for row in (0..<rows).reversed() {
            let position = offset + row
            guard position < matches.count else {
                let empty = matches.isEmpty && row == 0
                lines.append(empty ? theme.muted(String("  no matches".prefix(width))) : "")
                continue
            }
            let entry = entries[matches[position]]
            let isSelected = position == selected
            var line = isSelected ? theme.selected("▌") : " "
            func column(_ text: String, _ width: Int, _ gap: Int, _ style: Style) {
                let padded = String(repeating: " ", count: max(0, width - text.count)) + text + String(repeating: " ", count: gap)
                line += (isSelected ? theme.selected : style)(padded)
            }
            if numbers { column(String(entries[0].id - entry.id + 1), numberWidth, ages ? 2 : 1, theme.number) }
            if ages {
                // Dashes, not a guess, when the time is unknown.
                let known = age(entry.time, now: now)
                column(known ?? "--", 4, 1, known == nil ? theme.muted : theme.age)
            }
            line += isSelected ? theme.selected(" ") : " "
            line += command(entry.raw, terms: terms, room: room, selected: isSelected)
            lines.append(line)
        }
        return lines + [filterLine(width: width)]
    }

    /// The version goes before the name does, so a narrow window never shows part of a version.
    private func header(width: Int) -> String {
        let text = Tool.title.count < width ? Tool.title : Tool.name
        let shown = fit(displayCells(text), max(0, width - 1)).map(\.text).joined()
        let version = shown.dropFirst(Tool.name.count)
        return " " + theme.name(String(shown.prefix(Tool.name.count))) + (version.isEmpty ? "" : theme.muted(String(version)))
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
        let roles = shellRoles(cells.map(\.text))
        var line = ""
        var current: Style?
        for (index, cell) in cells.enumerated() {
            let style = selected ? (marked.contains(index) ? theme.selectedMatch : theme.selected)
                : marked.contains(index) ? theme.match : theme.style(roles[index])
            if style != current { line += style.start }
            current = style
            line += cell.text
        }
        if selected { line += theme.selected(String(repeating: " ", count: room - cells.reduce(0) { $0 + $1.width })) }
        return line + "\u{1B}[0m"
    }

    private func filterLine(width: Int) -> String {
        // Room for the largest count, so the line stays still while filtering.
        let total = String(entries.count), count = String(matches.count)
        var status = String(repeating: " ", count: total.count - count.count) + count + "/" + total
        // A mistake in the config file takes the place of the hints, so it can't go unnoticed.
        let hints = config.problems.isEmpty ? ["  ⏎ edit", "  esc cancel"] : ["  config: \(config.problems[0])", "  config problem"]
        for hint in hints where (config.problems.isEmpty || !status.contains("config")) && status.count + hint.count + 24 <= width { status += hint }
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
        return " " + theme.match("/") + " " + cells.map(\.text).joined() + "\u{1B}[7m \u{1B}[0m" + gap + theme.muted(status)
    }
}
