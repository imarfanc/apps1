import CoreGraphics
import Foundation

/// One slot in a palette. Legacy documents contain only shortcut buttons.
struct AppPaletteAction: Codable, Equatable {
    enum Kind: String, Codable { case shortcut, menuItem, divider, spacer }
    let kind: Kind
    static let maximumTitle = 64
    static let maximumSymbol = 64
    /// Stable within its app, so a page can edit or move one action.
    var id: String
    var title: String
    /// The SF Symbol shown in icon view.
    var symbol: String
    /// Sent on a click.
    var shortcut: KeyShortcut?
    /// Run on a click instead, for a `menuItem`: the titles from the menu bar
    /// down to the item, exactly as the app writes them.
    var menuPath: [String]?
    /// Sent on a right-click. Without one, a right-click opens App Palette's settings.
    var rightClick: KeyShortcut?
    /// Sent on a middle-click. Without one, a middle-click does nothing.
    var middleClick: KeyShortcut?

    init(id: String, title: String, symbol: String, shortcut: KeyShortcut, rightClick: KeyShortcut? = nil, middleClick: KeyShortcut? = nil) {
        kind = .shortcut
        self.id = id; self.title = title; self.symbol = symbol; self.shortcut = shortcut
        self.rightClick = rightClick; self.middleClick = middleClick
    }

    init(id: String, title: String, symbol: String, menuPath: [String], rightClick: KeyShortcut? = nil, middleClick: KeyShortcut? = nil) {
        kind = .menuItem
        self.id = id; self.title = title; self.symbol = symbol; self.menuPath = menuPath
        self.rightClick = rightClick; self.middleClick = middleClick
    }

    /// Something to click, rather than a divider or a spacer.
    var isButton: Bool { kind == .shortcut || kind == .menuItem }

    init(id: String, decoration: Kind) {
        self.id = id; kind = decoration
        title = ""; symbol = ""
    }

    private enum CodingKeys: String, CodingKey { case id, kind, title, symbol, shortcut, menuPath, rightClick, middleClick }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let id = try values.decode(String.self, forKey: .id)
        let kind = values.contains(.kind) ? try values.decode(Kind.self, forKey: .kind) : .shortcut
        if kind == .shortcut {
            self.init(id: id, title: try values.decode(String.self, forKey: .title),
                      symbol: try values.decode(String.self, forKey: .symbol),
                      shortcut: try values.decode(KeyShortcut.self, forKey: .shortcut),
                      rightClick: try values.decodeIfPresent(KeyShortcut.self, forKey: .rightClick),
                      middleClick: try values.decodeIfPresent(KeyShortcut.self, forKey: .middleClick))
        } else if kind == .menuItem {
            guard !values.contains(.shortcut) else {
                throw DecodingError.dataCorruptedError(forKey: .shortcut, in: values, debugDescription: "A menu item has a menuPath, not a shortcut.")
            }
            self.init(id: id, title: try values.decode(String.self, forKey: .title),
                      symbol: try values.decode(String.self, forKey: .symbol),
                      menuPath: try values.decode([String].self, forKey: .menuPath),
                      rightClick: try values.decodeIfPresent(KeyShortcut.self, forKey: .rightClick),
                      middleClick: try values.decodeIfPresent(KeyShortcut.self, forKey: .middleClick))
        } else {
            guard values.allKeys.allSatisfy({ $0 == .id || $0 == .kind }) else {
                throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "Decorations accept only id and kind.")
            }
            self.init(id: id, decoration: kind)
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(kind, forKey: .kind)
        guard isButton else { return }
        try values.encode(title, forKey: .title)
        try values.encode(symbol, forKey: .symbol)
        try values.encodeIfPresent(shortcut, forKey: .shortcut)
        try values.encodeIfPresent(menuPath, forKey: .menuPath)
        try values.encodeIfPresent(rightClick, forKey: .rightClick)
        try values.encodeIfPresent(middleClick, forKey: .middleClick)
    }

    /// The shortcut a click with this button sends, if it has one.
    func shortcut(for click: AppPaletteClick) -> KeyShortcut? {
        guard isButton else { return nil }
        return switch click {
        case .left: shortcut
        case .right: rightClick
        case .middle: middleClick
        }
    }

    var isValid: Bool {
        guard !id.isEmpty, id.count <= 64 else { return false }
        if !isButton {
            return title.isEmpty && symbol.isEmpty && shortcut == nil && menuPath == nil && rightClick == nil && middleClick == nil
        }
        return !title.trimmingCharacters(in: .whitespaces).isEmpty && title.count <= Self.maximumTitle
            && !symbol.isEmpty && symbol.count <= Self.maximumSymbol
            && (kind == .menuItem ? shortcut == nil && menuPath.map(AppMenuReader.isValid) == true : shortcut?.isValid == true && menuPath == nil)
            && rightClick?.isValid != false && middleClick?.isValid != false
    }
}

