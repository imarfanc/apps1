import AppKit

enum KeepAwakeColor: String, CaseIterable {
    case amber, orange, green, blue, purple

    var color: NSColor {
        switch self {
        case .amber: NSColor(srgbRed: 1, green: 0.69, blue: 0, alpha: 1)
        case .orange: .systemOrange
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        }
    }
}
