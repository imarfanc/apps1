import Darwin

@main
struct UnitTests {
    static func main() {
        parsing()
        times()
        filtering()
        keys()
        picking()
        drawing()
        colors()
        settings()
        creating()
        shellText()
        historyFile()
        deleting()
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
        let parsed = parseInput(Array("\u{0}typed\u{0}2\u{0}ls\u{0}10\u{0}a\nb\u{0}7\u{0}ls\u{0}9\u{0} \u{0}".utf8))
        check(parsed?.query == "typed", "query")
        check(parsed?.entries.map(\.id) == [10, 7], "newest first, repeats and blanks dropped")
        check(parseInput(Array("\u{0}\u{0}".utf8))?.entries.isEmpty == true, "empty history")
        check(parseInput([]) == nil, "nothing sent")
        check(parseInput(Array("\u{0}q\u{0}1\u{0}".utf8)) == nil, "number without a command")
        check(parseInput(Array("\u{0}q\u{0}x\u{0}ls\u{0}".utf8)) == nil, "bad number")
        check(parseInput([0, 0, 0x31, 0, 0xFF, 0xFE, 0])?.entries.first?.raw == [0xFF, 0xFE], "invalid UTF-8 is kept")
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
        check(read([0x03, 0x04]) == [.cancel, .delete], "Ctrl+C and Ctrl+D")
        check(read(Array("aé🎉\r".utf8)) == [.text("a"), .text("é"), .text("🎉"), .enter], "text")
        check(read([0x09, 0x0A, 0x0D]) == [.tab, .enter, .enter], "Tab is not Enter")
        check(read(Array("\u{1B}[200~\t\r\u{1B}[201~".utf8)) == [.ignored, .pasted(" "), .pasted(" "), .ignored], "a paste picks nothing")
        check(read([0xFF, 0x61]) == [.ignored, .text("a")], "bad UTF-8")
        check(read(Array("\u{1B}[200~a\nb\u{1B}[201~\r".utf8)) == [.ignored, .pasted("a"), .pasted(" "), .pasted("b"), .ignored, .enter],
              "a pasted newline does not pick")
        check(read(Array("\u{1B}[5~\u{1B}[6~\u{1B}[H\u{1B}[F\u{1B}x\u{1B}[99~".utf8))
              == [.pageUp, .pageDown, .oldest, .newest, .ignored, .ignored], "paging and unknown keys")
    }

    static func picking() {
        var picker = Picker(entries: entries((1...20).map { "command \($0)" }), query: "")
        picker.resize(terminalRows: 24)
        check(picker.rows == 15, "as tall as the window allows")
        check(picker.handle(.enter) == .run(20), "newest is selected first")
        check(picker.handle(.tab) == .edit(20), "Tab edits")
        _ = picker.handle(.down)
        check(picker.selected == 0, "stops at the newest")
        _ = picker.handle(.up)
        check(picker.handle(.enter) == .run(19), "Up is older")
        _ = picker.handle(.oldest)
        check(picker.handle(.enter) == .run(1), "oldest")
        check(picker.lines(width: 60).joined().contains("command 1\u{1B}") || picker.lines(width: 60)[1].contains("command 1"), "scrolled to it")
        for letter in ["1", "9"] { _ = picker.handle(.text(letter)) }
        check(picker.handle(.enter) == .run(19) && picker.matches.count == 1, "typing filters and reselects")
        _ = picker.handle(.text("zz"))
        check(picker.handle(.enter) == .open && picker.handle(.tab) == .open, "Enter and Tab with no matches do nothing")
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
        check(picker.rows == 1 && picker.lines(width: 40).count == 3, "short terminal")
        check(plain(picker.lines(width: 40)[0]) == " " + Tool.title, "header")
        check(plain(picker.lines(width: Tool.title.count + 1)[0]) == " " + Tool.title, "header just fits")
        check(plain(picker.lines(width: Tool.title.count)[0]) == " " + Tool.name, "narrow header drops the version")
        check(plain(picker.lines(width: 8)[0]) == " arfanh…", "very narrow header")
        picker.resize(terminalRows: 5)
        check(picker.lines(width: 40).count == 2, "no header in a very short terminal")
        picker.resize(terminalRows: 60)
        check(picker.rows == 20, "tall again")
        var narrow = Picker(entries: entries((1...20).map { "command \($0)" }), query: "20")
        narrow.resize(terminalRows: 24)
        check(narrow.rows == 1, "opens to fit the matches")
        _ = narrow.handle(.clear)
        check(narrow.rows == 15, "grows for more")
        _ = narrow.handle(.text("20"))
        check(narrow.rows == 15, "does not shrink while filtering")
    }

