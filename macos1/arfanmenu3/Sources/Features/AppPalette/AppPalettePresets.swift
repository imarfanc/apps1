import CoreGraphics
import Foundation

/// The actions an app starts with when the palette is turned on for it, read
/// from the YAML files in `Resources/AppPalettePresets/`. One file per app (or
/// family of bundle ids); `default.yaml` serves every other app. Adding an app
/// is adding a file: nothing here names one.
struct AppPalettePreset: Codable, Equatable {
    var name: String
    var bundleIDs: [String]
    var actions: [AppPaletteAction]
}

struct AppPalettePresets: Equatable {
    var presets: [AppPalettePreset]
    var fallback: AppPalettePreset

    /// The first preset naming this bundle id, else the generic one.
    func preset(bundleID: String) -> AppPalettePreset {
        presets.first { $0.bundleIDs.contains { $0.lowercased() == bundleID.lowercased() } } ?? fallback
    }

    /// A new app's entry: its preset's actions, its preset's name when the app
    /// does not supply one.
    func app(bundleID: String, name: String?) -> AppPaletteApp {
        let preset = preset(bundleID: bundleID)
        return AppPaletteApp(bundleID: bundleID, name: name ?? (preset == fallback ? bundleID : preset.name), actions: preset.actions)
    }

    enum LoadError: LocalizedError, Equatable {
        case file(String, String)
        var errorDescription: String? { if case .file(let name, let reason) = self { "\(name): \(reason)" } else { nil } }
    }

    /// The bundled presets. A preset that does not read is a build mistake:
    /// the self-test reads every file, and the app falls back to the four
    /// generic actions rather than failing.
    static let bundled: AppPalettePresets = {
        do { return try load(directory: directory) }
        catch {
            DebugLog.shared.log("app-palette", "Presets did not load: \(error.localizedDescription)")
            return AppPalettePresets(presets: [], fallback: generic)
        }
    }()

    static var directory: URL {
        #if SELFTEST
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AppPalettePresets")
        #else
        Bundle.main.resourceURL?.appendingPathComponent("AppPalettePresets") ?? URL(fileURLWithPath: "/nonexistent")
        #endif
    }

    /// Hide, Quit, New and New with Shift: the generic set, also used when the files are missing.
    static let generic = AppPalettePreset(name: "Any app", bundleIDs: [], actions: [
        AppPaletteAction(id: "hide", title: "Hide", symbol: "eye.slash", shortcut: KeyShortcut(keyCode: 4, modifiers: .maskCommand)),
        AppPaletteAction(id: "quit", title: "Quit", symbol: "power", shortcut: KeyShortcut(keyCode: 12, modifiers: .maskCommand)),
        AppPaletteAction(id: "new", title: "New", symbol: "plus.square", shortcut: KeyShortcut(keyCode: 45, modifiers: .maskCommand)),
        AppPaletteAction(id: "new-shift", title: "New (Shift)", symbol: "plus.square.on.square",
                         shortcut: KeyShortcut(keyCode: 45, modifiers: [.maskCommand, .maskShift])),
    ])

