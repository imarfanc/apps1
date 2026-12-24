import Foundation

/// Dock titles are also used by documents and minimized windows. Only an
/// application item can be a launch target; its URL takes priority over its name.
enum DockApplicationTarget: Equatable {
    case url(URL)
    case name(String)

    init?(subrole: String?, url: URL?, title: String?) {
        guard subrole == "AXApplicationDockItem" else { return nil }
        if let url {
            guard url.isFileURL, url.pathExtension.lowercased() == "app" else { return nil }
            self = .url(url.resolvingSymlinksInPath().standardizedFileURL)
        } else if let title, !title.isEmpty {
            self = .name(title)
        } else { return nil }
    }

    func matches(bundleURL: URL?, localizedName: String?) -> Bool {
        switch self {
        case .url(let url): bundleURL?.resolvingSymlinksInPath().standardizedFileURL == url
        case .name(let name): localizedName == name
        }
    }
}
