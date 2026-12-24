import AppKit
import Foundation

/// The settings backup, and the smaller 1.5.0 changes that have no suite of
/// their own: the cached system reads, strict booleans on the bridge, and the
/// window-cycling notices.
@MainActor
enum SettingsBackupSelfTest {
    static func run() -> [String] {
        var failures: [String] = []
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { failures.append(message) } }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ArfanMenu3Backup-\(UUID().uuidString)")
        let sourceSuite = "ArfanMenu3BackupSource.\(UUID().uuidString)", targetSuite = "ArfanMenu3BackupTarget.\(UUID().uuidString)"
        guard let source = UserDefaults(suiteName: sourceSuite), let target = UserDefaults(suiteName: targetSuite) else {
            return ["backup defaults suites"]
        }
        defer {
            source.removePersistentDomain(forName: sourceSuite)
            target.removePersistentDomain(forName: targetSuite)
            try? FileManager.default.removeItem(at: root)
        }

        // --- Every key the app writes is either backed up or left out on purpose.
        let settings = AppSettings(defaults: source)
        for key in AppSettings.BoolKey.allCases { settings[key] = !settings[key] }
        settings.theme = .classic
        settings.keepAwakeColor = .purple
        settings.warmScreenStrength = 40
        settings.oledDimmerStrength = 20
        settings.superKeyTrigger = .fn
        settings.dockWindowSort = .name
        settings.dockIconMode = .always
        settings.appSwitcher.iconSize = 56
        settings.appSwitcherExclusions = [SwitcherSavedApp(bundleID: "com.apple.Notes", name: "Notes")]
        settings.appSwitcherHotkey = KeyShortcut(keyCode: 35, modifiers: [.maskCommand, .maskAlternate])
        settings.shortcutPanelHotkey = nil
        settings.appVolumes = [AppVolumeSetting(bundleID: "com.apple.Music", name: "Music", volume: 30, muted: false)]
        let usage = settings.makeUsageStatistics()
        usage.record(.gestures)
        usage.flush()
        let library = ShortcutLibrary(fileURL: root.appendingPathComponent("library.json"), defaults: source)
        // Recovery ownership belongs to this Mac/session, never to an export.
        source.set(true, forKey: NativeCommandTab.disabledDefaultsKey)
        let written = Set(source.persistentDomain(forName: sourceSuite)?.keys.map { $0 } ?? [])
        let covered = Set(SettingsBackup.keys).union(SettingsBackup.excludedKeys)
        expect(written.subtracting(covered).isEmpty,
               "every settings key is in the backup or deliberately left out: \(written.subtracting(covered).sorted())")
        expect(Set(SettingsBackup.keys).isDisjoint(with: SettingsBackup.excludedKeys), "no key is both backed up and left out")

        // --- Round trip: export, read, apply into an empty domain.
        do {
            let data = try SettingsBackup.export(from: source, shortcuts: library.exportData(), appVersion: "1.5.0",
                                                 date: Date(timeIntervalSince1970: 1_800_000_000))
            let document = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let stored = document?["settings"] as? [String: Any]
            expect(document?["format"] as? String == SettingsBackup.format && document?["version"] as? Int == SettingsBackup.version,
                   "the backup names its format and version")
            expect((stored?["appVolumes"] as? [String: Any])?["json"] is [Any], "JSON-encoded settings are written as readable JSON")
            expect((stored?[UsageStatistics.defaultsKey] as? [String: Any])?["json"] != nil, "usage statistics are in a whole backup")
            expect(stored?[NativeCommandTab.disabledDefaultsKey] == nil, "Command-Tab recovery marker is excluded from exports")
            target.set(true, forKey: NativeCommandTab.disabledDefaultsKey)
            target.set("stale", forKey: "theme")
            target.set(true, forKey: "gestureNotificationsEnabled")
            let contents = try SettingsBackup.read(data)
            SettingsBackup.apply(contents, to: target)
            expect(target.bool(forKey: NativeCommandTab.disabledDefaultsKey), "imports never overwrite this Mac's Command-Tab recovery marker")
            let restored = AppSettings(defaults: target)
            expect(restored.makeUsageStatistics().snapshot.counts["gestures"] == 1, "usage totals round-trip")
            expect(restored.theme == .classic && restored.keepAwakeColor == .purple && restored.warmScreenStrength == 40
                   && restored.superKeyTrigger == .fn && restored.dockWindowSort == .name && restored.dockIconMode == .always,
                   "choice settings round-trip")
            expect(AppSettings.BoolKey.allCases.allSatisfy { restored[$0] == settings[$0] }, "every switch round-trips")
            expect(restored.appSwitcher == settings.appSwitcher && restored.appSwitcherExclusions == settings.appSwitcherExclusions
                   && restored.appSwitcherHotkey == settings.appSwitcherHotkey && restored.appVolumes == settings.appVolumes,
                   "JSON-encoded settings round-trip")
            expect(restored.gestures == settings.gestures && restored.hotCorners == settings.hotCorners
                   && restored.presetSettings.launchGroups == settings.presetSettings.launchGroups,
                   "gestures, Hot Corners and Launch Groups round-trip")
            expect(contents.shortcuts != nil && contents.appVersion == "1.5.0", "the Shortcut Library and the version come back")
            let importedLibrary = ShortcutLibrary(fileURL: root.appendingPathComponent("imported.json"), defaults: target)
            do { try importedLibrary.importData(contents.shortcuts ?? Data()) } catch { failures.append("the backup's Shortcut Library imports: \(error)") }
            expect(importedLibrary.shortcuts.map(\.id) == library.shortcuts.map(\.id), "the same shortcuts come back")
        } catch { failures.append("settings backup round trip: \(error)") }