    /// Columns used once styling is removed.
    static func width(_ line: String) -> Int {
        return displayCells(plain(line)).reduce(0) { $0 + $1.width }
    }

    static func drawing() {
        check(displayCells("a\n\u{1B}[2J\t").map(\.text) == ["a", "↵", "^[", "[", "2", "J", " "], "controls are spelled out")
        check(displayCells("\u{202E}\u{9B}").map(\.text) == ["�", "�"], "reordering marks and C1 controls")
        check(displayCells("日🎉é").map(\.width) == [2, 2, 1], "widths")
        check(fit(displayCells("日本語"), 5).map(\.text) == ["日", "本", "…"], "cut on a wide character")
        check(fit(displayCells("abc"), 3).count == 3, "exact fit is not cut")
        let list = entries(["echo 日本語 🎉 " + String(repeating: "long ", count: 80), "ls\n\u{1B}[31mred", "git"])
        let timed = list.enumerated().map { Entry(id: $1.id, raw: $1.raw, folded: $1.folded, time: $0 == 1 ? nil : 1000) }
        var broken = Config()
        broken.problems = ["line 12: selected-text-color must be a color name or 0 to 255"]
        for query in ["", "l", "nothing here", String(repeating: "wide日", count: 30)] {
          for (records, config) in [(list, Config()), (timed, Config()), (timed, broken)] {
            var picker = Picker(entries: records, query: query, config: config, now: 5000)
            picker.resize(terminalRows: 24)
            for columns in 4...140 {
                for line in picker.lines(width: columns) { check(width(line) <= columns, "\(columns) columns, filter \(query)") }
            }
          }
        }
    }

    static func times() {
        func parse(_ text: String) -> [Int: Int] { parseTimes(Array(text.utf8)[...]) }
        let listing = "100 105\n    1  102  loaded\n    2  50  old\n    3* 60  other shell\n    4  0  zero\n    5  106  live\n   6  99\n"
        check(parse(listing) == [2: 50, 3: 60, 5: 106, 6: 99], "times from loading are unknown")
        check(parse("100 105 3\n 2  103  loaded\n 3  103  live\n 4  0  zero\n") == [3: 103], "live commands keep their time")
        check(parse("100 105 0\n 2  103  loaded\n") == [:], "no live number")
        check(parse("") == [:] && parse("junk\n 1  5  ls\n") == [:] && parse("9 1\n 1  5  ls\n") == [:], "no usable window, no times")
        check(parse("1 2\nfc: no such event\n 7  9  ls\n") == [7: 9], "skips lines it can't read")
        let parsed = parseInput(Array("1 2\n 4  9  ls\n\u{0}q\u{0}4\u{0}ls\u{0}5\u{0}pwd\u{0}".utf8))
        check(parsed?.entries.map(\.time) == [nil, 9], "times join their commands")

        let day = 86400
        for (seconds, text) in [(0, "0s"), (59, "59s"), (60, "1m"), (3599, "59m"), (3600, "1h"), (day - 1, "23h"), (day, "1d"), (30 * day - 1, "29d"),
                                (30 * day, "1mo"), (364 * day, "11mo"), (365 * day, "1y"), (3650 * day, "10y")] {
            check(age(1_000_000_000 - seconds, now: 1_000_000_000) == text, "age of \(seconds) seconds")
        }
        check(age(nil, now: 5) == nil && age(6, now: 5) == nil, "unknown and future")

        func first(_ times: [Int?], _ config: Config = Config(), width: Int = 60) -> [String] {
            let list = times.enumerated().map { Entry(id: 9 - $0, raw: [0x6C, 0x73], folded: [0x6C, 0x73], time: $1) }
            var picker = Picker(entries: list, query: "", config: config, level: .none, now: 1000)
            picker.resize(terminalRows: 24)
            return picker.lines(width: width)[1...picker.rows].reversed().map(plain)
        }
        check(first([700, nil])[0].hasPrefix("▌ 1    5m  ls") && first([700, nil])[1] == "  2    --  ls", "known and unknown share a column: \(first([700, nil]))")
        check(first([nil, nil])[1] == "  2    --  ls", "the column stays when no time is known")
        check(first([700, 700], Config(yaml: "ages: false"))[1] == "  2  ls", "ages off")
        check(first([700, 700], Config(yaml: "numbers: false"))[1] == "   5m  ls", "numbers off")
        check(first([700, 700], Config(yaml: "numbers: false\nages: false"))[1] == "  ls", "both off")
        check(first([700, 700], width: 31)[1] == "  2    5m  ls", "both columns just fit")
        check(first([700, 700], width: 30)[1] == "   5m  ls", "numbers give way first")
        check(first([700, 700], width: 26)[1] == "  ls", "then ages")
    }