/// Which mouse button pressed an action.
enum AppPaletteClick { case left, right, middle }

/// The side of the window App Palette sits on. Top runs along the title bar,
/// left down the window's edge; both start at the traffic lights. Right and
/// bottom can be added here, with their geometry in `AppPaletteLayout`.
enum AppPaletteSide: String, Codable, CaseIterable {
    case top, left
    var isVertical: Bool { self == .left }
}

/// Where App Palette sits against its window. Only `side` is offered in
/// Settings today; the rest are saved so a later version can offer them
/// without a new stored shape.
struct AppPalettePlacement: Codable, Equatable {
    /// Which end of the side the palette starts from. `start` is the end with
    /// the traffic lights: the left of the top edge, the top of the left edge.
    enum Anchor: String, Codable, CaseIterable { case start, center, end }
    static let offsets = -2000...2000
    static let gaps = 0...64

    var side: AppPaletteSide = .left
    var anchor: Anchor = .start
    /// Points along the side, away from the anchor: the start gap, down from
    /// the window's top on the left side, in from its left edge on the top.
    var offset = 0
    /// Points between the palette and the window.
    var gap = 6

    init(side: AppPaletteSide = .left, anchor: Anchor = .start, offset: Int = 0, gap: Int = 6) {
        self.side = side; self.anchor = anchor; self.offset = offset; self.gap = gap
    }
    enum CodingKeys: String, CodingKey { case side, anchor, offset, gap }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        side = try values.decodeIfPresent(AppPaletteSide.self, forKey: .side) ?? .left
        anchor = try values.decodeIfPresent(Anchor.self, forKey: .anchor) ?? .start
        offset = try values.decodeIfPresent(Int.self, forKey: .offset) ?? 0
        gap = try values.decodeIfPresent(Int.self, forKey: .gap) ?? 6
    }
    var isValid: Bool { Self.offsets.contains(offset) && Self.gaps.contains(gap) }
}

/// How the buttons are drawn. Each case has an `AppPaletteRenderer`.
enum AppPaletteDisplay: String, Codable, CaseIterable { case icons, text, iconsAndText }

/// One app the palette is turned on for, by bundle id.
struct AppPaletteApp: Codable, Equatable {
    static let maximumActions = 24
    var bundleID: String
    var name: String
    var enabled = true
    /// Nil follows the default placement and display in `AppPaletteSettings`.
    var placement: AppPalettePlacement?
    var display: AppPaletteDisplay?
    var actions: [AppPaletteAction]
    var hasButtons: Bool { actions.contains(where: \.isButton) }

    init(bundleID: String, name: String, enabled: Bool = true, placement: AppPalettePlacement? = nil,
         display: AppPaletteDisplay? = nil, actions: [AppPaletteAction]) {
        self.bundleID = bundleID; self.name = name; self.enabled = enabled
        self.placement = placement; self.display = display; self.actions = actions
    }
    enum CodingKeys: String, CodingKey { case bundleID, name, enabled, placement, display, actions }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try values.decode(String.self, forKey: .bundleID)
        name = try values.decode(String.self, forKey: .name)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        placement = try values.decodeIfPresent(AppPalettePlacement.self, forKey: .placement)
        display = try values.decodeIfPresent(AppPaletteDisplay.self, forKey: .display)
        actions = try values.decodeIfPresent([AppPaletteAction].self, forKey: .actions) ?? []
    }

    var isValid: Bool {
        !bundleID.isEmpty && bundleID.count <= 512 && !name.isEmpty && name.count <= 256
            && actions.count <= Self.maximumActions && actions.allSatisfy(\.isValid)
            && Set(actions.map(\.id)).count == actions.count && placement?.isValid != false
    }
}

/// Everything App Palette saves, under one defaults key.
struct AppPaletteSettings: Codable, Equatable {
    static let defaultsKey = "appPaletteSettings"
    static let maximumApps = 64
    var placement = AppPalettePlacement()
    var display: AppPaletteDisplay = .icons
    /// The app's window count, last on the palette.
    var showWindowCount = true
    /// Hide a window's palette while the window is dragged, and show it where the window lands.
    var hideWhileDragging = false
    /// Only the window you are working in, the front app's focused window, gets a palette.
    var activeWindowOnly = true
    var apps: [AppPaletteApp] = []