        // --- A key the backup leaves out goes back to its default.
        target.set(true, forKey: "middleClickEnabled")
        SettingsBackup.apply(.init(settings: [:], shortcuts: nil, appVersion: nil), to: target)
        expect(target.object(forKey: "middleClickEnabled") == nil, "importing replaces: a key the file lacks is cleared")

        // --- Files that are not backups, or are from the future.
        func reads(_ object: Any) -> Bool { (try? SettingsBackup.read(JSONSerialization.data(withJSONObject: object))) != nil }
        expect(!reads(["format": "something else", "version": 1, "settings": [:]]), "a different file is rejected")
        expect(!reads(["format": SettingsBackup.format, "version": SettingsBackup.version + 1, "settings": [:]]), "a newer backup is rejected")
        expect(!reads(["format": SettingsBackup.format, "version": 1, "settings": ["theme": ["json": "a", "extra": 1]]]), "a malformed value is rejected")
        if let contents = try? SettingsBackup.read(JSONSerialization.data(withJSONObject: [
            "format": SettingsBackup.format, "version": 1,
            "settings": ["unknownKey": 1, "warmScreenStrength": 50, "middleClickEnabled": false, "menuBarItems": ["data": Data("[]".utf8).base64EncodedString()]],
        ])) {
            expect(contents.settings["unknownKey"] == nil, "keys this version does not know are skipped")
            expect(contents.settings["warmScreenStrength"] as? Int == 50 && contents.settings["middleClickEnabled"] as? Bool == false,
                   "numbers stay numbers and booleans stay booleans")
            expect(contents.settings["menuBarItems"] as? Data == Data("[]".utf8), "base64 data comes back as data")
        } else { failures.append("a minimal backup reads") }

        // --- Bridge booleans are JSON true or false, nothing else.
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "middleClickEnabled", "value": true])) != nil, "a boolean setting takes true")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "middleClickEnabled", "value": 1])) == nil, "a boolean setting rejects 1")
        expect((try? BridgeRequest.decode(type: "settings.set", payload: ["key": "appSwitcherEnabled", "value": 0])) == nil, "App Switcher's switch rejects 0 too")

        // --- Cached system reads.
        let environment = SnapshotEnvironment()
        var clock = Date(timeIntervalSince1970: 0), reads = 0
        environment.now = { clock }
        let read = { () -> SystemControls.Snapshot in reads += 1; return SystemControls.Snapshot(brightness: 10, volume: reads) }
        _ = environment.systemControlsSnapshot(read: read)
        _ = environment.systemControlsSnapshot(read: read)
        expect(reads == 1, "volume and brightness are read once within their lifetime")
        clock += SnapshotEnvironment.systemControlsLifetime + 0.1
        expect(environment.systemControlsSnapshot(read: read).volume == 2, "an expired reading is read again")
        environment.invalidateSystemControls()
        expect(environment.systemControlsSnapshot(read: read).volume == 3, "a change from a page reads again at once")
        expect(["bottom", "left", "right"].contains(environment.dockPosition), "the Dock position is one of three")

        // --- Window cycling notices.
        let cycleSuite = "ArfanMenu3Cycle.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: cycleSuite) {
            defer { defaults.removePersistentDomain(forName: cycleSuite) }
            let cycleSettings = AppSettings(defaults: defaults)
            let cycleLibrary = ShortcutLibrary(fileURL: root.appendingPathComponent("cycle.json"), defaults: defaults)
            let model = AppModel(settings: cycleSettings, shortcutLibrary: cycleLibrary)
            let chord = ShortcutEngine.cycleShortcut(backwards: false)
            var shortcut = ScriptShortcut.new(at: Date(timeIntervalSince1970: 1_800_000_000))
            shortcut.name = "Grave runner"
            shortcut.hotkey = chord
            cycleLibrary.upsert(shortcut)
            cycleSettings.windowCycleEnabled = false
            expect(model.windowCycleNotice(for: chord) == nil && model.windowCycleOverride == nil, "no notice while window cycling is off")
            cycleSettings.windowCycleEnabled = true
            expect(model.windowCycleNotice(for: chord) != nil, "a ⌘` script hotkey is flagged while window cycling is on")
            expect(model.windowCycleNotice(for: KeyShortcut(keyCode: 40, modifiers: .maskCommand)) == nil, "another hotkey is not flagged")
            expect(model.windowCycleOverride?.contains("Grave runner") == true, "the Keyboard Page names the shortcut that took ⌘`")
            expect(StateSnapshot(model: model).shortcuts.items.first { $0.id == shortcut.id.uuidString }?.hotkeyNotice != nil,
                   "the snapshot carries the notice to the Shortcut Editor")
        } else { failures.append("window cycling defaults suite") }

        // --- One window, by name.
        expect(MainWindow.accepts(name: "main") && MainWindow.accepts(name: "presets") && !MainWindow.accepts(name: "other"),
               "window.open names are the window and its three Sections")
        return failures
    }
}
