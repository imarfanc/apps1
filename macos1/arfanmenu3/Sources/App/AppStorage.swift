import Foundation

/// Keep app-owned data under the same identity as the signed bundle.
///
/// Data from older names (`com.arfan.arfanmenu3` and anything in Info.plist's
/// `FormerNames`) is carried over by the shared `LegacyIdentity.migrate()` at
/// launch. The pre-0.2.0 `Menu3` folder and `dev.local.menu3` domain were
/// carried over by 1.4.5 and earlier; 1.5.0 no longer looks for them.
enum AppStorage {
    static let bundleIdentifier = "io.github.imarfanc.arfanmenu3"

    static let supportDirectory: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        .appendingPathComponent(bundleIdentifier, isDirectory: true)
}
