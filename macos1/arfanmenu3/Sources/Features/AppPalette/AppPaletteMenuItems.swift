import AppKit
import ApplicationServices

/// One item of an app's menus, as `AppMenuReader` reads it from Accessibility
/// or a test makes it up. A submenu is read only when asked for.
struct AppMenuNode {
    var title: String
    var enabled = true
    /// Its keyboard shortcut as text, only to show.
    var shortcut: String?
    /// Nil for an item that does something itself.
    var submenu: (() -> AppMenuLevel)?
    var press: () -> AXError = { .success }
}

/// The items of one menu. Not `complete` when the app stopped answering or the
/// time ran out, so something may be missing from it.
struct AppMenuLevel {
    var nodes: [AppMenuNode]
    var complete = true
}

/// Why a menu item was not run.
enum AppMenuProblem: Error, Equatable {
    case missing, disabled, ambiguous, unreadable, refused, notInFront

    func message(path: [String], app: String) -> String {
        let item = "“" + path.joined(separator: " > ") + "”"
        return switch self {
        case .missing: "\(item) is not in \(app)’s menus now. It may have changed its name."
        case .disabled: "\(item) is turned off in \(app) right now."
        case .ambiguous: "\(app) has more than one \(item), so none was chosen."
        case .unreadable: "\(app) did not answer in time when asked for its menus."
        case .refused: "\(app) did not accept \(item)."
        case .notInFront: "\(app) did not come to the front."
        }
    }
}

/// An app's menu items, for the picker in Settings.
struct AppMenuListing: Encodable {
    enum State: String, Encodable {
        case ready
        /// Turned off when it was read. It can still be chosen: many items are
        /// off only while their app is in the background.
        case off
        /// Another item has the same path, so a click could not tell them apart.
        case duplicate
        /// A submenu with nothing in it until it is opened.
        case empty
    }
    struct Item: Encodable {
        var path: [String]
        /// The button's first title and symbol.
        var name: String
        var symbol: String
        var shortcut: String?
        var state: State
    }
    var items: [Item] = []
    var complete = true
}

/// Reads and presses the menus of a running app through Accessibility, without
/// opening them. Calls wait for the other app, so none of this may run on the
/// main thread. An item is only ever found by its exact path of titles.
enum AppMenuReader {
    static let listTime: TimeInterval = 4
    static let pressTime: TimeInterval = 2
    /// The longest wait for one answer.
    private static let messageTime: Float = 0.5
    static let depths = 2...8
    static let maximumTitle = 256
    static let maximumItems = 4000

    /// Whether a path could be one this reader listed. Paths also come from
    /// the Settings page and from imported files.
    static func isValid(path: [String]) -> Bool { depths.contains(path.count) && path.allSatisfy(isUsable) }

