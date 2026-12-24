import Foundation

struct CustomMenuBarItem: Codable, Equatable, Identifiable {
    enum DisplayMode: String, Codable { case blank, text, symbol, both, verticalLine }
    var id: UUID
    var title: String
    var enabled: Bool
    /// Missing display fields preserve the original title-only / symbol-only appearance.
    var symbolName: String
    var entries: [MenuBarEntry]
    var displayMode: DisplayMode? = nil
    var customText: String? = nil
    var resolvedDisplayMode: DisplayMode { displayMode ?? (symbolName.isEmpty ? .text : .symbol) }
    var displayedText: String { [.text, .both].contains(resolvedDisplayMode) ? (customText ?? title) : "" }
    var displayedSymbol: String { [.symbol, .both].contains(resolvedDisplayMode) ? symbolName : "" }

    static func isValid(_ items: [Self]) -> Bool {
        items.count <= 20 && Set(items.map(\.id)).count == items.count && items.allSatisfy {
            $0.title.count <= 80 && ($0.customText?.count ?? 0) <= 80
                && $0.symbolName.count <= 150 && $0.entries.count <= 100
                && Set($0.entries.map(\.id)).count == $0.entries.count && $0.entries.allSatisfy(\.isValid)
        }
    }
}

struct MenuBarEntry: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case action, separator, website, file }
    var id: UUID
    var title: String
    var kind: Kind
    var builtInAction: BuiltInAction?
    var shortcutID: UUID?
    var destination: String? = nil
    var keyboardShortcut: KeyShortcut? = nil
    private var openTarget: OpenTarget? {
        switch kind {
        case .website: OpenTarget(kind: .website, destination: destination ?? "")
        case .file: OpenTarget(kind: .file, destination: destination ?? "")
        case .action, .separator: nil
        }
    }
    var destinationURL: URL? { openTarget?.url }
    var action: AssignedAction? {
        kind == .separator ? nil : AssignedAction.resolve(builtIn: builtInAction, script: shortcutID, target: openTarget, keyboard: keyboardShortcut)
    }
    var isValid: Bool {
        if kind == .separator { return builtInAction == nil && shortcutID == nil && destination == nil && keyboardShortcut == nil }
        if kind == .website || kind == .file {
            return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 120
                && builtInAction == nil && shortcutID == nil && keyboardShortcut == nil && destinationURL != nil
        }
        let chosen = [builtInAction != nil, shortcutID != nil, keyboardShortcut != nil].filter { $0 }.count
        return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 120
            && destination == nil && chosen <= 1 && keyboardShortcut?.isValid != false
    }
}
