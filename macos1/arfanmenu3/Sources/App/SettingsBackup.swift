import Foundation

/// Settings and the Shortcut Library in one file, written and read on the
/// Import & Export Page, as JSON or YAML.
///
/// The file names the defaults keys it carries one by one. Values that are
/// JSON-encoded models in `UserDefaults` (gestures, App Palette, Menu Bar
/// Items…) are written as objects, so the file stays readable; anything else
/// that is binary is base64. A file carries some or all of the `Part`s, and
/// importing replaces every key of each part it carries: a key of that part
/// the file does not mention goes back to its default. Parts the file does
/// not carry are left alone. The app then restarts, because every Engine and
/// page reads its settings at launch.
///
/// A file is read and checked whole, each value against its model, before
/// anything is written, so a bad file changes nothing.
///
/// Usage statistics are a part of their own, since 1.7.0; a file that does not
/// list its parts, as every file before then, leaves them alone.
///
/// Left out on purpose: the App Launcher's record of what was opened (a
/// history, not a choice), window frames, Finder's own column preference that
/// Finder fitting remembers for this Mac, the Debug switch,
/// and the App Switcher background image file.
enum SettingsBackup {
    static let format = "ArfanMenu3 settings"
    /// 2 added `parts`, YAML, and App Switcher's names; 1 always held every part.
    static let version = 2

    /// The configuration keys, wherever in the app they are stored.
    static let keys: [String] = AppSettings.BoolKey.allCases.map(\.rawValue) + [
        "theme", "keepAwakeColor", "warmScreenStrength", "oledDimmerStrength", "superKeyTrigger", "windowCycleSort",
        "dockWindowSort", "dockIconMode", "shortcutPanelHotkey", "shortcutPanelDefaultsVersion",
        "menuBarItems", "appSwitcherConfiguration", "appSwitcherPins", "appSwitcherExclusions", "appSwitcherHotkey",
        "gestureDefinitions", "gestureDefaultsVersion", "hotCornerDefinitions", "hotCornerDefaultsVersion",
        "launchGroups", "launchGroupsSeeded", "shortcutLibrarySeedVersion", AppVolumeSetting.defaultsKey,
        "launcherConfiguration", "launcherPins", "launcherHidden", "launcherCategories", "launcherHotkey", "launcherDefaultsVersion",
        "functionKeyBindings", AppPaletteSettings.defaultsKey, Format.defaultsKey, UsageStatistics.defaultsKey,
        "screenshotHotkey", "screenshotFolder", "screenshotOptions",
        "clipboardHotkey", "clipboardHotkeyDefaulted", "clipboardOptions",
    ]

    /// Keys the app writes that a backup deliberately does not carry. The
    /// self-test fails when a key is in neither list, so a new setting cannot be
    /// left out of backups by accident.
    static let excludedKeys: Set<String> = [
        FinderColumnPreferences.managedKey, FinderColumnPreferences.previousKey, DebugMode.key,
        LauncherUsageStore.defaultsKey,
        // A previous session disabled macOS's ⌘Tab or ⌘`: recovery state for this Mac, not a preference.
        NativeCommandTab.Group.commandTab.defaultsKey, NativeCommandTab.Group.commandBacktick.defaultsKey,
        // The screenshot picker's last areas: positions on this Mac's displays.
        ScreenshotRecentArea.defaultsKey,
    ]

    /// What a person picks to export. Every key belongs to exactly one part.
    enum Part: String, CaseIterable {
        case appPalette, appSwitcher, appLauncher, shortcuts, input, general, statistics

        /// What a file that does not list its parts holds: everything but the
        /// statistics, which no such file carried.
        static let unlisted = Set(allCases).subtracting([.statistics])

        var title: String {
            switch self {
            case .appPalette: "App Palette"
            case .appSwitcher: "App Switcher"
            case .appLauncher: "App Launcher"
            case .shortcuts: "Shortcuts"
            case .input: "Mouse, keyboard and trackpad"
            case .general: "Everything else"
            case .statistics: "Usage statistics"
            }
        }
        var detail: String {
            switch self {
            case .appPalette: "The apps it is on for, their actions, and where it sits."
            case .appSwitcher: "Pins, exclusions, placement, appearance and hotkey."
            case .appLauncher: "Pins, categories, hidden apps, layout and hotkey."
            case .shortcuts: "Custom Shortcuts, the Quick Panel hotkey and Launch Groups."
            case .input: "MiddleClick, SuperKey, window cycling, DockClick, gestures, Hot Corners and function keys."
            case .general: "Appearance, Menu Bar Items, Dock icon, screen tints, app volumes, screenshots, Clipboard History settings and startup."
            case .statistics: "The totals on the Statistics page and the time kept awake. Importing replaces them."
            }
        }

