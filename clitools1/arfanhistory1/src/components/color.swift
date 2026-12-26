/// How much color a terminal can show.
enum ColorLevel: Int {
    case none, basic, full

    /// Reads NO_COLOR, COLORTERM and TERM. `value` looks up an environment variable.
    static func detect(_ value: (String) -> String?) -> ColorLevel {
        if let off = value("NO_COLOR"), !off.isEmpty { return .none }
        let term = value("TERM") ?? ""
        if ["", "dumb", "unknown"].contains(term) || term.hasPrefix("vt") || term.hasSuffix("-m") || term.hasSuffix("-mono") { return .none }
        if ["truecolor", "24bit"].contains(value("COLORTERM")) || term.contains("256color") || term.contains("direct") { return .full }
        return .basic
    }
}

/// One of the 256 terminal colors. The first 16 follow the terminal's theme.
struct Color: Equatable {
    let number: Int

    init(_ number: Int) { self.number = number }

    init?(name: String) {
        if let number = Int(name), (0...255).contains(number) {
            self.init(number)
            return
        }
        let names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        if name == "gray" || name == "grey" {
            self.init(8)
        } else if let index = names.firstIndex(of: name) {
            self.init(index)
        } else if name.hasPrefix("bright-"), let index = names.firstIndex(of: String(name.dropFirst(7))) {
            self.init(index + 8)
        } else {
            return nil
        }
    }

    /// Parameters for a text or background color escape sequence.
    func code(background: Bool = false) -> String {
        let shift = background ? 10 : 0
        if number < 8 { return String(30 + shift + number) }
        if number < 16 { return String(90 + shift + number - 8) }
        return "\(38 + shift);5;\(number)"
    }
}

/// Text styling as escape sequence parameters. Each style starts from a reset, so styles never leak into each other.
struct Style: Equatable {
    let codes: String

    func callAsFunction(_ text: String) -> String { start + text + "\u{1B}[0m" }
    var start: String { "\u{1B}[0" + (codes.isEmpty ? "" : ";" + codes) + "m" }
}
