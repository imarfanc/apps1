import Foundation

/// Local aggregate totals only. No input contents, event history, or telemetry.
/// Owned by AppModel and accessed on the main thread. One lazy checkpoint per
/// minute of activity avoids disk writes and UI broadcasts in input callbacks.
final class UsageStatistics {
    enum Counter: String, CaseIterable {
        case middleClicks, superKeyUses, gestures, shortcuts, quickPanelOpens, hotCorners, windowCycles
        case appLauncherOpens, appLauncherLaunches, appSwitcherOpens, appSwitcherLaunches, appPaletteActions
        case functionKeys, menuBarActions, dockClicks, launchGroups
    }

    struct Snapshot: Codable, Equatable {
        var counts: [String: Int] = [:]
        var keepAwakeSeconds: TimeInterval = 0
        var since: TimeInterval = Date().timeIntervalSince1970
    }

    private let defaults: UserDefaults
    private let now: () -> TimeInterval
    private let automaticSaves: Bool
    private var totals: Snapshot
    private var awakeSince: TimeInterval?
    private var pendingSave: Timer?
    static let defaultsKey = "localUsageStatistics.v1"

    init(defaults: UserDefaults, automaticSaves: Bool = true,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.defaults = defaults
        self.now = now
        self.automaticSaves = automaticSaves
        totals = Self.saved(in: defaults)
    }

    private static func saved(in defaults: UserDefaults) -> Snapshot {
        var totals = defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) } ?? Snapshot()
        // App Switcher's totals were counted as App Palette's before the rename.
        for (old, current) in renamedCounters {
            guard let count = totals.counts.removeValue(forKey: old) else { continue }
            totals.counts[current.rawValue, default: 0] += count
        }
        return totals
    }

    /// Takes the saved totals as they are now, after an import wrote them, so
    /// the save at quit keeps them rather than the totals counted before.
    func reload() {
        pendingSave?.invalidate()
        pendingSave = nil
        totals = Self.saved(in: defaults)
        if awakeSince != nil { awakeSince = now() }
    }

    static let renamedCounters: [String: Counter] = ["appPaletteOpens": .appSwitcherOpens, "appPaletteLaunches": .appSwitcherLaunches]

    var snapshot: Snapshot {
        var result = totals
        if let awakeSince { result.keepAwakeSeconds += max(0, now() - awakeSince) }
        return result
    }

    func record(_ counter: Counter) {
        totals.counts[counter.rawValue, default: 0] += 1
        scheduleSave()
    }

    func setKeepAwakeRunning(_ running: Bool) {
        guard running != (awakeSince != nil) else { return }
        if running { awakeSince = now(); scheduleSave() }
        else {
            totals = snapshot
            awakeSince = nil
            flush()
        }
    }

    func flush() {
        pendingSave?.invalidate()
        pendingSave = nil
        totals = snapshot
        if awakeSince != nil { awakeSince = now() }
        if let data = try? JSONEncoder().encode(totals) { defaults.set(data, forKey: Self.defaultsKey) }
        if awakeSince != nil { scheduleSave() }
    }

    private func scheduleSave() {
        guard automaticSaves, pendingSave == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: false) { [weak self] _ in self?.flush() }
        timer.tolerance = 10
        pendingSave = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    deinit { pendingSave?.invalidate() }
}