        static let explicitKeys: [Part: Set<String>] = [
            .appPalette: [AppPaletteSettings.defaultsKey],
            .appSwitcher: ["appSwitcherEnabled", "appSwitcherConfiguration", "appSwitcherPins", "appSwitcherExclusions", "appSwitcherHotkey"],
            .appLauncher: ["launcherConfiguration", "launcherPins", "launcherHidden", "launcherCategories", "launcherHotkey", "launcherDefaultsVersion"],
            .shortcuts: ["shortcutPanelHotkey", "shortcutPanelDefaultsVersion", "shortcutLibrarySeedVersion", "launchGroups", "launchGroupsSeeded"],
            .input: ["middleClickEnabled", "superKeyEnabled", "superKeyNotificationsEnabled", "superKeyTrigger", "windowCycleEnabled", "windowCycleSort", "windowCycleOrderShared",
                     "dockClickEnabled", "dockMiddleClickNewWindowEnabled", "dockWindowSort", "gestureNotificationsEnabled",
                     "gestureDefinitions", "gestureDefaultsVersion", "hotCornerDefinitions", "hotCornerDefaultsVersion",
                     "functionKeyBindings", "functionKeysCaptureTopRow"],
            .statistics: [UsageStatistics.defaultsKey],
        ]

        /// A key no part names is part of Everything else.
        static func of(_ key: String) -> Part { explicitKeys.first { $0.value.contains(key) }?.key ?? .general }
        var keys: [String] { SettingsBackup.keys.filter { Part.of($0) == self } }
    }

    enum Format: String, CaseIterable {
        case json, yaml
        static let defaultsKey = "backupFormat"
        var fileExtension: String { rawValue }
        var title: String { self == .json ? "JSON" : "YAML" }

