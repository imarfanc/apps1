import AppKit

/// What a copied item is. Decides its card and how it goes back on the clipboard.
enum ClipboardKind: String, Codable, CaseIterable {
    case text, code, link, image, file, color
}

/// One copied thing in the Clipboard History. Saved on this Mac only, in
/// `history.json` beside an `images` folder (see `ClipboardHistory`).
struct ClipboardItem: Codable, Equatable {
    var id = UUID()
    var kind: ClipboardKind
    /// The text, the link, the first file's path, or the colour as #RRGGBB.
    var text: String
    /// A link's page title, when the copying app gave one.
    var title: String?
    /// Every file's path, for `.file`.
    var files: [String]?
    /// The app that was in front when it was copied.
    var app: String?
    var bundleID: String?
    var copiedAt = Date()
    var pinned = false
    /// A name the person gave the card, shown in its header instead of its kind.
    var name: String?
    /// When it went to the Trash; nil while it is on a board. A card in the
    /// Trash keeps its pin, so restoring it puts it back where it was.
    var trashedAt: Date?
    /// For `.image`: the PNG's name in the `images` folder.
    var image: String?
    /// An image's size in pixels.
    var width: Int?
    var height: Int?
    /// An image's format as the copying app offered it, such as PNG or JPEG.
    var format: String?
    /// An image's or the files' size on disk.
    var bytes: Int?
    /// What makes two copies the same thing, so copying it again moves the
    /// old one to the front instead of adding it twice.
    var fingerprint: String

