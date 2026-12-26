import Darwin

/// Settings from the user's config file. The defaults match data/config.sample.yaml.
struct Config: Equatable {
    static let heights = 1...100

    var height = 14
    var numbers = true
    var ages = true
    var color = true
    var numberColor = Color(244)
    var ageColor = Color(32)
    var programColor = Color(30)
    var flagColor = Color(67)
    var stringColor = Color(133)
    var matchColor = Color(166)
    var selectedColor = Color(25)
    var selectedTextColor = Color(255)
    /// What was wrong with the file. Each bad line keeps its default.
    var problems: [String] = []

    init() {}

    /// Reads flat `key: value` lines, the only YAML the file needs.
    init(yaml: String) {
        for (index, line) in yaml.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let content = Self.trim(Self.withoutComment(line))
            if content.isEmpty || content == "---" { continue }
            guard let colon = content.firstIndex(of: ":") else {
                problems.append("line \(index + 1): expected `key: value`")
                continue
            }
            let key = Self.trim(content[..<colon])
            var value = Self.trim(content[content.index(after: colon)...])
            if value.count >= 2, let quote = value.first, quote == "\"" || quote == "'", value.last == quote {
                value = String(value.dropFirst().dropLast())
            }
            if let expected = set(key, value.lowercased()) { problems.append("line \(index + 1): \(expected)") }
        }
    }

    /// Returns what was expected when the value can't be used.
    private mutating func set(_ key: String, _ value: String) -> String? {
        switch key {
        case "height":
            guard let number = Int(value), Self.heights.contains(number) else { return "height must be 1 to 100" }
            height = number
        case "numbers": return setSwitch(\.numbers, key, value)
        case "ages": return setSwitch(\.ages, key, value)
        case "color":
            guard value == "auto" || value == "never" else { return "color must be auto or never" }
            color = value == "auto"
        case "number-color": return setColor(\.numberColor, key, value)
        case "age-color": return setColor(\.ageColor, key, value)
        case "program-color": return setColor(\.programColor, key, value)
        case "flag-color": return setColor(\.flagColor, key, value)
        case "string-color": return setColor(\.stringColor, key, value)
        case "match-color": return setColor(\.matchColor, key, value)
        case "selected-color": return setColor(\.selectedColor, key, value)
        case "selected-text-color": return setColor(\.selectedTextColor, key, value)
        default: return "unknown setting \(displayCells(key).map(\.text).joined())"
        }
        return nil
    }

    private mutating func setSwitch(_ path: WritableKeyPath<Config, Bool>, _ key: String, _ value: String) -> String? {
        guard value == "true" || value == "false" else { return "\(key) must be true or false" }
        self[keyPath: path] = value == "true"
        return nil
    }

    private mutating func setColor(_ path: WritableKeyPath<Config, Color>, _ key: String, _ value: String) -> String? {
        guard let color = Color(name: value) else { return "\(key) must be a color name or 0 to 255" }
        self[keyPath: path] = color
        return nil
    }

    private static func trim(_ text: Substring) -> String {
        var text = text
        while text.last?.isWhitespace == true { text.removeLast() }
        return String(text.drop(while: \.isWhitespace))
    }

    /// As in YAML, # starts a comment at the start of a line or after a space.
    private static func withoutComment(_ line: Substring) -> Substring {
        var previous: Character = " "
        for index in line.indices {
            if line[index] == "#", previous.isWhitespace { return line[..<index] }
            previous = line[index]
        }
        return line
    }

    // MARK: File

    /// ARFANHISTORY_CONFIG, or arfanhistory/config.yaml in XDG_CONFIG_HOME or ~/.config.
    static func path(_ value: (String) -> String?) -> String? {
        if let path = value("ARFANHISTORY_CONFIG"), !path.isEmpty { return path }
        if let folder = value("XDG_CONFIG_HOME"), folder.hasPrefix("/") { return folder + "/arfanhistory/config.yaml" }
        guard let home = value("HOME"), !home.isEmpty else { return nil }
        return home + "/.config/arfanhistory/config.yaml"
    }

    /// Saves the sample as the user's config if nothing is there yet. An existing file, or a link, is never touched.
    /// Returns what went wrong. The picker opens with the defaults either way.
    static func createIfMissing(_ path: String) -> String? {
        var info = stat()
        if lstat(path, &info) == 0 { return nil }
        func failure() -> String { "can't create it: " + String(cString: strerror(errno)) }
        for index in path.indices.dropFirst() where path[index] == "/" {
            let folder = String(path[..<index])
            if access(folder, F_OK) != 0, mkdir(folder, 0o755) != 0, errno != EEXIST { return failure() }
        }
        // Written in full under another name first, so no other shell can read half a file.
        var draft = Array((path + ".XXXXXX").utf8CString)
        let fd = mkstemp(&draft)
        if fd < 0 { return failure() }
        let bytes = Array(Sample.yaml.utf8)
        let isWritten = write(fd, bytes, bytes.count) == bytes.count && fchmod(fd, 0o644) == 0
        // The exclusive rename fails instead of replacing a file that appeared in the meantime.
        if isWritten, renamex_np(draft, path, UInt32(RENAME_EXCL)) == 0 {
            close(fd)
            return nil
        }
        let problem = errno == EEXIST ? nil : failure()
        close(fd)
        unlink(draft)
        return problem
    }

    /// No file means defaults, unless the user named the file. A file that can't be read is a problem worth showing.
    static func load(_ path: String?, isNamed: Bool = false) -> Config {
        guard let path else { return Config() }
        var config = Config()
        // Not blocking, so a pipe or device in its place can't hang the prompt.
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 {
            if errno != ENOENT { config.problems = ["could not read the file"] } else if isNamed { config.problems = ["file not found"] }
            return config
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 65536 else {
            config.problems = ["not a small text file"]
            return config
        }
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        let count = read(fd, &bytes, bytes.count)
        guard count >= 0 else {
            config.problems = ["could not read the file"]
            return config
        }
        return Config(yaml: String(decoding: bytes[..<count], as: UTF8.self))
    }
}

