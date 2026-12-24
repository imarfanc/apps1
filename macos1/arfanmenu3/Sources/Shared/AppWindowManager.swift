import AppKit
import ApplicationServices

/// What every `AppWindowManager` remembers together, so ⌘`, DockClick, App
/// Switcher and App Palette walk an app's windows in one order, and each knows
/// which window another brought forward a moment ago. Kept apart per sort
/// order, so two that sort differently never disturb each other.
@MainActor
final class WindowCycleMemory {
    static let shared = WindowCycleMemory()
    /// Geometric orders by sort and app, with where each window was then, so
    /// a desk rearranged since is read afresh.
    fileprivate var layouts: [WindowSort: [Int32: (order: [AXUIElement], places: [CGPoint?])]] = [:]
    /// The order a Recently used or Name cycle began with, kept while its app stays.
    fileprivate var cycles: [WindowSort: (pid: Int32, order: [AXUIElement])] = [:]
    /// The window the last cycle brought forward, the one it left, and when.
    /// Quick presses (⌘` with Command held) can ask before the app has moved
    /// its focus, and the stale answer would bounce between two windows.
    fileprivate var lastCycle: (pid: Int32, raised: AXUIElement, left: AXUIElement?, at: Date)?
}

/// Window listing, focusing and cycling for ⌘`, App Switcher, DockClick and App
/// Palette. Each holds its own manager for its own choices (`sort`,
/// `includesFullScreen`, `names`) and window tokens; the orders they walk are
/// in the one `WindowCycleMemory`.
/// Window tokens retain the exact AX window selected, never a changing list index.
@MainActor
final class AppWindowManager {
    /// Each token's app and window. A plain `list` forgets every earlier token;
    /// the center switcher keeps several apps' at once (`keepingOthers`).
    private var tokens: [String: (pid: Int32, window: AXUIElement)] = [:]
    var sort: WindowSort = .layout
    /// Also cycle to the app's full-screen windows, each in a Space of its own.
    /// From a full-screen window, the app's windows in other Spaces join too,
    /// since Accessibility then lists none of the desktop's windows.
    var includesFullScreen = false
    /// How much of each window's title the menu shows.
    var names: WindowNames = .full
    private let memory = WindowCycleMemory.shared

