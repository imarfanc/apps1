import Foundation

enum AppTheme: String, CaseIterable {
    case liquid
    case classic
}

@MainActor
final class AppSettings: ObservableObject {
    /// Every boolean setting a page may set by name through `settings.set`.
    /// The raw value is at once the bridge key, the State Snapshot field, and
    /// the `UserDefaults` key, so adding a switch is one case here, one stored
    /// property below with its two subscript lines, and one field in
    /// `StateSnapshot.Settings`.
    enum BoolKey: String, CaseIterable {
        case openWindowAtStartup
        case appSwitcherEnabled
        case oledDimmerEnabled
        case warmScreenEnabled
        case warmScreenIncludesHDR
        case keepAwakeEnabled
        case middleClickEnabled
        case windowCycleEnabled
        /// DockClick and App Switcher step through windows in the ⌘` order too.
        case windowCycleOrderShared
        case superKeyEnabled
        case superKeyNotificationsEnabled
        case dockClickEnabled
        case finderAutoFitColumnsEnabled
        case dockMiddleClickNewWindowEnabled
        case gestureNotificationsEnabled
        case dockIconHidden
        case functionKeysCaptureTopRow
    }

    private enum Key {
        static let superKeyTrigger = "superKeyTrigger"
        static let windowCycleSort = "windowCycleSort"
        static let dockIconMode = "dockIconMode"
        static let shortcutPanelHotkey = "shortcutPanelHotkey"
        static let shortcutPanelDefaultsVersion = "shortcutPanelDefaultsVersion"
        static let launcherConfiguration = "launcherConfiguration"
        static let launcherPins = "launcherPins"
        static let launcherHidden = "launcherHidden"
        static let launcherCategories = "launcherCategories"
        static let launcherHotkey = "launcherHotkey"
        static let launcherDefaultsVersion = "launcherDefaultsVersion"
        static let functionKeys = "functionKeyBindings"
        static let screenshotHotkey = "screenshotHotkey"
        static let screenshotFolder = "screenshotFolder"
        static let screenshotOptions = "screenshotOptions"
        static let clipboardHotkey = "clipboardHotkey"
        static let clipboardHotkeyDefaulted = "clipboardHotkeyDefaulted"
        static let clipboardOptions = "clipboardOptions"
    }
    static let defaultShortcutPanelHotkey = KeyShortcut(keyCode: 18, modifiers: [.maskCommand, .maskControl, .maskAlternate, .maskShift])
    private static let shortcutPanelDefaultsVersion = 1
    /// ⌥Space, Alfred's default: ⌘Space stays Spotlight's until it is turned
    /// off in System Settings, and then it can be recorded here instead.
    static let defaultLauncherHotkey = KeyShortcut(keyCode: 49, modifiers: .maskAlternate)
    /// ⇧⌘V opens the Clipboard History, as in Paste. Many apps use it for
    /// Paste and Match Style; clearing or changing it on the Clipboard Page sticks.
    static let defaultClipboardHotkey = KeyShortcut(keyCode: 9, modifiers: [.maskCommand, .maskShift])
    private static let launcherDefaultsVersion = 1
    private let defaults: UserDefaults
    func makeUsageStatistics() -> UsageStatistics { UsageStatistics(defaults: defaults) }
    func makeLauncherUsage() -> LauncherUsageStore { LauncherUsageStore(defaults: defaults) }
    let gestureSettings: GestureSettings
    let hotCornerSettings: HotCornerSettings
    let presetSettings: PresetSettings

    @Published var menuBarItems: [CustomMenuBarItem] { didSet { persistData(menuBarItems, key: "menuBarItems") } }

