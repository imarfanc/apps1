import Foundation

enum ShortcutLibraryTransferError: LocalizedError {
    case unsupportedVersion(Int)
    case duplicateIdentifiers
    case couldNotSave

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): "Shortcut library version \(version) is not supported."
        case .duplicateIdentifiers: "The imported library contains duplicate shortcut identifiers."
        case .couldNotSave: "The imported shortcuts could not be saved."
        }
    }
}

@MainActor
final class ShortcutLibrary: ObservableObject {
    @Published private(set) var shortcuts: [ScriptShortcut] = []
    @Published private(set) var loadError: String?
    private let fileURL: URL
    private let defaults: UserDefaults
    private let now: () -> Date
    private static let seedKey = "shortcutLibrarySeedVersion"
    private static let seedVersion = 4

    convenience init() {
        let base = AppStorage.supportDirectory.appendingPathComponent("Shortcuts", isDirectory: true)
        self.init(fileURL: base.appendingPathComponent("library.json"), defaults: .standard)
    }

    init(fileURL: URL, defaults: UserDefaults, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL; self.defaults = defaults; self.now = now
        load()
        seedIfNeeded()
    }

    var pinned: [ScriptShortcut] { ordered.filter(\.isPinned) }
    var ordered: [ScriptShortcut] { shortcuts.sorted { $0.order == $1.order ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending : $0.order < $1.order } }
    var categories: [String] { Array(Set(shortcuts.map(\.category))).sorted() }
    func shortcut(id: UUID) -> ScriptShortcut? { shortcuts.first { $0.id == id } }

    func upsert(_ shortcut: ScriptShortcut) {
        var value = shortcut; value.updatedAt = now()
        if let index = shortcuts.firstIndex(where: { $0.id == value.id }) { shortcuts[index] = value }
        else { value.order = (shortcuts.map(\.order).max() ?? -1) + 1; shortcuts.append(value) }
        normalizeOrder(); persist()
    }

    func delete(id: UUID) { shortcuts.removeAll { $0.id == id }; normalizeOrder(); persist() }
    func duplicate(id: UUID) -> ScriptShortcut? {
        guard var copy = shortcut(id: id) else { return nil }
        let date = now(); copy.id = UUID(); copy.name += " Copy"; copy.origin = .user; copy.hotkey = nil; copy.isPinned = false; copy.createdAt = date; copy.updatedAt = date
        upsert(copy); return copy
    }
    func togglePin(id: UUID) { guard var value = shortcut(id: id) else { return }; value.isPinned.toggle(); upsert(value) }

