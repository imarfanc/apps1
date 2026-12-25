import Foundation
import CoreGraphics

struct AppSwitcherConfiguration: Codable, Equatable {
    enum ClickAction: String, Codable { case menu, newWindow, hide, quit, activate, showAll, activateOrCycle, showAllOrCycle, reveal, none }
    var singleClickAction: ClickAction = .activateOrCycle
    var doubleClickAction: ClickAction = .none
    var middleClickAction: ClickAction = .quit
    var rightClickAction: ClickAction = .menu
    /// Apps whose icon clicks differ from the four above, matched by bundle id.
    /// Starts with Skydive, set to follow the global clicks until changed.
    var clickExceptions: [ClickException] = Self.defaultClickExceptions
    static let defaultClickExceptions = [ClickException(bundleID: "com.openai.sky.dive", name: "Skydive")]
    static let maximumClickExceptions = 100
    enum Mode: String, Codable { case persistent, autoHide, onDemand }
    enum Edge: String, Codable { case left, right, top, bottom }
    enum Alignment: String, Codable { case start, center, end }
    enum Appearance: String, Codable { case system, light, dark }
    enum Material: String, Codable { case hud, sidebar, popover }
    enum BackgroundMode: String, Codable { case material, image }
    var backgroundMode: BackgroundMode = .material
    var windowSort: WindowSort = .layout
    var cycleFullScreen = true
    var windowNames: WindowNames = .full
    enum Sort: String, Codable { case name, recent, launch }
    var appearance: Appearance = .system
    var material: Material = .hud
    var sort: Sort = .name
    var reverseSort = false
    var showRunningIndicator = true
    var showActiveIndicator = true
    var showPinnedSeparator = true
    var showAppCount = false
    var hoverRAM = false
    var hoverCPU = false
    var hoverDisk = false
    var hoverNetwork = false
    var hoverMetrics: [Bool] { [hoverRAM, hoverCPU, hoverDisk, hoverNetwork] }
    /// The key held while Tab is pressed to open the center switcher.
    enum CenterModifier: String, Codable { case option, control, command }
    /// The center switcher: a large row of apps in the middle of the screen,
    /// held open like ⌘Tab. On by default; works with the edge switcher off too.
    var centerEnabled = true
    var centerModifier: CenterModifier = .option
    var centerIconSize = 96
    /// A row of the selected app's windows under the icons.
    var centerShowWindows = true
    /// Pictures of the windows, or a compact list of their names.
    enum CenterWindowStyle: String, Codable { case previews, list }
    var centerWindowStyle: CenterWindowStyle = .previews
    /// The highlighted app's windows, or every app's.
    enum CenterWindowScope: String, Codable { case selected, all }
    var centerWindowScope: CenterWindowScope = .selected
    /// Width of one window preview, in points.
    var centerWindowSize = 176
    /// With every app's windows shown, ` goes on from one app's windows to the next app's.
    var centerCycleAllWindows = true
    /// Holding Tab (or Shift-Tab, ← or →) stops at the last app (or the first)
    /// instead of starting over; a fresh press still wraps around. On by default.
    var centerStopAtEnd = true
    /// Keys that act on the highlighted app (or its highlighted window) while
    /// the hold key is down, as ⌘Tab's Q and H do. W quits and H hides to start.
    var centerKeyActions: [CenterKeyAction] = Self.defaultCenterKeyActions
    static let defaultCenterKeyActions = [CenterKeyAction(keyCode: 13, action: .quit), CenterKeyAction(keyCode: 4, action: .hide)]
    static let maximumCenterKeyActions = 20
    var hasHoverUsage: Bool { hoverMetrics.contains(true) }

