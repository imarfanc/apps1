import AppKit
import Carbon.HIToolbox

/// A key chord that shows or hides the keyboard from any app.
struct Hotkey: Codable, Equatable {
    var keyCode: UInt16
    /// `NSEvent.ModifierFlags` bits, limited to ⌃⌥⇧⌘.
    var modifiers: UInt

    static let allowed: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    static let standard = Hotkey(keyCode: 40, flags: [.control, .option, .command])

    init(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        modifiers = flags.intersection(Self.allowed).rawValue
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    /// A bare letter would be swallowed everywhere, so only an F-key may stand alone.
    var isValid: Bool {
        guard keyCode < 128, KeyCatalog.key(for: keyCode)?.modifier == nil else { return false }
        return !flags.isEmpty || KeyCatalog.functionKeys.contains(keyCode)
    }

    var carbonModifiers: UInt32 {
        var value = 0
        if flags.contains(.control) { value |= controlKey }
        if flags.contains(.option) { value |= optionKey }
        if flags.contains(.shift) { value |= shiftKey }
        if flags.contains(.command) { value |= cmdKey }
        return UInt32(value)
    }

    func displayName(translator: KeyTranslator? = nil) -> String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let prefix = symbols.compactMap { flags.contains($0.0) ? $0.1 : nil }.joined()
        let known = KeyCatalog.key(for: keyCode)
        let key: String
        if keyCode == 49 { key = "Space" } else if let label = known?.label { key = label } else {
            key = (translator?.string(for: keyCode, shift: false, option: false, caps: false)
                   ?? KeyCatalog.name(for: keyCode) ?? "Key \(keyCode)").uppercased()
        }
        return prefix + key
    }
}

enum ScreenCorner: String, CaseIterable, Codable {
    case topLeft, topRight, bottomLeft, bottomRight

    var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }
}

enum PanelAppearance: String, CaseIterable {
    case dark, light, system

    var title: String {
        switch self {
        case .dark: "Dark"
        case .light: "Light"
        case .system: "Match system"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .dark: NSAppearance(named: .darkAqua)
        case .light: NSAppearance(named: .aqua)
        case .system: nil
        }
    }
}

