import Foundation

/// Carries saved data over when the app's identity changes. Two kinds of change are covered:
/// the move from com.arfan.<name> to io.github.imarfanc.<name>, the prefix every macos-apps1 app
/// shares, and a rename, for which Info.plist's FormerNames lists the names the app had, newest first.
/// On a normal launch, preferences, the web view's local storage and cookies, and the Application
/// Support folder move from each old identity to the current one. Anything already saved under the
/// current identity wins, and a failed step is retried at the next launch.
enum LegacyIdentity {
    static let prefix = "io.github.imarfanc."

    static func migrate(bundle: Bundle = .main) {
        guard let identifier = bundle.bundleIdentifier,
              let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String else { return }
        migrate(identifier: identifier, name: name, former: bundle.object(forInfoDictionaryKey: "FormerNames") as? [String] ?? [])
    }

    static func migrate(identifier: String, name: String, former: [String], defaults: UserDefaults = .standard,
                        library: URL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]) {
        guard identifier.hasPrefix(prefix) else { return }
        // Newest first, so a setting saved under a more recent identity wins over an older one.
        let identifiers = ([name] + former).flatMap { [prefix + $0.lowercased(), "com.arfan." + $0.lowercased()] }
        for old in identifiers where old != identifier {
            if let previous = defaults.persistentDomain(forName: old), !previous.isEmpty {
                let current = defaults.persistentDomain(forName: identifier) ?? [:]
                defaults.setPersistentDomain(current.merging(previous) { current, _ in current }, forName: identifier)
                // Flush before retiring the old domain so a failed write keeps it as a backup.
                if defaults.synchronize() {
                    defaults.removePersistentDomain(forName: old)
                    _ = defaults.synchronize()
                }
            }
            for folder in ["WebKit", "HTTPStorages", "Application Support"] {
                move(library.appendingPathComponent("\(folder)/\(old)"), to: library.appendingPathComponent("\(folder)/\(identifier)"))
            }
            move(library.appendingPathComponent("HTTPStorages/\(old).binarycookies"),
                 to: library.appendingPathComponent("HTTPStorages/\(identifier).binarycookies"))
        }
        // Apps that name their Application Support folder after themselves.
        for old in former where old != name {
            move(library.appendingPathComponent("Application Support/\(old)"), to: library.appendingPathComponent("Application Support/\(name)"))
        }
    }

    private static func move(_ from: URL, to: URL) {
        let manager = FileManager.default
        if manager.fileExists(atPath: from.path), !manager.fileExists(atPath: to.path) {
            try? manager.moveItem(at: from, to: to)
        }
    }
}
