import Foundation

/// The settings you might want to change. Edit a value, then rebuild.
enum Config {
    /// Height of the window controls and extra room to drag beside them when the sidebar is hidden.
    static let controlsHeight: CGFloat = 32
    static let dragWidth: CGFloat = 36

    /// The sidebar's width, in points: the first time, the narrowest and the widest.
    static let sidebarWidth: CGFloat = 230
    static let sidebarNarrowest: CGFloat = 170
    static let sidebarWidest: CGFloat = 420

    /// The window's size the first time it opens. After that it remembers where you left it.
    static let windowWidth: CGFloat = 1180
    static let windowHeight: CGFloat = 780
}

/// Only these libraries can provide pages or launch a command in Rex.
enum PreviewServer: String, CaseIterable {
    // These persisted IDs also key WebKit data. Keep them stable across folder renames.
    case python = "htmls-library1", rust = "htmls-library2pr"

    var libraryName: String { self == .python ? "html-library1" : "html-library2pr" }
    var folder: String { "~/Documents/github1/" + libraryName }
    var root: URL { URL(fileURLWithPath: (folder as NSString).expandingTildeInPath, isDirectory: true) }
    var port: Int { self == .python ? 8123 : 8124 }
    var scriptName: String { self == .python ? "serve.py" : "serve.sh" }
    var serverCommand: String { self == .python ? "uv run \(scriptName)" : "./\(scriptName)" }
    // Keep the original library's existing selection.
    var openKey: String { self == .python ? "openApp" : "openApp." + rawValue }
}
