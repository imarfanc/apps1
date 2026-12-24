import Foundation

/// Every app the App Launcher can open, read from the folders macOS installs apps
/// into. A scan reads only each bundle's Info.plist, so it is quick, and runs
/// off the main thread; the App Launcher asks for one each time it opens, and the
/// page hears about the result only when the list actually changed.
@MainActor
final class LauncherIndex {
    /// A folder to look in and how deep to look. Depth 2 reaches the
    /// `Utilities` folder and vendor folders such as `Adobe Photoshop 2026/`.
    struct Root {
        var path: String
        var depth: Int
    }

    nonisolated static func defaultRoots(home: String = NSHomeDirectory()) -> [Root] {
        [
            Root(path: "/Applications", depth: 2),
            Root(path: "/System/Applications", depth: 2),
            Root(path: "/System/Library/CoreServices/Applications", depth: 1),
            Root(path: home + "/Applications", depth: 2),
        ]
    }

    /// Finder lives outside every Applications folder, and is still the app
    /// most worth finding.
    static let extraApps = ["/System/Library/CoreServices/Finder.app"]

    private let roots: [Root]
    private(set) var apps: [LauncherApp] = []
    private var paths: Set<String> = []
    private var scanning = false
    private var scanAgain = false
    private(set) var hasScanned = false
    /// Called on the main thread after a scan that changed the list.
    var changed: (() -> Void)?

    init(roots: [Root] = LauncherIndex.defaultRoots()) {
        self.roots = roots
    }

    func app(id: String) -> LauncherApp? { apps.first { $0.id == id } }
    /// Only apps in the index have their icons served to the page.
    func contains(path: String) -> Bool { paths.contains(path) }

    func refresh() {
        guard !scanning else { scanAgain = true; return }
        scanning = true
        let roots = roots, extras = Self.extraApps
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = Self.scan(roots: roots, extras: extras)
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanning = false
                self.hasScanned = true
                if found != self.apps {
                    self.apps = found
                    self.paths = Set(found.map(\.path))
                    self.changed?()
                }
                if self.scanAgain { self.scanAgain = false; self.refresh() }
            }
        }
    }

    #if SELFTEST
    func scanNowForTesting() {
        apps = Self.scan(roots: roots, extras: Self.extraApps)
        paths = Set(apps.map(\.path))
        hasScanned = true
    }
    #endif

    // MARK: Scanning

    nonisolated static func scan(roots: [Root], extras: [String]) -> [LauncherApp] {
        var found: [LauncherApp] = []
        var seen: Set<String> = []
        func add(_ url: URL) {
            guard let app = read(url), seen.insert(app.id.lowercased()).inserted else { return }
            found.append(app)
        }
        for root in roots { walk(URL(fileURLWithPath: root.path, isDirectory: true), depth: root.depth, add: add) }
        for path in extras where FileManager.default.fileExists(atPath: path) { add(URL(fileURLWithPath: path)) }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private nonisolated static func walk(_ folder: URL, depth: Int, add: (URL) -> Void) {
        guard depth > 0, let entries = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [.skipsHiddenFiles]) else { return }
        for entry in entries {
            if entry.pathExtension.lowercased() == "app" { add(entry); continue }
            let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true, values?.isPackage != true { walk(entry, depth: depth - 1, add: add) }
        }
    }

    /// One bundle, or nil for a background-only agent that has nothing to show.
    nonisolated static func read(_ url: URL) -> LauncherApp? {
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
        if info["LSBackgroundOnly"] as? Bool == true { return nil }
        let path = url.standardizedFileURL.path
        let fileName = url.deletingPathExtension().lastPathComponent
        var name = FileManager.default.displayName(atPath: path)
        if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
        if name.isEmpty { name = fileName }
        let bundleID = (info["CFBundleIdentifier"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        var aliases: [String] = []
        for alias in [fileName, info["CFBundleName"] as? String].compactMap({ $0 })
        where alias.caseInsensitiveCompare(name) != .orderedSame && !aliases.contains(where: { $0.caseInsensitiveCompare(alias) == .orderedSame }) {
            aliases.append(alias)
        }
        let other = path.contains("/Utilities/") || path.hasPrefix("/System/Library/CoreServices/Applications/")
        return LauncherApp(id: bundleID ?? path, name: name, path: path, bundleID: bundleID,
                           group: other ? .other : .applications, aliases: aliases)
    }
}
