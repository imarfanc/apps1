import AppKit
import Foundation

/// The one JSON document every page renders from. Pages hold no derived state:
/// a fresh snapshot arrives after every change and replaces what they drew.
struct StateSnapshot: Codable, Equatable {
    struct App: Codable, Equatable {
        var name: String
        var version: String
        var build: String
        /// `AppReleaseChannel` in Info.plist, such as "Beta"; nil for a release.
        var channel: String?
        /// The `debug` defaults key, which reveals the Debug Page.
        var debug: Bool
    }

    struct Permissions: Codable, Equatable {
        var accessibilityGranted: Bool
        var screenRecordingGranted: Bool
        /// Allowed since launch; a relaunch lets ArfanMenu3 use them. `PermissionKind` raw values.
        var waitingForRelaunch: [String]
        /// macOS 27.3 or later, where Accessibility became System & App Protection Override.
        var splitAccessibility: Bool
    }

    struct Diagnostics: Codable, Equatable {
        var touch: String?
        var secureInput: String?
        var centerSwitcher: String?
        var superKeyReadiness: String
        var superKeyMessage: String?
        var warmScreen: String?
        var finderColumns: String?
        /// Which saved script hotkeys take ⌘` or ⇧⌘` from window cycling.
        var windowCycleOverride: String?
    }

    struct Settings: Codable, Equatable {
        var keepAwakeEnabled: Bool
        var keepAwakeColor: String
        var appSwitcherEnabled: Bool
        var oledDimmerEnabled: Bool
        var oledDimmerStrength: Int
        var warmScreenStrength: Int
        var warmScreenEnabled: Bool
        var warmScreenIncludesHDR: Bool
        var middleClickEnabled: Bool
        var windowCycleEnabled: Bool
        var windowCycleSort: String
        var windowCycleOrderShared: Bool
        var superKeyEnabled: Bool
        var superKeyTrigger: String
        var superKeyNotificationsEnabled: Bool
        var dockWindowSort: String
        var finderAutoFitColumnsEnabled: Bool
        var dockClickEnabled: Bool
        var dockMiddleClickNewWindowEnabled: Bool
        var gestureNotificationsEnabled: Bool
        var openWindowAtStartup: Bool
        var launchAtLogin: Bool
        var dockIconHidden: Bool
        var theme: String
        var dockIconMode: String
        var functionKeysCaptureTopRow: Bool
        var backupFormat: String
    }

    /// App Palette's settings as saved, with the presets a page can add.
    struct AppPalette: Codable, Equatable {
        struct Preset: Codable, Equatable {
            var name: String
            /// The first of its bundle ids that is installed, else the first.
            var bundleID: String
            var installed: Bool
            var added: Bool
        }
        var settings: AppPaletteSettings
        var presets: [Preset]
        /// The actions an app without a preset starts with.
        var defaultActions: [AppPaletteAction]
        var running: Bool
        var windows: Int
        var diagnostic: String?
    }

    /// The parts of an Import & Export file, in the order a page lists them.
    struct Backup: Codable, Equatable {
        struct Part: Codable, Equatable { var id: String; var title: String; var detail: String }
        var parts: [Part]
        var formats: [String]
    }

    struct Gesture: Codable, Equatable {
        var builtInAction: String?
        var id: String
        var fingerCount: Int
        var direction: String
        /// The row's name: "Swipe up", "Pinch", "Swipe left from the right edge".
        var title: String
        var symbol: String
        var shortcut: KeyShortcut?
        var shortcutDisplayName: String?
        var enabled: Bool
        var scriptShortcutID: String?
        var openTarget: OpenTarget?
        /// The same chord on another enabled gesture, or on a script shortcut.
        var conflict: String?
        /// macOS's own gesture on the same motion, which runs as well.
        var systemConflict: String?
        /// macOS's own keyboard shortcut on the chord it sends, which macOS takes.
        var systemShortcut: String?
    }

    struct HotCorner: Codable, Equatable {
        var enabled: Bool
        var builtInAction: String?
        var id: String
        var position: String
        var title: String
        var symbol: String
        var keyboardShortcut: KeyShortcut?
        var keyboardDisplayName: String?
        var scriptShortcutID: String?
        var openTarget: OpenTarget?
    }

    /// Every built-in action, which is what the pages' one action picker offers.
    struct BuiltInChoice: Codable, Equatable {
        var id: String
        var title: String
    }

