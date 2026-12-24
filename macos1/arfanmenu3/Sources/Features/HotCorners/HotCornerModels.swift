import Combine
import Foundation

enum HotCornerPosition: String, Codable, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }
    var symbol: String {
        switch self {
        case .topLeft: "arrow.up.left"
        case .topRight: "arrow.up.right"
        case .bottomLeft: "arrow.down.left"
        case .bottomRight: "arrow.down.right"
        }
    }
}

struct HotCornerDefinition: Codable, Equatable, Identifiable {
    var id: String { position.rawValue }
    var position: HotCornerPosition
    var keyboardShortcut: KeyShortcut?
    var scriptShortcutID: UUID?
    var enabled: Bool = false
    var builtInAction: BuiltInAction? = nil
    var openTarget: OpenTarget? = nil
    var action: AssignedAction? {
        AssignedAction.resolve(builtIn: builtInAction, script: scriptShortcutID, target: openTarget, keyboard: keyboardShortcut)
    }
    var isConfigured: Bool { enabled && action != nil }

    enum CodingKeys: String, CodingKey { case position, keyboardShortcut, scriptShortcutID, enabled, builtInAction, openTarget }

    init(position: HotCornerPosition, keyboardShortcut: KeyShortcut?, scriptShortcutID: UUID?,
         enabled: Bool? = nil, builtInAction: BuiltInAction? = nil, openTarget: OpenTarget? = nil) {
        self.position = position
        self.keyboardShortcut = keyboardShortcut
        self.scriptShortcutID = scriptShortcutID
        self.builtInAction = builtInAction
        self.openTarget = openTarget
        self.enabled = enabled ?? (builtInAction != nil || keyboardShortcut != nil || scriptShortcutID != nil || openTarget != nil)
    }

    // Migrate older definitions in place: assigned actions were enabled; empty corners were off.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(position: try values.decode(HotCornerPosition.self, forKey: .position),
                  keyboardShortcut: try values.decodeIfPresent(KeyShortcut.self, forKey: .keyboardShortcut),
                  scriptShortcutID: try values.decodeIfPresent(UUID.self, forKey: .scriptShortcutID),
                  enabled: try values.decodeIfPresent(Bool.self, forKey: .enabled),
                  builtInAction: try values.decodeIfPresent(BuiltInAction.self, forKey: .builtInAction),
                  openTarget: try values.decodeIfPresent(OpenTarget.self, forKey: .openTarget))
    }
}

enum HotCornerDefaults {
    static let all = HotCornerPosition.allCases.map {
        HotCornerDefinition(position: $0, keyboardShortcut: nil, scriptShortcutID: nil)
    }
}

@MainActor
final class HotCornerSettings: ObservableObject {
    private static let definitionsKey = "hotCornerDefinitions"
    private static let defaultsVersionKey = "hotCornerDefaultsVersion"
    private let defaults: UserDefaults
    @Published var definitions: [HotCornerDefinition] { didSet { save() } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.definitionsKey),
           let value = try? JSONDecoder().decode([HotCornerDefinition].self, from: data) {
            let existing = Set(value.map(\.id))
            definitions = value + HotCornerDefaults.all.filter { !existing.contains($0.id) }
        } else { definitions = HotCornerDefaults.all }
    }

    /// Every corner starts empty. The version key is still stamped so the old
    /// top-left default is never applied to an install that predates this.
    func configureDefaults() {
        guard defaults.integer(forKey: Self.defaultsVersionKey) < 1 else { return }
        defaults.set(1, forKey: Self.defaultsVersionKey)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(definitions), forKey: Self.definitionsKey)
    }
}
