import AppKit

/// The modifier keys the keyboard can hold down for the next key.
enum ModifierKey: String, CaseIterable {
    case shift, control, option, command, fn, capsLock

    var flag: CGEventFlags {
        switch self {
        case .shift: .maskShift
        case .control: .maskControl
        case .option: .maskAlternate
        case .command: .maskCommand
        case .fn: .maskSecondaryFn
        case .capsLock: .maskAlphaShift
        }
    }
}

/// One key a layout file can name.
struct NamedKey {
    var code: CGKeyCode
    /// Shown on the key. Nil for a character key, whose label comes from the
    /// current keyboard input source.
    var label: String?
    var modifier: ModifierKey?
    var isCharacter: Bool { label == nil }
}

/// Every key name a layout file may use, and the virtual key code it sends.
enum KeyCatalog {
    static let named: [String: NamedKey] = {
        var keys: [String: NamedKey] = [:]
        // Character keys are named by what they type on a US keyboard.
        let characters: [(String, CGKeyCode)] = [
            ("a", 0), ("s", 1), ("d", 2), ("f", 3), ("h", 4), ("g", 5), ("z", 6), ("x", 7), ("c", 8), ("v", 9),
            ("§", 10), ("b", 11), ("q", 12), ("w", 13), ("e", 14), ("r", 15), ("y", 16), ("t", 17),
            ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("6", 22), ("5", 23), ("=", 24), ("9", 25), ("7", 26),
            ("-", 27), ("8", 28), ("0", 29), ("]", 30), ("o", 31), ("u", 32), ("[", 33), ("i", 34), ("p", 35),
            ("l", 37), ("j", 38), ("'", 39), ("k", 40), (";", 41), ("\\", 42), (",", 43), ("/", 44), ("n", 45),
            ("m", 46), (".", 47), ("`", 50),
        ]
        for (name, code) in characters { keys[name] = NamedKey(code: code) }
        let modifiers: [(String, CGKeyCode, String, ModifierKey)] = [
            ("shift", 56, "⇧", .shift), ("rshift", 60, "⇧", .shift),
            ("ctrl", 59, "⌃", .control), ("rctrl", 62, "⌃", .control),
            ("opt", 58, "⌥", .option), ("ropt", 61, "⌥", .option),
            ("cmd", 55, "⌘", .command), ("rcmd", 54, "⌘", .command),
            ("fn", 63, "fn", .fn), ("caps", 57, "⇪", .capsLock),
        ]
        for (name, code, label, modifier) in modifiers {
            keys[name] = NamedKey(code: code, label: label, modifier: modifier)
        }
        let actions: [(String, CGKeyCode, String)] = [
            ("esc", 53, "esc"), ("tab", 48, "⇥"), ("return", 36, "↩"), ("space", 49, ""),
            ("delete", 51, "⌫"), ("forwarddelete", 117, "⌦"),
            ("left", 123, "◀"), ("right", 124, "▶"), ("down", 125, "▼"), ("up", 126, "▲"),
            ("home", 115, "↖"), ("end", 119, "↘"), ("pageup", 116, "⇞"), ("pagedown", 121, "⇟"),
            ("f1", 122, "F1"), ("f2", 120, "F2"), ("f3", 99, "F3"), ("f4", 118, "F4"), ("f5", 96, "F5"),
            ("f6", 97, "F6"), ("f7", 98, "F7"), ("f8", 100, "F8"), ("f9", 101, "F9"), ("f10", 109, "F10"),
            ("f11", 103, "F11"), ("f12", 111, "F12"), ("f13", 105, "F13"), ("f14", 107, "F14"),
            ("f15", 113, "F15"), ("f16", 106, "F16"), ("f17", 64, "F17"), ("f18", 79, "F18"),
            ("f19", 80, "F19"), ("f20", 90, "F20"),
            ("kp0", 82, "0"), ("kp1", 83, "1"), ("kp2", 84, "2"), ("kp3", 85, "3"), ("kp4", 86, "4"),
            ("kp5", 87, "5"), ("kp6", 88, "6"), ("kp7", 89, "7"), ("kp8", 91, "8"), ("kp9", 92, "9"),
            ("kp.", 65, "."), ("kp*", 67, "*"), ("kp+", 69, "+"), ("kp/", 75, "/"), ("kp-", 78, "−"),
            ("kp=", 81, "="), ("kpenter", 76, "⌅"), ("kpclear", 71, "⌧"),
        ]
        for (name, code, label) in actions { keys[name] = NamedKey(code: code, label: label) }
        return keys
    }()

    private static let byCode: [CGKeyCode: (name: String, key: NamedKey)] = {
        var table: [CGKeyCode: (String, NamedKey)] = [:]
        for (name, key) in named { table[key.code] = (name, key) }
        return table
    }()

    /// What a US keyboard types with Shift held, for when the input source
    /// cannot be read.
    static let shiftedUS: [String: String] = [
        "`": "~", "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(",
        "0": ")", "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<", ".": ">",
        "/": "?", "§": "±",
    ]

    static func name(for code: CGKeyCode) -> String? { byCode[code]?.name }
    static func key(for code: CGKeyCode) -> NamedKey? { byCode[code]?.key }

    static let functionKeys: Set<CGKeyCode> = Set((1...20).compactMap { named["f\($0)"]?.code })
    static let navigationKeys: Set<CGKeyCode> = [115, 116, 117, 119, 121, 123, 124, 125, 126]
    static let keypadKeys: Set<CGKeyCode> = Set(named.filter { $0.key.hasPrefix("kp") }.map(\.value.code))

    /// Flags a real keyboard sets on these keys by itself.
    static func intrinsicFlags(for code: CGKeyCode) -> CGEventFlags {
        if code >= 123 && code <= 126 { return [.maskNumericPad, .maskSecondaryFn] }
        if functionKeys.contains(code) || navigationKeys.contains(code) { return .maskSecondaryFn }
        if keypadKeys.contains(code) { return .maskNumericPad }
        return []
    }

    /// The modifiers of a chord in the order macOS writes them: ⌃⌥⇧⌘.
    static func symbols(for flags: CGEventFlags) -> String {
        let all: [(CGEventFlags, String)] = [(.maskSecondaryFn, "fn "), (.maskControl, "⌃"), (.maskAlternate, "⌥"),
                                             (.maskShift, "⇧"), (.maskCommand, "⌘")]
        return all.compactMap { flags.contains($0.0) ? $0.1 : nil }.joined()
    }

    /// What fn turns a key into, as on a Mac laptop keyboard.
    static let fnRemap: [CGKeyCode: CGKeyCode] = [123: 115, 124: 119, 126: 116, 125: 121, 51: 117]
}