    private func windows(_ pid: Int32) -> [AXUIElement] {
        guard AXIsProcessTrusted() else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        // A failed query must not discard the last successful identity order.
        guard let live = app.attribute(kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        let appName = NSRunningApplication(processIdentifier: pid)?.localizedName
        guard sort.isGeometric else { return WindowOrderManager.ordered(live, sort: sort, title: { self.title($0, appName: appName) }) }
        let runningPIDs = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        memory.layouts = memory.layouts.mapValues { apps in apps.filter { runningPIDs.contains($0.key) } }
        // The order is kept while the windows stay where they were; once one
        // has moved, it is read from the windows again.
        let ordered = WindowOrderManager.remembered(live, memory: memory.layouts[sort]?[pid], sort: sort,
                                                    position: WindowOrderManager.position) { CFEqual($0, $1) }
        memory.layouts[sort, default: [:]][pid] = (ordered, ordered.map(WindowOrderManager.position))
        return ordered
    }
    private func title(_ window: AXUIElement, appName: String?) -> String {
        let title = WindowTitle.display(window.string(kAXTitleAttribute) ?? "", appName: appName, names: names)
        return title.isEmpty ? "Untitled window" : title
    }
    static func isStandard(_ window: AXUIElement) -> Bool {
        isStandardWindow(role: window.string(kAXRoleAttribute), subrole: window.string(kAXSubroleAttribute))
    }
    private func focusedWindow(_ pid: Int32) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let focused = app.attribute(kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        return (focused as! AXUIElement)
    }
    /// With `includesFullScreen`, the windows Accessibility left out of `listed`:
    /// full-screen ones, and from a full-screen window every other one.
    private func otherSpaceWindows(pid: Int32, listed: [AXUIElement], focused: AXUIElement?) -> [AXUIElement] {
        guard includesFullScreen else { return [] }
        let fromFullScreen = focused.map(OtherSpaceWindowFinder.isFullScreen) ?? false
        return OtherSpaceWindowFinder.windows(pid: pid, listed: listed)
            .filter { Self.isStandard($0) && (fromFullScreen || OtherSpaceWindowFinder.isFullScreen($0)) }
    }
    /// Whether the app shows a window to bring forward: a standard window that
    /// is not minimized. nil without Accessibility permission, when the app's
    /// windows cannot be read. Other Spaces are asked only when needed, so a
    /// busy app costs one timeout, not two.
    func hasVisibleStandardWindow(pid: Int32) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        func visible(_ window: AXUIElement) -> Bool {
            Self.isStandard(window) && (window.attribute(kAXMinimizedAttribute) as? Bool) != true
        }
        let listed = windows(pid)
        if listed.contains(where: visible) { return true }
        return otherSpaceWindows(pid: pid, listed: listed, focused: focusedWindow(pid)).contains(where: visible)
    }
    private func allWindows(_ pid: Int32) -> [AXUIElement] {
        let listed = windows(pid)
        return listed + otherSpaceWindows(pid: pid, listed: listed, focused: focusedWindow(pid))
    }
    /// Each window's token, shown title, whether it is focused, full screen or
    /// minimized, and its window server id (empty when unknown).
    func list(pid: Int32, keepingOthers: Bool = false) -> [[String: String]] {
        if keepingOthers { tokens = tokens.filter { $0.value.pid != pid } } else { tokens.removeAll() }
        let appName = NSRunningApplication(processIdentifier: pid)?.localizedName
        let focused = focusedWindow(pid)
        return allWindows(pid).map { window in
            let token = UUID().uuidString
            tokens[token] = (pid, window)
            return ["id": token, "title": title(window, appName: appName),
                    "focused": String(focused.map { CFEqual($0, window) } ?? false),
                    "fullScreen": String(OtherSpaceWindowFinder.isFullScreen(window)),
                    "minimized": String((window.attribute(kAXMinimizedAttribute) as? Bool) == true),
                    "windowID": OtherSpaceWindowFinder.windowID(window).map { String($0) } ?? ""]
        }
    }
    /// Puts the app's focused window into full screen, or takes it out.
    func toggleFullScreen(pid: Int32) throws {
        guard AXIsProcessTrusted() else { throw AppWindowError.accessibilityRequired("Full screen needs Accessibility permission.") }
        guard let window = focusedWindow(pid) ?? windows(pid).first(where: Self.isStandard) else {
            throw AppWindowError.message("This app has no window to put in full screen.")
        }
        let isFullScreen = OtherSpaceWindowFinder.isFullScreen(window)
        if !isFullScreen { try raise(window, pid: pid) }
        guard AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, isFullScreen ? kCFBooleanFalse : kCFBooleanTrue) == .success else {
            throw AppWindowError.message("This window cannot enter or exit full screen.")
        }
    }
    func focus(token: String, pid: Int32) throws {
        guard AXIsProcessTrusted() else { throw AppWindowError.accessibilityRequired("Selecting a window needs Accessibility permission.") }
        guard let entry = tokens[token], entry.pid == pid, allWindows(pid).contains(where: { CFEqual($0, entry.window) }) else {
            throw AppWindowError.message("That window has closed. Open the menu again.")
        }
        try raise(entry.window, pid: pid)
    }
    enum WindowOperation { case close, minimize }
    /// Closes or minimizes the window `token` names, or with no token the app's
    /// focused window (else its first standard one), without bringing it forward.
    func perform(_ operation: WindowOperation, token: String?, pid: Int32) throws {
        guard AXIsProcessTrusted() else { throw AppWindowError.accessibilityRequired("Closing or minimizing a window needs Accessibility permission.") }
        let window: AXUIElement
        if let token {
            guard let entry = tokens[token], entry.pid == pid, allWindows(pid).contains(where: { CFEqual($0, entry.window) }) else {
                throw AppWindowError.message("That window has closed.")
            }
            window = entry.window
        } else {
            guard let found = focusedWindow(pid) ?? windows(pid).first(where: Self.isStandard) else {
                throw AppWindowError.message("This app has no window to close or minimize.")
            }
            window = found
        }
        switch operation {
        case .close:
            guard let button = window.attribute(kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID(),
                  AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success else {
                throw AppWindowError.message("This window cannot be closed.")
            }
        case .minimize:
            guard AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success else {
                throw AppWindowError.message("This window cannot be minimized.")
            }
        }
    }
    /// Cycling skips floating panels, dialogs and other non-standard windows,
    /// as macOS's own ⌘` does; `list` still offers every window by name.
    static func isStandardWindow(role: String?, subrole: String?) -> Bool {
        role == kAXWindowRole && (subrole == nil || subrole == kAXStandardWindowSubrole)
    }
    func cycle(pid: Int32, backwards: Bool = false) throws {
        guard AXIsProcessTrusted() else { throw AppWindowError.accessibilityRequired("Cycling windows needs Accessibility permission.") }
        let listed = windows(pid)
        let focused = focusedWindow(pid)
        let current = listed.filter(Self.isStandard) + otherSpaceWindows(pid: pid, listed: listed, focused: focused)
        let available: [AXUIElement]
        if sort.isGeometric {
            // `windows` already keeps the order, and reads it again after a window moves.
            available = current
        } else {
            // Recently used changes with every raise, so the order seen on the first press is kept.
            var order = memory.cycles[sort].flatMap { $0.pid == pid ? $0.order : nil } ?? []
            order.removeAll { old in !current.contains { CFEqual(old, $0) } }
            for window in current where !order.contains(where: { CFEqual($0, window) }) { order.append(window) }
            memory.cycles[sort] = (pid, order)
            available = order
        }
        guard !available.isEmpty else { throw AppWindowError.message("This app has no accessible windows to cycle.") }
        let index = Self.cycleStart(focused: focused, last: memory.lastCycle.flatMap { $0.pid == pid ? $0 : nil }) { window in
            available.firstIndex { CFEqual($0, window) }
        }
        guard let next = WindowOrderManager.cycleIndex(count: available.count, focusedIndex: index, backwards: backwards) else { return }
        try raise(available[next], pid: pid)
        memory.lastCycle = (pid, available[next], focused, Date())
    }
    /// Where a cycle starts: the focused window, unless the last cycle raised
    /// a window moments ago and the app still reports none or the one it left.
    static func cycleStart<W>(focused: W?, last: (pid: Int32, raised: W, left: W?, at: Date)?, now: Date = Date(),
                              index: (W) -> Int?) -> Int? {
        let focusedIndex = focused.flatMap(index)
        guard let last, now.timeIntervalSince(last.at) < 1.5, let raisedIndex = index(last.raised) else { return focusedIndex }
        let stale = focusedIndex == nil || focusedIndex == last.left.flatMap(index)
        return stale ? raisedIndex : focusedIndex
    }
    private func raise(_ window: AXUIElement, pid: Int32) throws {
        guard AXIsProcessTrusted() else { throw AppWindowError.accessibilityRequired("Selecting a window needs Accessibility permission.") }
        if (window.attribute(kAXMinimizedAttribute) as? Bool) == true {
            guard AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success else {
                throw AppWindowError.message("This window could not be restored.")
            }
        }
        if NSRunningApplication(processIdentifier: pid)?.activate(options: []) != true {
            guard AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success else {
                throw AppWindowError.message("macOS could not activate this app. Try again.")
            }
        }
        _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        guard AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success else {
            throw AppWindowError.message("This app could not bring that window forward.")
        }
    }
}

