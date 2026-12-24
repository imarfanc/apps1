import Foundation

/// App actions any assignable Feature can run. A new case is offered everywhere:
/// pages list `allCases` from the State Snapshot, and `AppModel.perform` runs it.
enum BuiltInAction: String, Codable, CaseIterable {
    case quickPanel, appSwitcher, launcher, screenshot, clipboard
    var title: String {
        switch self {
        case .quickPanel: "Quick Panel"
        case .appSwitcher: "Show/Hide App Switcher"
        case .launcher: "App Launcher"
        case .screenshot: "Take Screenshot"
        case .clipboard: "Clipboard History"
        }
    }

    /// Ids saved before App Switcher was renamed from App Palette (1.6.0 and
    /// earlier). Never reuse one of these for a new action.
    static let legacyIDs: [String: BuiltInAction] = ["appPalette": .appSwitcher]

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let action = BuiltInAction(rawValue: raw) ?? Self.legacyIDs[raw] else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown built-in action “\(raw)”."))
        }
        self = action
    }
}

/// A website or a file or folder to open. May be saved unfinished: the action
/// only exists once `url` does, so an empty field runs nothing.
struct OpenTarget: Codable, Hashable {
    enum Kind: String, Codable { case website, file }
    static let maximumLength = 4096
    var kind: Kind
    var destination: String

    var isValid: Bool { destination.count <= Self.maximumLength }
    var url: URL? {
        guard !destination.isEmpty, isValid,
              !destination.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        if kind == .file { return destination.hasPrefix("/") ? URL(fileURLWithPath: destination) : nil }
        guard let url = URL(string: destination),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""), let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

/// What a Hot Corner, gesture, Menu Bar Items entry or function key runs. Each
/// stores its fields under its own saved keys; this is the one meaning of them.
enum AssignedAction: Equatable {
    case builtIn(BuiltInAction)
    case script(UUID)
    case keyboard(KeyShortcut)
    case open(URL)

    /// A gesture keeps its chord while something else is selected, so the chord
    /// comes last, and an unfinished target must not fall back to it.
    static func resolve(builtIn: BuiltInAction?, script: UUID?, target: OpenTarget?, keyboard: KeyShortcut?) -> AssignedAction? {
        if let builtIn { return .builtIn(builtIn) }
        if let script { return .script(script) }
        if let target { return target.url.map(AssignedAction.open) }
        return keyboard.map(AssignedAction.keyboard)
    }
}
