import AppKit
import UniformTypeIdentifiers

/// The work behind the Default browser Preset Page and the Popover's browser
/// switcher: which apps can be the web browser, which one is, and asking macOS
/// to change it.
///
/// A browser here is an app that opens http links, https links, and HTML files.
/// Apps that only claim web links to catch their own (ChatGPT, terminals) fail
/// the HTML test and stay out of the switcher, unless one of them already is
/// the default. Nothing is stored; the pages ask again after each change.
enum DefaultBrowser {
    struct Browser {
        var bundleID: String
        var name: String
        var isDefault: Bool

        var payload: [String: Any] { ["bundleID": bundleID, "name": name, "isDefault": isDefault] }
    }

    private static let httpProbe = URL(string: "http://example.com")!
    private static let httpsProbe = URL(string: "https://example.com")!

    /// The bundle identifier of the app that opens http links now.
    static func current() -> String? { handler(for: httpProbe) }

    static func browsers() -> [Browser] {
        let workspace = NSWorkspace.shared
        let https = Set(workspace.urlsForApplications(toOpen: httpsProbe))
        let html = Set(workspace.urlsForApplications(toOpen: .html))
        let current = current()?.lowercased()
        var seen = Set<String>()
        return workspace.urlsForApplications(toOpen: httpProbe).compactMap { url -> Browser? in
            guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return nil }
            let isDefault = bundleID.lowercased() == current
            guard isDefault || (https.contains(url) && html.contains(url)),
                  seen.insert(bundleID.lowercased()).inserted else { return nil }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return Browser(bundleID: bundleID, name: name, isDefault: isDefault)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Asks macOS to make `bundleID` the default browser. macOS answers with
    /// its own “Use … / Keep …” alert, and `completion` runs once the person
    /// has chosen, with an error message or nil. Choosing Keep is not an error.
    static func make(bundleID: String, completion: @escaping (String?) -> Void) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return completion("\(bundleID) is not installed.")
        }
        let workspace = NSWorkspace.shared
        workspace.setDefaultApplication(at: url, toOpenURLsWithScheme: "http") { error in
            DispatchQueue.main.async {
                if let message = failure(error) { return completion(message) }
                // Kept the old browser: stop here, or https would raise a
                // second alert for a change the person just declined.
                guard matches(handler(for: httpProbe), bundleID) else { return completion(nil) }
                // Approving http normally moves https with it. Only ask again
                // for https when it did not, so one change means one alert.
                guard !matches(handler(for: httpsProbe), bundleID) else { return completion(nil) }
                workspace.setDefaultApplication(at: url, toOpenURLsWithScheme: "https") { error in
                    DispatchQueue.main.async { completion(failure(error)) }
                }
            }
        }
    }

    private static func handler(for probe: URL) -> String? {
        NSWorkspace.shared.urlForApplication(toOpen: probe).flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    private static func matches(_ bundleID: String?, _ other: String) -> Bool {
        bundleID?.caseInsensitiveCompare(other) == .orderedSame
    }

    private static func failure(_ error: Error?) -> String? {
        guard let error else { return nil }
        if (error as? CocoaError)?.code == .userCancelled { return nil }
        return error.localizedDescription
    }
}
