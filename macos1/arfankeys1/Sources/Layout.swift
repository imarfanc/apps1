import AppKit

/// Alternate clicks reuse normal key actions. Menu entries cannot nest alternate clicks.
indirect enum KeyClickAction {
    case key(LayoutKey)
    /// Nil entries are menu separators.
    case menu([LayoutKey?])
}

/// One key of a layout, placed on the layout's unit grid.
struct LayoutKey {
    /// The virtual key code sent. Nil for a key that types `text`.
    var code: CGKeyCode?
    /// A label from the layout file, shown instead of the usual one.
    var label: String?
    /// Optional SF Symbol or self-contained SVG, replacing only the visible legend.
    var symbol: String?
    var svg: String?
    /// Custom hover text. An empty string disables this key's tooltip.
    var tooltip: String?
    /// Hide the hint and keycap for an icon key; its full cell stays clickable.
    var iconOnly = false
    /// Grows or shrinks the icon, within its cell; 1 is the usual size.
    var iconScale: CGFloat = 1
    /// Opt an SVG into monochrome template tinting. Otherwise its colors are preserved.
    var tintIcon = false
    /// Optional subtle keycap tint, independent of the legend and current theme.
    var backgroundTint: NSColor?
    var rightClick: KeyClickAction?
    var middleClick: KeyClickAction?
    /// Typed as-is when set.
    var text: String?
    /// An app this key opens: a name, a bundle identifier, or a path.
    var app: String?
    /// A web page this key opens, in `app` when set.
    var url: URL?
    /// How many times one click sends the key, like L three times to skip 30 seconds on YouTube.
    var times = 1
    /// The id of a layout this key switches the keyboard to.
    var targetLayout: String?
    /// A native control, like the system-volume slider, instead of a key.
    var control: SystemControl?
    /// The chord behind a renamed key, shown small: ⌘C on a key labelled Copy.
    var hint: String?
    /// Modifiers this key always sends with, like ⌘ on a Copy key.
    var chord: CGEventFlags = []
    /// Set when this key holds a modifier instead of typing.
    var modifier: ModifierKey?
    /// True when the label comes from the keyboard input source.
    var isCharacter = false
    /// How many rows tall, for a key like the number pad's Enter.
    var span: CGFloat = 1
    /// In key units, origin at the top left of the layout.
    var frame: CGRect = .zero
}

struct KeyboardLayout {
    var id: String
    var name: String
    var keys: [LayoutKey]
    /// In key units.
    var size: CGSize
    /// The file it was read from.
    var source: URL?
    /// False leaves the suggestion strip out, whatever Settings says.
    var showsSuggestions = true
    /// A user-defined category, independent of the stable layout id.
    var category: String?
}

struct LayoutError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

