import AppKit

/// Feeds the Keyboard Page's Test Pad.
///
/// Menu1 drew this from an `NSView` watching `keyDown`, `keyUp`, and
/// `flagsChanged`. A web page sees none of that faithfully — Caps Lock and Fn
/// barely register, and the synthetic modifiers SuperKey emits are exactly the
/// thing being tested — so the same monitor runs natively and the page renders
/// the tokens it sends.
@MainActor
final class TestPadMonitor {
    private static let modifierSymbols: [UInt16: String] = [
        59: "⌃", 62: "⌃", 58: "⌥", 61: "⌥", 56: "⇧", 60: "⇧",
        55: "⌘", 54: "⌘", 57: "⇪", 63: "fn",
    ]

    private var monitor: Any?
    private let emit: ([String: Any]) -> Void

    init(emit: @escaping ([String: Any]) -> Void) { self.emit = emit }

    var isWatching: Bool { monitor != nil }

    func start(in window: NSWindow?) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self, weak window] event in
            guard let self, let window, window.isKeyWindow,
                  event.window == nil || event.window === window else { return event }
            self.record(event)
            return event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    private func record(_ event: NSEvent) {
        switch event.type {
        case .flagsChanged:
            guard let symbol = Self.modifierSymbols[event.keyCode] else { return }
            let down = event.modifierFlags.contains(Self.modifierFlag(for: event.keyCode))
            emit(["token": "\(symbol)\(down ? "↓" : "↑")", "isModifier": true])
        case .keyDown:
            let key = Self.displayKey(for: event)
            let required: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
            let message = event.modifierFlags.intersection(required) == required
                ? "SuperKey detected: ⌃⌥⇧⌘\(key)"
                : "Last key: \(key)"
            emit(["token": "\(key)\(event.isARepeat ? "↻" : "↓")", "isModifier": false, "message": message])
        case .keyUp:
            emit(["token": "\(Self.displayKey(for: event))↑", "isModifier": false])
        default:
            break
        }
    }

    private static func modifierFlag(for keyCode: UInt16) -> NSEvent.ModifierFlags {
        switch keyCode {
        case 59, 62: .control
        case 58, 61: .option
        case 56, 60: .shift
        case 55, 54: .command
        case 57: .capsLock
        case 63: .function
        default: []
        }
    }

    private static func displayKey(for event: NSEvent) -> String {
        if let value = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return value.uppercased()
        }
        switch event.keyCode {
        case 36: return "Return"
        case 48: return "Tab"
        case 49: return "Space"
        case 51: return "Delete"
        case 53: return "Escape"
        case 115: return "Home"
        case 116: return "Page Up"
        case 117: return "Forward Delete"
        case 119: return "End"
        case 121: return "Page Down"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "Key \(event.keyCode)"
        }
    }
}