/// The panel's look: quiet numbers, blue ages, commands colored by part, and one bright row.
struct Theme {
    let name: Style
    let muted: Style
    let number: Style
    let age: Style
    let program: Style
    let flag: Style
    let string: Style
    let match: Style
    let selected: Style
    let selectedMatch: Style

    init(_ level: ColorLevel, _ config: Config = Config()) {
        // Terminals with 16 colors swap only what they can't show. The selected pair changes together to stay readable.
        func usable(_ color: Color) -> Bool { level == .full || color.number < 16 }
        func style(_ color: Color, basic: String, none: String, bold: Bool = false) -> Style {
            if level == .none { return Style(codes: none) }
            return Style(codes: (bold ? "1;" : "") + (usable(color) ? color.code() : basic))
        }
        name = Style(codes: "1")
        muted = Style(codes: "2")
        number = style(config.numberColor, basic: "2", none: "2")
        age = style(config.ageColor, basic: "34", none: "")
        program = style(config.programColor, basic: "32", none: "1")
        flag = style(config.flagColor, basic: "36", none: "")
        string = style(config.stringColor, basic: "35", none: "")
        match = style(config.matchColor, basic: "31", none: "1;4", bold: true)
        let pair = usable(config.selectedColor) && usable(config.selectedTextColor)
            ? (back: config.selectedColor, text: config.selectedTextColor) : (back: Color(6), text: Color(0))
        let row = level == .none ? "7" : pair.text.code() + ";" + pair.back.code(background: true)
        selected = Style(codes: row)
        selectedMatch = Style(codes: "1;4;" + row)
    }

    func style(_ role: ShellRole) -> Style {
        switch role {
        case .plain: Style(codes: "")
        case .program: program
        case .flag: flag
        case .string: string
        }
    }
}
