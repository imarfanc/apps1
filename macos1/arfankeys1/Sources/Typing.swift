import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

/// Asks the current keyboard input source what a key types, so the labels
/// match what lands in the document on any input source, not just US.
final class KeyTranslator {
    private var layoutData: Data?
    private var keyboardType = UInt32(LMGetKbdType())

    init() { refresh() }

    /// Call after the input source changes.
    func refresh() {
        keyboardType = UInt32(LMGetKbdType())
        layoutData = nil
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return }
        layoutData = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
    }

    func string(for code: CGKeyCode, shift: Bool, option: Bool, caps: Bool) -> String? {
        guard let layoutData else { return nil }
        // UCKeyTranslate takes Carbon modifier bits shifted down one byte.
        let modifiers = UInt32((shift ? shiftKey : 0) | (option ? optionKey : 0) | (caps ? alphaLock : 0)) >> 8
        var deadKeys: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        let status = layoutData.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, code, UInt16(kUCKeyActionDisplay),
                           modifiers, keyboardType, OptionBits(kUCKeyTranslateNoDeadKeysMask),
                           &deadKeys, buffer.count, &length, &buffer)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: buffer, count: length)
        return text.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f } ? nil : text
    }
}

/// One key event the keyboard asks for.
struct KeyStroke: Equatable {
    var code: CGKeyCode
    var down: Bool
    var flags: UInt64
    var repeating = false
}

/// Where key presses go. The app posts them to macOS; the self-tests record them.
protocol KeyOutput: AnyObject {
    func post(_ stroke: KeyStroke)
    func type(_ text: String)
    func open(app: String)
    /// Opens a web page, in `app` when given, else in the default browser.
    func open(url: URL, in app: String?)
    var capsLock: Bool { get set }
    /// Modifiers held down on the physical keyboard right now.
    var heldFlags: CGEventFlags { get }
}

final class SystemKeyOutput: KeyOutput {
    /// Marks events this app posted, so its own highlight monitor skips them.
    static let marker: Int64 = 0x41_4B_31_59
    private let source = CGEventSource(stateID: .privateState)
    /// Stands in when macOS refuses to switch the real Caps Lock.
    private var softCapsLock: Bool?

    func post(_ stroke: KeyStroke) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: stroke.down) else { return }
        event.flags = CGEventFlags(rawValue: stroke.flags)
        if stroke.repeating { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.post(tap: .cghidEventTap)
    }

    /// One event pair per character: apps drop the end of a long string sent as one event.
    func type(_ text: String) {
        for character in text {
            let units = Array(String(character).utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { return }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
                event.post(tap: .cghidEventTap)
            }
        }
    }

    func open(app: String) {
        guard let url = AppLocator.url(for: app) else { NSSound.beep(); return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func open(url: URL, in app: String?) {
        guard let app else { NSWorkspace.shared.open(url); return }
        guard let appURL = AppLocator.url(for: app) else { NSSound.beep(); return }
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    var heldFlags: CGEventFlags {
        CGEventSource.flagsState(.hidSystemState).intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand])
    }

    /// The real lock, light included, so the physical keyboard agrees. Read from
    /// the keyboard driver itself, which is right even before any key event says so.
    var capsLock: Bool {
        get {
            if let softCapsLock { return softCapsLock }
            var state = false
            if let connection = hidSystem, IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS {
                return state
            }
            return CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
        }
        set {
            let done = hidSystem.map { IOHIDSetModifierLockState($0, Int32(kIOHIDCapsLockState), newValue) == KERN_SUCCESS } ?? false
            softCapsLock = done ? nil : newValue
        }
    }

    /// One connection to the keyboard driver, kept open: the state is read several times a second.
    private lazy var hidSystem: io_connect_t? = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        return IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS ? connection : nil
    }()

    deinit {
        if let hidSystem { IOServiceClose(hidSystem) }
    }
}

/// Finds an app from what a layout file calls it: a path, a bundle identifier, or a name.
enum AppLocator {
    private static var found: [String: URL] = [:]

    static func url(for app: String) -> URL? {
        if let url = found[app], FileManager.default.fileExists(atPath: url.path) { return url }
        var candidates: [URL] = []
        if app.hasPrefix("/") || app.hasPrefix("~") {
            candidates.append(URL(fileURLWithPath: (app as NSString).expandingTildeInPath))
        } else {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { candidates.append(url) }
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            for folder in ["/Applications", "\(home)/Applications", "/System/Applications", "/System/Applications/Utilities",
                           "/Applications/Utilities"] {
                candidates.append(URL(fileURLWithPath: "\(folder)/\(app).app"))
            }
        }
        let url = candidates.first { FileManager.default.fileExists(atPath: $0.path) }
        found[app] = url
        return url
    }

