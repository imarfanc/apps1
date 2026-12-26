import Darwin

@main
struct UnitTests {
    static func main() {
        parsing()
        filtering()
        keys()
        picking()
        drawing()
        print("  unit tests passed")
    }

    static func check(_ condition: Bool, _ message: String, line: Int = #line) {
        if condition { return }
        print("  FAILED line \(line): \(message)")
        exit(1)
    }

    static func entries(_ commands: [String]) -> [Entry] {
        commands.enumerated().reversed().map { Entry(id: $0 + 1, raw: Array($1.utf8), folded: fold(Array($1.utf8))) }
    }

    static func parsing() {
        let parsed = parseInput(Array("typed\u{0}2\u{0}ls\u{0}10\u{0}a\nb\u{0}7\u{0}ls\u{0}9\u{0} \u{0}".utf8))
        check(parsed?.query == "typed", "query")
        check(parsed?.entries.map(\.id) == [10, 7], "newest first, repeats and blanks dropped")
        check(parseInput(Array("\u{0}".utf8))?.entries.isEmpty == true, "empty history")
        check(parseInput([]) == nil, "nothing sent")
        check(parseInput(Array("q\u{0}1\u{0}".utf8)) == nil, "number without a command")
        check(parseInput(Array("q\u{0}x\u{0}ls\u{0}".utf8)) == nil, "bad number")
        check(parseInput([0, 0x31, 0, 0xFF, 0xFE, 0])?.entries.first?.raw == [0xFF, 0xFE], "invalid UTF-8 is kept")
    }

    static func filtering() {
        let list = entries(["git switch main", "make TEST", "ls É"])
        check(filter(list, "") == [0, 1, 2], "no filter")
        check(filter(list, "MAIN git") == [2], "every term, any order, any case")
        check(filter(list, "test") == [1], "case in the command")
        check(filter(list, "é") == [0], "case beyond ASCII")
        check(filter(list, "git test").isEmpty, "all terms are needed")
    }

    static func read(_ bytes: [UInt8]) -> [Key] {
        var rest = bytes[...]
        var reader = KeyReader { _ in rest.popFirst() }
        var keys: [Key] = []
        while let key = reader.next() { keys.append(key) }
        return keys
    }

    static func keys() {
        check(read(Array("\u{1B}[A\u{1B}OA\u{1B}[1;2B\u{10}\u{0E}".utf8)) == [.up, .up, .down, .up, .down], "arrows")
        check(read([0x1B]) == [.cancel], "lone Esc")
        check(read(Array("aé🎉\r".utf8)) == [.text("a"), .text("é"), .text("🎉"), .enter], "text")
        check(read([0xFF, 0x61]) == [.ignored, .text("a")], "bad UTF-8")
        check(read(Array("\u{1B}[200~a\nb\u{1B}[201~\r".utf8)) == [.ignored, .text("a"), .text(" "), .text("b"), .ignored, .enter],
              "a pasted newline does not pick")
        check(read(Array("\u{1B}[5~\u{1B}[6~\u{1B}[H\u{1B}[F\u{1B}x\u{1B}[99~".utf8))
              == [.pageUp, .pageDown, .oldest, .newest, .ignored, .ignored], "paging and unknown keys")
    }

    static func picking() {
        var picker = Picker(entries: entries((1...20).map { "command \($0)" }), query: "")
        picker.resize(terminalRows: 24)
        check(picker.rows == Picker.maxRows, "rows")
        check(picker.handle(.enter) == .picked(20), "newest is selected first")
        _ = picker.handle(.down)
        check(picker.selected == 0, "stops at the newest")
        _ = picker.handle(.up)
        check(picker.handle(.enter) == .picked(19), "Up is older")
        _ = picker.handle(.oldest)
        check(picker.handle(.enter) == .picked(1), "oldest")
        check(picker.lines(width: 60).joined().contains("command 1\u{1B}") || picker.lines(width: 60)[0].contains("command 1 "), "scrolled to it")
        for letter in ["1", "9"] { _ = picker.handle(.text(letter)) }
        check(picker.handle(.enter) == .picked(19) && picker.matches.count == 1, "typing filters and reselects")
        _ = picker.handle(.text("zz"))
        check(picker.handle(.enter) == .open, "Enter with no matches does nothing")
        _ = picker.handle(.up)
        check(picker.selected == 0, "moving with no matches")
        _ = picker.handle(.clear)
        for text in ["a", " ", "b", "c"] { _ = picker.handle(.text(text)) }
        _ = picker.handle(.deleteWord)
        check(picker.query == "a ", "delete word")
        _ = picker.handle(.clear)
        _ = picker.handle(.backspace)
        check(picker.query.isEmpty && picker.matches.count == 20, "clear")
        check(picker.handle(.cancel) == .cancelled, "cancel")
        picker.resize(terminalRows: 6)
        check(picker.rows == 2 && picker.lines(width: 40).count == 3, "short terminal")
    }

    /// Columns used once styling is removed.
    static func width(_ line: String) -> Int {
        var plain = "", styling = false
        for scalar in line.unicodeScalars {
            if scalar.value == 0x1B { styling = true } else if !styling { plain.unicodeScalars.append(scalar) } else if scalar == "m" { styling = false }
        }
        return displayCells(plain).reduce(0) { $0 + $1.width }
    }

    static func drawing() {
        check(displayCells("a\n\u{1B}[2J\t").map(\.text) == ["a", "↵", "^[", "[", "2", "J", " "], "controls are spelled out")
        check(displayCells("\u{202E}\u{9B}").map(\.text) == ["�", "�"], "reordering marks and C1 controls")
        check(displayCells("日🎉é").map(\.width) == [2, 2, 1], "widths")
        check(fit(displayCells("日本語"), 5).map(\.text) == ["日", "本", "…"], "cut on a wide character")
        check(fit(displayCells("abc"), 3).count == 3, "exact fit is not cut")
        let list = entries(["echo 日本語 🎉 " + String(repeating: "long ", count: 80), "ls\n\u{1B}[31mred", "git"])
        for query in ["", "l", "nothing here", String(repeating: "wide日", count: 30)] {
            var picker = Picker(entries: list, query: query)
            picker.resize(terminalRows: 24)
            for columns in 4...140 {
                for line in picker.lines(width: columns) { check(width(line) <= columns, "\(columns) columns, filter \(query)") }
            }
        }
    }
}
