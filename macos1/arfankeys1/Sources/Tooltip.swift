import AppKit

/// A key's hover bubble: a title, an optional description, then a small table
/// with one row per way to click the key.
struct TooltipContent: Equatable {
    struct Row: Equatable {
        /// Click, Right-click, Middle-click, or a name from the layout.
        var trigger: String
        /// What the click does, when the title does not already say.
        var action: String?
        /// Drawn as a keycap, like ⌘C or K.
        var shortcut: String?
        /// Small print after the keycap, like the < that ⇧, types.
        var note: String?
    }

    var title: String
    var details: [String] = []
    var rows: [Row] = []

    /// Reads a layout's tooltip text. The first line is the title, a line like
    /// "Right-click: Redo" becomes a row, a shortcut line like "⌘C" or "K" becomes
    /// the Click row, and any other line is description. Click actions the text
    /// leaves out, and shortcuts it does not spell out, come from the key itself.
    init(text: String, key: LayoutKey, describe: (LayoutKey) -> String) {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        title = lines.first ?? ""
        for line in lines.dropFirst() {
            if let colon = line.range(of: ":"), line[..<colon.lowerBound].lowercased().hasSuffix("click") {
                rows.append(Self.row(String(line[..<colon.lowerBound]), line[colon.upperBound...].trimmingCharacters(in: .whitespaces)))
            } else if !rows.contains(where: { $0.trigger == "Click" }), let keys = Self.shortcut(line) {
                rows.append(Row(trigger: "Click", shortcut: keys.0, note: keys.1))
            } else {
                details.append(line)
            }
        }
        if !rows.contains(where: { $0.trigger == "Click" }), let hint = key.hint {
            rows.append(Row(trigger: "Click", shortcut: hint))
        }
        for (trigger, action) in [("Right-click", key.rightClick), ("Middle-click", key.middleClick)] {
            guard let action else { continue }
            let derived: Row
            switch action {
            case .key(let alternate):
                derived = Row(trigger: trigger, action: Self.capitalized(alternate.label ?? describe(alternate)), shortcut: alternate.hint)
            case .menu:
                derived = Row(trigger: trigger, action: "Menu")
            }
            if let index = rows.firstIndex(where: { $0.trigger.caseInsensitiveCompare(trigger) == .orderedSame }) {
                if rows[index].shortcut == nil, rows[index].action?.caseInsensitiveCompare(derived.action ?? "") == .orderedSame {
                    rows[index].shortcut = derived.shortcut
                }
            } else {
                rows.append(derived)
            }
        }
        let order = ["click", "right-click", "middle-click"]
        func rank(_ row: Row) -> Int { order.firstIndex(of: row.trigger.lowercased()) ?? order.count }
        rows = rows.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// "Paste and Match Style ⇧⌥⌘V" splits into an action and its keycap.
    private static func row(_ trigger: String, _ value: String) -> Row {
        let trigger = capitalized(trigger)
        if let space = value.lastIndex(of: " "), let keys = shortcut(String(value[value.index(after: space)...])) {
            return Row(trigger: trigger, action: capitalized(value[..<space].trimmingCharacters(in: .whitespaces)),
                       shortcut: keys.0, note: keys.1)
        }
        if let keys = shortcut(value) { return Row(trigger: trigger, shortcut: keys.0, note: keys.1) }
        return Row(trigger: trigger, action: capitalized(value))
    }

    /// A short line that names keys, like ⇧⌘V, K, ← or "⇧,  (<)". Words are not shortcuts.
    static func shortcut(_ text: String) -> (String, String?)? {
        var main = text
        var note: String?
        if text.hasSuffix(")"), let open = text.lastIndex(of: "("), open > text.startIndex {
            note = String(text[text.index(after: open)..<text.index(before: text.endIndex)])
            main = text[..<open].trimmingCharacters(in: .whitespaces)
        }
        let named = ["esc", "tab", "space", "return", "delete", "home", "end"]
        guard !main.isEmpty, !main.contains(" "),
              main.count <= 2 || main.contains(where: { "⌃⌥⇧⌘".contains($0) }) || named.contains(main.lowercased()) else { return nil }
        return (main.count == 1 ? main.uppercased() : main, note)
    }

    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    /// A lone shortcut sits beside the title instead of in a table of one.
    var inlineShortcut: Row? {
        rows.count == 1 && rows[0].trigger == "Click" && rows[0].action == nil ? rows[0] : nil
    }
}

// MARK: Drawing

extension TooltipContent {
    private typealias Attributes = [NSAttributedString.Key: Any]
    private static let padding = NSSize(width: 11, height: 8)
    private static let rowHeight: CGFloat = 18
    private static let rowGap: CGFloat = 3
    private static let columnGap: CGFloat = 14

