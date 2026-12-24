import AppKit
import Combine
import Foundation

/// One app inside a Launch Group. The bundle identifier is the durable handle;
/// the name is only what the page shows, and is refreshed from disk on load.
struct LaunchApp: Codable, Equatable, Identifiable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

struct LaunchGroup: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var apps: [LaunchApp]
}

@MainActor
enum LaunchGroupDefaults {
    /// Candidate groups, filtered on first run to the apps actually installed.
    /// A group whose apps are all missing is dropped rather than shipped empty.
    private static let candidates: [(String, [String])] = [
        ("Daily", ["com.apple.Safari", "com.apple.mail", "com.apple.iCal", "com.apple.Notes", "com.apple.MobileSMS"]),
        ("Work", ["com.microsoft.VSCode", "com.googlecode.iterm2", "com.apple.Terminal", "com.tinyspeck.slackmacgap", "com.figma.Desktop"]),
        ("Media", ["com.apple.Music", "com.apple.Photos", "com.spotify.client", "com.apple.TV"]),
    ]

    static func installed() -> [LaunchGroup] {
        candidates.compactMap { name, bundleIDs in
            let apps = bundleIDs.compactMap { bundleID -> LaunchApp? in
                guard let title = ApplicationTool.installedName(bundleID: bundleID) else { return nil }
                return LaunchApp(bundleID: bundleID, name: title)
            }
            guard !apps.isEmpty else { return nil }
            return LaunchGroup(id: name.lowercased(), name: name, apps: apps)
        }
    }
}

/// The Launch Groups shown on the Preset Shortcuts window's Launch Apps page.
/// Stored whole, the way the Shortcut Library is: the page edits a list and
/// hands the whole list back.
@MainActor
final class PresetSettings: ObservableObject {
    private static let groupsKey = "launchGroups"
    private static let seededKey = "launchGroupsSeeded"
    private let defaults: UserDefaults

    @Published var launchGroups: [LaunchGroup] { didSet { save() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.groupsKey),
           let stored = try? JSONDecoder().decode([LaunchGroup].self, from: data) {
            launchGroups = stored
        } else if defaults.bool(forKey: Self.seededKey) {
            // Seeded once and then emptied by hand: leave it empty.
            launchGroups = []
        } else {
            launchGroups = LaunchGroupDefaults.installed()
            defaults.set(true, forKey: Self.seededKey)
            save()
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(launchGroups), forKey: Self.groupsKey)
    }
}
