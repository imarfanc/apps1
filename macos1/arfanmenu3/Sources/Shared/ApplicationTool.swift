import AppKit
import UniformTypeIdentifiers

/// Native app queries and operations shared by Presets and App Switcher.
@MainActor
enum ApplicationTool {
    /// Apps that are listed but never quit from here. Quitting Finder leaves the
    /// desktop without a file manager, and quitting ArfanMenu3 from inside ArfanMenu3
    /// takes the window down with it.
    static let guardedBundleIDs: Set<String> = Set(
        ["com.apple.finder", Bundle.main.bundleIdentifier ?? "io.github.imarfanc.arfanmenu3"].map { $0.lowercased() }
    )

    struct RunningApp {
        var pid: Int32
        var name: String
        var bundleID: String
        var guarded: Bool
    }

    // MARK: Apps

    /// Every app with a Dock presence, in alphabetical order.
    static func runningApps() -> [RunningApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .map { app in
                let bundleID = app.bundleIdentifier ?? ""
                return RunningApp(pid: app.processIdentifier,
                                  name: app.localizedName ?? bundleID,
                                  bundleID: bundleID,
                                  guarded: guardedBundleIDs.contains(bundleID.lowercased()))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func installedName(bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }

    static func isRunning(bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame
        }
    }

    /// Opens an app without stealing focus from the window the click came from.
    static func launch(bundleID: String, completion: @escaping (String?) -> Void) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return completion("\(bundleID) is not installed.")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            DispatchQueue.main.async { completion(error?.localizedDescription) }
        }
    }

    /// A polite quit — the same request the Dock sends, so unsaved work still
    /// gets its own dialog from the app itself. `force` ends it at once instead,
    /// as Force Quit does, and unsaved work is lost.
    static func quit(pid: Int32, force: Bool = false) -> String? {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return "That app is no longer running." }
        let bundleID = (app.bundleIdentifier ?? "").lowercased()
        guard !guardedBundleIDs.contains(bundleID) else { return "\(app.localizedName ?? "That app") is protected." }
        if force { return app.forceTerminate() ? nil : "\(app.localizedName ?? "That app") could not be force quit." }
        return app.terminate() ? nil : "\(app.localizedName ?? "That app") refused to quit."
    }

    /// A PNG data URL of an app's icon, for the page. Icons are the whole point
    /// of the launcher wall, and a web view cannot read them off disk itself.
    static func iconDataURL(bundleID: String, pointSize: CGFloat) -> String? {
        let workspace = NSWorkspace.shared
        let icon: NSImage?
        if let running = workspace.runningApplications.first(where: {
            $0.bundleIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame
        }), let image = running.icon {
            icon = image
        } else if let url = workspace.urlForApplication(withBundleIdentifier: bundleID) {
            icon = workspace.icon(forFile: url.path)
        } else {
            icon = nil
        }
        guard let icon else { return nil }
        let size = NSSize(width: pointSize, height: pointSize)
        let target = NSImage(size: size)
        target.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: NSRect(origin: .zero, size: size))
        target.unlockFocus()
        guard let tiff = target.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64," + png.base64EncodedString()
    }

    /// Offers the Applications folder so a Launch Group can gain an app.
    static func chooseApps(title: String) -> [SwitcherSavedApp] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.compactMap { url in
            guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return nil }
            return SwitcherSavedApp(bundleID: bundleID,
                             name: FileManager.default.displayName(atPath: url.path)
                                 .replacingOccurrences(of: ".app", with: ""))
        }
    }

}
