import AppKit
import ApplicationServices

struct KeyShortcut: Codable, Hashable {
    var keyCode: CGKeyCode
    var modifiers: CGEventFlags
    init(keyCode: CGKeyCode, modifiers: CGEventFlags) { self.keyCode = keyCode; self.modifiers = modifiers.intersection(Self.mask(for: keyCode)) }
    /// ⌘⌃⌥⇧, and fn too on a key that does not carry it by itself, so fn-Space
    /// is a shortcut of its own. The arrows, the navigation keys and the F-keys
    /// always arrive with fn (`ShortcutSender.keyboardFlags`), so there it is dropped;
    /// so is Enter (76), which a laptop only types as fn-Return.
    static func mask(for keyCode: CGKeyCode) -> CGEventFlags {
        keyCode == 76 || ShortcutSender.keyboardFlags(for: keyCode).contains(.maskSecondaryFn) ? .shortcutMask : CGEventFlags.shortcutMask.union(.maskSecondaryFn)
    }
    private enum CodingKeys: String, CodingKey { case keyCode, modifiers, displayName }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(keyCode: try values.decode(CGKeyCode.self, forKey: .keyCode), modifiers: CGEventFlags(rawValue: try values.decode(UInt64.self, forKey: .modifiers)))
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self); try values.encode(keyCode, forKey: .keyCode); try values.encode(modifiers.rawValue, forKey: .modifiers)
        // For pages, which cannot name a key code. Never read back.
        try values.encode(displayName, forKey: .displayName)
    }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.keyCode == rhs.keyCode && lhs.modifiers.rawValue == rhs.modifiers.rawValue }
    func hash(into hasher: inout Hasher) { hasher.combine(keyCode); hasher.combine(modifiers.rawValue) }
    var isValid: Bool { keyCode < 128 && !modifiers.isEmpty }
    var displayName: String {
        let labels: [(CGEventFlags, String)] = [(.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘")]
        let fn = modifiers.contains(.maskSecondaryFn) ? "fn " : ""
        return fn + labels.compactMap { modifiers.contains($0.0) ? $0.1 : nil }.joined() + KeyNames.name(for: keyCode)
    }
}

extension CGEventFlags { static let shortcutMask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift] }

enum KeyNames {
    static func name(for code: CGKeyCode) -> String {
        let names: [CGKeyCode: String] = [0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"-",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"Tab",49:"Space",51:"Delete",53:"Escape",76:"Enter",123:"←",124:"→",125:"↓",126:"↑",122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12"]
        return names[code] ?? "Key \(code)"
    }
}

enum ShortcutSender {
    // Shared by generated shortcuts and SuperKey: synthetic input must not
    // start another physical SuperKey chord or acquire its modifiers.
    static let eventMarker: Int64 = 0x4D314B59
    /// A chord ArfanMenu3 took and is handing back unchanged, such as ⌘` when
    /// window cycling found nothing to cycle. Only the Shortcut Engine reads it,
    /// and lets it through so the front app's own handling runs.
    static let replayMarker: Int64 = 0x4D33524C

    /// The flags a keyboard adds by itself: Fn on the arrows, the navigation keys
    /// and the F-keys, and the numeric-pad flag on the arrows too. macOS saves
    /// its own shortcuts on those keys with Fn and matches it, so without it a
    /// sent ⌃→ would reach the front app instead of moving a space.
    /// `KeyShortcut` never stores these flags; they are added when sending.
    static func keyboardFlags(for keyCode: CGKeyCode) -> CGEventFlags {
        if (123...126).contains(keyCode) { return [.maskSecondaryFn, .maskNumericPad] }
        return functionKeyCodes.contains(keyCode) ? .maskSecondaryFn : []
    }

    /// Help, Home, Page Up, Forward Delete, End, Page Down, and F1 through F20.
    private static let functionKeyCodes: Set<CGKeyCode> = [114, 115, 116, 117, 119, 121,
                                                           122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]

    /// What a chord is sent with: its modifiers and what the keyboard would add.
    static func flags(for shortcut: KeyShortcut) -> CGEventFlags { shortcut.modifiers.union(keyboardFlags(for: shortcut.keyCode)) }

    static func emit(_ shortcut: KeyShortcut, to processID: pid_t? = nil, marker: Int64 = eventMarker) {
        guard shortcut.isValid, let down = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: true), let up = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: false) else { return }
        for event in [down, up] {
            event.flags = flags(for: shortcut)
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            if let processID { event.postToPid(processID) }
            else { event.post(tap: .cghidEventTap) }
        }
    }
}