/// How much of a window's title App Switcher's menu shows.
enum WindowNames: String, Codable, CaseIterable { case full, file, folder }

/// Shortens titles such as "Page - Google Chrome - Profile" or "notes.md — project".
/// `file` keeps the file or page; `folder` keeps a browser's profile, else an
/// editor's folder, else the file or page.
enum WindowTitle {
    static func display(_ title: String, appName: String?, names: WindowNames) -> String {
        guard names != .full else { return title }
        var base = title, profile: String?
        // The app's name, and a browser profile after it, end many titles:
        // "Page - Google Chrome - Arfan", "Page - Google Chrome (Incognito)".
        if let appName, !appName.isEmpty {
            for separator in [" - ", " — ", " – "] {
                guard let range = base.range(of: separator + appName, options: .backwards) else { continue }
                let rest = base[range.upperBound...].replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
                    .components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if !rest.isEmpty { profile = rest.joined(separator: " · ") }
                base = String(base[..<range.lowerBound]); break
            }
        }
        // Editors such as Cursor and VS Code put the folder after an em dash.
        let parts = base.components(separatedBy: " — ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let chosen = names == .folder ? profile ?? (parts.count > 1 ? parts[1] : parts.first) : parts.first
        return chosen ?? title
    }
}

enum AppWindowError: LocalizedError {
    case message(String)
    case accessibilityRequired(String)
    var errorDescription: String? { switch self { case .message(let text), .accessibilityRequired(let text): return text } }
}