    // Explicit migration: configurations saved before these options keep their
    // placement and mode; only missing new fields receive defaults.
    enum CodingKeys: String, CodingKey {
        case singleClickAction, doubleClickAction, middleClickAction, rightClickAction, mode, displayID, edge, alignment, iconSize, spacing, margin, alignmentMargin, padding, autoHideDelay, autoShowDelay
        case windowSort, cycleFullScreen, windowNames, appearance, material, backgroundMode, sort, reverseSort, showRunningIndicator, showActiveIndicator, showPinnedSeparator, showAppCount
        case hoverRAM, hoverCPU, hoverDisk, hoverNetwork
        case centerEnabled, centerModifier, centerIconSize, centerShowWindows, centerWindowStyle, centerWindowScope, centerWindowSize, centerCycleAllWindows, centerStopAtEnd, centerKeyActions
        case clickExceptions
    }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        singleClickAction = try c.decodeIfPresent(ClickAction.self, forKey: .singleClickAction) ?? .activateOrCycle
        doubleClickAction = try c.decodeIfPresent(ClickAction.self, forKey: .doubleClickAction) ?? .none
        middleClickAction = try c.decodeIfPresent(ClickAction.self, forKey: .middleClickAction) ?? .quit
        rightClickAction = try c.decodeIfPresent(ClickAction.self, forKey: .rightClickAction) ?? .menu
        clickExceptions = try c.decodeIfPresent([ClickException].self, forKey: .clickExceptions) ?? Self.defaultClickExceptions
        mode = try c.decode(Mode.self, forKey: .mode)
        displayID = try c.decode(String.self, forKey: .displayID)
        edge = try c.decode(Edge.self, forKey: .edge)
        alignment = try c.decodeIfPresent(Alignment.self, forKey: .alignment) ?? .start
        iconSize = try c.decode(Int.self, forKey: .iconSize)
        spacing = try c.decode(Int.self, forKey: .spacing)
        padding = try c.decodeIfPresent(Int.self, forKey: .padding) ?? 8
        margin = try c.decode(Int.self, forKey: .margin)
        // Older configurations used the same distance on both axes.
        alignmentMargin = try c.decodeIfPresent(Int.self, forKey: .alignmentMargin) ?? margin
        autoShowDelay = try c.decodeIfPresent(Int.self, forKey: .autoShowDelay) ?? 0
        autoHideDelay = try c.decodeIfPresent(Int.self, forKey: .autoHideDelay) ?? 0
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
        material = try c.decodeIfPresent(Material.self, forKey: .material) ?? .hud
        backgroundMode = try c.decodeIfPresent(BackgroundMode.self, forKey: .backgroundMode) ?? .material
        windowSort = try c.decodeIfPresent(WindowSort.self, forKey: .windowSort) ?? .layout
        cycleFullScreen = try c.decodeIfPresent(Bool.self, forKey: .cycleFullScreen) ?? true
        windowNames = try c.decodeIfPresent(WindowNames.self, forKey: .windowNames) ?? .full
        sort = try c.decodeIfPresent(Sort.self, forKey: .sort) ?? .name
        reverseSort = try c.decodeIfPresent(Bool.self, forKey: .reverseSort) ?? false
        showRunningIndicator = try c.decodeIfPresent(Bool.self, forKey: .showRunningIndicator) ?? true
        showPinnedSeparator = try c.decodeIfPresent(Bool.self, forKey: .showPinnedSeparator) ?? true
        showAppCount = try c.decodeIfPresent(Bool.self, forKey: .showAppCount) ?? false
        showActiveIndicator = try c.decodeIfPresent(Bool.self, forKey: .showActiveIndicator) ?? true
        hoverRAM = try c.decodeIfPresent(Bool.self, forKey: .hoverRAM) ?? false
        hoverCPU = try c.decodeIfPresent(Bool.self, forKey: .hoverCPU) ?? false
        hoverDisk = try c.decodeIfPresent(Bool.self, forKey: .hoverDisk) ?? false
        hoverNetwork = try c.decodeIfPresent(Bool.self, forKey: .hoverNetwork) ?? false
        centerEnabled = try c.decodeIfPresent(Bool.self, forKey: .centerEnabled) ?? true
        centerModifier = try c.decodeIfPresent(CenterModifier.self, forKey: .centerModifier) ?? .option
        centerIconSize = try c.decodeIfPresent(Int.self, forKey: .centerIconSize) ?? 96
        centerShowWindows = try c.decodeIfPresent(Bool.self, forKey: .centerShowWindows) ?? true
        centerWindowStyle = try c.decodeIfPresent(CenterWindowStyle.self, forKey: .centerWindowStyle) ?? .previews
        centerWindowScope = try c.decodeIfPresent(CenterWindowScope.self, forKey: .centerWindowScope) ?? .selected
        centerWindowSize = try c.decodeIfPresent(Int.self, forKey: .centerWindowSize) ?? 176
        centerCycleAllWindows = try c.decodeIfPresent(Bool.self, forKey: .centerCycleAllWindows) ?? true
        centerStopAtEnd = try c.decodeIfPresent(Bool.self, forKey: .centerStopAtEnd) ?? true
        centerKeyActions = try c.decodeIfPresent([CenterKeyAction].self, forKey: .centerKeyActions) ?? Self.defaultCenterKeyActions
    }
    var mode: Mode = .persistent
    var displayID = "main"
    var edge: Edge = .right
    var alignment: Alignment = .start
    var iconSize = 40
    var spacing = 8
    var padding = 8
    var margin = 8
    var alignmentMargin = 8
    var autoShowDelay = 0 // milliseconds
    var autoHideDelay = 0 // milliseconds
    var vertical: Bool { edge == .left || edge == .right }
    var isValid: Bool {
        (displayID == "main" || UUID(uuidString: displayID) != nil)
            && (0...5000).contains(autoShowDelay) && (0...5000).contains(autoHideDelay) && (24...96).contains(iconSize) && (0...24).contains(spacing)
            && (0...64).contains(margin) && (0...64).contains(alignmentMargin) && (0...64).contains(padding)
            && (48...160).contains(centerIconSize) && (120...320).contains(centerWindowSize)
            && clickExceptions.count <= Self.maximumClickExceptions && clickExceptions.allSatisfy(\.isValid)
            && Set(clickExceptions.map { $0.bundleID.lowercased() }).count == clickExceptions.count
            && centerKeyActions.count <= Self.maximumCenterKeyActions && centerKeyActions.allSatisfy(\.isValid)
            && Set(centerKeyActions.map(\.keyCode)).count == centerKeyActions.count
    }
}

