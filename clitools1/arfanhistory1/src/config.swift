import Darwin

/// Settings from the user's config file. The defaults match data/config.sample.yaml.
struct Config: Equatable {
    static let heights = 1...100
    static let previews = 0...20

    var height = 14
    var preview = 4
    var numbers = true
    var ages = true
    var color = true
    var numberColor = Color.dim
    var ageColor = Color.indexed(4)
    var programColor = Color.indexed(2)
    var flagColor = Color.indexed(6)
    var stringColor = Color.indexed(5)
    var matchColor = Color.indexed(1)
    var selectedColor = Color.indexed(4)
    var selectedTextColor = Color.auto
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
        case "preview":
            guard let number = Int(value), Self.previews.contains(number) else { return "preview must be 0 to 20" }
            preview = number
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
        guard let color = Color(name: value), color != .auto || key == "selected-text-color" else { return "\(key) must be a color name or 0 to 255" }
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

    /// Where settings live. A name the user gives wins. Names from before the rename still count.
    struct Location: Equatable {
        var path: String
        /// The user named this file, so it is theirs to create.
        var isNamed = false
        /// The file used before the rename.
        var old: String?
    }

    static func location(_ value: (String) -> String?) -> Location? {
        for name in ["ARFANHISTORY1_CONFIG", "ARFANHISTORY_CONFIG"] {
            if let path = value(name), !path.isEmpty { return Location(path: path, isNamed: true) }
        }
        var folder = value("XDG_CONFIG_HOME") ?? ""
        if !folder.hasPrefix("/") {
            guard let home = value("HOME"), !home.isEmpty else { return nil }
            folder = home + "/.config"
        }
        return Location(path: folder + "/arfanhistory1/config.yaml", old: folder + "/arfanhistory/config.yaml")
    }

    /// Reads the settings, from the old file while there is no new one.
    static func load(_ location: Location?) -> Config {
        guard let location else { return Config() }
        if let old = location.old, !exists(location.path), let bytes = oldSettings(old) {
            return Config(yaml: String(decoding: bytes, as: UTF8.self))
        }
        return load(location.path, isNamed: location.isNamed)
    }

    /// Creates the config on first use, from the old file if the user had changed it. The old file is left as it is.
    static func createIfMissing(_ location: Location) -> String? {
        if location.isNamed { return nil }
        return createIfMissing(location.path, location.old.flatMap(oldSettings) ?? Array(Sample.yaml.utf8))
    }

    private static func exists(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0
    }

    /// The old file's bytes, unless it is missing or still exactly what the picker had written there itself.
    /// Those defaults were fixed colors, and copying them would keep the new ones from following the theme.
    static func oldSettings(_ path: String) -> [UInt8]? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 65536 else { return nil }
        guard let bytes = HistoryFile.contents(path), fingerprint(bytes) != 0xFE0944D72DABDDF1 else { return nil }
        return bytes
    }

    /// FNV-1a, to recognize one known file.
    static func fingerprint(_ bytes: [UInt8]) -> UInt64 {
        bytes.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    /// Saves a config if nothing is there yet. An existing file, or a link, is never touched.
    /// Returns what went wrong. The picker opens with the defaults either way.
    static func createIfMissing(_ path: String, _ bytes: [UInt8] = Array(Sample.yaml.utf8)) -> String? {
        if exists(path) { return nil }
        func failure() -> String { "can't create it: " + String(cString: strerror(errno)) }
        for index in path.indices.dropFirst() where path[index] == "/" {
            let folder = String(path[..<index])
            if access(folder, F_OK) != 0, mkdir(folder, 0o755) != 0, errno != EEXIST { return failure() }
        }
        // Written in full under another name first, so no other shell can read half a file.
        var draft = Array((path + ".XXXXXX").utf8CString)
        let fd = mkstemp(&draft)
        if fd < 0 { return failure() }
        let isWritten = writeAll(fd, bytes) && fchmod(fd, 0o644) == 0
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
    /// The row about to be deleted, and the question about it.
    let danger: Style
    let problem: Style

    init(_ level: ColorLevel, _ config: Config = Config()) {
        // A color the terminal can't show gives way to the default, which every color terminal can.
        let fallback = Config()
        func style(_ path: KeyPath<Config, Color>, none: String, extra: String = "") -> Style {
            if level == .none { return Style(codes: none) }
            let color = config[keyPath: path].works(at: level) ? config[keyPath: path] : fallback[keyPath: path]
            return Style(codes: extra + color.code())
        }
        name = Style(codes: "1")
        muted = Style(codes: "2")
        number = style(\.numberColor, none: "2")
        age = style(\.ageColor, none: "")
        program = style(\.programColor, none: "1")
        flag = style(\.flagColor, none: "")
        string = style(\.stringColor, none: "")
        // Underlined as well, so a match shows whatever the theme makes of the color.
        match = style(\.matchColor, none: "1;4", extra: "1;4;")
        let works = config.selectedColor.works(at: level) && config.selectedTextColor.works(at: level)
        let pair = works ? config : fallback
        // Reversed, the row takes the color and its text takes the theme's background. The two contrast in any theme
        // where that color is readable as text.
        let row = level == .none ? "7" : pair.selectedTextColor == .auto ? "7;" + pair.selectedColor.code()
            : pair.selectedTextColor.code() + ";" + pair.selectedColor.code(background: true)
        selected = Style(codes: row)
        selectedMatch = Style(codes: "1;4;" + row)
        danger = Style(codes: level == .none ? "1;7" : "7;31")
        problem = Style(codes: level == .none ? "1" : "1;31")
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