    @Published var openWindowAtStartup: Bool { didSet { save(openWindowAtStartup, .openWindowAtStartup) } }
    @Published var appSwitcherEnabled: Bool { didSet { save(appSwitcherEnabled, .appSwitcherEnabled) } }
    @Published var appSwitcher: AppSwitcherConfiguration { didSet { persistData(appSwitcher, key: "appSwitcherConfiguration") } }
    @Published var appSwitcherPins: [SwitcherSavedApp] { didSet { persistData(appSwitcherPins, key: "appSwitcherPins") } }
    @Published var appSwitcherExclusions: [SwitcherSavedApp] { didSet { persistData(appSwitcherExclusions, key: "appSwitcherExclusions") } }
    @Published var appSwitcherHotkey: KeyShortcut? { didSet { persistData(appSwitcherHotkey, key: "appSwitcherHotkey") } }
    /// The apps App Palette is on for, their actions, and where and how it shows.
    @Published var appPalette: AppPaletteSettings { didSet { persistData(appPalette, key: AppPaletteSettings.defaultsKey) } }
    /// JSON or YAML, for Settings › Import & Export.
    @Published var backupFormat: SettingsBackup.Format { didSet { defaults.set(backupFormat.rawValue, forKey: SettingsBackup.Format.defaultsKey) } }
    @Published var launcher: LauncherConfiguration { didSet { persistData(launcher, key: Key.launcherConfiguration) } }
    /// Apps shown first in the App Launcher, in this order.
    @Published var launcherPins: [LauncherSavedApp] { didSet { persistData(launcherPins, key: Key.launcherPins) } }
    /// Apps the App Launcher never shows or finds.
    @Published var launcherHidden: [LauncherSavedApp] { didSet { persistData(launcherHidden, key: Key.launcherHidden) } }
    /// The groups pins can be assigned to. Seeded until the user changes them.
    @Published var launcherCategories: [LauncherCategory] { didSet { persistData(launcherCategories, key: Key.launcherCategories) } }
    @Published var launcherHotkey: KeyShortcut? { didSet { saveLauncherHotkey() } }
    /// Apps turned down or muted in the Popover's Sound & display tab, by bundle id.
    @Published var appVolumes: [AppVolumeSetting] { didSet { persistData(appVolumes, key: AppVolumeSetting.defaultsKey) } }
    /// One binding for each of F1 through F12.
    @Published var functionKeys: [FunctionKeyBinding] { didSet { persistData(functionKeys, key: Key.functionKeys) } }
    /// Opens the screenshot picker. None until one is recorded.
    @Published var screenshotHotkey: KeyShortcut? { didSet { persistData(screenshotHotkey, key: Key.screenshotHotkey) } }
    /// Where screenshots are saved; nil is the Desktop.
    @Published var screenshotFolder: String? {
        didSet {
            if let screenshotFolder { defaults.set(screenshotFolder, forKey: Key.screenshotFolder) }
            else { defaults.removeObject(forKey: Key.screenshotFolder) }
        }
    }
    /// The file name and format, and the card's size, side, time and ✕.
    @Published var screenshotOptions: ScreenshotOptions { didSet { persistData(screenshotOptions, key: Key.screenshotOptions) } }
    /// Opens the Clipboard History.
    @Published var clipboardHotkey: KeyShortcut? { didSet { persistData(clipboardHotkey, key: Key.clipboardHotkey) } }
    /// Watching, layout, what is kept, ignored apps and the cards' look.
    @Published var clipboardOptions: ClipboardOptions { didSet { persistData(clipboardOptions, key: Key.clipboardOptions) } }
    /// Run a function key's action from the matching brightness or sound key too.
    @Published var functionKeysCaptureTopRow: Bool { didSet { save(functionKeysCaptureTopRow, .functionKeysCaptureTopRow) } }