    /// Whether `text` reads like code rather than prose: several lines, and
    /// enough of them indented or ending in code punctuation, or a shell prompt.
    static func looksLikeCode(_ text: String) -> Bool {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        if lines.count == 1 {
            let line = lines[0].trimmingCharacters(in: .whitespaces)
            return line.hasPrefix("$ ") || line.hasPrefix("./") || line.hasPrefix("git ") || line.hasPrefix("cd ")
        }
        guard lines.count >= 2 else { return false }
        let codeish = lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return line.hasPrefix("  ") || line.hasPrefix("\t")
                || ["{", "}", ";", ")", "(", "=>", "->", ":"].contains { trimmed.hasSuffix($0) }
                || trimmed.hasPrefix("//") || trimmed.hasPrefix("#!") || trimmed.hasPrefix("import ")
                || trimmed.hasPrefix("func ") || trimmed.hasPrefix("const ") || trimmed.hasPrefix("let ")
                || trimmed.hasPrefix("git ") || trimmed.hasPrefix("cd ") || trimmed.hasPrefix("./")
        }
        return Double(codeish.count) / Double(lines.count) >= 0.5
    }

    /// A web address on its own: http or https, a host, no spaces.
    static func link(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 4096, !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// A colour written as #RGB or #RRGGBB, as #RRGGBB.
    static func hexColor(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("#") else { return nil }
        let digits = trimmed.dropFirst()
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 6 { return "#" + digits.uppercased() }
        if digits.count == 3 { return "#" + digits.map { "\($0)\($0)" }.joined().uppercased() }
        return nil
    }

    static func hex(_ color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let value = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int(($0 * 255).rounded()).clamped(to: 0...255) }
        return String(format: "#%02X%02X%02X", value[0], value[1], value[2])
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

/// Settings › Clipboard. Every field decodes with a default, so a value saved
/// by an older build still loads after a field is added.
struct ClipboardOptions: Codable, Equatable {
    // ─── Defaults: what a fresh install starts with ─────────────────────────────
    //
    // How many items are kept, newest first. Pinned items don't count and are
    // never dropped. Settings offers 50, 100, 200, 500 and 1000.
    static let defaultKeepCount = 200
    static let keepCountRange = 10...2000
    // Days an item is kept; 0 keeps them until the count above is reached.
    static let keepDaysRange = 0...365
    // Minutes the panel keeps the last board (Pinned, Trash) after you last used it,
    // before it opens on Main again; 0 always opens on Main, -1 never goes back.
    static let boardResetRange = -1...1440
    // Apps whose copies are never saved, by bundle ID. Password managers also
    // mark their copies private, which is always respected; these are a second
    // guard for the common ones.
    static let defaultIgnoredApps = ["com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7",
                                     "com.bitwarden.desktop", "com.apple.Passwords"]
    static let maximumIgnoredApps = 100

    /// Where the history appears.
    enum Layout: String, Codable, CaseIterable {
        /// A shelf along the bottom of the screen, cards side by side.
        case bottom
        /// A column down the left or right side, cards one under another.
        case left, right
        /// A window in the middle, cards in a grid, like the App Launcher.
        case window
    }

    /// How each card looks. Settings shows a live preview of one.
    struct Look: Codable, Equatable {
        enum Size: String, Codable, CaseIterable { case s, m, l }
        /// The coloured band at the top: the app's own colour, a colour per kind, or none.
        enum Header: String, Codable, CaseIterable { case app, kind, plain }
        /// The app icon in the band (Inset); filling the card's top corner, still
        /// square (Large, `corner`); or reaching the band's top, right and bottom
        /// with a faded copy to its left (Larger).
        enum IconStyle: String, Codable, CaseIterable { case inset, corner, larger }
        static let radiusRange = 4...20
        static let linesRange = 2...9

        var size: Size = .m
        var header: Header = .app
        /// Corner roundness, in points.
        var radius = 14
        /// How many lines of a copied text show.
        var lines = 6
        var showIcon = true
        var iconStyle: IconStyle = .inset
        var showTime = true
        var showDetails = true
        var showNumbers = true

        var isValid: Bool { Self.radiusRange.contains(radius) && Self.linesRange.contains(lines) }

        init() {}
        private enum CodingKeys: String, CodingKey { case size, header, radius, lines, showIcon, iconStyle, showTime, showDetails, showNumbers }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            size = try values.decodeIfPresent(Size.self, forKey: .size) ?? .m
            header = try values.decodeIfPresent(Header.self, forKey: .header) ?? .app
            radius = try values.decodeIfPresent(Int.self, forKey: .radius) ?? 14
            lines = try values.decodeIfPresent(Int.self, forKey: .lines) ?? 6
            showIcon = try values.decodeIfPresent(Bool.self, forKey: .showIcon) ?? true
            iconStyle = try values.decodeIfPresent(IconStyle.self, forKey: .iconStyle) ?? .inset
            showTime = try values.decodeIfPresent(Bool.self, forKey: .showTime) ?? true
            showDetails = try values.decodeIfPresent(Bool.self, forKey: .showDetails) ?? true
            showNumbers = try values.decodeIfPresent(Bool.self, forKey: .showNumbers) ?? true
        }
    }

    /// Watch the clipboard and keep what is copied.
    var enabled = true
    var layout: Layout = .bottom
    /// Return pastes straight into the app you were in; off, it only copies.
    var pasteOnReturn = true
    /// Pinned items also show (first) in Main; off, they show only under Pinned.
    var pinnedInMain = false
    /// ⌘C on a card copies it and closes the panel; off, the panel stays open.
    var closeOnCopy = true
    var boardResetMinutes = 3
    /// Tint the whole panel with the board's colour (Pinned is yellow); off, only its tab is coloured.
    var tintBoards = true
    var keepCount = Self.defaultKeepCount
    var keepDays = 0
    var ignoredApps = Self.defaultIgnoredApps
    var look = Look()

    var isValid: Bool {
        Self.keepCountRange.contains(keepCount) && Self.boardResetRange.contains(boardResetMinutes) && Self.keepDaysRange.contains(keepDays) && look.isValid
            && ignoredApps.count <= Self.maximumIgnoredApps && ignoredApps.allSatisfy { !$0.isEmpty && $0.count <= 255 }
    }

    init() {}
    private enum CodingKeys: String, CodingKey { case enabled, layout, pasteOnReturn, pinnedInMain, closeOnCopy, boardResetMinutes, tintBoards, keepCount, keepDays, ignoredApps, look }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        layout = try values.decodeIfPresent(Layout.self, forKey: .layout) ?? .bottom
        pasteOnReturn = try values.decodeIfPresent(Bool.self, forKey: .pasteOnReturn) ?? true
        pinnedInMain = try values.decodeIfPresent(Bool.self, forKey: .pinnedInMain) ?? false
        closeOnCopy = try values.decodeIfPresent(Bool.self, forKey: .closeOnCopy) ?? true
        boardResetMinutes = try values.decodeIfPresent(Int.self, forKey: .boardResetMinutes) ?? 3
        tintBoards = try values.decodeIfPresent(Bool.self, forKey: .tintBoards) ?? true
        keepCount = try values.decodeIfPresent(Int.self, forKey: .keepCount) ?? Self.defaultKeepCount
        keepDays = try values.decodeIfPresent(Int.self, forKey: .keepDays) ?? 0
        ignoredApps = try values.decodeIfPresent([String].self, forKey: .ignoredApps) ?? Self.defaultIgnoredApps
        look = try values.decodeIfPresent(Look.self, forKey: .look) ?? Look()
    }

    /// The options as the page reads them.
    var payload: [String: Any] {
        ["layout": layout.rawValue, "pasteOnReturn": pasteOnReturn, "pinnedInMain": pinnedInMain, "closeOnCopy": closeOnCopy, "boardResetMinutes": boardResetMinutes, "tintBoards": tintBoards,
         "look": ["size": look.size.rawValue, "header": look.header.rawValue, "radius": look.radius, "lines": look.lines,
                  "showIcon": look.showIcon, "iconStyle": look.iconStyle.rawValue, "showTime": look.showTime, "showDetails": look.showDetails, "showNumbers": look.showNumbers]]
    }
}