/// One key that acts on the center switcher's highlighted app while its hold
/// key is down. Window actions take the highlighted window, or the app's
/// front window when none is highlighted.
struct CenterKeyAction: Codable, Equatable {
    enum Action: String, Codable, CaseIterable { case quit, forceQuit, hide, closeWindow, minimizeWindow }
    var keyCode: CGKeyCode
    var action: Action
    /// Letters, digits, punctuation, Space and Delete. Tab, `, Return, Escape
    /// and the arrows already move or close the switcher.
    static let allowedKeys: Set<CGKeyCode> = Set((0...47).map { CGKeyCode($0) }).subtracting([10, 36]).union([49, 51])
    var isValid: Bool { Self.allowedKeys.contains(keyCode) }
}

/// One app's own icon clicks in App Switcher. A click left nil ("Use default")
/// follows the global setting; Resources/Web/switcher-clicks.js picks the action.
struct ClickException: Codable, Equatable {
    typealias ClickAction = AppSwitcherConfiguration.ClickAction
    var bundleID: String
    var name: String
    var singleClickAction: ClickAction?
    var doubleClickAction: ClickAction?
    var middleClickAction: ClickAction?
    var rightClickAction: ClickAction?
    var isValid: Bool { !bundleID.isEmpty && bundleID.count <= 512 && name.count <= 256 }
}

struct SwitcherApp: Codable, Equatable {
    var bundleID: String
    var name: String
    var pid: Int32?
    var pinned = false
    var active = false
    var hidden = false
    var installed = true
    var guarded = false
    var lastActivated: Double = 0
    var launchedAt: Double = 0
    var icon: String?
}

struct SwitcherSavedApp: Codable, Equatable {
    var bundleID: String
    var name: String
}

struct SwitcherDisplay: Codable, Equatable {
    var id: String
    var name: String
}

struct AppSwitcherSnapshot: Codable, Equatable {
    var configuration: AppSwitcherConfiguration
    var pins: [SwitcherSavedApp]
    var exclusions: [SwitcherSavedApp]
    var items: [SwitcherApp]
    var displays: [SwitcherDisplay]
    var hotkey: KeyShortcut?
    var hotkeyDisplayName: String?
    var doubleClickInterval: Double = 0.5
    var background: SwitcherBackgroundSnapshot = .init(available: false, source: "", loading: false)
}

struct SwitcherBackgroundSnapshot: Codable, Equatable {
    var available: Bool
    var source: String
    var loading: Bool
}

struct SwitcherHover: Equatable {
    var bundleID: String
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

enum SwitcherAction: String, CaseIterable { case showAll, activate, activateOrCycle, showAllOrCycle, newWindow, toggleFullScreen, hide, quit, forceQuit, reveal, pin, unpin, exclude }
enum SwitcherListAction: String { case unpin, up, down, unexclude }

/// Pure ordering and geometry rules, shared by production and self-tests.
enum AppSwitcherLayout {
    static func items(running: [SwitcherApp], pins: [SwitcherSavedApp], exclusions: [SwitcherSavedApp],
                      sort: AppSwitcherConfiguration.Sort = .name, reverse: Bool = false,
                      installed: (SwitcherSavedApp) -> SwitcherApp) -> [SwitcherApp] {
        let excluded = Set(exclusions.map { $0.bundleID.lowercased() })
        var seen = excluded
        var result: [SwitcherApp] = []
        for pin in pins where seen.insert(pin.bundleID.lowercased()).inserted {
            var app = running.first { $0.bundleID.lowercased() == pin.bundleID.lowercased() } ?? installed(pin)
            app.pinned = true
            result.append(app)
        }
        let sorted = running.sorted { left, right in
            let a = sort == .recent ? left.lastActivated : left.launchedAt
            let b = sort == .recent ? right.lastActivated : right.launchedAt
            if sort != .name, a != b { return sort == .recent ? a > b : a < b }
            let order = left.name.localizedStandardCompare(right.name)
            return order == .orderedSame ? left.bundleID < right.bundleID : order == .orderedAscending
        }
        for app in (reverse ? Array(sorted.reversed()) : sorted) where seen.insert(app.bundleID.lowercased()).inserted {
            result.append(app)
        }
        return result
    }