    private static func isUsable(_ title: String) -> Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= maximumTitle
    }

    // MARK: Reading a tree

    /// An app's own menus: the bar without the Apple menu, which macOS puts
    /// first in every app, and without Services, which holds other apps' items.
    static func ownMenus(_ bar: AppMenuLevel) -> AppMenuLevel {
        var menus = Array(bar.nodes.dropFirst())
        if let submenu = menus.first?.submenu {
            menus[0].submenu = {
                var level = submenu()
                level.nodes.removeAll { $0.submenu != nil && servicesTitles.contains($0.title) }
                return level
            }
        }
        return AppMenuLevel(nodes: menus, complete: bar.complete)
    }

    /// Accessibility does not mark the Services menu, so it is known by its name.
    private static let servicesTitles: Set<String> = [
        "Services", "Dienste", "Diensten", "Servicios", "Servizi", "Serviços", "Serveis", "Tjänster", "Tjenester", "Palvelut",
        "Usługi", "Služby", "Szolgáltatások", "Servicii", "Hizmetler", "Службы", "Служби", "Υπηρεσίες", "サービス", "服务", "服務", "서비스",
    ]

    static func list(_ menus: AppMenuLevel) -> AppMenuListing {
        var listing = AppMenuListing(complete: menus.complete)
        func visit(_ level: AppMenuLevel, _ parents: [String], _ enabled: Bool) {
            if !level.complete { listing.complete = false }
            for node in level.nodes where isUsable(node.title) {
                guard listing.items.count < maximumItems else { listing.complete = false; return }
                let path = parents + [node.title], on = enabled && node.enabled
                func add(_ state: AppMenuListing.State) {
                    guard depths.contains(path.count) else { return }
                    listing.items.append(.init(path: path, name: String(node.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(AppPaletteAction.maximumTitle)),
                                               symbol: AppMenuSymbols.symbol(for: node.title), shortcut: node.shortcut, state: state))
                }
                guard let submenu = node.submenu else { add(on ? .ready : .off); continue }
                guard path.count < depths.upperBound else { listing.complete = false; continue }
                let children = submenu()
                if children.nodes.isEmpty && children.complete { add(.empty) } else { visit(children, path, on) }
            }
        }
        visit(menus, [], true)
        let counts = Dictionary(listing.items.filter { $0.state != .empty }.map { ($0.path, 1) }, uniquingKeysWith: +)
        for index in listing.items.indices where counts[listing.items[index].path, default: 0] > 1 && listing.items[index].state != .empty {
            listing.items[index].state = .duplicate
        }
        return listing
    }

    /// The one item with exactly this path. Anything less certain is a problem:
    /// no item, more than one, one that is off, or menus not read to the end.
    static func find(_ path: [String], in menus: AppMenuLevel) -> Result<AppMenuNode, AppMenuProblem> {
        guard isValid(path: path) else { return .failure(.missing) }
        var found: [(node: AppMenuNode, enabled: Bool)] = []
        var complete = true
        func visit(_ level: AppMenuLevel, _ depth: Int, _ enabled: Bool) {
            if !level.complete { complete = false }
            for node in level.nodes where node.title == path[depth] {
                let on = enabled && node.enabled
                if depth == path.count - 1 { if node.submenu == nil { found.append((node, on)) } }
                else if let submenu = node.submenu { visit(submenu(), depth + 1, on) }
            }
        }
        visit(menus, 0, true)
        guard complete else { return .failure(.unreadable) }
        guard found.count < 2 else { return .failure(.ambiguous) }
        guard let match = found.first else { return .failure(.missing) }
        return match.enabled ? .success(match.node) : .failure(.disabled)
    }

    /// Finds the item and presses it once. An item that is missing or off is
    /// looked for again for a moment: an app that has just come forward may
    /// still be bringing its menus up to date.
    static func press(_ path: [String], attempts: Int = 4, menus: () -> AppMenuLevel) -> AppMenuProblem? {
        var problem = AppMenuProblem.missing
        for attempt in 0..<attempts {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.1) }
            switch find(path, in: menus()) {
            case .success(let node):
                switch node.press() {
                // An item that opens a dialog can hold its answer until the dialog
                // closes, so no answer in time is not a failure, and never a reason to press again.
                case .success, .cannotComplete: return nil
                default: return .refused
                }
            case .failure(let reason):
                problem = reason
                guard reason == .missing || reason == .disabled else { return reason }
            }
        }
        return problem
    }

    // MARK: A running app

    static func list(pid: pid_t) -> AppMenuListing { list(menus(pid: pid, until: Date().addingTimeInterval(listTime))) }

    static func press(_ path: [String], pid: pid_t) -> AppMenuProblem? {
        let deadline = Date().addingTimeInterval(pressTime)
        return press(path) { menus(pid: pid, until: deadline) }
    }

    private static func menus(pid: pid_t, until deadline: Date) -> AppMenuLevel {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messageTime)
        guard let value = app.attribute(kAXMenuBarAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return AppMenuLevel(nodes: [], complete: false)
        }
        return ownMenus(level(in: value as! AXUIElement, until: deadline))
    }

    private static let attributes = [kAXTitleAttribute, kAXEnabledAttribute, kAXChildrenAttribute,
                                     kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute]

    /// The items of a menu or of the menu bar. A child element does not take
    /// its parent's time limit, so each gets its own.
    private static func level(in menu: AXUIElement, until deadline: Date) -> AppMenuLevel {
        AXUIElementSetMessagingTimeout(menu, messageTime)
        var children: CFTypeRef?
        guard Date() < deadline else { return AppMenuLevel(nodes: [], complete: false) }
        switch AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &children) {
        case .success, .noValue: break
        default: return AppMenuLevel(nodes: [], complete: false)
        }
        var result = AppMenuLevel(nodes: [])
        for element in children as? [AXUIElement] ?? [] {
            guard Date() < deadline else { result.complete = false; break }
            AXUIElementSetMessagingTimeout(element, messageTime)
            var copied: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &copied) == .success,
                  let values = copied as? [Any], values.count == attributes.count else { result.complete = false; continue }
            // A separator has an empty title; an item drawn by a view of its own can have none at all.
            guard let title = values[0] as? String, !title.isEmpty else { continue }
            var node = AppMenuNode(title: title, enabled: values[1] as? Bool ?? false,
                                   shortcut: shortcut(character: values[3] as? String, modifiers: values[4] as? Int, virtualKey: values[5] as? Int),
                                   press: { AXUIElementPerformAction(element, kAXPressAction as CFString) })
            if let submenu = (values[2] as? [AXUIElement])?.first {
                node.submenu = { level(in: submenu, until: deadline) }
            }
            result.nodes.append(node)
        }
        return result
    }

    /// A shortcut as Accessibility gives it: a character or a key code, and
    /// modifiers where ⌘ is there unless bit 3 says it is not.
    static func shortcut(character: String?, modifiers: Int?, virtualKey: Int?) -> String? {
        let keyNames = [36: "Return", 115: "Home", 116: "Page Up", 117: "Forward Delete", 119: "End", 121: "Page Down"]
        var key: String?
        if let virtualKey, (0..<128).contains(virtualKey) {
            let name = keyNames[virtualKey] ?? KeyNames.name(for: CGKeyCode(virtualKey))
            if !name.hasPrefix("Key ") { key = name }
        }
        if key == nil, virtualKey == nil, let scalar = character?.unicodeScalars.first {
            if scalar == " " { key = "Space" }
            else if scalar.value > 32, scalar.value != 127, !(0xE000...0xF8FF).contains(scalar.value) { key = character?.uppercased() }
        }
        guard let key else { return nil }
        let flags = modifiers ?? 0
        let signs = [(16, "fn "), (4, "⌃"), (2, "⌥"), (1, "⇧")].filter { flags & $0.0 != 0 }.map(\.1).joined()
        return signs + (flags & 8 == 0 ? "⌘" : "") + key
    }
}

