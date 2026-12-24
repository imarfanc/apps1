import Foundation

/// The Debug Page switch: something turned on while diagnosing and off again
/// afterwards, so it has no control in Settings.
///
///     defaults write io.github.imarfanc.arfanmenu3 debug -bool true
///
/// It is read once at launch, so a change takes effect on restart. Versions up
/// to 1.4.5 read it from `config.yaml` in Application Support instead;
/// `migrateConfigFile` carries a `debug: true` there over, once.
enum DebugMode {
    static let key = "debug"

    /// Read at first use, which is after launch has run the migration.
    static let enabled = isEnabled(in: .standard)

    static func isEnabled(in defaults: UserDefaults) -> Bool { defaults.bool(forKey: key) }

    /// Moves the old file's flag into the defaults and removes the file, which
    /// held nothing else. A file that cannot be read is left where it is.
    static func migrateConfigFile(at url: URL = AppStorage.supportDirectory.appendingPathComponent("config.yaml"),
                                  into defaults: UserDefaults = .standard) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let turnedOn = text.split(separator: "\n").contains { line in
            let content = line.prefix { $0 != "#" }.replacingOccurrences(of: " ", with: "").lowercased()
            return content == "debug:true"
        }
        if turnedOn && defaults.object(forKey: key) == nil { defaults.set(true, forKey: key) }
        try? FileManager.default.removeItem(at: url)
    }
}