/// Reads a layout file. The format is described in README.md.
enum LayoutParser {
    static func parse(_ data: Data, id: String) throws -> KeyboardLayout {
        let json: Any
        do { json = try JSONSerialization.jsonObject(with: data) } catch {
            throw LayoutError("not valid JSON: \(error.localizedDescription)")
        }
        guard let root = json as? [String: Any] else { throw LayoutError("the file must hold one { } object") }
        guard let rows = root["rows"] as? [Any], !rows.isEmpty else { throw LayoutError("\"rows\" must be a list with at least one row") }
        let name = (root["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id

        var category: String?
        if let value = root["category"] {
            guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                throw LayoutError("the layout: \"category\" must be a nonempty string")
            }
            category = text
        }

        // First pass: each row as cells with widths; second pass stretches every
        // row to the widest one, so a row never has to add up exactly.
        var parsed: [(height: CGFloat, cells: [Cell])] = []
        for (index, row) in rows.enumerated() {
            let place = "row \(index + 1)"
            var height: CGFloat = 1
            var iconOnly = false
            let items: [Any]
            if let list = row as? [Any] { items = list } else if let object = row as? [String: Any] {
                guard let list = object["keys"] as? [Any] else { throw LayoutError("\(place): a row object needs \"keys\"") }
                items = list
                if let value = object["h"] { height = try size(value, "\(place): \"h\"") }
                iconOnly = try boolean(object, "iconOnly", place) ?? false
            } else { throw LayoutError("\(place): a row is a list of keys, or { \"h\": …, \"keys\": [ … ] }") }
            guard !items.isEmpty else { throw LayoutError("\(place): has no keys") }
            parsed.append((height, try items.enumerated().map { try cell($1, "\(place), key \($0 + 1)", iconOnly: iconOnly) }))
        }
        let width = parsed.map { $0.cells.reduce(0) { $0 + $1.width } }.max() ?? 0
        var keys: [LayoutKey] = []
        var y: CGFloat = 0
        let rowHeights = parsed.map(\.height)
        for (rowIndex, row) in parsed.enumerated() {
            let scale = width / row.cells.reduce(0) { $0 + $1.width }
            var x: CGFloat = 0
            for cell in row.cells {
                let cellWidth = cell.width * scale
                let slot = row.height / CGFloat(max(cell.keys.count, 1))
                for (index, key) in cell.keys.enumerated() {
                    guard var key else { continue }
                    // A key alone in its slot spans whole rows, whatever their heights; a stacked key spans slots.
                    let height = cell.keys.count == 1 ? rowsHeight(key.span, from: rowIndex, rowHeights) : slot * key.span
                    key.frame = CGRect(x: x, y: y + CGFloat(index) * slot, width: cellWidth, height: height)
                    keys.append(key)
                }
                x += cellWidth
            }
            y += row.height
        }
        guard !keys.isEmpty else { throw LayoutError("the layout has no keys") }
        // A tall key in the last row would hang out of the layout.
        let height = max(y, keys.map(\.frame.maxY).max() ?? y)
        let suggestions = try boolean(root, "suggestions", "the layout") ?? true
        return KeyboardLayout(id: id, name: name, keys: keys, size: CGSize(width: width, height: height), showsSuggestions: suggestions, category: category)
    }

    /// The height of `span` rows from `start`. Past the last row, rows are as tall as the last.
    private static func rowsHeight(_ span: CGFloat, from start: Int, _ heights: [CGFloat]) -> CGFloat {
        var left = span, total: CGFloat = 0, index = start
        while left > 0 {
            total += heights[min(index, heights.count - 1)] * min(left, 1)
            left -= 1
            index += 1
        }
        return total
    }

    /// One slot in a row: a key, a gap (no keys), or keys stacked top to bottom.
    private struct Cell {
        var width: CGFloat
        var keys: [LayoutKey?]
    }

    private static func cell(_ item: Any, _ place: String, iconOnly: Bool = false) throws -> Cell {
        if let name = item as? String { return Cell(width: 1, keys: [try key(named: name, place)]) }
        guard let object = item as? [String: Any] else { throw LayoutError("\(place): expected a key name or a { } object") }
        let width = try object["w"].map { try size($0, "\(place): \"w\"") } ?? 1
        if let gap = object["gap"] { return Cell(width: try size(gap, "\(place): \"gap\""), keys: []) }
        if let stack = object["stack"] {
            guard let items = stack as? [Any], !items.isEmpty else { throw LayoutError("\(place): \"stack\" must be a list of keys") }
            let keys: [LayoutKey?] = try items.enumerated().map { index, item in
                if item is NSNull { return nil }
                let inner = try cell(item, "\(place), stack item \(index + 1)", iconOnly: iconOnly)
                guard inner.keys.count == 1 else { throw LayoutError("\(place): a stack holds single keys or null") }
                return inner.keys[0]
            }
            return Cell(width: width, keys: keys)
        }
        if let value = object["control"] {
            guard let control = (value as? String).flatMap(SystemControl.init) else {
                let names = SystemControl.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
                throw LayoutError("\(place): \"control\" must be one of \(names)")
            }
            guard Set(object.keys).isSubset(of: ["control", "w", "h"]) else {
                throw LayoutError("\(place): a control takes only \"w\" and \"h\"")
            }
            var key = LayoutKey(control: control)
            if let value = object["h"] { key.span = try size(value, "\(place): \"h\"") }
            return Cell(width: width, keys: [key])
        }
        var key: LayoutKey
        if let name = object["key"] as? String { key = try self.key(named: name, place) } else if let code = object["code"] as? Int {
            guard (0..<128).contains(code) else { throw LayoutError("\(place): \"code\" must be 0 to 127") }
            let known = KeyCatalog.key(for: CGKeyCode(code))
            key = LayoutKey(code: CGKeyCode(code), label: known?.label ?? (known == nil ? "\(code)" : nil),
                            modifier: known?.modifier, isCharacter: known?.isCharacter ?? false)
        } else if let text = object["text"] as? String, !text.isEmpty {
            key = LayoutKey(label: text, text: text)
        } else if let link = object["url"] {
            guard let text = link as? String, let url = URL(string: text),
                  ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host, !host.isEmpty else {
                throw LayoutError("\(place): \"url\" must be an http or https address")
            }
            key = LayoutKey(app: (object["open"] as? String).flatMap { $0.isEmpty ? nil : $0 }, url: url)
        } else if let app = object["open"] as? String, !app.isEmpty {
            // No label here: the key shows the app's icon, or its name when the app is missing.
            key = LayoutKey(app: app)
        } else if let id = object["layout"] as? String, !id.isEmpty {
            key = LayoutKey(targetLayout: id)
        } else { throw LayoutError("\(place): needs \"key\", \"code\", \"text\", \"open\", \"url\", \"layout\", \"control\", \"gap\" or \"stack\"") }
        if let value = object["h"] { key.span = try size(value, "\(place): \"h\"") }
        if let value = object["times"] {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let times = value as? Int, (1...60).contains(times), key.code != nil, key.modifier == nil else {
                throw LayoutError("\(place): \"times\" must be 1 to 60, on a key with \"key\" or \"code\"")
            }
            key.times = times
        }
        let label = object["label"] as? String
        if let mods = object["mods"] {
            guard let names = mods as? [String] else { throw LayoutError("\(place): \"mods\" must be a list like [\"cmd\", \"shift\"]") }
            for name in names {
                guard let modifier = KeyCatalog.named[name]?.modifier, modifier != .capsLock else {
                    throw LayoutError("\(place): unknown modifier \"\(name)\"; use shift, ctrl, opt, cmd or fn")
                }
                key.chord.insert(modifier.flag)
            }
            guard let code = key.code else { throw LayoutError("\(place): \"mods\" needs \"key\" or \"code\"") }
            // A chord key is a button, not a letter. It is named by its chord, ⌘C,
            // and a label of its own moves the chord to the small print.
            if !key.chord.isEmpty {
                let name = KeyCatalog.name(for: code) ?? "\(code)"
                let chord = KeyCatalog.symbols(for: key.chord)
                    + (key.label.flatMap { $0.isEmpty ? nil : $0 } ?? (name.count == 1 ? name.uppercased() : name.capitalized))
                key.label = chord
                key.hint = label == nil ? nil : chord
                key.isCharacter = false
            }
        }
        if let label { key.label = label; key.isCharacter = false }
        for field in ["symbol", "svg"] {
            if let value = object[field] {
                guard let name = value as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw LayoutError("\(place): \"\(field)\" must be a nonempty string")
                }
                if field == "symbol" { key.symbol = name } else { key.svg = name }
            }
        }
        guard key.symbol == nil || key.svg == nil else { throw LayoutError("\(place): choose either \"symbol\" or \"svg\"") }
        key.iconOnly = try boolean(object, "iconOnly", place) ?? iconOnly
        if let value = object["iconScale"] {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let scale = value as? Double, (0.5...3).contains(scale) else {
                throw LayoutError("\(place): \"iconScale\" must be a number from 0.5 to 3")
            }
            key.iconScale = CGFloat(scale)
        }
        key.tintIcon = try boolean(object, "tintIcon", place) ?? false
        if let value = object["backgroundTint"] {
            guard let hex = value as? String,
                  hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil,
                  let rgb = UInt32(hex.dropFirst(), radix: 16) else {
                throw LayoutError("\(place): \"backgroundTint\" must be a #RRGGBB color")
            }
            key.backgroundTint = NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                                         green: CGFloat((rgb >> 8) & 255) / 255,
                                         blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
        if let value = object["tooltip"] {
            guard let text = value as? String else { throw LayoutError("\(place): \"tooltip\" must be a string") }
            key.tooltip = text
        }
        if let value = object["rightClick"] { key.rightClick = try clickAction(value, "\(place), rightClick", allowsMenu: true) }
        if let value = object["middleClick"] { key.middleClick = try clickAction(value, "\(place), middleClick", allowsMenu: false) }
        return Cell(width: width, keys: [key])
    }

    private static func clickAction(_ value: Any, _ place: String, allowsMenu: Bool) throws -> KeyClickAction {
        if let object = value as? [String: Any], let menu = object["menu"] {
            guard allowsMenu, object.count == 1, let entries = menu as? [Any], (1...32).contains(entries.count) else {
                throw LayoutError("\(place): only rightClick supports { \"menu\": [1–32 actions] }")
            }
            let keys: [LayoutKey?] = try entries.enumerated().map { index, item in
                if let separator = item as? [String: Any], separator.count == 1,
                   try boolean(separator, "separator", place) == true { return nil }
                return try clickKey(item, "\(place), menu item \(index + 1)")
            }
            guard keys.contains(where: { $0 != nil }) else { throw LayoutError("\(place): menu needs at least one action") }
            return .menu(keys)
        }
        return .key(try clickKey(value, place))
    }

    private static func clickKey(_ value: Any, _ place: String) throws -> LayoutKey {
        if let name = value as? String { return try key(named: name, place) }
        guard let object = value as? [String: Any] else { throw LayoutError("\(place): expected a key name or action object") }
        let allowed: Set<String> = ["key", "code", "text", "open", "url", "layout", "mods", "label", "symbol", "svg", "tintIcon", "times"]
        guard Set(object.keys).isSubset(of: allowed) else {
            throw LayoutError("\(place): action supports key/code/text/open/url/layout, mods, times, label and icons; no nested clicks or geometry")
        }
        // With a URL, open names its browser rather than a second action.
        let actions = object["url"] == nil ? ["key", "code", "text", "open", "layout"] : ["key", "code", "text", "url", "layout"]
        guard actions.filter({ object[$0] != nil }).count == 1 else {
            throw LayoutError("\(place): choose exactly one of key, code, text, open, url or layout")
        }
        guard let key = try cell(object, place).keys.first ?? nil else { throw LayoutError("\(place): missing action") }
        return key
    }

    private static func boolean(_ object: [String: Any], _ field: String, _ place: String) throws -> Bool? {
        guard let value = object[field] else { return nil }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            throw LayoutError("\(place): \"\(field)\" must be true or false")
        }
        return number.boolValue
    }