        /// By the file's extension, else by its first character: JSON starts with `{`.
        static func of(fileExtension: String?, data: Data) -> Format {
            switch fileExtension?.lowercased() {
            case "json": return .json
            case "yaml", "yml": return .yaml
            default:
                let first = data.first { ![UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r"), UInt8(ascii: "\n")].contains($0) }
                return first == UInt8(ascii: "{") ? .json : .yaml
            }
        }
    }

    enum BackupError: LocalizedError, Equatable {
        case notABackup, newerVersion(Int), badValue(String), badShortcuts(String), unreadable(Format, String)
        var errorDescription: String? {
            switch self {
            case .notABackup: "Nothing was imported. This file is not an ArfanMenu3 settings file."
            case .newerVersion(let version): "Nothing was imported. This file is version \(version), from a newer ArfanMenu3. Update the app to import it."
            case .badValue(let key): "Nothing was imported. The file's \(Part.of(key).title) settings hold a value this version cannot use, under “\(key)”."
            case .badShortcuts(let reason): "Nothing was imported. The file's Shortcut Library could not be read: \(reason)"
            case .unreadable(let format, let reason): "Nothing was imported. This \(format.title) file could not be read. \(reason)"
            }
        }
    }

    /// The file's bytes, from whatever the defaults hold now. The library is
    /// only written when the Shortcuts part is.
    static func export(from defaults: UserDefaults, shortcuts: Data?, parts: Set<Part> = Set(Part.allCases), format: Format = .json,
                       appVersion: String, date: Date = Date()) throws -> Data {
        var settings: [String: Any] = [:]
        for key in keys where parts.contains(Part.of(key)) {
            guard let value = defaults.object(forKey: key) else { continue }
            settings[key] = encoded(value)
        }
        var document: [String: Any] = [
            "format": Self.format, "version": version, "appVersion": appVersion,
            "exportedAt": ISO8601DateFormatter().string(from: date),
            "parts": Part.allCases.filter(parts.contains).map(\.rawValue),
            "settings": settings,
        ]
        if parts.contains(.shortcuts), let shortcuts { document["shortcuts"] = try JSONSerialization.jsonObject(with: shortcuts) }
        switch format {
        case .json: return try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        case .yaml: return Data(("# ArfanMenu3 settings. Import it in Settings › Import & Export.\n" + YAML.string(from: document, layout: yamlLayout(settings))).utf8)
        }
    }

    /// A YAML file reads top down: what it is first, then each part's settings
    /// under a comment naming the part, then the Shortcut Library.
    static func yamlLayout(_ settings: [String: Any]) -> YAML.Layout {
        let heads = ["format", "version", "appVersion", "exportedAt", "parts", "settings", "shortcuts"]
        let present = keys.filter { settings[$0] != nil }
        // Each part's first key carries the part's comment.
        var firstOfPart: [String: Part] = [:]
        for part in Part.allCases { if let first = present.filter({ Part.of($0) == part }).sorted().first { firstOfPart[first] = part } }
        var layout = YAML.Layout()
        layout.order = { path, names in
            switch path {
            case []: return heads.filter(names.contains)
            case ["settings"]:
                return names.sorted { left, right in
                    let a = Part.allCases.firstIndex(of: Part.of(left)) ?? 0, b = Part.allCases.firstIndex(of: Part.of(right)) ?? 0
                    return a == b ? left < right : a < b
                }
            default: return names.sorted()
            }
        }
        layout.comment = { path, key in
            switch (path, key) {
            case ([], "settings"): return "Settings, by part. A value saved as JSON sits under json:, other data under data:."
            case ([], "shortcuts"): return "The Shortcut Library: your Custom Shortcuts."
            case (["settings"], _): return firstOfPart[key].map { "\($0.title): \($0.detail)" }
            default: return nil
            }
        }
        return layout
    }

    /// What a file would change, checked whole before anything is written.
    struct Contents {
        var settings: [String: Any]
        var shortcuts: Data?
        var appVersion: String?
        var parts: Set<Part> = Part.unlisted
    }

    static func read(_ data: Data, format: Format? = nil) throws -> Contents {
        let format = format ?? Format.of(fileExtension: nil, data: data)
        let parsed: Any
        switch format {
        case .json:
            do { parsed = try JSONSerialization.jsonObject(with: data) }
            catch { throw BackupError.unreadable(.json, "Check that it is a file ArfanMenu3 exported.") }
        case .yaml:
            guard let text = String(data: data, encoding: .utf8) else { throw BackupError.unreadable(.yaml, "It is not UTF-8 text.") }
            do { parsed = try YAML.parse(text) }
            catch { throw BackupError.unreadable(.yaml, error.localizedDescription) }
        }
        guard let document = parsed as? [String: Any],
              document["format"] as? String == Self.format,
              let number = document["version"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              var raw = document["settings"] as? [String: Any] else { throw BackupError.notABackup }
        let fileVersion = number.intValue
        guard fileVersion <= version else { throw BackupError.newerVersion(fileVersion) }
        // Files from before App Switcher's rename call its keys App Palette's.
        for (old, current) in AppSettings.renamedKeys where raw[current] == nil {
            if let value = raw[old] { raw[current] = value }
        }
        var parts = Part.unlisted
        if fileVersion >= 2, let listed = document["parts"] {
            guard let names = listed as? [String] else { throw BackupError.notABackup }
            parts = Set(names.compactMap(Part.init(rawValue:)))
        }
        var settings: [String: Any] = [:]
        // Keys this version does not know, or of parts the file does not carry, are skipped rather than written.
        for key in keys where parts.contains(Part.of(key)) {
            guard let value = raw[key] else { continue }
            guard let decoded = decoded(value), accepts(key, decoded) else { throw BackupError.badValue(key) }
            settings[key] = decoded
        }
        var shortcuts: Data?
        if parts.contains(.shortcuts), let library = document["shortcuts"] {
            guard JSONSerialization.isValidJSONObject(library),
                  let encoded = try? JSONSerialization.data(withJSONObject: library) else { throw BackupError.badShortcuts("it is not a list of shortcuts.") }
            do { try ShortcutLibrary.validate(encoded) }
            catch { throw BackupError.badShortcuts(error.localizedDescription) }
            shortcuts = encoded
        }
        return Contents(settings: settings, shortcuts: shortcuts, appVersion: document["appVersion"] as? String, parts: parts)
    }

    /// Writes every key of each part the file carries: the file's value, or
    /// none so the default applies. The caller restarts the app afterwards.
    static func apply(_ contents: Contents, to defaults: UserDefaults) {
        for key in keys where contents.parts.contains(Part.of(key)) {
            if let value = contents.settings[key] { defaults.set(value, forKey: key) }
            else { defaults.removeObject(forKey: key) }
        }
    }

    // MARK: Values

    /// Booleans, numbers and strings as themselves; JSON data as the object it
    /// holds; other data as base64.
    private static func encoded(_ value: Any) -> Any {
        if let data = value as? Data {
            if let object = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) { return ["json": object] }
            return ["data": data.base64EncodedString()]
        }
        return value
    }

    private static func decoded(_ value: Any) -> Any? {
        if let wrapper = value as? [String: Any] {
            if wrapper.count == 1, let object = wrapper["json"] {
                return try? JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed)
            }
            if wrapper.count == 1, let text = wrapper["data"] as? String { return Data(base64Encoded: text) }
            return nil
        }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue }
            return number.doubleValue == number.doubleValue.rounded() ? number.intValue : number.doubleValue
        }
        return value as? String
    }

    /// Whether a value is one the app would read back, by the model it is
    /// stored as. A key with no rule here takes any plain value.
    static func accepts(_ key: String, _ value: Any) -> Bool {
        func model<T: Decodable>(_ type: T.Type, _ valid: (T) -> Bool = { _ in true }) -> Bool {
            guard let data = value as? Data, let decoded = try? JSONDecoder().decode(T.self, from: data) else { return false }
            return valid(decoded)
        }
        func choice<T: RawRepresentable>(_ type: T.Type) -> Bool where T.RawValue == String {
            (value as? String).flatMap(T.init(rawValue:)) != nil
        }
        if AppSettings.BoolKey(rawValue: key) != nil || key == "launchGroupsSeeded" { return value is Bool }
        switch key {
        case AppPaletteSettings.defaultsKey: return model(AppPaletteSettings.self) { $0.isValid }
        case "appSwitcherConfiguration": return model(AppSwitcherConfiguration.self) { $0.isValid }
        case "appSwitcherPins", "appSwitcherExclusions": return model([SwitcherSavedApp].self)
        case "appSwitcherHotkey", "shortcutPanelHotkey", "launcherHotkey", "screenshotHotkey", "clipboardHotkey": return model(KeyShortcut?.self) { $0?.isValid != false }
        case "menuBarItems": return model([CustomMenuBarItem].self) { CustomMenuBarItem.isValid($0) }
        case "gestureDefinitions": return model([GestureDefinition].self)
        case "hotCornerDefinitions": return model([HotCornerDefinition].self)
        case "launchGroups": return model([LaunchGroup].self)
        case "launcherConfiguration": return model(LauncherConfiguration.self) { $0.isValid }
        case "launcherPins", "launcherHidden": return model([LauncherSavedApp].self)
        case "launcherCategories": return model([LauncherCategory].self) { LauncherCategory.isValid($0) }
        case "functionKeyBindings": return model([FunctionKeyBinding].self)
        case AppVolumeSetting.defaultsKey: return model([AppVolumeSetting].self) { AppVolumeSetting.isValid($0) }
        case UsageStatistics.defaultsKey:
            return model(UsageStatistics.Snapshot.self) { $0.counts.values.allSatisfy { $0 >= 0 } && $0.keepAwakeSeconds >= 0 && $0.keepAwakeSeconds.isFinite }
        case "theme": return choice(AppTheme.self)
        case "keepAwakeColor": return choice(KeepAwakeColor.self)
        case "superKeyTrigger": return choice(SuperKeyTrigger.self)
        case "dockWindowSort", "windowCycleSort": return choice(WindowSort.self)
        case "dockIconMode": return choice(DockIconMode.self)
        case Format.defaultsKey: return choice(Format.self)
        case "screenshotFolder": return (value as? String).map { $0.hasPrefix("/") } ?? false
        case "screenshotOptions": return model(ScreenshotOptions.self) { $0.isValid }
        case "clipboardOptions": return model(ClipboardOptions.self) { $0.isValid }
        case "clipboardHotkeyDefaulted": return value is Bool
        case "warmScreenStrength", "oledDimmerStrength", "shortcutPanelDefaultsVersion", "gestureDefaultsVersion",
             "hotCornerDefaultsVersion", "shortcutLibrarySeedVersion", "launcherDefaultsVersion": return value is Int
        default: return true
        }
    }
}