    func exportData() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(ShortcutLibraryFile(version: 1, shortcuts: ordered))
    }

    /// Reads a library file without saving it, so a settings import can check
    /// every part before it writes any.
    @discardableResult
    nonisolated static func validate(_ data: Data) throws -> ShortcutLibraryFile {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let imported = try decoder.decode(ShortcutLibraryFile.self, from: data)
        guard imported.version == 1 else { throw ShortcutLibraryTransferError.unsupportedVersion(imported.version) }
        guard Set(imported.shortcuts.map(\.id)).count == imported.shortcuts.count else { throw ShortcutLibraryTransferError.duplicateIdentifiers }
        return imported
    }

    func importData(_ data: Data) throws {
        let imported = try Self.validate(data)
        let previous = shortcuts
        shortcuts = imported.shortcuts
        normalizeOrder()
        guard persist() else { shortcuts = previous; normalizeOrder(); throw ShortcutLibraryTransferError.couldNotSave }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do { let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; shortcuts = try decoder.decode(ShortcutLibraryFile.self, from: Data(contentsOf: fileURL)).shortcuts; normalizeOrder() }
        catch { loadError = "The shortcut library could not be read. A new library will be used."; shortcuts = [] }
    }

    private func seedIfNeeded() {
        let installedVersion = defaults.integer(forKey: Self.seedKey)
        guard installedVersion < Self.seedVersion else { return }
        let date = now()
        if installedVersion == 0 { shortcuts.append(contentsOf: Self.builtIns(at: date)) }
        else {
            if installedVersion < 2 { shortcuts.append(Self.pythonExample(at: date, order: shortcuts.count)) }
            if installedVersion < 3 {
                shortcuts.append(Self.mixedLanguagesExample(at: date, order: shortcuts.count))
                shortcuts.append(Self.resizeWindowExample(at: date, order: shortcuts.count))
            }
            if installedVersion < 4 {
                if let index = shortcuts.firstIndex(where: { $0.origin == .builtIn && $0.name == "Resize & Center Active Window" }) {
                    shortcuts[index].name = "resize1"
                    shortcuts[index].updatedAt = date
                } else if !shortcuts.contains(where: { $0.name.localizedCaseInsensitiveCompare("resize1") == .orderedSame }) {
                    shortcuts.append(Self.resizeWindowExample(at: date, order: shortcuts.count))
                }
            }
        }
        normalizeOrder()
        if persist() { defaults.set(Self.seedVersion, forKey: Self.seedKey) }
    }

    private func normalizeOrder() {
        for index in shortcuts.indices { shortcuts[index].order = index }
    }
    @discardableResult private func persist() -> Bool {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(ShortcutLibraryFile(version: 1, shortcuts: shortcuts)).write(to: fileURL, options: .atomic)
            loadError = nil
            return true
        } catch { loadError = "Could not save shortcuts: \(error.localizedDescription)"; return false }
    }

    private static func builtIns(at date: Date) -> [ScriptShortcut] {
        [
            .init(id: UUID(), name: "Open Downloads", language: .zsh, category: "Files", color: .blue, symbolName: "folder", source: "#!/bin/zsh\nopen \"$HOME/Downloads\"", hotkey: nil, isPinned: true, origin: .builtIn, order: 0, createdAt: date, updatedAt: date),
            .init(id: UUID(), name: "Copy Current Date", language: .zsh, category: "Utilities", color: .orange, symbolName: "calendar", source: "#!/bin/zsh\ndate '+%Y-%m-%d' | pbcopy", hotkey: nil, isPinned: true, origin: .builtIn, order: 1, createdAt: date, updatedAt: date),
            .init(id: UUID(), name: "Open System Settings", language: .appleScript, category: "System", color: .gray, symbolName: "gearshape", source: "tell application \"System Settings\" to activate", hotkey: nil, isPinned: false, origin: .builtIn, order: 2, createdAt: date, updatedAt: date),
            .init(id: UUID(), name: "New Finder Window", language: .appleScript, category: "Apps", color: .blue, symbolName: "macwindow.badge.plus", source: "tell application \"Finder\" to make new Finder window", hotkey: nil, isPinned: false, origin: .builtIn, order: 3, createdAt: date, updatedAt: date),
            pythonExample(at: date, order: 4),
            mixedLanguagesExample(at: date, order: 5),
            resizeWindowExample(at: date, order: 6),
        ]
    }

    private static func pythonExample(at date: Date, order: Int) -> ScriptShortcut {
        .init(id: UUID(), name: "Python System Info", language: .python, category: "Utilities", color: .green,
              symbolName: "terminal", source: "import platform\n\nprint(f\"Python {platform.python_version()} on {platform.system()}\")",
              hotkey: nil, isPinned: false, origin: .builtIn, order: order, createdAt: date, updatedAt: date)
    }

    private static func mixedLanguagesExample(at date: Date, order: Int) -> ScriptShortcut {
        let source = #"""
        #!/bin/zsh
        set -euo pipefail

        apple_result="$(osascript <<'APPLESCRIPT'
        return "AppleScript says hello"
        APPLESCRIPT
        )"

        python_result="$(uv run python - <<'PYTHON'
        print("Python says hello")
        PYTHON
        )"

        javascript_result="$(osascript -l JavaScript <<'JAVASCRIPT'
        const message = "JavaScript says hello";
        message;
        JAVASCRIPT
        )"

        printf '%s\n%s\n%s\n' "$apple_result" "$python_result" "$javascript_result"
        """#
        return .init(id: UUID(), name: "Zsh Language Mix", language: .zsh, category: "Utilities", color: .purple,
                     symbolName: "wand.and.stars", source: source, hotkey: nil, isPinned: false, origin: .builtIn,
                     order: order, createdAt: date, updatedAt: date)
    }

    private static func resizeWindowExample(at date: Date, order: Int) -> ScriptShortcut {
        let source = #"""
        set targetBundleID to system attribute "MENU3_TARGET_APP_BUNDLE_ID"
        if targetBundleID is "" then error "No active application was captured."

        tell application "Finder" to set screenBounds to bounds of window of desktop
        set screenWidth to item 3 of screenBounds
        set screenHeight to item 4 of screenBounds
        set targetWidth to 1200
        set targetHeight to 800
        if targetWidth > screenWidth - 160 then set targetWidth to screenWidth - 160
        if targetHeight > screenHeight - 160 then set targetHeight to screenHeight - 160
        set targetX to (screenWidth - targetWidth) / 2
        set targetY to (screenHeight - targetHeight) / 2

        tell application "System Events"
            set targetProcess to first application process whose bundle identifier is targetBundleID
            if (count of windows of targetProcess) is 0 then error "The active application has no windows."
            set position of front window of targetProcess to {targetX, targetY}
            set size of front window of targetProcess to {targetWidth, targetHeight}
            set frontmost of targetProcess to true
        end tell
        """#
        return .init(id: UUID(), name: "resize1", language: .appleScript, category: "System", color: .teal,
                     symbolName: "macwindow.badge.plus", source: source, hotkey: nil, isPinned: false, origin: .builtIn,
                     order: order, createdAt: date, updatedAt: date)
    }
}