    private static func key(named name: String, _ place: String) throws -> LayoutKey {
        guard let known = KeyCatalog.named[name] else {
            throw LayoutError("\(place): unknown key \"\(name)\"")
        }
        return LayoutKey(code: known.code, label: known.label, modifier: known.modifier, isCharacter: known.isCharacter)
    }

    private static func size(_ value: Any, _ place: String) throws -> CGFloat {
        // A JSON true would otherwise pass as the number 1.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue > 0, number.doubleValue <= 40 else {
            throw LayoutError("\(place) must be a number above 0")
        }
        return CGFloat(number.doubleValue)
    }
}

/// The layouts the app can show: the bundled ones, then the user's own, which
/// replace a bundled layout with the same file name.
final class LayoutStore {
    static let defaultID = "mac-ansi"
    let bundledFolder: URL?
    let userFolder: URL?
    private(set) var layouts: [KeyboardLayout] = []
    /// One line per file that could not be read.
    private(set) var problems: [String] = []

    init(bundledFolder: URL?, userFolder: URL?) {
        self.bundledFolder = bundledFolder
        self.userFolder = userFolder
        reload()
    }

    static var standardUserFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ArfanKeys1/Layouts", isDirectory: true)
    }

    func reload() {
        var found: [String: KeyboardLayout] = [:]
        problems = []
        for folder in [bundledFolder, userFolder].compactMap({ $0 }) {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension.lowercased() == "json" {
                let id = file.deletingPathExtension().lastPathComponent
                do {
                    found[id] = try LayoutParser.parse(try Data(contentsOf: file), id: id)
                    found[id]?.source = file
                } catch {
                    problems.append("\(file.lastPathComponent): \((error as? LayoutError)?.description ?? error.localizedDescription)")
                }
            }
        }
        // The default layout leads; the rest follow by name.
        layouts = found.values.sorted {
            if ($0.id == Self.defaultID) != ($1.id == Self.defaultID) { return $0.id == Self.defaultID }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        problems.sort()
    }

    /// Writes a copy of a layout's file, renamed so both can sit in the list.
    /// The file is copied as written, spacing and all, to serve as a starting point.
    func export(_ layout: KeyboardLayout, to destination: URL) throws {
        guard let source = layout.source else { throw LayoutError("this layout has no file to copy") }
        var text = try String(contentsOf: source, encoding: .utf8)
        let title = destination.deletingPathExtension().lastPathComponent
        if let name = text.range(of: #""name"\s*:\s*"(?:[^"\\]|\\.)*""#, options: .regularExpression),
           let encoded = try? JSONEncoder().encode(title), let quoted = String(data: encoded, encoding: .utf8) {
            text.replaceSubrange(name, with: "\"name\": \(quoted)")
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: destination, atomically: true, encoding: .utf8)
    }

    /// The layout with this id, or the first one when it is gone.
    func layout(id: String) -> KeyboardLayout? {
        layouts.first { $0.id == id } ?? layouts.first
    }
}