    init(placement: AppPalettePlacement = AppPalettePlacement(), display: AppPaletteDisplay = .icons,
         showWindowCount: Bool = true, hideWhileDragging: Bool = false, activeWindowOnly: Bool = true, apps: [AppPaletteApp] = []) {
        self.placement = placement; self.display = display; self.showWindowCount = showWindowCount
        self.hideWhileDragging = hideWhileDragging; self.activeWindowOnly = activeWindowOnly; self.apps = apps
    }
    enum CodingKeys: String, CodingKey { case placement, display, showWindowCount, hideWhileDragging, activeWindowOnly, apps }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        placement = try values.decodeIfPresent(AppPalettePlacement.self, forKey: .placement) ?? AppPalettePlacement()
        display = try values.decodeIfPresent(AppPaletteDisplay.self, forKey: .display) ?? .icons
        showWindowCount = try values.decodeIfPresent(Bool.self, forKey: .showWindowCount) ?? true
        hideWhileDragging = try values.decodeIfPresent(Bool.self, forKey: .hideWhileDragging) ?? false
        activeWindowOnly = try values.decodeIfPresent(Bool.self, forKey: .activeWindowOnly) ?? true
        apps = try values.decodeIfPresent([AppPaletteApp].self, forKey: .apps) ?? []
    }

    var isValid: Bool {
        placement.isValid && apps.count <= Self.maximumApps && apps.allSatisfy(\.isValid)
            && Set(apps.map { $0.bundleID.lowercased() }).count == apps.count
    }

    func app(bundleID: String) -> AppPaletteApp? { apps.first { $0.bundleID.lowercased() == bundleID.lowercased() } }
    /// Bundle ids, lowercased, with the palette on.
    var enabledBundleIDs: Set<String> { Set(apps.filter { $0.enabled && $0.hasButtons }.map { $0.bundleID.lowercased() }) }
    /// An app's own placement sets its side; Settings offers the start gap
    /// and the rest for every app at once, so they come from the default.
    func placement(for app: AppPaletteApp) -> AppPalettePlacement {
        var result = placement
        if let side = app.placement?.side { result.side = side }
        return result
    }
    func display(for app: AppPaletteApp) -> AppPaletteDisplay { app.display ?? display }
}

/// Where a palette goes for a window, in AppKit screen coordinates (origin at
/// the bottom left). Pure, so the self-test checks it with made-up frames.
enum AppPaletteLayout {
    /// The traffic lights take about this much of a standard title bar.
    static let trafficLights = CGSize(width: 76, height: 28)

    static func frame(window: CGRect, size: CGSize, placement: AppPalettePlacement, screen: CGRect) -> CGRect {
        let gap = CGFloat(placement.gap), offset = CGFloat(placement.offset)
        var origin: CGPoint
        switch placement.side {
        case .top:
            let x: CGFloat
            switch placement.anchor {
            case .start: x = window.minX + offset
            case .center: x = window.midX - size.width / 2 + offset
            case .end: x = window.maxX - size.width - offset
            }
            origin = CGPoint(x: x, y: window.maxY + gap)
            // No room above, as with a window against the menu bar: sit in the
            // title bar instead, past the traffic lights.
            if origin.y + size.height > screen.maxY {
                origin.y = window.maxY - (trafficLights.height + size.height) / 2
                if placement.anchor == .start { origin.x = max(origin.x, window.minX + trafficLights.width) }
            }
        case .left:
            let top: CGFloat
            switch placement.anchor {
            case .start: top = window.maxY - offset
            case .center: top = window.midY + size.height / 2 - offset
            case .end: top = window.minY + size.height + offset
            }
            origin = CGPoint(x: window.minX - gap - size.width, y: top - size.height)
            // No room to the left, as with a window against the screen edge:
            // sit inside the window, under the title bar.
            if origin.x < screen.minX {
                origin.x = window.minX + 4
                if placement.anchor == .start { origin.y = min(origin.y, window.maxY - trafficLights.height - size.height) }
            }
        }
        origin.x = min(max(origin.x, screen.minX), screen.maxX - size.width)
        origin.y = min(max(origin.y, screen.minY), screen.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }

    /// A window too small to hold its palette gets none.
    static func fits(window: CGRect, size: CGSize, side: AppPaletteSide) -> Bool {
        side.isVertical ? window.height >= size.height : window.width >= size.width
    }
}
