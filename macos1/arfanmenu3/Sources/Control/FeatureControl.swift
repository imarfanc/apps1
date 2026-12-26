import AppKit

extension AppModel {
    /// Called only after checking the version and argument count on the server.
    func featureControl(_ command: LauncherRequest.Command, _ args: [String]) throws -> Data {
        var result: [String: Any] = ["version": 1, "command": command.rawValue]
        switch command {
        case .palette, .enable, .disable:
            if command != .palette { try setPalette(args[0], enabled: command == .enable) }
            result["apps"] = settings.appPalette.apps.map { app -> [String: Any] in
                ["bundleID": app.bundleID, "name": app.name, "enabled": app.enabled, "actionCount": app.actions.count]
            }
        case .clipboard, .list:
            let history = clipboardHistory
            result["enabled"] = settings.clipboardOptions.enabled
            result["watching"] = history.isWatching
            result["count"] = history.items.count
            if command == .list {
                // Do not use the web payload: it includes text, paths and thumbnails.
                result["items"] = history.items.map { item -> [String: Any] in
                    ["id": item.id.uuidString, "kind": item.kind.rawValue, "pinned": item.pinned,
                     "trashed": item.trashedAt != nil, "copiedAt": (item.copiedAt.timeIntervalSince1970 * 1000).rounded()]
                }
            }
        case .get, .copy, .pinItem, .unpinItem, .trash, .restore:
            guard let id = UUID(uuidString: args[0]), let item = clipboardHistory.items.first(where: { $0.id == id }) else {
                throw ControlError("unknownItem", "Select an item UUID from clipboard list.")
            }
            result["id"] = id.uuidString
            switch command {
            case .get:
                guard item.kind != .image else { throw ControlError("unsupported", "Use clipboard copy for images.") }
                result["kind"] = item.kind.rawValue
                if item.kind == .file { result["files"] = item.files ?? [item.text] }
                else { result["text"] = item.text }
            case .copy:
                if clipboardHistory.write(id: id) != nil { throw ControlError("copyFailed", "Could not copy that item.") }
            case .pinItem, .unpinItem: clipboardHistory.setPinned(id: id, command == .pinItem)
            case .trash: clipboardHistory.trash(id: id)
            case .restore: clipboardHistory.restore(id: id)
            default: throw ControlError("invalidRequest", "Unknown clipboard action.")
            }
        case .screenshots:
            let options = settings.screenshotOptions
            result["screenRecordingGranted"] = ScreenshotCapture.hasPermission
            result["format"] = options.format.rawValue
            result["saveWhen"] = options.saveWhen.rawValue
            result["copyEachShot"] = options.copyEachShot
            result["timerSeconds"] = options.timerSeconds
            result["hasLastFile"] = screenshots.lastFile != nil
            result["busy"] = screenshots.busy
            result["pending"] = screenshots.pending != nil
        case .take:
            guard !screenshots.busy else { throw ControlError("busy", "Finish the current screenshot first.") }
            guard ScreenshotCapture.hasPermission else { throw ControlError("permission", "Grant ArfanMenu3 Screen Recording first.") }
            takeScreenshot()
        case .reveal:
            switch args[0] {
            case "last":
                guard let file = screenshots.lastFile, FileManager.default.fileExists(atPath: file.path) else {
                    throw ControlError("notFound", "No saved screenshot available this session.")
                }
                NSWorkspace.shared.activateFileViewerSelecting([file])
            case "folder":
                let folder = screenshots.folder()
                guard let info = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                      info.isDirectory == true, info.isPackage == false, NSWorkspace.shared.open(folder) else {
                    throw ControlError("notFound", "Cannot open the screenshot folder.")
                }
            default: throw ControlError("invalidRequest", "Select last or folder.")
            }
        default: throw ControlError("invalidRequest", "Unknown feature command.")
        }
        let data = try JSONSerialization.data(withJSONObject: result)
        guard data.count <= LauncherSocket.maximumResponse else { throw ControlError("limit", "Result exceeds 16 MiB.") }
        return data
    }

    private func setPalette(_ id: String, enabled: Bool) throws {
        guard id.count <= 512, settings.appPalette.isValid else { throw ControlError("invalidPalette", "Check bundle ID and App Palette settings.") }
        if let index = settings.appPalette.apps.firstIndex(where: { $0.bundleID.lowercased() == id.lowercased() }) {
            if settings.appPalette.apps[index].enabled != enabled { settings.appPalette.apps[index].enabled = enabled }
            return
        }
        guard enabled, let app = launcherIndex.apps.first(where: { $0.bundleID?.lowercased() == id.lowercased() }),
              let bundleID = app.bundleID else { throw ControlError("unknownApp", "Select a configured or indexed bundle ID.") }
        if let problem = addAppPaletteApps([(bundleID, app.name)]) { throw ControlError("palette", problem) }
    }
}