    private static var titleAttributes: Attributes {
        [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor]
    }
    private static var detailAttributes: Attributes {
        [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
    }
    private static var triggerAttributes: Attributes {
        [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
    }
    private static var actionAttributes: Attributes {
        [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.labelColor]
    }
    private static var keycapAttributes: Attributes {
        [.font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium), .foregroundColor: NSColor.labelColor]
    }
    private static var noteAttributes: Attributes {
        [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.tertiaryLabelColor]
    }

    private static func width(_ text: String, _ attributes: Attributes) -> CGFloat {
        ceil((text as NSString).size(withAttributes: attributes).width)
    }

    private static func wrapped(_ text: String, _ attributes: Attributes, width: CGFloat) -> CGSize {
        let size = (text as NSString).boundingRect(with: CGSize(width: width, height: 200), options: .usesLineFragmentOrigin,
                                                   attributes: attributes).size
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    private static func keycapWidth(_ text: String) -> CGFloat { max(width(text, keycapAttributes) + 10, 18) }

    /// Action, keycap and note, as laid out in one row.
    private static func trailingWidth(_ row: Row) -> CGFloat {
        var total: CGFloat = 0
        if let action = row.action { total += width(action, actionAttributes) }
        if let shortcut = row.shortcut { total += (row.action == nil ? 0 : 8) + keycapWidth(shortcut) }
        if let note = row.note { total += 5 + width(note, noteAttributes) }
        return total
    }

    /// Draws the bubble above `anchor`, or below it near the top, kept inside `bounds`.
    /// Drawn by the keyboard view itself, so it never takes focus or intercepts clicks.
    func draw(near anchor: NSRect, in bounds: NSRect) {
        let maxWidth = max(80, min(300, bounds.width - 32))
        let inline = inlineShortcut
        let table = inline == nil ? rows : []
        let inlineWidth = inline.map { Self.columnGap + Self.trailingWidth($0) } ?? 0
        let titleSize = Self.wrapped(title, Self.titleAttributes, width: maxWidth - inlineWidth)
        let detailSizes = details.map { Self.wrapped($0, Self.detailAttributes, width: maxWidth) }
        let triggerWidth = table.map { Self.width($0.trigger, Self.triggerAttributes) }.max() ?? 0
        let tableWidth = table.isEmpty ? 0 : triggerWidth + Self.columnGap + (table.map(Self.trailingWidth).max() ?? 0)
        let contentWidth = min(maxWidth, max(titleSize.width + inlineWidth, detailSizes.map(\.width).max() ?? 0, tableWidth))
        var height = max(titleSize.height, inline == nil ? 0 : 16)
        for size in detailSizes { height += 2 + size.height }
        if !table.isEmpty { height += 14 + CGFloat(table.count) * Self.rowHeight + CGFloat(table.count - 1) * Self.rowGap }
        let size = CGSize(width: contentWidth + Self.padding.width * 2, height: ceil(height) + Self.padding.height * 2)

        var rect = NSRect(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 6, width: size.width, height: size.height)
        if rect.minY < 6 { rect.origin.y = anchor.maxY + 6 }
        rect.origin.x = min(max(rect.minX, 6), max(6, bounds.width - rect.width - 6))
        rect.origin.y = min(max(rect.minY, 6), max(6, bounds.height - rect.height - 6))

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.set()
        NSColor.windowBackgroundColor.setFill()
        let shape = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.separatorColor.setStroke()
        shape.lineWidth = 0.5
        shape.stroke()

        let x = rect.minX + Self.padding.width
        var y = rect.minY + Self.padding.height
        let titleHeight = max(titleSize.height, inline == nil ? 0 : 16)
        (title as NSString).draw(with: NSRect(x: x, y: y + (titleHeight - titleSize.height) / 2, width: titleSize.width, height: titleSize.height),
                                 options: .usesLineFragmentOrigin, attributes: Self.titleAttributes)
        if let inline {
            Self.drawTrailing(inline, from: rect.maxX - Self.padding.width - Self.trailingWidth(inline), middle: y + titleHeight / 2)
        }
        y += titleHeight
        for (detail, size) in zip(details, detailSizes) {
            y += 2
            (detail as NSString).draw(with: NSRect(x: x, y: y, width: contentWidth, height: size.height),
                                      options: .usesLineFragmentOrigin, attributes: Self.detailAttributes)
            y += size.height
        }
        guard !table.isEmpty else { return }
        y += 7
        NSColor.separatorColor.setFill()
        NSRect(x: x, y: y, width: contentWidth, height: 0.5).fill()
        y += 7
        for row in table {
            let middle = y + Self.rowHeight / 2
            Self.drawText(row.trigger, Self.triggerAttributes, x: x, middle: middle)
            Self.drawTrailing(row, from: x + triggerWidth + Self.columnGap, middle: middle)
            y += Self.rowHeight + Self.rowGap
        }
    }

    private static func drawTrailing(_ row: Row, from start: CGFloat, middle: CGFloat) {
        var x = start
        if let action = row.action {
            drawText(action, actionAttributes, x: x, middle: middle)
            x += width(action, actionAttributes) + 8
        }
        if let shortcut = row.shortcut {
            let cap = NSRect(x: x, y: middle - 8, width: keycapWidth(shortcut), height: 16)
            let path = NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4)
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            path.fill()
            NSColor.separatorColor.setStroke()
            path.lineWidth = 0.5
            path.stroke()
            drawText(shortcut, keycapAttributes, x: cap.midX - width(shortcut, keycapAttributes) / 2, middle: middle)
            x = cap.maxX
        }
        if let note = row.note { drawText(note, noteAttributes, x: x + 5, middle: middle) }
    }

    private static func drawText(_ text: String, _ attributes: Attributes, x: CGFloat, middle: CGFloat) {
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: x, y: middle - size.height / 2), withAttributes: attributes)
    }
}

extension TooltipContent {
    /// A copy with these parts, for tests.
    func with(title: String, details: [String] = [], rows: [Row]) -> TooltipContent {
        var copy = self
        copy.title = title
        copy.details = details
        copy.rows = rows
        return copy
    }
}