    static func plain(_ line: String) -> String {
        var plain = "", styling = false
        for scalar in line.unicodeScalars {
            if scalar.value == 0x1B { styling = true } else if !styling { plain.unicodeScalars.append(scalar) } else if scalar == "m" { styling = false }
        }
        return plain
    }

    static func colors() {
        func level(_ values: [String: String]) -> ColorLevel { .detect { values[$0] } }
        check(level(["TERM": "xterm-256color"]) == .full && level(["TERM": "xterm", "COLORTERM": "truecolor"]) == .full, "full")
        check(level(["TERM": "xterm"]) == .basic, "basic")
        check(level([:]) == .none && level(["TERM": "dumb", "COLORTERM": "truecolor"]) == .none && level(["TERM": "vt100"]) == .none, "none")
        check(level(["TERM": "xterm-256color", "NO_COLOR": "1"]) == .none, "NO_COLOR")
        check(level(["TERM": "xterm-256color", "NO_COLOR": ""]) == .full, "empty NO_COLOR")
        check(Color(name: "bright-blue")?.code() == "94" && Color(name: "red")?.code(background: true) == "41" && Color(name: "67")?.code() == "38;5;67", "codes")
        check(Color(name: "256") == nil && Color(name: "-1") == nil && Color(name: "blurple") == nil && Color(name: "bright-gray") == nil, "bad colors")
        check(Color(name: "dim") == .dim && Color(name: "default")?.code() == "39", "theme roles")
        check(level(["TERM": "xterm-rex"]) == .full, "Rex's own terminal type")
        check(Theme(.full).selected.codes == "7;34" && Theme(.none).selected.codes == "7", "the selected row reverses the theme")
        check(Theme(.full, Config(yaml: "selected-color: 25\nselected-text-color: 255")).selected.codes == "38;5;255;48;5;25", "fixed colors on request")
        check(Theme(.basic, Config(yaml: "selected-color: red\nselected-text-color: 255")).selected.codes == "7;34", "the pair falls back together")
        check(Theme(.basic, Config(yaml: "age-color: 200")).age.codes == "34", "a color it can't show falls back")
        check(Set([Theme(.basic).program, Theme(.basic).age, Theme(.basic).flag, Theme(.basic).string].map(\.codes)).count == 4, "16 colors stay distinct")
        check(Theme(.basic, Config(yaml: "age-color: red")).age.codes == "31", "a color it can show is kept")
        for level in [ColorLevel.none, .basic, .full] {
            var picker = Picker(entries: entries(["git a", "git b"]), query: "git", level: level)
            picker.resize(terminalRows: 24)
            let all = picker.lines(width: 60).joined()
            check(!all.contains("38;5;") && !all.contains("48;5;"), "every default follows the theme")
            if level == .none { check(!all.contains("\u{1B}[0;3") && all.contains("\u{1B}[0;7m"), "reverse video without color") }
        }
    }

