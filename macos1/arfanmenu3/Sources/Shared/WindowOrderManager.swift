import AppKit
import ApplicationServices

/// `layout` is left to right, then top to bottom. `stacks` and `columns`
/// exist for ⌘` cycling only (Keyboard › Window cycling).
enum WindowSort: String, Codable, CaseIterable {
    case appOrder, name, layout, stacks, columns
    /// Seeded from window positions, then remembered while the windows stay put.
    var isGeometric: Bool { self == .layout || self == .stacks || self == .columns }
    /// The orders ⌘` offers, with the names Keyboard › Window cycling and App Switcher's menu use.
    static let cycleOrders: [(sort: WindowSort, title: String)] = [
        (.stacks, "Stacks"), (.layout, "Left to right"), (.columns, "Top to bottom"), (.appOrder, "Recently used"),
    ]
    /// DockClick's and App Switcher's own Sort windows, used while they don't share the ⌘` order.
    static let ownOrders: [(sort: WindowSort, title: String)] = [
        (.stacks, "Stacks"), (.layout, "Left to right"), (.columns, "Top to bottom"), (.appOrder, "App order"), (.name, "Name"),
    ]
}

/// Window ordering shared by ⌘`, DockClick, App Switcher and App Palette.
enum WindowOrderManager {
    static func ordered<T>(_ windows: [T], sort: WindowSort, title: (T) -> String) -> [T] {
        guard sort == .name else { return windows }
        return windows.enumerated().sorted {
            let comparison = title($0.element).localizedStandardCompare(title($1.element))
            return comparison == .orderedSame ? $0.offset < $1.offset : comparison == .orderedAscending
        }.map(\.element)
    }
    /// Match ArfanView1 layouts: seed by geometry, then retain surviving identities.
    static func layoutOrdered<T>(_ windows: [T], previous: [T], sort: WindowSort = .layout,
                                 position: (T) -> CGPoint?, same: (T, T) -> Bool) -> [T] {
        let far = CGPoint(x: CGFloat.greatestFiniteMagnitude, y: CGFloat.greatestFiniteMagnitude)
        let points = windows.map { position($0) ?? far }
        let discovered = geometricOrder(points, sort: sort).map { windows[$0] }
        var result = previous.filter { old in windows.contains { same(old, $0) } }
        for window in discovered where !result.contains(where: { same($0, window) }) { result.append(window) }
        return result
    }
    /// `layoutOrdered` from a remembered order, which is dropped once a window
    /// it holds has moved: the order is kept only while the windows stay put.
    static func remembered<T>(_ windows: [T], memory: (order: [T], places: [CGPoint?])?, sort: WindowSort,
                              position: (T) -> CGPoint?, same: (T, T) -> Bool) -> [T] {
        var previous = memory?.order ?? []
        if let memory, memory.places.count == previous.count,
           zip(previous, memory.places).contains(where: { window, place in
               windows.contains { same($0, window) } && !samePlace(position(window), place)
           }) {
            previous = []
        }
        return layoutOrdered(windows, previous: previous, sort: sort, position: position, same: same)
    }
    /// Within two points, which a window that was not moved always is.
    static func samePlace(_ a: CGPoint?, _ b: CGPoint?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.x - b.x) <= 2 && abs(a.y - b.y) <= 2
    }
    /// Indexes of `points` (window top-left corners) in the order `sort` asks for.
    /// Edges within `tolerance` count as level, so windows set by hand in a row
    /// with tops a few points apart still go left to right.
    static func geometricOrder(_ points: [CGPoint], sort: WindowSort, tolerance: CGFloat = 24) -> [Int] {
        switch sort {
        case .columns: return banded(points, primary: { $0.y }, secondary: { $0.x }, tolerance: tolerance)
        case .stacks: return stacks(points, tolerance: tolerance).flatMap { $0 }
        default: return banded(points, primary: { $0.x }, secondary: { $0.y }, tolerance: tolerance)
        }
    }

    /// Sorted by `primary` in bands: a point within `tolerance` of its band's
    /// first point joins the band, and a band is read by `secondary`.
    private static func banded(_ points: [CGPoint], primary: @escaping (CGPoint) -> CGFloat, secondary: @escaping (CGPoint) -> CGFloat,
                               tolerance: CGFloat) -> [Int] {
        func less(_ value: @escaping (CGPoint) -> CGFloat, _ then: @escaping (CGPoint) -> CGFloat) -> (Int, Int) -> Bool {
            { a, b in
                let first = value(points[a]), second = value(points[b])
                if first != second { return first < second }
                let thenA = then(points[a]), thenB = then(points[b])
                return thenA != thenB ? thenA < thenB : a < b
            }
        }
        var result: [Int] = [], band: [Int] = []
        for index in points.indices.sorted(by: less(primary, secondary)) {
            if let first = band.first, primary(points[index]) - primary(points[first]) > tolerance {
                result += band.sorted(by: less(secondary, primary)); band = []
            }
            band.append(index)
        }
        return result + band.sorted(by: less(secondary, primary))
    }

    /// Windows piled as cascades, each finished before the next starts.
    /// A row (tops level, stepping right) and a column (lefts level, stepping
    /// down) are found first; what is left joins diagonal cascades, each
    /// window stepping down from the one before by at most `step`. Stacks go
    /// top first, then left first.
    static func stacks(_ points: [CGPoint], tolerance: CGFloat = 24, step: CGFloat = 220) -> [[Int]] {
        var left = Set(points.indices)
        var groups: [[Int]] = []
        func level(_ value: (Int) -> CGFloat, along: (Int) -> CGFloat) {
            let sorted = left.sorted { value($0) != value($1) ? value($0) < value($1) : $0 < $1 }
            var run: [Int] = []
            func flush() {
                let spread = (run.map(along).max() ?? 0) - (run.map(along).min() ?? 0)
                if run.count >= 2, spread > tolerance {
                    groups.append(run.sorted { along($0) != along($1) ? along($0) < along($1) : $0 < $1 })
                    run.forEach { left.remove($0) }
                }
                run = []
            }
            for index in sorted {
                if let last = run.last, value(index) - value(last) > tolerance { flush() }
                run.append(index)
            }
            flush()
        }
        level({ points[$0].y }, along: { points[$0].x })
        level({ points[$0].x }, along: { points[$0].y })
        var cascades: [[Int]] = []
        for index in left.sorted(by: { points[$0].y != points[$1].y ? points[$0].y < points[$1].y : $0 < $1 }) {
            let point = points[index]
            if let target = cascades.indices.first(where: { c in
                let last = points[cascades[c].last!]
                let dx = point.x - last.x, dy = point.y - last.y
                return dy > 0 && dy <= step && abs(dx) <= step
            }) { cascades[target].append(index) } else { cascades.append([index]) }
        }
        groups += cascades
        return groups.sorted {
            let a = points[$0[0]], b = points[$1[0]]
            return abs(a.y - b.y) > tolerance ? a.y < b.y : a.x < b.x
        }
    }

    static func cycleIndex(count: Int, focusedIndex: Int?, backwards: Bool) -> Int? {
        guard count > 0 else { return nil }
        guard let focusedIndex, (0..<count).contains(focusedIndex) else { return backwards ? count - 1 : 0 }
        return (focusedIndex + (backwards ? count - 1 : 1)) % count
    }
    static func position(_ window: AXUIElement) -> CGPoint? {
        guard let raw = window.attribute(kAXPositionAttribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(unsafeBitCast(raw, to: AXValue.self), .cgPoint, &point), point.x.isFinite, point.y.isFinite else { return nil }
        return point
    }
}