    struct FunctionKeys: Codable, Equatable {
        struct Key: Codable, Equatable {
            var number: Int
            var id: String
            var title: String
            var builtInAction: String?
            var keyboardShortcut: KeyShortcut?
            var keyboardDisplayName: String?
            var scriptShortcutID: String?
            var openTarget: OpenTarget?
            var enabled: Bool
            /// A saved hotkey holds the bare key, so this action does not run.
            var conflict: String?
            /// macOS's own shortcut on the bare key.
            var systemConflict: String?
            /// Hotkeys with modifiers on this key, which still work.
            var chords: String?
        }
        /// "Use F1, F2, etc. keys as standard function keys".
        var standard: Bool
        var keys: [Key]
    }

    struct RunResult: Codable, Equatable {
        var stdout: String
        var stderr: String
        var exitCode: Int32
        var wasCancelled: Bool
        var succeeded: Bool
        var endedAt: Date
    }

    struct Shortcut: Codable, Equatable {
        var id: String
        var name: String
        var language: String
        var category: String
        var color: String
        var colorHex: String
        var symbolName: String
        var validSymbol: String
        var source: String
        var hotkey: KeyShortcut?
        var hotkeyDisplayName: String?
        /// Set when this hotkey replaces window cycling's chord.
        var hotkeyNotice: String?
        var isPinned: Bool
        var origin: String
        var order: Int
        // Carried so the page can hand a whole shortcut back to `shortcuts.upsert`.
        var createdAt: Date
        var updatedAt: Date
        var isRunning: Bool
        var lastResult: RunResult?
    }

    struct Language: Codable, Equatable {
        var id: String
        var title: String
        var sample: String
    }

    struct Shortcuts: Codable, Equatable {
        var items: [Shortcut]
        var categories: [String]
        var presetCategories: [String]
        var symbolGroups: [ScriptShortcut.SymbolGroup]
        var colors: [String]
        var colorHexes: [String: String]
        var languages: [Language]
        var loadError: String?
        var panelHotkey: KeyShortcut?
        var panelHotkeyDisplayName: String?
    }

    /// The Popover's Sound & display tab: apps that hold audio now, and the ones saved
    /// at a volume of their own, running or not.
    struct Volume: Codable, Equatable {
        struct App: Codable, Equatable {
            var bundleID: String
            var name: String
            var playing: Bool
            var adjusted: Bool
        }
        struct Adjusted: Codable, Equatable {
            var bundleID: String
            var name: String
            var volume: Int
            var muted: Bool
            var running: Bool
            var playing: Bool
        }
        var supported: Bool
        var diagnostic: String?
        var needsPermission: Bool
        var apps: [App]
        var adjusted: [Adjusted]
    }

    /// The App Launcher's settings. The app list itself is not here: it is large,
    /// and only the App Launcher wants it, so it comes from `launcher.apps`.
    struct Launcher: Codable, Equatable {
        struct SavedApp: Codable, Equatable {
            var id: String
            var name: String
            var bundleID: String?
            /// False once the index has looked and not found it.
            var installed: Bool
            /// One of `categories`, or nil while unassigned.
            var categoryID: String?
        }
        var configuration: LauncherConfiguration
        var hotkey: KeyShortcut?
        var hotkeyDisplayName: String?
        var categories: [LauncherCategory]
        var pins: [SavedApp]
        var hidden: [SavedApp]
    }

    /// The Screenshots Page: the hotkey, where shots go, and the permission.
    struct Clipboard: Codable, Equatable {
        struct App: Codable, Equatable {
            var bundleID: String
            var name: String
        }
        var hotkey: KeyShortcut?
        var hotkeyDisplayName: String?
        var options: ClipboardOptions
        var watching: Bool
        var count: Int
        var pinnedCount: Int
        /// Apps something was copied from, for Settings' "ignore" menu, and
        /// the ignored ones with names where known.
        var apps: [App]
        var ignored: [App]
    }

    struct Screenshots: Codable, Equatable {
        var hotkey: KeyShortcut?
        var hotkeyDisplayName: String?
        /// The folder as people read it, such as `~/Desktop`.
        var folder: String
        var folderIsDefault: Bool
        var permissionGranted: Bool
        /// Why the last screenshot failed.
        var notice: String?
        var lastFile: String?
        /// The file name and format, and the card's size, side, time and ✕.
        var options: ScreenshotOptions
        /// The name pattern a fresh install starts with, for the Page's Reset.
        var defaultFileName: String
    }