    static func settings() {
        check(Config(yaml: "") == Config(), "empty file")
        let config = Config(yaml: "---\nheight: 5 # rows\n\n  ages : False\nage-color: \"Red\"\n# height: 9\nmatch-color: '200'\r\n")
        check(config.height == 5 && !config.ages && config.ageColor == .indexed(1) && config.matchColor == .indexed(200) && config.problems.isEmpty, "values: \(config)")
        let bad = Config(yaml: "height: 0\nheight: tall\nages: yes\nnope\nsize\u{1B}: 3\nselected-color:\nage-color: red")
        check(bad.problems.count == 6 && bad.problems[0].hasPrefix("line 1:") && bad.problems[4].contains("size^["), "problems: \(bad.problems)")
        check(bad.height == 24 && bad.ageColor == .indexed(1), "bad lines keep defaults, good lines still count")
        let sample = Config.load("data/config.sample.yaml")
        check(sample == Config() && Config(yaml: Sample.yaml) == Config(), "the sample must match the defaults")
        check(Config.load("/nonexistent/x") == Config() && Config.load(nil) == Config(), "missing file")
        check(Config.load("/nonexistent/x", isNamed: true).problems == ["file not found"], "missing file the user named")
        check(Config.load("/dev/zero").problems.count == 1 && Config.load("src").problems.count == 1, "not a regular file")
        func place(_ values: [String: String]) -> Config.Location? { Config.location { values[$0] } }
        check(place(["HOME": "/h"]) == .init(path: "/h/.config/arfanhistory1/config.yaml", old: "/h/.config/arfanhistory/config.yaml"), "home")
        check(place(["HOME": "/h", "XDG_CONFIG_HOME": "/x"])?.path == "/x/arfanhistory1/config.yaml", "XDG")
        check(place(["HOME": "/h", "ARFANHISTORY1_CONFIG": "/c", "ARFANHISTORY_CONFIG": "/o"]) == .init(path: "/c", isNamed: true), "a named file")
        check(place(["HOME": "/h", "ARFANHISTORY_CONFIG": "/o"])?.path == "/o" && place([:]) == nil, "the old name, and nothing")
        check(Config.oldSettings("tests/fixtures/config-arfanhistory.yaml") == nil, "the old defaults are recognized")
        check(Config.oldSettings("data/config.sample.yaml") != nil && Config.oldSettings("/nonexistent") == nil, "other files are not")
        check(Config(yaml: "preview: 0").preview == 0 && Config(yaml: "preview: 21").problems.count == 1, "preview")
        check(Config(yaml: "age-color: auto").problems.count == 1, "auto is for the selected text only")
    }

    static func text(_ path: String) -> String? {
        guard let file = fopen(path, "r") else { return nil }
        defer { fclose(file) }
        var bytes = [UInt8](repeating: 0, count: 65536)
        return String(decoding: bytes[..<fread(&bytes, 1, 65536, file)], as: UTF8.self)
    }