    static func frame(configuration c: AppSwitcherConfiguration, available: CGRect, count: Int, hasPinnedBoundary: Bool = false) -> CGRect {
        let horizontal = CGFloat(c.vertical ? c.margin : c.alignmentMargin)
        let vertical = CGFloat(c.vertical ? c.alignmentMargin : c.margin)
        let bounds = available.insetBy(dx: min(horizontal, available.width / 4), dy: min(vertical, available.height / 4))
        let cell = CGFloat(c.iconSize)
        let accessories = (c.showPinnedSeparator && hasPinnedBoundary ? 1 + c.spacing : 0) + (c.showAppCount ? 28 + c.spacing : 0)
        let length = CGFloat(accessories) + CGFloat(max(1, count)) * cell + CGFloat(max(0, count - 1) * c.spacing) + CGFloat(c.padding * 2)
        let size = c.vertical
            ? CGSize(width: min(bounds.width, cell + CGFloat(c.padding * 2)), height: min(bounds.height, length))
            : CGSize(width: min(bounds.width, length), height: min(bounds.height, cell + CGFloat(c.padding * 2)))
        let fraction: CGFloat = c.alignment == .start ? 0 : c.alignment == .end ? 1 : 0.5
        var x = bounds.minX + (bounds.width - size.width) * fraction
        var y = bounds.maxY - size.height - (bounds.height - size.height) * fraction
        switch c.edge {
        case .left: x = bounds.minX
        case .right: x = bounds.maxX - size.width
        case .top: y = bounds.maxY - size.height
        case .bottom: y = bounds.minY
        }
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    /// Screen-edge cursor coordinates can equal maxY; CGRect.contains excludes it.
    static func isAtEdge(_ point: CGPoint, trigger: CGRect) -> Bool {
        point.x >= trigger.minX && point.x <= trigger.maxX
            && point.y >= trigger.minY && point.y <= trigger.maxY
    }

    /// Include the margin in the pointer runway, but only reveal at the physical screen edge.
    static func trigger(frame: CGRect, screen: CGRect, edge: AppSwitcherConfiguration.Edge) -> CGRect {
        switch edge {
        case .left: return CGRect(x: screen.minX, y: frame.minY, width: 2, height: frame.height)
        case .right: return CGRect(x: screen.maxX - 2, y: frame.minY, width: 2, height: frame.height)
        case .top: return CGRect(x: frame.minX, y: screen.maxY - 2, width: frame.width, height: 2)
        case .bottom: return CGRect(x: frame.minX, y: screen.minY, width: frame.width, height: 2)
        }
    }
}

/// Deadline based instead of queued timers: rapid pointer changes cannot fire stale transitions.
struct SwitcherVisibility {
    private(set) var visible = false
    private var deadline: TimeInterval?
    private var pending: Bool?
    private var suppressedUntilExit = false

    mutating func reset(mode: AppSwitcherConfiguration.Mode) {
        visible = mode == .persistent
        deadline = nil; pending = nil; suppressedUntilExit = false
    }
    mutating func dismiss() {
        visible = false; deadline = nil; pending = nil; suppressedUntilExit = true
    }
    mutating func toggle() {
        if visible { dismiss() } else { visible = true; deadline = nil; pending = nil }
    }
    mutating func update(now: TimeInterval, atEdge: Bool, inRunway: Bool, busy: Bool, hideDelay: TimeInterval = 0, showDelay: TimeInterval = 0) {
        if busy { deadline = nil; pending = nil; return }
        if suppressedUntilExit {
            if !inRunway && !atEdge { suppressedUntilExit = false }
            return
        }
        let target = visible ? inRunway : atEdge
        if target == visible { deadline = nil; pending = nil; return }
        if pending != target { pending = target; deadline = now + (target ? showDelay : hideDelay) }
        if let deadline, now >= deadline { visible = target; self.deadline = nil; pending = nil }
    }
}