    /// What to call the app on its key when it has no icon to show.
    static func name(for app: String) -> String {
        if let url = url(for: app) { return url.deletingPathExtension().lastPathComponent }
        return URL(fileURLWithPath: app).deletingPathExtension().lastPathComponent
    }
}

/// What a tap on a key meant for the text being written, for word suggestions.
enum KeyInput: Equatable {
    case text(String)
    case deleteBackward
    /// Anything that moves the cursor or leaves the word: arrows, shortcuts, Return.
    case other
}

/// How firmly a modifier is held: for the next key only, or until tapped off.
enum Latch { case off, once, locked }

struct Legend: Equatable {
    var primary: String
    /// The other character on the key, shown small: `!` above `1`.
    var secondary: String?
}

/// Turns taps on keys into key events: sticky modifiers, fn, Caps Lock,
/// and the labels that follow from them. Knows nothing about views.
final class KeyboardEngine {
    private let output: KeyOutput
    private let translate: (CGKeyCode, _ shift: Bool, _ option: Bool, _ caps: Bool) -> String?
    private(set) var latches: [ModifierKey: Latch] = [:]
    /// The key event being held down, to release with the same code and flags.
    private var held: KeyStroke?
    /// Called when a label or a lit key may have changed.
    var onChange: (() -> Void)?
    /// Publishes latched modifiers so physical clicks and other apps see them too.
    var onModifiersChanged: ((CGEventFlags) -> Void)?
    /// Called with the layout id a layout key asks for.
    var onSwitchLayout: ((String) -> Void)?
    /// Called with what each key press, and each repeat, typed.
    var onInput: ((KeyInput) -> Void)?
    private var heldInput: KeyInput?
    /// Moves a space this keyboard just typed to after . , ; : ! or ?, as phone keyboards do: "word |" + "." is "word. |".
    var smartPunctuation = true
    /// The text before the cursor, when the app in front can say. A space is moved only if it is really there.
    var textBeforeCursor: () -> String? = { nil }
    /// True when the last thing this keyboard typed was a space and nothing else has happened since.
    private var sentSpace = false
    static let spacedPunctuation: Set<String> = [".", ",", ";", ":", "!", "?"]

    init(output: KeyOutput, translate: @escaping (CGKeyCode, Bool, Bool, Bool) -> String?) {
        self.output = output
        self.translate = translate
    }

    func latch(_ modifier: ModifierKey) -> Latch {
        modifier == .capsLock ? (output.capsLock ? .locked : .off) : (latches[modifier] ?? .off)
    }

    /// Latched modifiers plus the ones held on the physical keyboard.
    var activeFlags: CGEventFlags {
        var flags = output.heldFlags
        for (modifier, state) in latches where state != .off { flags.insert(modifier.flag) }
        if output.capsLock { flags.insert(.maskAlphaShift) }
        return flags
    }

    var latchedFlags: CGEventFlags {
        latches.reduce(into: CGEventFlags()) { flags, entry in
            if entry.value != .off { flags.insert(entry.key.flag) }
        }
    }

    /// Called after an external click or physical key finishes. Locked latches stay on.
    func finishExternalInput() { sentSpace = false; clearOnce() }

    /// A physical key, a click elsewhere or another app: the space this keyboard typed may not be before the cursor now.
    func noteExternalInput() { sentSpace = false }

    func press(_ key: LayoutKey) {
        release()
        if let modifier = key.modifier {
            if modifier == .capsLock { output.capsLock.toggle() } else {
                switch latches[modifier] ?? .off {
                case .off: latches[modifier] = .once
                case .once: latches[modifier] = .locked
                case .locked: latches[modifier] = .off
                }
            }
            onModifiersChanged?(latchedFlags)
            onChange?()
            return
        }
        // A latched modifier or a layout switch may come between the space and the mark; anything else ends it.
        let afterSpace = sentSpace
        if key.targetLayout == nil { sentSpace = false }
        if let text = key.text {
            output.type(text)
            onInput?(.text(text))
            clearOnce()
            return
        }
        if let url = key.url {
            output.open(url: url, in: key.app)
            onInput?(.other)
            clearOnce()
            return
        }
        if let app = key.app {
            output.open(app: app)
            onInput?(.other)
            clearOnce()
            return
        }
        if let id = key.targetLayout {
            onSwitchLayout?(id)
            clearOnce()
            return
        }
        guard let code = key.code else { return }
        var flags = activeFlags.union(key.chord)
        var sent = code
        if flags.contains(.maskSecondaryFn), let remapped = KeyCatalog.fnRemap[code] {
            sent = remapped
            flags.remove(.maskSecondaryFn)
        }
        flags.formUnion(KeyCatalog.intrinsicFlags(for: sent))
        let stroke = KeyStroke(code: sent, down: true, flags: flags.rawValue)
        let keyInput = input(for: key, sent: sent, flags: flags)
        if smartPunctuation, afterSpace, key.times == 1, case .text(let mark) = keyInput, Self.spacedPunctuation.contains(mark),
           spaceBeforeCursor() {
            for code in [CGKeyCode(51), sent, 49] {
                let tapFlags = code == sent ? flags.rawValue : 0
                output.post(KeyStroke(code: code, down: true, flags: tapFlags))
                output.post(KeyStroke(code: code, down: false, flags: tapFlags))
            }
            [.deleteBackward, .text(mark), .text(" ")].forEach { onInput?($0) }
            sentSpace = true
            clearOnce()
            return
        }
        // Extra taps go first; the last one stays down like any other key.
        for _ in 1..<max(key.times, 1) {
            output.post(stroke)
            output.post(KeyStroke(code: sent, down: false, flags: flags.rawValue))
            onInput?(keyInput)
        }
        held = stroke
        output.post(stroke)
        heldInput = keyInput
        sentSpace = keyInput == .text(" ")
        onInput?(keyInput)
    }