    static func creating() {
        var template = Array("/tmp/arfanhistory1-unit.XXXXXX".utf8CString)
        guard mkdtemp(&template) != nil else { return check(false, "temporary folder") }
        let root = String(decoding: template.dropLast().map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let path = root + "/a/b/config.yaml"
        check(Config.createIfMissing(path) == nil && text(path) == text("data/config.sample.yaml"), "creates folders and an exact copy")
        let file = fopen(path, "w")!
        fputs("height: 3\n", file)
        fclose(file)
        check(Config.createIfMissing(path) == nil && text(path) == "height: 3\n", "never overwrites")
        let link = root + "/link.yaml"
        symlink(root + "/gone", link)
        check(Config.createIfMissing(link) == nil && access(root + "/gone", F_OK) != 0, "a broken link is left alone")
        check(Config.createIfMissing(path + "/x/config.yaml")?.contains("Not a directory") == true, "a file where a folder should be")
        for item in [link, path, root + "/a/b", root + "/a", root] { check(remove(item) == 0, "nothing extra left behind in \(item)") }
    }

    static func shellText() {
        func roles(_ text: String) -> String {
            shellRoles(displayCells(text).map(\.text)).map { [.plain: ".", .program: "P", .flag: "F", .string: "S"][$0]! }.joined()
        }
        check(roles("git log --all") == "PPP.....FFFFF", "program and flag")
        check(roles("rg 'a b' x") == "PP.SSSSS..", "string")
        check(roles("A=1 sudo ls -a|wc") == "....PPPP.PP.FF.PP", "assignment, prefix and pipe: " + roles("A=1 sudo ls -a|wc"))
        check(roles("a \"\\\" b\" c") == "P.SSSSSS..", "escaped quote: " + roles("a \"\\\" b\" c"))
        check(roles("a;b\nc") == "P.P.P", "separators")
        check(roles("x --m='a b") == "P.FFFFSSSS", "cut off inside a quote: " + roles("x --m='a b"))
        check(roles("") == "" && roles("\\") == "P" && roles("a \\") == "P..", "edges")
    }

    static func historyFile() {
        func command(_ record: String) -> String { String(decoding: HistoryFile.command(Array(record.utf8)[...]), as: UTF8.self) }
        check(command("ls\n") == "ls" && command(": 12:3;ls -l;x\n") == "ls -l;x", "both formats")
        check(command("a \\\n b\n") == "a \n b" && command("a \\\\\nb\n") == "a \\\nb", "newlines")
        check(command("\\:x\n") == ":x" && command("x\\ \n") == "x\\" && command("x \n") == "x ", "escapes zsh adds")
        check(HistoryFile.command([0xC3, 0x83, 0x89, 0x0A]) == [0xC3, 0xA9], "zsh's byte escapes")
        let file = "a\n: 1:0;b\nmulti \\\nb\nb \n\nb"
        let (kept, removed, left) = HistoryFile.removing(Array("b".utf8), from: Array(file.utf8))
        check(removed == 2 && left == 4 && String(decoding: kept, as: UTF8.self) == "a\nmulti \\\nb\nb \n\n", "only exact matches go")
        check(HistoryFile.removing([0x7A], from: Array(file.utf8)).kept == Array(file.utf8), "nothing else changes")
    }

    static func deleting() {
        let parsed = parseInput(Array("\u{0}\u{0}1\u{0}b\u{0}2\u{0}a\u{0}3\u{0}b\u{0}".utf8))!.entries
        check(parsed.map(\.copies) == [2, 1], "copies")
        var picker = Picker(entries: parsed, query: "")
        picker.resize(terminalRows: 24)
        _ = picker.handle(.up)
        check(picker.handle(.delete) == .open && picker.isConfirming, "asks first")
        for key in [Key.enter, .tab, .cancel, .delete, .text("n"), .pasted("y"), .up] {
            check(picker.handle(key) == .open && !picker.isConfirming && picker.selected == 1, "\(key) keeps it and stays")
            _ = picker.handle(.delete)
        }
        check(picker.handle(.ignored) == .open && picker.isConfirming, "an unknown key is no answer")
        for width in 4...100 { for line in picker.lines(width: width) { check(self.width(line) <= width, "question at \(width) columns") } }
        check(picker.handle(.text("y")) == .delete(id: 2, row: 1), "y deletes")
        var none = Picker(entries: parsed, query: "zzz")
        none.resize(terminalRows: 24)
        check(none.handle(.delete) == .open && !none.isConfirming, "nothing to delete")
        var old = Picker(entries: parsed, query: "", canDelete: false, canRun: false)
        old.resize(terminalRows: 24)
        check(old.handle(.tab) == .edit(3) && old.handle(.enter) == .edit(3), "an old plugin only edits")
        check(old.handle(.delete) == .open && !old.isConfirming && old.notice.hasPrefix("!"), "an old plugin can't delete")
        var back = Picker(entries: parsed, query: "", notice: "done", row: 9)
        back.resize(terminalRows: 24)
        check(back.selected == 1 && plain(back.lines(width: 60)[3]) == " done", "opens where it was, with the result")
        _ = back.handle(.up)
        check(back.notice.isEmpty, "until the next key")
        var empty = Picker(entries: [], query: "", notice: "done")
        empty.resize(terminalRows: 24)
        check(empty.lines(width: 40).count == 7 && empty.handle(.enter) == .open && empty.handle(.tab) == .open, "nothing left")
    }
}
