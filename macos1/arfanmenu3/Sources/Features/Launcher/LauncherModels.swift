import Foundation

/// How the App Launcher looks. Every field decodes with a default, so a value
/// saved by an older build still loads after a field is added.
struct LauncherConfiguration: Codable, Equatable {
    enum Layout: String, Codable, CaseIterable { case grid, list }
    /// `glass` is Liquid Glass on macOS 26 or later and the popover material before.
    enum Material: String, Codable, CaseIterable { case glass, hud, popover, sidebar, menu }
    enum Appearance: String, Codable, CaseIterable { case system, light, dark }

    static let iconSizes = 32...96

    var layout: Layout = .grid
    var material: Material = .glass
    var appearance: Appearance = .system
    var iconSize = 56

    var isValid: Bool { Self.iconSizes.contains(iconSize) }

    init() {}

    private enum CodingKeys: String, CodingKey { case layout, material, appearance, iconSize }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        layout = try values.decodeIfPresent(Layout.self, forKey: .layout) ?? .grid
        material = try values.decodeIfPresent(Material.self, forKey: .material) ?? .glass
        appearance = try values.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
        iconSize = try values.decodeIfPresent(Int.self, forKey: .iconSize) ?? 56
    }
}

/// A pinned or hidden app. `id` is the bundle identifier, or the path for the
/// rare app without one; `name` is kept so Settings can name a missing app.
struct LauncherSavedApp: Codable, Equatable {
    var id: String
    var name: String
    /// A pin's category. Nil is unassigned, as every pin starts.
    var categoryID: String? = nil

    static let maximumCount = 200
    static func isValidID(_ id: String) -> Bool { !id.isEmpty && id.count <= 1024 }
}

/// A named group of pinned apps. The App Launcher shows the ones that hold a pin,
/// in this order, above any unassigned pins.
struct LauncherCategory: Codable, Equatable {
    var id: String
    var name: String

    static let maximumCount = 20
    static let maximumNameLength = 40
    static let seeded = [("first", "first"), ("second", "second"), ("third", "third")].map(LauncherCategory.init)

    static func isValid(_ categories: [LauncherCategory]) -> Bool {
        categories.count <= maximumCount && Set(categories.map(\.id)).count == categories.count && categories.allSatisfy {
            LauncherSavedApp.isValidID($0.id) && $0.id.count <= 64 && $0.name.count <= maximumNameLength
                && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// The category a pin shows under: its own if that still exists, otherwise none.
    static func resolve(_ id: String?, in categories: [LauncherCategory]) -> String? {
        categories.first { $0.id == id }?.id
    }
}

/// What `launcher.edit` does to one app.
enum LauncherEditAction: String { case pin, unpin, hide, unhide }

/// One installed app the App Launcher can open. `group` is the section it sits in
/// while nothing is typed: Applications, or Other for utilities.
struct LauncherApp: Equatable {
    enum Group: String { case applications, other }
    var id: String
    var name: String
    var path: String
    var bundleID: String?
    var group: Group
    /// Other names it answers to: the file name and `CFBundleName` when the
    /// shown name is localized differently.
    var aliases: [String]

    var payload: [String: Any] {
        ["id": id, "name": name, "path": path, "bundleID": bundleID ?? NSNull(), "group": group.rawValue, "aliases": aliases]
    }
}

/// How often and how recently each app was opened from the App Launcher, so search
/// can put the apps you use first. A history rather than a setting, so it stays
/// out of settings backups.
@MainActor
final class LauncherUsageStore {
    nonisolated static let defaultsKey = "launcherUsage"
    private static let maximumEntries = 500

    struct Entry: Codable, Equatable {
        var count: Int
        var last: Date
    }

    private let defaults: UserDefaults
    private(set) var entries: [String: Entry]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries = defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    func record(_ id: String, at date: Date = Date()) {
        var entry = entries[id] ?? Entry(count: 0, last: date)
        entry.count += 1
        entry.last = date
        entries[id] = entry
        if entries.count > Self.maximumEntries {
            // Forget the apps opened longest ago rather than letting the list grow.
            for (key, _) in entries.sorted(by: { $0.value.last < $1.value.last }).prefix(entries.count - Self.maximumEntries) {
                entries[key] = nil
            }
        }
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.defaultsKey)
    }

    /// `{id: [count, seconds since 1970]}`, compact because it rides with every app list.
    var payload: [String: Any] {
        entries.mapValues { [$0.count, $0.last.timeIntervalSince1970] }
    }
}
