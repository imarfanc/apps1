import ApplicationServices
import Combine
import Foundation

/// The motion a gesture is made of. Swipes move the contacts' centroid; a
/// pinch or spread changes how far the five contacts sit from it. A
/// two-finger swipe is an edge swipe, named by its direction: left starts at
/// the right edge.
enum GestureDirection: String, Codable, CaseIterable {
    case up, down, left, right, pinch, spread
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .up: "arrow.up"; case .down: "arrow.down"; case .left: "arrow.left"; case .right: "arrow.right"
        case .pinch: "arrow.down.right.and.arrow.up.left"; case .spread: "arrow.up.left.and.arrow.down.right"
        }
    }
    var isPinch: Bool { self == .pinch || self == .spread }
    /// The trackpad edge a swipe this way starts from, as an edge swipe.
    var startingEdge: String? {
        switch self {
        case .left: "right"; case .right: "left"; case .down: "top"; case .up: "bottom"
        case .pinch, .spread: nil
        }
    }
}

struct GestureDefinition: Codable, Hashable, Identifiable {
    var id: String { "\(fingerCount)-\(direction.rawValue)" }
    var fingerCount: Int
    var direction: GestureDirection
    /// Nil until a chord is recorded. Only the pinch and spread ship without one;
    /// every saved swipe has one, so older data decodes unchanged.
    var shortcut: KeyShortcut?
    var enabled: Bool
    var scriptShortcutID: UUID? = nil
    // Missing in older saved assignments: decode as nil, preserving their action.
    var builtInAction: BuiltInAction? = nil
    var openTarget: OpenTarget? = nil

    var action: AssignedAction? {
        AssignedAction.resolve(builtIn: builtInAction, script: scriptShortcutID, target: openTarget, keyboard: shortcut)
    }
    /// Two fingers swipe only from an edge, so a scroll is never mistaken for one.
    var isEdgeSwipe: Bool { fingerCount == 2 }
    /// "swipe up", "pinch", "swipe left from the right edge".
    var motion: String {
        if direction.isPinch { return direction.rawValue }
        if isEdgeSwipe, let edge = direction.startingEdge { return "swipe \(direction.rawValue) from the \(edge) edge" }
        return "swipe \(direction.rawValue)"
    }
    /// "3-finger swipe up", "5-finger pinch": the notification and conflict wording.
    var title: String { "\(fingerCount)-finger \(motion)" }
    /// "Swipe up", "Pinch": the Trackpad Page's row, under a card that names the finger count.
    var rowTitle: String { motion.prefix(1).uppercased() + motion.dropFirst() }
    /// The chord this gesture sends, when it sends one rather than doing something else.
    var sentShortcut: KeyShortcut? { if case .keyboard(let chord) = action { chord } else { nil } }
}

enum GestureDefaults {
    static let version = 3
    static let all: [GestureDefinition] = [
        .init(fingerCount: 3, direction: .up, shortcut: .init(keyCode: 18, modifiers: [.maskCommand, .maskControl, .maskAlternate, .maskShift]), enabled: false),
        .init(fingerCount: 3, direction: .down, shortcut: .init(keyCode: 14, modifiers: [.maskCommand, .maskControl, .maskAlternate, .maskShift]), enabled: false),
        .init(fingerCount: 3, direction: .left, shortcut: .init(keyCode: 48, modifiers: [.maskControl, .maskShift]), enabled: true),
        .init(fingerCount: 3, direction: .right, shortcut: .init(keyCode: 48, modifiers: .maskControl), enabled: true),
        .init(fingerCount: 4, direction: .up, shortcut: .init(keyCode: 17, modifiers: .maskCommand), enabled: true),
        .init(fingerCount: 4, direction: .down, shortcut: .init(keyCode: 13, modifiers: .maskCommand), enabled: true),
        .init(fingerCount: 4, direction: .left, shortcut: .init(keyCode: 48, modifiers: [.maskControl, .maskShift]), enabled: true),
        .init(fingerCount: 4, direction: .right, shortcut: .init(keyCode: 48, modifiers: .maskControl), enabled: true),
        // Off and without an action: macOS uses the same motions for Apps and
        // Show Desktop. Older saved lists gain these through the merge in
        // `GestureSettings.init`, so they need no defaults version.
        .init(fingerCount: 5, direction: .pinch, shortcut: nil, enabled: false),
        .init(fingerCount: 5, direction: .spread, shortcut: nil, enabled: false),
        // Edge swipes, off and without an action for the same reason: the
        // right edge is macOS's Notification Center.
        .init(fingerCount: 2, direction: .left, shortcut: nil, enabled: false),
        .init(fingerCount: 2, direction: .right, shortcut: nil, enabled: false),
        .init(fingerCount: 2, direction: .down, shortcut: nil, enabled: false),
        .init(fingerCount: 2, direction: .up, shortcut: nil, enabled: false),
    ]