    struct KeepAwake: Codable, Equatable {
        var isRunning: Bool
        var elapsedSeconds: TimeInterval
        var diagnostic: String?
    }

    var statistics: UsageStatistics.Snapshot
    var keepAwake: KeepAwake
    var menuBarItems: [CustomMenuBarItem]
    var appSwitcher: AppSwitcherSnapshot
    var appPalette: AppPalette
    var backup: Backup
    var launcher: Launcher
    var screenshots: Screenshots
    var clipboard: Clipboard
    var systemControls: SystemControls.Snapshot
    var volume: Volume
    var app: App
    var permissions: Permissions
    var diagnostics: Diagnostics
    var settings: Settings
    var gestures: [Gesture]
    var dockPosition: String
    var hotCorners: [HotCorner]
    var builtInActions: [BuiltInChoice]
    var functionKeys: FunctionKeys
    var launchGroups: [LaunchGroup]
    var shortcuts: Shortcuts

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension StateSnapshot {
    @MainActor
    init(model: AppModel) {
        statistics = model.statistics.snapshot
        keepAwake = KeepAwake(isRunning: model.keepAwakeEngine.isRunning,
                              elapsedSeconds: model.keepAwakeEngine.elapsedSeconds,
                              diagnostic: model.keepAwakeEngine.diagnostic)
        menuBarItems = model.settings.menuBarItems
        appSwitcher = AppSwitcherSnapshot(configuration: model.settings.appSwitcher, pins: model.settings.appSwitcherPins,
                                          exclusions: model.settings.appSwitcherExclusions, items: model.appSwitcherEngine.items,
                                          displays: SnapshotEnvironment.shared.displayList, hotkey: model.settings.appSwitcherHotkey,
                                          hotkeyDisplayName: model.settings.appSwitcherHotkey?.displayName, doubleClickInterval: NSEvent.doubleClickInterval,
                                          background: model.appSwitcherBackground.snapshot)
        let presets = AppPalettePresets.bundled
        appPalette = AppPalette(
            settings: model.settings.appPalette,
            presets: presets.presets.map { preset in
                let installed = preset.bundleIDs.first { SnapshotEnvironment.shared.installedName(bundleID: $0) != nil }
                return AppPalette.Preset(name: preset.name, bundleID: installed ?? preset.bundleIDs.first ?? "", installed: installed != nil,
                                         added: preset.bundleIDs.contains { model.settings.appPalette.app(bundleID: $0) != nil })
            },
            defaultActions: presets.fallback.actions,
            running: model.appPaletteEngine.isRunning,
            windows: model.appPaletteEngine.windowCount,
            diagnostic: model.appPaletteEngine.diagnostic)
        backup = Backup(parts: SettingsBackup.Part.allCases.map { Backup.Part(id: $0.rawValue, title: $0.title, detail: $0.detail) },
                        formats: SettingsBackup.Format.allCases.map(\.rawValue))
        let index = model.launcherIndex
        func saved(_ app: LauncherSavedApp) -> Launcher.SavedApp {
            let found = index.app(id: app.id)
            return Launcher.SavedApp(id: app.id, name: found?.name ?? app.name, bundleID: found?.bundleID ?? (app.id.hasPrefix("/") ? nil : app.id),
                                     installed: found != nil || !index.hasScanned,
                                     categoryID: LauncherCategory.resolve(app.categoryID, in: model.settings.launcherCategories))
        }
        launcher = Launcher(configuration: model.settings.launcher, hotkey: model.settings.launcherHotkey,
                            hotkeyDisplayName: model.settings.launcherHotkey?.displayName,
                            categories: model.settings.launcherCategories,
                            pins: model.settings.launcherPins.map(saved), hidden: model.settings.launcherHidden.map(saved))
        screenshots = Screenshots(hotkey: model.settings.screenshotHotkey, hotkeyDisplayName: model.settings.screenshotHotkey?.displayName,
                                  folder: ScreenshotFiles.displayPath(ScreenshotFiles.folder(model.settings.screenshotFolder)),
                                  folderIsDefault: model.settings.screenshotFolder == nil,
                                  permissionGranted: ScreenshotCapture.hasPermission, notice: model.screenshotNotice,
                                  lastFile: model.screenshots.lastFile?.lastPathComponent,
                                  options: model.settings.screenshotOptions, defaultFileName: ScreenshotOptions.defaultFileName)
        let history = model.clipboardHistory.items.filter { $0.trashedAt == nil }
        var seen: [String: String] = [:]
        for item in history { if let id = item.bundleID, seen[id] == nil { seen[id] = item.app ?? id } }
        let ignored = model.settings.clipboardOptions.ignoredApps
        clipboard = Clipboard(hotkey: model.settings.clipboardHotkey, hotkeyDisplayName: model.settings.clipboardHotkey?.displayName,
                              options: model.settings.clipboardOptions, watching: model.clipboardHistory.isWatching,
                              count: history.count, pinnedCount: history.filter(\.pinned).count,
                              apps: seen.filter { !ignored.contains($0.key) }.map { Clipboard.App(bundleID: $0.key, name: $0.value) }
                                  .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
                              ignored: ignored.map { id in
                                  Clipboard.App(bundleID: id, name: seen[id] ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                                      .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id)
                              })
        systemControls = SnapshotEnvironment.shared.systemControlsSnapshot()
        let audioApps = model.appVolumeEngine.apps
        let saved = Set(model.settings.appVolumes.map { $0.bundleID.lowercased() })
        volume = Volume(
            supported: AppVolumeEngine.isSupported,
            diagnostic: model.appVolumeEngine.diagnostic,
            needsPermission: model.appVolumeEngine.needsPermission,
            apps: audioApps.map { Volume.App(bundleID: $0.bundleID, name: $0.name, playing: $0.playing, adjusted: saved.contains($0.bundleID.lowercased())) },
            adjusted: model.settings.appVolumes.map { setting in
                let live = audioApps.first { $0.bundleID.lowercased() == setting.bundleID.lowercased() }
                return Volume.Adjusted(bundleID: setting.bundleID, name: setting.name, volume: setting.volume, muted: setting.muted,
                                running: live != nil, playing: live?.playing ?? false)
            }
        )
        let settings = model.settings
        let library = model.shortcutLibrary
        let runner = model.scriptRunner

        app = App(
            name: "ArfanMenu3",
            // Info.plist is the one place the version is written. Only the
            // self-test binary, which has no bundle, ever sees the fallback.
            version: Self.infoString("CFBundleShortVersionString") ?? "unbundled",
            build: Self.infoString("CFBundleVersion") ?? "unbundled",
            channel: Self.infoString("AppReleaseChannel"),
            debug: DebugMode.enabled
        )
        permissions = Permissions(accessibilityGranted: model.permissions.accessibilityGranted,
                                  screenRecordingGranted: model.permissions.screenRecordingGranted,
                                  waitingForRelaunch: model.permissions.waitingForRelaunch.map(\.rawValue).sorted(),
                                  splitAccessibility: PermissionCenter.splitAccessibility)
        diagnostics = Diagnostics(
            touch: model.touchDiagnostic,
            secureInput: model.permissions.secureInputDiagnostic,
            centerSwitcher: model.centerSwitcherDiagnostic,
            superKeyReadiness: Self.readinessName(model.superKeyReadiness),
            superKeyMessage: Self.readinessMessage(model.superKeyReadiness, trigger: settings.superKeyTrigger),
            warmScreen: model.warmScreenDiagnostic,
            finderColumns: model.finderColumnsDiagnostic,
            windowCycleOverride: model.windowCycleOverride
        )
        self.settings = Settings(
            keepAwakeEnabled: settings.keepAwakeEnabled,
            keepAwakeColor: settings.keepAwakeColor.rawValue,
            appSwitcherEnabled: settings.appSwitcherEnabled,
            oledDimmerEnabled: settings.oledDimmerEnabled,
            oledDimmerStrength: settings.oledDimmerStrength,
            warmScreenStrength: settings.warmScreenStrength,
            warmScreenEnabled: settings.warmScreenEnabled,
            warmScreenIncludesHDR: settings.warmScreenIncludesHDR,
            middleClickEnabled: settings.middleClickEnabled,
            windowCycleEnabled: settings.windowCycleEnabled,
            windowCycleSort: settings.windowCycleSort.rawValue,
            windowCycleOrderShared: settings.windowCycleOrderShared,
            superKeyEnabled: settings.superKeyEnabled,
            superKeyTrigger: settings.superKeyTrigger.rawValue,
            superKeyNotificationsEnabled: settings.superKeyNotificationsEnabled,
            dockWindowSort: settings.dockWindowSort.rawValue,
            finderAutoFitColumnsEnabled: settings.finderAutoFitColumnsEnabled,
            dockClickEnabled: settings.dockClickEnabled,
            dockMiddleClickNewWindowEnabled: settings.dockMiddleClickNewWindowEnabled,
            gestureNotificationsEnabled: settings.gestureNotificationsEnabled,
            openWindowAtStartup: settings.openWindowAtStartup,
            launchAtLogin: model.launchAtLogin,
            dockIconHidden: settings.dockIconHidden,
            theme: settings.theme.rawValue,
            dockIconMode: settings.dockIconMode.rawValue,
            functionKeysCaptureTopRow: settings.functionKeysCaptureTopRow,
            backupFormat: settings.backupFormat.rawValue
        )

        let reserved = Set(library.shortcuts.compactMap(\.hotkey))
        let definitions = settings.gestures
        let systemGestures = SnapshotEnvironment.shared.systemTrackpadGestures
        let systemShortcuts = SnapshotEnvironment.shared.systemKeyboardShortcuts
        gestures = definitions.map { definition in
            Gesture(
                builtInAction: definition.builtInAction?.rawValue,
                id: definition.id,
                fingerCount: definition.fingerCount,
                direction: definition.direction.rawValue,
                title: definition.rowTitle,
                symbol: definition.direction.symbol,
                shortcut: definition.shortcut,
                shortcutDisplayName: definition.shortcut?.displayName,
                enabled: definition.enabled,
                scriptShortcutID: definition.scriptShortcutID?.uuidString,
                openTarget: definition.openTarget,
                conflict: Self.gestureConflict(definition, in: definitions, reserved: reserved),
                systemConflict: Self.systemGestureConflict(definition, system: systemGestures),
                systemShortcut: Self.systemShortcutNote(definition, system: systemShortcuts)
            )
        }

        dockPosition = SnapshotEnvironment.shared.dockPosition
        hotCorners = settings.hotCorners.map { definition in
            HotCorner(
                enabled: definition.enabled,
                builtInAction: definition.builtInAction?.rawValue,
                id: definition.id,
                position: definition.position.rawValue,
                title: definition.position.title,
                symbol: definition.position.symbol,
                keyboardShortcut: definition.keyboardShortcut,
                keyboardDisplayName: definition.keyboardShortcut?.displayName,
                scriptShortcutID: definition.scriptShortcutID?.uuidString,
                openTarget: definition.openTarget
            )
        }

        builtInActions = BuiltInAction.allCases.map { BuiltInChoice(id: $0.rawValue, title: $0.title) }
        let systemKeys = SnapshotEnvironment.shared.systemFunctionKeys
        functionKeys = FunctionKeys(standard: systemKeys.standard, keys: settings.functionKeys.map { binding in
            FunctionKeys.Key(
                number: binding.number,
                id: binding.id,
                title: binding.title,
                builtInAction: binding.builtInAction?.rawValue,
                keyboardShortcut: binding.keyboardShortcut,
                keyboardDisplayName: binding.keyboardShortcut?.displayName,
                scriptShortcutID: binding.scriptShortcutID?.uuidString,
                openTarget: binding.openTarget,
                enabled: binding.enabled,
                conflict: binding.activeAction == nil ? nil : model.functionKeyConflict(binding),
                systemConflict: Self.systemFunctionKeyConflict(binding, system: systemKeys),
                chords: binding.activeAction == nil ? nil : model.functionKeyChords(binding)
            )
        })

        launchGroups = settings.presetSettings.launchGroups

        shortcuts = Shortcuts(
            items: library.ordered.map { shortcut in
                Shortcut(
                    id: shortcut.id.uuidString,
                    name: shortcut.name,
                    language: shortcut.language.rawValue,
                    category: shortcut.category,
                    color: shortcut.color.rawValue,
                    colorHex: shortcut.color.hex,
                    symbolName: shortcut.symbolName,
                    validSymbol: shortcut.validSymbol,
                    source: shortcut.source,
                    hotkey: shortcut.hotkey,
                    hotkeyDisplayName: shortcut.hotkey?.displayName,
                    hotkeyNotice: model.windowCycleNotice(for: shortcut.hotkey),
                    isPinned: shortcut.isPinned,
                    origin: shortcut.origin.rawValue,
                    order: shortcut.order,
                    createdAt: shortcut.createdAt,
                    updatedAt: shortcut.updatedAt,
                    isRunning: runner.runningIDs.contains(shortcut.id),
                    lastResult: runner.results[shortcut.id].map(RunResult.init)
                )
            },
            categories: library.categories,
            presetCategories: ScriptShortcut.categories,
            symbolGroups: ScriptShortcut.symbolGroups,
            colors: ScriptColor.allCases.map(\.rawValue),
            colorHexes: Dictionary(uniqueKeysWithValues: ScriptColor.allCases.map { ($0.rawValue, $0.hex) }),
            languages: ScriptLanguage.allCases.map { Language(id: $0.rawValue, title: $0.title, sample: $0.sample) },
            loadError: library.loadError,
            panelHotkey: settings.shortcutPanelHotkey,
            panelHotkeyDisplayName: settings.shortcutPanelHotkey?.displayName
        )
    }

    private static func infoString(_ key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Two enabled gestures sending one chord. Three- and four-finger swipes
    /// compare within a finger count, as Menu1's Trackpad Page did, because
    /// the defaults pair 3- and 4-finger left and right on purpose; an edge
    /// swipe or a five-finger gesture compares with every gesture.
    static func gestureConflict(_ definition: GestureDefinition,
                                in definitions: [GestureDefinition],
                                reserved: Set<KeyShortcut>) -> String? {
        guard let shortcut = definition.sentShortcut else { return nil }
        let others = definitions.filter {
            $0.id != definition.id && $0.enabled && $0.sentShortcut == shortcut
                && ($0.fingerCount == definition.fingerCount || !Self.pairedSwipes.contains($0.fingerCount)
                    || !Self.pairedSwipes.contains(definition.fingerCount))
        }
        if !others.isEmpty {
            return "\(shortcut.displayName) is also sent by " + ListFormatter.localizedString(byJoining: others.map(\.title)) + "."
        }
        return reserved.contains(shortcut) ? "This hotkey is assigned to a script shortcut." : nil
    }

    private static let pairedSwipes: Set<Int> = [3, 4]

    static func systemGestureConflict(_ definition: GestureDefinition, system: SystemTrackpadGestures) -> String? {
        guard let name = system.name(for: definition) else { return nil }
        return "macOS uses this for \(name), so both run. Turn it off in Trackpad Settings › More Gestures."
    }

    static func systemShortcutNote(_ definition: GestureDefinition, system: SystemKeyboardShortcuts) -> String? {
        guard let shortcut = definition.sentShortcut, let system = system.shortcuts[shortcut] else { return nil }
        let what = system.name.map { "macOS's \($0)" } ?? "a macOS keyboard shortcut"
        return "\(shortcut.displayName) runs \(what), so macOS takes it and the front app never gets it."
    }

    static func systemFunctionKeyConflict(_ binding: FunctionKeyBinding, system: SystemFunctionKeys) -> String? {
        guard binding.activeAction != nil, let name = system.shortcuts[binding.number] else { return nil }
        return "macOS uses \(binding.title) for \(name), and may run it as well. Turn it off in Keyboard Settings › Keyboard Shortcuts."
    }

    private static func readinessName(_ readiness: SuperKeyReadiness) -> String {
        switch readiness {
        case .off: "off"
        case .preparing: "preparing"
        case .ready: "ready"
        case .failed: "failed"
        }
    }

    private static func readinessMessage(_ readiness: SuperKeyReadiness, trigger: SuperKeyTrigger) -> String? {
        switch readiness {
        case .off: "SuperKey is off"
        case .preparing: "Preparing \(trigger.title)…"
        case .ready: "\(trigger.title) is ready"
        case .failed(let message): message
        }
    }
}

extension StateSnapshot.RunResult {
    init(_ result: ScriptRunResult) {
        stdout = result.stdout
        stderr = result.stderr
        exitCode = result.exitCode
        wasCancelled = result.wasCancelled
        succeeded = result.succeeded
        endedAt = result.endedAt
    }
}