/// A first symbol for a menu item's button, from the words in its title.
enum AppMenuSymbols {
    static let fallback = "filemenu.and.selection"
    /// The first row with a word in the title wins, so the particular come before the general.
    static let table: [(words: [String], symbol: String)] = [
        (["sidebar"], "sidebar.left"), (["zen", "fullscreen", "full"], "arrow.up.left.and.arrow.down.right"),
        (["terminal", "console"], "terminal"), (["settings", "preferences"], "gearshape"), (["folder"], "folder"),
        (["trash", "delete", "remove"], "trash"), (["undo"], "arrow.uturn.backward"), (["redo"], "arrow.uturn.forward"),
        (["cut"], "scissors"), (["copy", "duplicate"], "doc.on.doc"), (["paste"], "doc.on.clipboard"), (["print"], "printer"),
        (["find", "search"], "magnifyingglass"), (["replace"], "arrow.left.arrow.right"), (["share"], "square.and.arrow.up"),
        (["save", "export", "download"], "square.and.arrow.down"), (["zoom", "bigger", "larger"], "plus.magnifyingglass"),
        (["reload", "refresh", "update", "updates"], "arrow.clockwise"), (["back", "previous"], "chevron.left"),
        (["forward", "next"], "chevron.right"), (["bookmark", "bookmarks"], "bookmark"), (["history", "recent"], "clock"),
        (["tab", "tabs"], "square.on.square"), (["quit"], "power"), (["close"], "xmark.square"), (["hide"], "eye.slash"),
        (["minimize"], "minus.square"), (["window", "windows"], "macwindow"), (["new", "add", "create"], "plus.square"),
        (["run", "play", "start"], "play"), (["stop"], "stop"), (["help"], "questionmark.circle"), (["about", "info"], "info.circle"),
        (["show", "view"], "eye"), (["open"], "arrow.up.forward.square"),
    ]

    static func symbol(for title: String) -> String {
        let words = Set(title.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted))
        return table.first { !words.isDisjoint(with: $0.words) }?.symbol ?? fallback
    }
}
