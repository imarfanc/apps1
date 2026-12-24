import AppKit

extension ScriptColor {
    /// The same nine colors as hex, for the web pages and the Menu Panel.
    var hex: String {
        switch self {
        case .blue: "#0a84ff"
        case .purple: "#bf5af2"
        case .pink: "#ff375f"
        case .red: "#ff453a"
        case .orange: "#ff9f0a"
        case .yellow: "#ffd60a"
        case .green: "#32d74b"
        case .teal: "#40c8e0"
        case .gray: "#98989d"
        }
    }
}

extension ScriptShortcut {
    /// SF Symbol names come from free text, so fall back rather than draw nothing.
    var validSymbol: String { NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) == nil ? "terminal" : symbolName }
}
