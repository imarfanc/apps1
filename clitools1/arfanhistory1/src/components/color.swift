/// How much color a terminal can show.
enum ColorLevel: Int {
    case none, basic, full

    /// Reads NO_COLOR, COLORTERM and TERM. `value` looks up an environment variable.
    static func detect(_ value: (String) -> String?) -> ColorLevel {
        if let off = value("NO_COLOR"), !off.isEmpty { return .none }
        let term = value("TERM") ?? ""
        if ["", "dumb", "unknown"].contains(term) || term.hasPrefix("vt") || term.hasSuffix("-m") || term.hasSuffix("-mono") { return .none }
        if ["truecolor", "24bit"].contains(value("COLORTERM")) || term.contains("256color") || term.contains("direct") || term == "xterm-rex" { return .full }
        return .basic
    }
}

/// A color, or a role the terminal's theme fills in. The first 16 colors follow the theme too. The rest are fixed.
enum Color: Equatable {
    case indexed(Int)
    /// The theme's text color.
    case normal
    /// A fainter version of the text color.
    case dim
    /// Left to the caller to choose.
    case auto

    init?(name: String) {
        let names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        if let number = Int(name) {
            guard (0...255).contains(number) else { return nil }
            self = .indexed(number)
        } else if let index = names.firstIndex(of: name) {
            self = .indexed(index)
        } else if name.hasPrefix("bright-"), let index = names.firstIndex(of: String(name.dropFirst(7))) {
            self = .indexed(index + 8)
        } else {
            switch name {
            case "gray", "grey": self = .indexed(8)
            case "default": self = .normal
            case "dim": self = .dim
            case "auto": self = .auto
            default: return nil
            }
        }
    }

    func works(at level: ColorLevel) -> Bool {
        if case .indexed(let number) = self { return level == .full || level == .basic && number < 16 }
        return true
    }

    /// Parameters for a text or background color escape sequence.
    func code(background: Bool = false) -> String {
        let shift = background ? 10 : 0
        switch self {
        case .indexed(let number):
            if number < 8 { return String(30 + shift + number) }
            if number < 16 { return String(90 + shift + number - 8) }
            return "\(38 + shift);5;\(number)"
        case .normal, .auto: return String(39 + shift)
        case .dim: return background ? "49" : "2"
        }
    }
}

/// Text styling as escape sequence parameters. Each style starts from a reset, so styles never leak into each other.
struct Style: Equatable {
    let codes: String

    func callAsFunction(_ text: String) -> String { start + text + "\u{1B}[0m" }
    var start: String { "\u{1B}[0" + (codes.isEmpty ? "" : ";" + codes) + "m" }
}