/// Everything the user can choose, kept in UserDefaults. A change posts
/// `didChange`; the app delegate then brings every part of the app in line.
final class Settings {
    static let didChange = Notification.Name("ArfanKeys1SettingsDidChange")
    static let cornerDelays: [TimeInterval] = [0, 0.25, 0.5, 1]
    static let tooltipDelays: [TimeInterval] = [0, 0.15, 0.35, 0.6, 1, 1.5]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["showAtLaunch": true, "highlightPhysicalKeys": true, "opacity": 1.0,
                                     "hotCornerDelay": 0.25, "tooltipDelay": 0.35, "keySounds": true, "showSuggestions": true])
    }

    private func changed() { NotificationCenter.default.post(name: Self.didChange, object: self) }

    var layoutID: String {
        get { defaults.string(forKey: "layout") ?? LayoutStore.defaultID }
        set {
            let history = [newValue, layoutID] + recentLayoutIDs
            var seen = Set<String>()
            defaults.set(Array(history.filter { seen.insert($0).inserted }.prefix(3)), forKey: "recentLayouts")
            defaults.set(newValue, forKey: "layout")
            changed()
        }
    }

    var recentLayoutIDs: [String] { defaults.stringArray(forKey: "recentLayouts") ?? [] }

    static let sizePresets = [100, 120, 90, 80, 70, 110, 60]
    var recentSizes: [Int] { defaults.array(forKey: "recentSizes") as? [Int] ?? [] }

    func recordSize(_ percent: Int) {
        guard Self.sizePresets.contains(percent) else { return }
        defaults.set(Array(([percent] + recentSizes.filter { $0 != percent }).prefix(2)), forKey: "recentSizes")
    }

    /// Nil when the user cleared it. A fresh install starts with ⌃⌥⌘K.
    var hotkey: Hotkey? {
        get {
            guard let data = defaults.data(forKey: "hotkey") else { return .standard }
            guard let hotkey = try? JSONDecoder().decode(Hotkey.self, from: data), hotkey.isValid else { return nil }
            return hotkey
        }
        set {
            // Empty data records "cleared", which is not the same as "never set".
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "hotkey")
            changed()
        }
    }

    var hotCorners: Set<ScreenCorner> {
        get { Set((defaults.stringArray(forKey: "hotCorners") ?? []).compactMap(ScreenCorner.init)) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: "hotCorners"); changed() }
    }

    /// How long the pointer must rest in a corner, in seconds.
    var hotCornerDelay: TimeInterval {
        get { min(max(defaults.double(forKey: "hotCornerDelay"), 0), 5) }
        set { defaults.set(newValue, forKey: "hotCornerDelay"); changed() }
    }

    var opacity: Double {
        get { min(max(defaults.double(forKey: "opacity"), 0.3), 1) }
        set { defaults.set(min(max(newValue, 0.3), 1), forKey: "opacity"); changed() }
    }

    var appearance: PanelAppearance {
        get { defaults.string(forKey: "appearance").flatMap(PanelAppearance.init) ?? .dark }
        set { defaults.set(newValue.rawValue, forKey: "appearance"); changed() }
    }

    var showAtLaunch: Bool {
        get { defaults.bool(forKey: "showAtLaunch") }
        set { defaults.set(newValue, forKey: "showAtLaunch"); changed() }
    }

    var keySounds: Bool {
        get { defaults.bool(forKey: "keySounds") }
        set { defaults.set(newValue, forKey: "keySounds"); changed() }
    }

    /// Seconds the pointer rests on an icon before its tooltip shows.
    var tooltipDelay: TimeInterval {
        get { min(max(defaults.double(forKey: "tooltipDelay"), 0), 5) }
        set { defaults.set(newValue, forKey: "tooltipDelay"); changed() }
    }

    var showIconTooltips: Bool {
        get { defaults.object(forKey: "showIconTooltips") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showIconTooltips"); changed() }
    }

    /// Moves the space after a word to after . , ; : ! or ? typed next.
    var smartPunctuation: Bool {
        get { defaults.object(forKey: "smartPunctuation") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "smartPunctuation"); changed() }
    }

    var learnWords: Bool {
        get { defaults.object(forKey: "learnWords") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "learnWords"); changed() }
    }

    var aboveLaunchers: Bool {
        get { defaults.object(forKey: "aboveLaunchers") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "aboveLaunchers"); changed() }
    }

    /// Off unless chosen: every other value sends what is typed to a model.
    var aiProvider: PredictionProvider {
        get { defaults.string(forKey: "aiProvider").flatMap(PredictionProvider.init) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: "aiProvider"); changed() }
    }

    /// With a provider on: also suggest the next word, before a letter of it is typed.
    var predictNextWord: Bool {
        get { defaults.object(forKey: "predictNextWord") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "predictNextWord"); changed() }
    }

    /// With a provider on: ask it about the word being typed, after each letter.
    var predictCurrentWord: Bool {
        get { defaults.object(forKey: "predictCurrentWord") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "predictCurrentWord"); changed() }
    }

    /// With a provider on: read the text before the cursor from the app in front, not just what was typed.
    var readFocusedText: Bool {
        get { defaults.object(forKey: "readFocusedText") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "readFocusedText"); changed() }
    }

    /// With a provider on: whether the macOS spelling service's words are shown as well.
    var spellingWithAI: Bool {
        get { defaults.object(forKey: "spellingWithAI") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "spellingWithAI"); changed() }
    }

    /// With a provider on: show its words on a row of their own, above the local suggestions. Off keeps one row.
    var splitAISuggestions: Bool {
        get { defaults.bool(forKey: "splitAISuggestions") }
        set { defaults.set(newValue, forKey: "splitAISuggestions"); changed() }
    }

    /// Providers whose saved key has passed a test, so Settings can show the tick again after a relaunch.
    var verifiedProviders: Set<PredictionProvider> {
        get { Set((defaults.stringArray(forKey: "verifiedProviders") ?? []).compactMap(PredictionProvider.init)) }
        set {
            guard newValue != verifiedProviders else { return }
            defaults.set(newValue.map(\.rawValue).sorted(), forKey: "verifiedProviders")
            changed()
        }
    }

    /// Requests and tokens per provider since the app was first used. Saved quietly: a new total is not a
    /// settings change, and announcing one after every request would redo the whole app each time.
    var usageTotals: [PredictionProvider: PredictionUsage] {
        get {
            guard let data = defaults.data(forKey: "usageTotals"),
                  let saved = try? JSONDecoder().decode([String: PredictionUsage].self, from: data) else { return [:] }
            return Dictionary(uniqueKeysWithValues: saved.compactMap { name, usage in PredictionProvider(rawValue: name).map { ($0, usage) } })
        }
        set {
            let named = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.rawValue, $0.value) })
            defaults.set(try? JSONEncoder().encode(named), forKey: "usageTotals")
        }
    }

    var showSuggestions: Bool {
        get { defaults.bool(forKey: "showSuggestions") }
        set { defaults.set(newValue, forKey: "showSuggestions"); changed() }
    }

    var highlightPhysicalKeys: Bool {
        get { defaults.bool(forKey: "highlightPhysicalKeys") }
        set { defaults.set(newValue, forKey: "highlightPhysicalKeys"); changed() }
    }
}