    private func persistData<T: Encodable>(_ value: T, key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    @Published var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    @Published var oledDimmerEnabled: Bool { didSet { save(oledDimmerEnabled, .oledDimmerEnabled) } }
    @Published var warmScreenStrength: Int { didSet { defaults.set(warmScreenStrength, forKey: "warmScreenStrength") } }
    @Published var oledDimmerStrength: Int { didSet { defaults.set(oledDimmerStrength, forKey: "oledDimmerStrength") } }
    @Published var warmScreenEnabled: Bool { didSet { save(warmScreenEnabled, .warmScreenEnabled) } }
    /// Off leaves a display running in HDR at its original colors; on warms it like the rest.
    @Published var warmScreenIncludesHDR: Bool { didSet { save(warmScreenIncludesHDR, .warmScreenIncludesHDR) } }
    /// Persisted, so Keep Awake left on at quit is on again at the next launch.
    @Published var keepAwakeEnabled: Bool { didSet { save(keepAwakeEnabled, .keepAwakeEnabled) } }
    @Published var keepAwakeColor: KeepAwakeColor { didSet { defaults.set(keepAwakeColor.rawValue, forKey: "keepAwakeColor") } }
    @Published var middleClickEnabled: Bool { didSet { save(middleClickEnabled, .middleClickEnabled) } }
    @Published var windowCycleEnabled: Bool { didSet { save(windowCycleEnabled, .windowCycleEnabled) } }
    @Published var windowCycleOrderShared: Bool { didSet { save(windowCycleOrderShared, .windowCycleOrderShared) } }
    @Published var superKeyEnabled: Bool { didSet { save(superKeyEnabled, .superKeyEnabled) } }
    /// The order ⌘` steps through: layout, stacks, columns or appOrder (recently used).
    @Published var windowCycleSort: WindowSort { didSet { defaults.set(windowCycleSort.rawValue, forKey: Key.windowCycleSort) } }
    @Published var superKeyTrigger: SuperKeyTrigger { didSet { defaults.set(superKeyTrigger.rawValue, forKey: Key.superKeyTrigger) } }
    @Published var superKeyNotificationsEnabled: Bool { didSet { save(superKeyNotificationsEnabled, .superKeyNotificationsEnabled) } }
    @Published var dockWindowSort: WindowSort { didSet { defaults.set(dockWindowSort.rawValue, forKey: "dockWindowSort") } }
    @Published var finderAutoFitColumnsEnabled: Bool { didSet { save(finderAutoFitColumnsEnabled, .finderAutoFitColumnsEnabled) } }
    @Published var dockClickEnabled: Bool { didSet { save(dockClickEnabled, .dockClickEnabled) } }
    @Published var dockMiddleClickNewWindowEnabled: Bool { didSet { save(dockMiddleClickNewWindowEnabled, .dockMiddleClickNewWindowEnabled) } }
    @Published var gestureNotificationsEnabled: Bool { didSet { save(gestureNotificationsEnabled, .gestureNotificationsEnabled) } }
    /// When ArfanMenu3 shows in the Dock and ⌘Tab. See `DockIconMode`.
    @Published var dockIconMode: DockIconMode { didSet { defaults.set(dockIconMode.rawValue, forKey: Key.dockIconMode) } }
    @Published var shortcutPanelHotkey: KeyShortcut? { didSet { savePanelHotkey() } }

    /// The switch the pages and the Menu Panel still show: on means `.never`,
    /// off means the default of following the windows.
    var dockIconHidden: Bool {
        get { dockIconMode == .never }
        set { dockIconMode = newValue ? .never : .whileWindowOpen }
    }
    var hotCorners: [HotCornerDefinition] {
        get { hotCornerSettings.definitions }
        set { hotCornerSettings.definitions = newValue }
    }
    var gestures: [GestureDefinition] {
        get { gestureSettings.definitions }
        set { gestureSettings.definitions = newValue }
    }

    /// App Switcher was called App Palette up to 1.6.0, and stored under these
    /// names. The new App Palette never uses them.
    nonisolated static let renamedKeys: [(old: String, current: String)] = [
        ("appPaletteEnabled", "appSwitcherEnabled"), ("appPaletteConfiguration", "appSwitcherConfiguration"),
        ("appPalettePins", "appSwitcherPins"), ("appPaletteExclusions", "appSwitcherExclusions"),
        ("appPaletteHotkey", "appSwitcherHotkey"),
    ]

    /// Moves each renamed key once. A current value wins over a stale old one.
    nonisolated static func migrateRenamedKeys(in defaults: UserDefaults) {
        for (old, current) in renamedKeys {
            guard let value = defaults.object(forKey: old) else { continue }
            if defaults.object(forKey: current) == nil { defaults.set(value, forKey: current) }
            defaults.removeObject(forKey: old)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.migrateRenamedKeys(in: defaults)
        func stored<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        let savedMenuBarItems = stored([CustomMenuBarItem].self, "menuBarItems") ?? []
        menuBarItems = CustomMenuBarItem.isValid(savedMenuBarItems) ? savedMenuBarItems : []
        openWindowAtStartup = defaults.object(forKey: BoolKey.openWindowAtStartup.rawValue) as? Bool ?? true
        appSwitcherEnabled = defaults.bool(forKey: "appSwitcherEnabled")
        let configuration = stored(AppSwitcherConfiguration.self, "appSwitcherConfiguration") ?? AppSwitcherConfiguration()
        appSwitcher = configuration.isValid ? configuration : AppSwitcherConfiguration()
        appSwitcherPins = stored([SwitcherSavedApp].self, "appSwitcherPins") ?? [SwitcherSavedApp(bundleID: "com.apple.finder", name: "Finder")]
        appSwitcherExclusions = stored([SwitcherSavedApp].self, "appSwitcherExclusions") ?? []
        appSwitcherHotkey = stored(KeyShortcut.self, "appSwitcherHotkey")
        let paletteSettings = stored(AppPaletteSettings.self, AppPaletteSettings.defaultsKey) ?? AppPaletteSettings()
        appPalette = paletteSettings.isValid ? paletteSettings : AppPaletteSettings()
        backupFormat = defaults.string(forKey: SettingsBackup.Format.defaultsKey).flatMap(SettingsBackup.Format.init(rawValue:)) ?? .json
        let launcherConfiguration = stored(LauncherConfiguration.self, Key.launcherConfiguration) ?? LauncherConfiguration()
        launcher = launcherConfiguration.isValid ? launcherConfiguration : LauncherConfiguration()
        launcherPins = stored([LauncherSavedApp].self, Key.launcherPins) ?? []
        launcherHidden = stored([LauncherSavedApp].self, Key.launcherHidden) ?? []
        let savedCategories = stored([LauncherCategory].self, Key.launcherCategories)
        launcherCategories = savedCategories.flatMap { LauncherCategory.isValid($0) ? $0 : nil } ?? LauncherCategory.seeded
        // A default hotkey once, as the Quick Panel's: clearing it afterwards sticks.
        let storedLauncherHotkey = stored(KeyShortcut.self, Key.launcherHotkey)
        if defaults.integer(forKey: Key.launcherDefaultsVersion) < Self.launcherDefaultsVersion {
            let defaultedLauncherHotkey = storedLauncherHotkey ?? Self.defaultLauncherHotkey
            launcherHotkey = defaultedLauncherHotkey
            defaults.set(try? JSONEncoder().encode(defaultedLauncherHotkey), forKey: Key.launcherHotkey)
            defaults.set(Self.launcherDefaultsVersion, forKey: Key.launcherDefaultsVersion)
        } else { launcherHotkey = storedLauncherHotkey }
        let savedVolumes = stored([AppVolumeSetting].self, AppVolumeSetting.defaultsKey) ?? []
        appVolumes = AppVolumeSetting.isValid(savedVolumes) ? savedVolumes : []
        functionKeys = FunctionKeyBinding.normalized(stored([FunctionKeyBinding].self, Key.functionKeys) ?? [])
        screenshotHotkey = stored(KeyShortcut.self, Key.screenshotHotkey)
        screenshotFolder = defaults.string(forKey: Key.screenshotFolder).flatMap { $0.isEmpty ? nil : $0 }
        let savedShotOptions = stored(ScreenshotOptions.self, Key.screenshotOptions) ?? ScreenshotOptions()
        screenshotOptions = savedShotOptions.isValid ? savedShotOptions : ScreenshotOptions()
        // A default hotkey once: clearing it afterwards sticks.
        if defaults.bool(forKey: Key.clipboardHotkeyDefaulted) {
            clipboardHotkey = stored(KeyShortcut.self, Key.clipboardHotkey)
        } else {
            let defaulted = stored(KeyShortcut.self, Key.clipboardHotkey) ?? Self.defaultClipboardHotkey
            clipboardHotkey = defaulted
            defaults.set(try? JSONEncoder().encode(defaulted), forKey: Key.clipboardHotkey)
            defaults.set(true, forKey: Key.clipboardHotkeyDefaulted)
        }
        let savedClipboard = stored(ClipboardOptions.self, Key.clipboardOptions) ?? ClipboardOptions()
        clipboardOptions = savedClipboard.isValid ? savedClipboard : ClipboardOptions()
        theme = defaults.string(forKey: "theme").flatMap(AppTheme.init(rawValue:)) ?? .liquid
        keepAwakeColor = defaults.string(forKey: "keepAwakeColor").flatMap(KeepAwakeColor.init(rawValue:)) ?? .amber
        gestureSettings = GestureSettings(defaults: defaults)
        hotCornerSettings = HotCornerSettings(defaults: defaults)
        presetSettings = PresetSettings(defaults: defaults)
        func bool(_ key: BoolKey, default fallback: Bool = false) -> Bool { defaults.object(forKey: key.rawValue) as? Bool ?? fallback }
        // Carry settings from the earlier Extra Dim implementation into the canonical keys.
        for (old, current) in [("dimScreenEnabled", "oledDimmerEnabled"), ("dimScreenStrength", "oledDimmerStrength")] {
            if defaults.object(forKey: current) == nil, let value = defaults.object(forKey: old) {
                defaults.set(value, forKey: current)
            }
        }
        oledDimmerEnabled = bool(.oledDimmerEnabled)
        warmScreenStrength = min(100, max(0, (defaults.object(forKey: "warmScreenStrength") as? Int ?? 100) / 10 * 10))
        oledDimmerStrength = min(90, max(0, (defaults.object(forKey: "oledDimmerStrength") as? Int ?? 30)))
        warmScreenEnabled = bool(.warmScreenEnabled)
        warmScreenIncludesHDR = bool(.warmScreenIncludesHDR)
        keepAwakeEnabled = bool(.keepAwakeEnabled)
        middleClickEnabled = bool(.middleClickEnabled)
        windowCycleEnabled = bool(.windowCycleEnabled, default: true)
        windowCycleOrderShared = bool(.windowCycleOrderShared, default: true)
        superKeyEnabled = bool(.superKeyEnabled)
        windowCycleSort = defaults.string(forKey: Key.windowCycleSort).flatMap(WindowSort.init(rawValue:)) ?? .layout
        superKeyTrigger = defaults.string(forKey: Key.superKeyTrigger).flatMap(SuperKeyTrigger.init(rawValue:)) ?? .capsLock
        superKeyNotificationsEnabled = bool(.superKeyNotificationsEnabled, default: true)
        dockWindowSort = defaults.string(forKey: "dockWindowSort").flatMap(WindowSort.init(rawValue:)) ?? .layout
        finderAutoFitColumnsEnabled = bool(.finderAutoFitColumnsEnabled)
        dockClickEnabled = bool(.dockClickEnabled)
        dockMiddleClickNewWindowEnabled = bool(.dockMiddleClickNewWindowEnabled, default: true)
        gestureNotificationsEnabled = bool(.gestureNotificationsEnabled, default: true)
        functionKeysCaptureTopRow = bool(.functionKeysCaptureTopRow)
        // `dockIconMode` supersedes the boolean `dockIconHidden`; carry an old
        // choice across once, then the mode key is the record.
        if let stored = defaults.string(forKey: Key.dockIconMode).flatMap(DockIconMode.init(rawValue:)) {
            dockIconMode = stored
        } else {
            dockIconMode = bool(.dockIconHidden) ? .never : .whileWindowOpen
            defaults.set(dockIconMode.rawValue, forKey: Key.dockIconMode)
        }
        let storedPanelHotkey = defaults.data(forKey: Key.shortcutPanelHotkey).flatMap { try? JSONDecoder().decode(KeyShortcut.self, from: $0) }
        if defaults.integer(forKey: Key.shortcutPanelDefaultsVersion) < Self.shortcutPanelDefaultsVersion {
            let defaultedPanelHotkey = storedPanelHotkey ?? Self.defaultShortcutPanelHotkey
            shortcutPanelHotkey = defaultedPanelHotkey
            defaults.set(try? JSONEncoder().encode(defaultedPanelHotkey), forKey: Key.shortcutPanelHotkey)
            defaults.set(Self.shortcutPanelDefaultsVersion, forKey: Key.shortcutPanelDefaultsVersion)
        } else { shortcutPanelHotkey = storedPanelHotkey }
    }

    /// One boolean setting by its bridge key. Key paths would be shorter, but
    /// a key path to a main-actor property is a Swift 6 error.
    subscript(key: BoolKey) -> Bool {
        get {
            switch key {
            case .openWindowAtStartup: openWindowAtStartup
            case .appSwitcherEnabled: appSwitcherEnabled
            case .oledDimmerEnabled: oledDimmerEnabled
            case .warmScreenEnabled: warmScreenEnabled
            case .warmScreenIncludesHDR: warmScreenIncludesHDR
            case .keepAwakeEnabled: keepAwakeEnabled
            case .middleClickEnabled: middleClickEnabled
            case .windowCycleEnabled: windowCycleEnabled
            case .windowCycleOrderShared: windowCycleOrderShared
            case .superKeyEnabled: superKeyEnabled
            case .superKeyNotificationsEnabled: superKeyNotificationsEnabled
            case .dockClickEnabled: dockClickEnabled
            case .finderAutoFitColumnsEnabled: finderAutoFitColumnsEnabled
            case .dockMiddleClickNewWindowEnabled: dockMiddleClickNewWindowEnabled
            case .gestureNotificationsEnabled: gestureNotificationsEnabled
            case .dockIconHidden: dockIconHidden
            case .functionKeysCaptureTopRow: functionKeysCaptureTopRow
            }
        }
        set {
            switch key {
            case .openWindowAtStartup: openWindowAtStartup = newValue
            case .appSwitcherEnabled: appSwitcherEnabled = newValue
            case .oledDimmerEnabled: oledDimmerEnabled = newValue
            case .warmScreenEnabled: warmScreenEnabled = newValue
            case .warmScreenIncludesHDR: warmScreenIncludesHDR = newValue
            case .keepAwakeEnabled: keepAwakeEnabled = newValue
            case .middleClickEnabled: middleClickEnabled = newValue
            case .windowCycleEnabled: windowCycleEnabled = newValue
            case .windowCycleOrderShared: windowCycleOrderShared = newValue
            case .superKeyEnabled: superKeyEnabled = newValue
            case .superKeyNotificationsEnabled: superKeyNotificationsEnabled = newValue
            case .dockClickEnabled: dockClickEnabled = newValue
            case .finderAutoFitColumnsEnabled: finderAutoFitColumnsEnabled = newValue
            case .dockMiddleClickNewWindowEnabled: dockMiddleClickNewWindowEnabled = newValue
            case .gestureNotificationsEnabled: gestureNotificationsEnabled = newValue
            case .dockIconHidden: dockIconHidden = newValue
            case .functionKeysCaptureTopRow: functionKeysCaptureTopRow = newValue
            }
        }
    }

    func restoreGestures() { gestureSettings.restoreDefaults() }
    func configureHotCornerDefaults() {
        hotCornerSettings.configureDefaults()
    }
    private func save(_ value: Bool, _ key: BoolKey) { defaults.set(value, forKey: key.rawValue) }
    private func saveLauncherHotkey() {
        if let launcherHotkey, let data = try? JSONEncoder().encode(launcherHotkey) { defaults.set(data, forKey: Key.launcherHotkey) }
        else { defaults.removeObject(forKey: Key.launcherHotkey) }
    }
    private func savePanelHotkey() {
        if let shortcutPanelHotkey, let data = try? JSONEncoder().encode(shortcutPanelHotkey) { defaults.set(data, forKey: Key.shortcutPanelHotkey) }
        else { defaults.removeObject(forKey: Key.shortcutPanelHotkey) }
    }
}