    static func load(directory: URL) throws -> AppPalettePresets {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { ["yaml", "yml"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var presets: [AppPalettePreset] = []
        var fallback: AppPalettePreset?
        for file in files {
            let name = file.lastPathComponent
            do {
                let (preset, isDefault) = try read(String(contentsOf: file, encoding: .utf8))
                if isDefault {
                    guard fallback == nil else { throw LoadError.file(name, "a second file says default: true") }
                    fallback = preset
                } else { presets.append(preset) }
            } catch let error as LoadError { throw error }
            catch { throw LoadError.file(name, error.localizedDescription) }
        }
        return AppPalettePresets(presets: presets, fallback: fallback ?? generic)
    }

    /// One preset file. Each action is `title`, `symbol` and `keys`, such as
    /// `shift+cmd+n`, and optionally `rightClick` and `middleClick` chords; its
    /// id comes from its title.
    static func read(_ text: String) throws -> (AppPalettePreset, isDefault: Bool) {
        func fail(_ reason: String) -> Error { NSError(domain: "AppPalettePresets", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]) }
        guard let document = try YAML.parse(text) as? [String: Any] else { throw fail("expected name, bundleIDs and actions") }
        guard let name = document["name"] as? String, !name.isEmpty else { throw fail("name is missing") }
        let isDefault = (document["default"] as? NSNumber)?.boolValue == true
        let bundleIDs = (document["bundleIDs"] as? [Any] ?? []).compactMap { $0 as? String }
        guard isDefault || !bundleIDs.isEmpty else { throw fail("bundleIDs is missing") }
        guard let list = document["actions"] as? [Any], !list.isEmpty, list.count <= AppPaletteApp.maximumActions else {
            throw fail("actions needs 1 to \(AppPaletteApp.maximumActions) entries")
        }
        var actions: [AppPaletteAction] = []
        for (index, entry) in list.enumerated() {
            guard let body = entry as? [String: Any], let title = body["title"] as? String,
                  let symbol = body["symbol"] as? String, let keys = body["keys"] as? String else {
                throw fail("action \(index + 1) needs title, symbol and keys")
            }
            guard let shortcut = AppPaletteKeys.shortcut(keys) else { throw fail("action \(index + 1): “\(keys)” is not a key chord") }
            /// `rightClick` and `middleClick` are optional key chords of their own.
            func optional(_ key: String) throws -> KeyShortcut? {
                guard let raw = body[key], !(raw is NSNull) else { return nil }
                guard let text = raw as? String, let chord = AppPaletteKeys.shortcut(text) else { throw fail("action \(index + 1): \(key) is not a key chord") }
                return chord
            }
            var id = AppPaletteKeys.slug(title)
            while actions.contains(where: { $0.id == id }) { id += "-2" }
            let action = AppPaletteAction(id: id, title: title, symbol: symbol, shortcut: shortcut,
                                          rightClick: try optional("rightClick"), middleClick: try optional("middleClick"))
            guard action.isValid else { throw fail("action \(index + 1) is too long or empty") }
            actions.append(action)
        }
        return (AppPalettePreset(name: name, bundleIDs: bundleIDs, actions: actions), isDefault)
    }
}

/// Key chords as people write them in the preset files: `cmd+n`, `shift+cmd+n`.
enum AppPaletteKeys {
    static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand, "⌘": .maskCommand,
        "shift": .maskShift, "⇧": .maskShift,
        "option": .maskAlternate, "opt": .maskAlternate, "alt": .maskAlternate, "⌥": .maskAlternate,
        "ctrl": .maskControl, "control": .maskControl, "⌃": .maskControl,
    ]

    static let keys: [String: CGKeyCode] = {
        var table: [String: CGKeyCode] = [:]
        for code in CGKeyCode(0)..<128 {
            let name = KeyNames.name(for: code)
            if !name.hasPrefix("Key ") { table[name.lowercased()] = code }
        }
        let aliases: [String: CGKeyCode] = [
            "`": 50, "return": 36, "space": 49, "tab": 48, "esc": 53, "escape": 53, "delete": 51, "backspace": 51,
            "left": 123, "right": 124, "down": 125, "up": 126, "enter": 76, "comma": 43, "period": 47,
            "plus": 24, "minus": 27, "slash": 44, "backslash": 42,
        ]
        table.merge(aliases) { _, alias in alias }
        return table
    }()

    /// At least one modifier, and exactly one key, which comes last.
    static func shortcut(_ text: String) -> KeyShortcut? {
        // "+" can name the key itself ("cmd++"), so split from the end.
        var parts = text.lowercased().replacingOccurrences(of: " ", with: "").components(separatedBy: "+")
        if text.hasSuffix("++") { parts.removeLast(2); parts.append("plus") }
        guard let key = parts.popLast(), let code = keys[key], !parts.isEmpty else { return nil }
        var flags: CGEventFlags = []
        for part in parts {
            guard let flag = modifiers[part] else { return nil }
            flags.insert(flag)
        }
        let shortcut = KeyShortcut(keyCode: code, modifiers: flags)
        return shortcut.isValid ? shortcut : nil
    }

    static func slug(_ title: String) -> String {
        let words = title.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let slug = words.joined(separator: "-")
        return slug.isEmpty ? "action" : String(slug.prefix(48))
    }
}