    static let updatedIDs: Set<String> = ["3-up", "3-down", "3-left", "3-right", "4-left", "4-right"]
}

@MainActor
final class GestureSettings: ObservableObject {
    private static let definitionsKey = "gestureDefinitions"
    private static let defaultsVersionKey = "gestureDefaultsVersion"
    private let defaults: UserDefaults
    @Published var definitions: [GestureDefinition] { didSet { save() } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let loadedDefinitions: [GestureDefinition]
        if let data = defaults.data(forKey: Self.definitionsKey),
           let value = try? JSONDecoder().decode([GestureDefinition].self, from: data) {
            let existing = Set(value.map(\.id))
            loadedDefinitions = value + GestureDefaults.all.filter { !existing.contains($0.id) }
        } else { loadedDefinitions = GestureDefaults.all }

        if defaults.integer(forKey: Self.defaultsVersionKey) < GestureDefaults.version {
            let replacements = Dictionary(uniqueKeysWithValues: GestureDefaults.all.map { ($0.id, $0) })
            definitions = loadedDefinitions.map {
                GestureDefaults.updatedIDs.contains($0.id) ? replacements[$0.id] ?? $0 : $0
            }
            defaults.set(try? JSONEncoder().encode(definitions), forKey: Self.definitionsKey)
            defaults.set(GestureDefaults.version, forKey: Self.defaultsVersionKey)
        } else { definitions = loadedDefinitions }
    }

    func restoreDefaults() { definitions = GestureDefaults.all }

    private func save() {
        defaults.set(try? JSONEncoder().encode(definitions), forKey: Self.definitionsKey)
    }
}

/// macOS's own trackpad gestures (System Settings › Trackpad › More Gestures)
/// on the motions ArfanMenu3 also offers. Read, never written. ArfanMenu3
/// cannot claim the touch, so with one on, both run.
struct SystemTrackpadGestures: Equatable {
    /// "Apps" on macOS 26 and later, "Launchpad" before: pinch with thumb and three fingers.
    var pinch: String?
    /// "Show Desktop": spread with thumb and three fingers.
    var spread: String?
    /// "Notification Center": swipe left from the right edge with two fingers.
    var rightEdge: String?
    /// "Swipe between pages": scroll left or right with two fingers.
    var pageSwipe: String?

    static let trackpadDomains = ["com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad"]
    static let globalDomain = kCFPreferencesAnyApplication as String

    /// The system name of the gesture on this motion, when it is on. From the
    /// right edge, Notification Center takes the touch before page swiping can.
    func name(for definition: GestureDefinition) -> String? {
        switch (definition.fingerCount, definition.direction) {
        case (5, .pinch): pinch
        case (5, .spread): spread
        case (2, .left): rightEdge ?? pageSwipe
        case (2, .right): pageSwipe
        default: nil
        }
    }

    /// `TrackpadFiveFingerPinchGesture` is 2 for on and 0 for off, in both
    /// trackpad domains; it gates the five-finger pinch as a whole. The Dock
    /// keys are the two checkboxes; an absent one is on, as on a fresh Mac.
    /// macOS 26 renamed Launchpad's key to `showSpotlightGestureEnabled`.
    /// `TrackpadTwoFingerFromRightEdgeSwipeGesture` is 3 for on and 0 for off,
    /// and `AppleEnableSwipeNavigateWithScrolls` is off when page swiping is
    /// set to three fingers or off; both are on when absent.
    static func read(majorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                     value: (_ key: String, _ domain: String) -> Any? = { key, domain in
                         CFPreferencesCopyAppValue(key as CFString, domain as CFString)
                     }) -> SystemTrackpadGestures {
        func number(_ key: String, _ domain: String) -> Int? { (value(key, domain) as? NSNumber)?.intValue }
        /// Either trackpad domain turning it on counts.
        func driverEnabled(_ key: String) -> Bool {
            let values = trackpadDomains.compactMap { number(key, $0) }
            return values.isEmpty || values.contains(where: { $0 != 0 })
        }
        var gestures = SystemTrackpadGestures()
        if driverEnabled("TrackpadFiveFingerPinchGesture") {
            let dock = "com.apple.dock"
            let apps = number("showSpotlightGestureEnabled", dock) ?? number("showLaunchpadGestureEnabled", dock) ?? 1
            let desktop = number("showDesktopGestureEnabled", dock) ?? 1
            gestures.pinch = apps != 0 ? (majorVersion >= 26 ? "Apps" : "Launchpad") : nil
            gestures.spread = desktop != 0 ? "Show Desktop" : nil
        }
        if driverEnabled("TrackpadTwoFingerFromRightEdgeSwipeGesture") { gestures.rightEdge = "Notification Center" }
        if (number("AppleEnableSwipeNavigateWithScrolls", globalDomain) ?? 1) != 0 { gestures.pageSwipe = "Swipe between pages" }
        return gestures
    }
}

