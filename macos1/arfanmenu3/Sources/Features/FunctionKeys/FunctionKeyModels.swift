import AppKit
import ApplicationServices
import Foundation

/// The action on one of F1 through F12. A key that is off, or has no action, is
/// not in the Shortcut Engine's table at all, so it passes through untouched.
struct FunctionKeyBinding: Codable, Equatable, Identifiable {
    static let keyCodes: [CGKeyCode] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
    static let numbers = 1...12

    var number: Int
    var keyboardShortcut: KeyShortcut? = nil
    var scriptShortcutID: UUID? = nil
    var builtInAction: BuiltInAction? = nil
    var openTarget: OpenTarget? = nil
    /// Off keeps the action for later, as a gesture or a Hot Corner does.
    var enabled = false

    enum CodingKeys: String, CodingKey { case number, keyboardShortcut, scriptShortcutID, builtInAction, openTarget, enabled }

    var id: String { "f\(number)" }
    var title: String { "F\(number)" }
    var keyCode: CGKeyCode { Self.keyCodes[number - 1] }
    /// The bare key. F-key events always carry the Fn flag, which `KeyShortcut` drops.
    var plainKey: KeyShortcut { KeyShortcut(keyCode: keyCode, modifiers: []) }
    var action: AssignedAction? {
        AssignedAction.resolve(builtIn: builtInAction, script: scriptShortcutID, target: openTarget, keyboard: keyboardShortcut)
    }
    /// What the key runs right now.
    var activeAction: AssignedAction? { enabled ? action : nil }
    var isValid: Bool { Self.numbers.contains(number) && openTarget?.isValid != false && keyboardShortcut?.isValid != false }

    static let defaults = numbers.map { FunctionKeyBinding(number: $0) }

    /// One binding per key, in key order, whatever was saved or sent.
    static func normalized(_ bindings: [FunctionKeyBinding]) -> [FunctionKeyBinding] {
        defaults.map { fallback in bindings.first { $0.number == fallback.number && $0.isValid } ?? fallback }
    }
}

extension FunctionKeyBinding {
    /// Saved before the switch existed, a key with an action was on.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(number: try values.decode(Int.self, forKey: .number),
                  keyboardShortcut: try values.decodeIfPresent(KeyShortcut.self, forKey: .keyboardShortcut),
                  scriptShortcutID: try values.decodeIfPresent(UUID.self, forKey: .scriptShortcutID),
                  builtInAction: try values.decodeIfPresent(BuiltInAction.self, forKey: .builtInAction),
                  openTarget: try values.decodeIfPresent(OpenTarget.self, forKey: .openTarget))
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? (action != nil)
    }
}

/// With "Use F1, F2, etc. keys as standard function keys" off, these top-row keys
/// arrive as system-defined events rather than key codes. Key types are from
/// IOKit's `ev_keymap.h`, positions from Apple's keyboards. F3 to F6 do different
/// things across keyboards and are not all sent this way, so they are not matched.
enum FunctionKeyTopRow {
    /// `NX_SYSDEFINED`, which has no `CGEventType` case.
    static let eventMask = CGEventMask(1) << 14
    private static let auxiliaryButtons: Int16 = 8
    private static let numbers: [Int: Int] = [
        3: 1, 2: 2, // brightness down, up
        18: 7, 20: 7, // previous, rewind
        16: 8, // play
        17: 9, 19: 9, // next, fast
        7: 10, 1: 11, 0: 12, // mute, sound down, up
    ]

    struct Press: Equatable { var number: Int; var isDown: Bool; var isRepeat: Bool }

    static func press(subtype: Int16, data1: Int) -> Press? {
        guard subtype == auxiliaryButtons, let number = numbers[(data1 & 0xFFFF0000) >> 16] else { return nil }
        let state = (data1 & 0xFF00) >> 8
        guard state == 0x0A || state == 0x0B else { return nil }
        return Press(number: number, isDown: state == 0x0A, isRepeat: data1 & 1 != 0)
    }

    static func press(from event: CGEvent) -> Press? {
        guard let event = NSEvent(cgEvent: event), event.type == .systemDefined else { return nil }
        return press(subtype: event.subtype.rawValue, data1: event.data1)
    }
}

/// What macOS itself does with the function keys. Read, never written.
struct SystemFunctionKeys: Equatable {
    /// "Use F1, F2, etc. keys as standard function keys".
    var standard = false
    /// The macOS shortcut on each bare key, by key number.
    var shortcuts: [Int: String] = [:]

    private static let standardKey = "com.apple.keyboard.fnState"
    private static let names = [36: "Show Desktop", 32: "Mission Control", 33: "Application Windows"]

    /// Goes to cfprefsd for a change made in System Settings; not for every key press.
    static func readStandard() -> Bool {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return (CFPreferencesCopyAppValue(standardKey as CFString, kCFPreferencesAnyApplication) as? NSNumber)?.boolValue ?? false
    }

    /// `AppleSymbolicHotKeys` holds only what has been changed, so Show Desktop on
    /// F11 counts as on when its entry 36 is absent, as on a fresh Mac.
    static func read(standard: Bool = readStandard(),
                     symbolicHotKeys: [String: Any]? = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]) -> SystemFunctionKeys {
        var keys = SystemFunctionKeys(standard: standard)
        let entries = symbolicHotKeys ?? [:]
        if entries["36"] == nil { keys.shortcuts[11] = names[36] }
        for (id, entry) in entries {
            guard let entry = entry as? [String: Any], (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [NSNumber], parameters.count == 3,
                  let index = FunctionKeyBinding.keyCodes.firstIndex(of: CGKeyCode(truncatingIfNeeded: parameters[1].intValue)),
                  CGEventFlags(rawValue: parameters[2].uint64Value).intersection(.shortcutMask).isEmpty else { continue }
            keys.shortcuts[index + 1] = Int(id).flatMap { names[$0] } ?? "a keyboard shortcut"
        }
        return keys
    }
}
