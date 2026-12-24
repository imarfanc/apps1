import Foundation

enum ScriptLanguage: String, Codable, CaseIterable, Identifiable {
    case appleScript
    case zsh
    case python
    var id: String { rawValue }
    var title: String {
        switch self {
        case .appleScript: "AppleScript"
        case .zsh: "Zsh"
        case .python: "Python (uv)"
        }
    }
    var executable: URL {
        switch self {
        case .appleScript: URL(fileURLWithPath: "/usr/bin/osascript")
        case .zsh: URL(fileURLWithPath: "/bin/zsh")
        case .python: URL(fileURLWithPath: "/usr/bin/env")
        }
    }
    var arguments: [String] {
        switch self {
        case .appleScript: ["-"]
        case .zsh: ["-l"]
        case .python: ["uv", "run", "python", "-"]
        }
    }
    var sample: String {
        switch self {
        case .appleScript: "tell application \"Finder\"\n    display dialog \"Hello from ArfanMenu3\"\nend tell"
        case .zsh: "#!/bin/zsh\necho \"Hello from ArfanMenu3\""
        case .python: "print(\"Hello from ArfanMenu3 via uv\")"
        }
    }

    static func sourceAfterChanging(from previous: ScriptLanguage, to next: ScriptLanguage, currentSource: String) -> String {
        let replace = currentSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || currentSource == previous.sample
        return replace ? next.sample : currentSource
    }
}

enum ScriptColor: String, Codable, CaseIterable, Identifiable {
    case blue, purple, pink, red, orange, yellow, green, teal, gray
    var id: String { rawValue }
}

enum ShortcutOrigin: String, Codable { case builtIn, user }

struct ScriptShortcut: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var language: ScriptLanguage
    var category: String
    var color: ScriptColor
    var symbolName: String
    var source: String
    var hotkey: KeyShortcut?
    var isPinned: Bool
    var origin: ShortcutOrigin
    var order: Int
    var createdAt: Date
    var updatedAt: Date

    static let categories = ["General", "Apps", "Files", "Web", "System", "Utilities"]

    /// The icons offered on the Appearance Tab, grouped by what a shortcut is
    /// likely to be about. A shortcut can still name any SF Symbol by hand.
    struct SymbolGroup: Codable, Equatable {
        var title: String
        var symbols: [String]
    }

    static let symbolGroups: [SymbolGroup] = [
        .init(title: "Scripting", symbols: [
            "terminal", "applescript", "curlybraces", "chevron.left.forwardslash.chevron.right",
            "bolt", "wand.and.stars", "hammer", "gearshape", "gearshape.2", "slider.horizontal.3",
            "play", "repeat", "timer",
        ]),
        .init(title: "Files", symbols: [
            "folder", "folder.badge.plus", "doc", "doc.text", "doc.on.doc", "tray", "tray.and.arrow.down",
            "archivebox", "trash", "externaldrive", "internaldrive", "clipboard", "magnifyingglass",
        ]),
        .init(title: "Apps & windows", symbols: [
            "app", "app.badge", "macwindow", "macwindow.badge.plus", "macwindow.on.rectangle",
            "rectangle.3.group", "square.grid.2x2", "dock.rectangle", "sidebar.left", "desktopcomputer",
            "display", "power",
        ]),
        .init(title: "Web & network", symbols: [
            "globe", "link", "network", "antenna.radiowaves.left.and.right", "wifi", "icloud",
            "arrow.down.circle", "arrow.up.circle", "square.and.arrow.up", "envelope", "paperplane",
        ]),
        .init(title: "System", symbols: [
            "keyboard", "computermouse", "cursorarrow.motionlines", "speaker.wave.2", "moon",
            "sun.max", "battery.100", "lock", "lock.open", "bell", "eye", "eye.slash",
        ]),
        .init(title: "Day to day", symbols: [
            "calendar", "clock", "checkmark.circle", "star", "heart", "flag", "tag", "bookmark",
            "note.text", "person", "music.note", "photo", "video", "cart", "creditcard", "sparkles",
        ]),
    ]

    /// Every offered icon, flattened — the order the groups are in.
    static let symbols = symbolGroups.flatMap(\.symbols)

    static func defaultName(at date: Date = Date()) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yy.M.d_HH.mm"
        return "shortcut-\(formatter.string(from: date))"
    }

    static func new(at date: Date = Date()) -> ScriptShortcut {
        .init(id: UUID(), name: defaultName(at: date), language: .appleScript, category: "General", color: .blue,
              symbolName: "terminal", source: ScriptLanguage.appleScript.sample, hotkey: nil, isPinned: false,
              origin: .user, order: 0, createdAt: date, updatedAt: date)
    }
}

struct ScriptRunResult: Identifiable, Equatable {
    let id: UUID
    let shortcutID: UUID
    let stdout: String
    let stderr: String
    let exitCode: Int32
    let startedAt: Date
    let endedAt: Date
    let wasCancelled: Bool
    var succeeded: Bool { exitCode == 0 && !wasCancelled }
}

struct ShortcutLibraryFile: Codable {
    var version: Int
    var shortcuts: [ScriptShortcut]
}