/// macOS's own keyboard shortcuts (System Settings › Keyboard › Keyboard
/// Shortcuts) that a chord ArfanMenu3 sends would run, by chord. Read, never
/// written. macOS takes one before any app sees the key, and it matches the Fn
/// flag too. `ShortcutSender` adds Fn where the keyboard would, so a gesture on
/// ⌃→ moves a space like the keys do. A shortcut saved with Fn on another key,
/// such as the Globe key's, is not one a sent chord can reach, so it is left out.
struct SystemKeyboardShortcuts: Equatable {
    struct Shortcut: Equatable {
        /// System Settings' name for it, when this list knows it.
        var name: String?
    }
    var shortcuts: [KeyShortcut: Shortcut] = [:]

    /// The ones named here, with the chord each ships on and whether it ships on.
    /// `AppleSymbolicHotKeys` holds only what has been changed, and a changed
    /// entry that was turned back on may keep no chord of its own.
    private static let known: [Int: (name: String, keyCode: CGKeyCode, modifiers: CGEventFlags, on: Bool)] = {
        let arrow: CGEventFlags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
        var known: [Int: (name: String, keyCode: CGKeyCode, modifiers: CGEventFlags, on: Bool)] = [
            32: ("Mission Control", 126, arrow, true),
            33: ("Application windows", 125, arrow, true),
            79: ("Move left a space", 123, arrow, true),
            81: ("Move right a space", 124, arrow, true),
            64: ("Show Spotlight search", 49, .maskCommand, true),
            65: ("Show Finder search window", 49, [.maskAlternate, .maskCommand], true),
            28: ("Save picture of screen as a file", 20, [.maskShift, .maskCommand], true),
            29: ("Copy picture of screen to the clipboard", 20, [.maskControl, .maskShift, .maskCommand], true),
            30: ("Save picture of selected area as a file", 21, [.maskShift, .maskCommand], true),
            31: ("Copy picture of selected area to the clipboard", 21, [.maskControl, .maskShift, .maskCommand], true),
            184: ("Screenshot and recording options", 23, [.maskShift, .maskCommand], true),
        ]
        for (index, keyCode) in ([18, 19, 20, 21, 23, 22, 26, 28, 25] as [CGKeyCode]).enumerated() {
            known[118 + index] = ("Switch to Desktop \(index + 1)", keyCode, .maskControl, false)
        }
        return known
    }()

    static func read(symbolicHotKeys: [String: Any]? = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]) -> SystemKeyboardShortcuts {
        let entries = symbolicHotKeys ?? [:]
        var system = SystemKeyboardShortcuts()
        func add(_ keyCode: CGKeyCode, _ modifiers: CGEventFlags, _ name: String?) {
            let chord = KeyShortcut(keyCode: keyCode, modifiers: modifiers)
            let sentWithFn = ShortcutSender.keyboardFlags(for: keyCode).contains(.maskSecondaryFn)
            if chord.isValid, modifiers.contains(.maskSecondaryFn) == sentWithFn { system.shortcuts[chord] = Shortcut(name: name) }
        }
        for (id, value) in known where entries[String(id)] == nil && value.on { add(value.keyCode, value.modifiers, value.name) }
        for (key, entry) in entries {
            guard let entry = entry as? [String: Any], (entry["enabled"] as? NSNumber)?.boolValue == true else { continue }
            let known = Int(key).flatMap { Self.known[$0] }
            if let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [NSNumber], parameters.count == 3 {
                add(CGKeyCode(truncatingIfNeeded: parameters[1].intValue), CGEventFlags(rawValue: parameters[2].uint64Value), known?.name)
            } else if let known {
                add(known.keyCode, known.modifiers, known.name)
            }
        }
        return system
    }
}