    /// Without a reading, trusts that nothing came between; with one, wants a single space after something typed.
    private func spaceBeforeCursor() -> Bool {
        guard let before = textBeforeCursor() else { return true }
        return before.hasSuffix(" ") && before.dropLast().last.map { !$0.isWhitespace } == true
    }

    private func input(for key: LayoutKey, sent: CGKeyCode, flags: CGEventFlags) -> KeyInput {
        if !flags.intersection([.maskCommand, .maskControl]).isEmpty { return .other }
        if sent == 51 { return .deleteBackward }
        if sent == 49 { return .text(" ") }
        guard key.isCharacter else { return .other }
        let typed = translate(sent, flags.contains(.maskShift), flags.contains(.maskAlternate), flags.contains(.maskAlphaShift))
        return typed.map(KeyInput.text) ?? .other
    }

    /// Replaces the end of what was typed: backspaces, then text. Used by word suggestions.
    func insert(_ text: String, deleting count: Int) {
        release()
        for _ in 0..<count {
            for down in [true, false] { output.post(KeyStroke(code: 51, down: down, flags: 0)) }
        }
        output.type(text)
        sentSpace = text.hasSuffix(" ")
    }

    /// Sends the held key again, as a real keyboard does while a key stays down.
    func repeatHeld() {
        guard var stroke = held else { return }
        // Held space types several; moving one would leave the rest.
        sentSpace = false
        stroke.repeating = true
        output.post(stroke)
        if let heldInput { onInput?(heldInput) }
    }

    func release() {
        guard var stroke = held else { return }
        held = nil
        heldInput = nil
        stroke.down = false
        output.post(stroke)
        clearOnce()
    }

    /// Drops every latched modifier, for when the keyboard is put away.
    func reset() {
        release()
        guard latches.values.contains(where: { $0 != .off }) else { return }
        latches = [:]
        onModifiersChanged?(latchedFlags)
        onChange?()
    }

    private func clearOnce() {
        let before = latches
        latches = latches.filter { $0.value == .locked }
        if before != latches { onModifiersChanged?(latchedFlags); onChange?() }
    }

    func legend(for key: LayoutKey) -> Legend {
        let flags = activeFlags
        if let code = key.code, flags.contains(.maskSecondaryFn), key.chord.isEmpty, key.text == nil,
           let remapped = KeyCatalog.fnRemap[code], let label = KeyCatalog.key(for: remapped)?.label {
            return Legend(primary: label)
        }
        if let url = key.url { return Legend(primary: key.label ?? url.host ?? url.absoluteString) }
        if let app = key.app { return Legend(primary: key.label ?? AppLocator.name(for: app)) }
        if let id = key.targetLayout { return Legend(primary: key.label ?? id) }
        guard key.isCharacter, let code = key.code else { return Legend(primary: key.label ?? "", secondary: key.hint) }
        let shift = flags.contains(.maskShift), option = flags.contains(.maskAlternate), caps = flags.contains(.maskAlphaShift)
        let name = KeyCatalog.name(for: code) ?? ""
        let plain = translate(code, false, option, caps) ?? name
        let shifted = translate(code, true, option, caps) ?? KeyCatalog.shiftedUS[name] ?? name.uppercased()
        // A letter shows one character; a key like 1 shows both of its.
        if shifted == plain || shifted.lowercased() == plain.lowercased() {
            return Legend(primary: shift ? shifted : plain)
        }
        return shift ? Legend(primary: shifted, secondary: plain) : Legend(primary: plain, secondary: shifted)
    }
}
