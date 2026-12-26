// The StateSnapshot (Sources/Bridge/StateSnapshot.swift) a fresh install would send, with a few sample
// shortcuts, menu bar items and apps added. Defaults are copied from the Swift types named beside them.
const COMMAND = 1048576, OPTION = 524288, CONTROL = 262144, SHIFT = 131072;
const iso = (daysAgo) => new Date(Date.now() - daysAgo * 86400000).toISOString();
const uuid = (n) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

// Resources/AppPalettePresets/*.yaml, as AppPalettePresets reads them.
const chord = (keyCode, modifiers, displayName) => ({ keyCode, modifiers, displayName });
const action = (id, title, symbol, shortcut, extra = {}) => ({ id, kind: "shortcut", title, symbol, shortcut, ...extra });
// AppMenuListing: what the menu item picker lists for each running app. Chrome has one of each state.
const menuItem = (path, symbol = "filemenu.and.selection", shortcut, state = "ready") =>
  ({ path: path.split(" > "), name: path.split(" > ").pop(), symbol, state, ...(shortcut ? { shortcut } : {}) });
export const paletteMenus = {
  "com.apple.finder": [menuItem("Finder > Settings…", "gearshape", "⌘,"), menuItem("File > New Smart Folder", "folder"), menuItem("File > Eject", undefined, "⌘E", "duplicate"),
    menuItem("File > Eject", undefined, "⌃⌘E", "duplicate"), menuItem("View > as Icons", undefined, "⌘1"), menuItem("View > Sort By > Name", undefined, "⌃⌥⌘1"),
    menuItem("View > Show Path Bar", "eye", "⌥⌘P"), menuItem("Go > Recent Folders", "clock", null, "empty")],
  "com.google.Chrome": [menuItem("Google Chrome > About Google Chrome", "info.circle"), menuItem("Google Chrome > Settings…", "gearshape", "⌘,"),
    menuItem("File > New Tab", "square.on.square", "⌘T"), menuItem("File > Open Recent", "clock", null, "empty"), menuItem("File > Share > Copy Link", "doc.on.doc"),
    menuItem("Edit > Undo", "arrow.uturn.backward", "⌘Z", "off"), menuItem("Edit > Find > Find…", "magnifyingglass", "⌘F"),
    menuItem("View > Always Show Bookmarks Bar", "bookmark", "⇧⌘B"), menuItem("View > Appearance > Zen Mode", "arrow.up.left.and.arrow.down.right"),
    menuItem("View > Developer > View Source", "eye", "⌥⌘U"), menuItem("View > Developer > Developer Tools", undefined, "⌥⌘I"),
    menuItem("Tab > Group Tab", "square.on.square"), menuItem("Tab > Pin Tab", "square.on.square"), menuItem("Window > Untitled", undefined, null, "duplicate"),
    menuItem("Window > Untitled", undefined, null, "duplicate"), menuItem("Help > <b>Report an Issue…</b>", "questionmark.circle", "⌥⇧⌘I")],
};
export const paletteActions = {
  default: [action("hide", "Hide", "eye.slash", chord(4, COMMAND, "⌘H")), action("quit", "Quit", "power", chord(12, COMMAND, "⌘Q")),
    action("new", "New", "plus.square", chord(45, COMMAND, "⌘N")), action("new-shift", "New (Shift)", "plus.square.on.square", chord(45, COMMAND | SHIFT, "⇧⌘N"))],
  finder: [action("new-window", "New Window", "macwindow.badge.plus", chord(45, COMMAND, "⌘N")),
    action("new-folder", "New Folder", "folder.badge.plus", chord(45, COMMAND | SHIFT, "⇧⌘N")),
    action("new-tab", "New Tab", "plus.square.on.square", chord(17, COMMAND, "⌘T")),
    action("go-to-folder", "Go to Folder", "arrow.right.circle", chord(5, COMMAND | SHIFT, "⇧⌘G")),
    action("hide", "Hide", "eye.slash", chord(4, COMMAND, "⌘H")), action("close-window", "Close Window", "xmark.square", chord(13, COMMAND, "⌘W"))],
  chrome: [action("new-tab", "New Tab", "plus.square", chord(17, COMMAND, "⌘T")), action("new-window", "New Window", "macwindow.badge.plus", chord(45, COMMAND, "⌘N")),
    action("new-incognito-window", "New Incognito Window", "eyeglasses", chord(45, COMMAND | SHIFT, "⇧⌘N")),
    action("reopen-closed-tab", "Reopen Closed Tab", "arrow.uturn.backward.square", chord(17, COMMAND | SHIFT, "⇧⌘T")),
    action("hide", "Hide", "eye.slash", chord(4, COMMAND, "⌘H")), action("quit", "Quit", "power", chord(12, COMMAND, "⌘Q"))],
};

// GestureDefaults.all
const EDGES = { left: "right", right: "left", down: "top", up: "bottom" };
export const gestureDefaults = () => [
  [3, "up", 18, CONTROL | OPTION | SHIFT | COMMAND, "⌃⌥⇧⌘1", false], [3, "down", 14, CONTROL | OPTION | SHIFT | COMMAND, "⌃⌥⇧⌘E", false],
  [3, "left", 48, CONTROL | SHIFT, "⌃⇧⇥", true], [3, "right", 48, CONTROL, "⌃⇥", true],
  [4, "up", 17, COMMAND, "⌘T", true], [4, "down", 13, COMMAND, "⌘W", true],
  [4, "left", 48, CONTROL | SHIFT, "⌃⇧⇥", true], [4, "right", 48, CONTROL, "⌃⇥", true],
  [5, "pinch", null, null, null, false], [5, "spread", null, null, null, false],
  [2, "left", null, null, null, false], [2, "right", null, null, null, false],
  [2, "down", null, null, null, false], [2, "up", null, null, null, false],
].map(([fingerCount, direction, keyCode, modifiers, shortcutDisplayName, enabled]) => {
  // SystemTrackpadGestures on a Mac with every More Gestures option as it ships.
  const system = fingerCount === 5 ? { pinch: "Apps", spread: "Show Desktop" }[direction]
    : fingerCount === 2 ? { left: "Notification Center", right: "Swipe between pages" }[direction] : null;
  const title = fingerCount === 5 ? direction[0].toUpperCase() + direction.slice(1)
    : fingerCount === 2 ? `Swipe ${direction} from the ${EDGES[direction]} edge` : "Swipe " + direction;
  return {
    id: `${fingerCount}-${direction}`, fingerCount, direction, enabled, title,
    symbol: { pinch: "arrow.down.right.and.arrow.up.left", spread: "arrow.up.left.and.arrow.down.right" }[direction] ?? "arrow." + direction,
    shortcut: keyCode === null ? null : { keyCode, modifiers }, shortcutDisplayName,
    builtInAction: null, scriptShortcutID: null, openTarget: null, conflict: null,
    systemConflict: system ? `macOS uses this for ${system}, so both run. Turn it off in Trackpad Settings › More Gestures.` : null,
    // SystemKeyboardShortcuts: none of these chords is one of macOS's own.
    systemShortcut: null,
  };
});

// HotCornerPosition and HotCornerDefaults.all
const corners = [["topLeft", "Top left", "arrow.up.left"], ["topRight", "Top right", "arrow.up.right"], ["bottomLeft", "Bottom left", "arrow.down.left"], ["bottomRight", "Bottom right", "arrow.down.right"]];

// ScriptShortcut.symbolGroups
const symbolGroups = [
  ["Scripting", "terminal applescript curlybraces chevron.left.forwardslash.chevron.right bolt wand.and.stars hammer gearshape gearshape.2 slider.horizontal.3 play repeat timer"],
  ["Files", "folder folder.badge.plus doc doc.text doc.on.doc tray tray.and.arrow.down archivebox trash externaldrive internaldrive clipboard magnifyingglass"],
  ["Apps & windows", "app app.badge macwindow macwindow.badge.plus macwindow.on.rectangle rectangle.3.group square.grid.2x2 dock.rectangle sidebar.left desktopcomputer display power"],
  ["Web & network", "globe link network antenna.radiowaves.left.and.right wifi icloud arrow.down.circle arrow.up.circle square.and.arrow.up envelope paperplane"],
  ["System", "keyboard computermouse cursorarrow.motionlines speaker.wave.2 moon sun.max battery.100 lock lock.open bell eye eye.slash"],
  ["Day to day", "calendar clock checkmark.circle star heart flag tag bookmark note.text person music.note photo video cart creditcard sparkles"],
].map(([title, symbols]) => ({ title, symbols: symbols.split(" ") }));
export const colorHexes = { blue: "#0A84FF", purple: "#BF5AF2", pink: "#FF375F", red: "#FF453A", orange: "#FF9F0A", yellow: "#FFD60A", green: "#30D158", teal: "#40C8E0", gray: "#98989D" };

const shortcut = (n, name, language, category, color, symbolName, source, extra = {}) => ({
  id: uuid(n), name, language, category, color, colorHex: colorHexes[color], symbolName, validSymbol: symbolName, source,
  hotkey: null, hotkeyDisplayName: null, hotkeyNotice: null, isPinned: false, origin: "user", order: n, createdAt: iso(20 - n), updatedAt: iso(3), isRunning: false, lastResult: null, ...extra,
});

export const apps = [
  ["com.apple.finder", "Finder"], ["com.apple.Safari", "Safari"], ["com.google.Chrome", "Google Chrome"], ["com.apple.mail", "Mail"],
  ["com.apple.Notes", "Notes"], ["com.apple.Terminal", "Terminal"], ["com.apple.Music", "Music"], ["com.apple.systempreferences", "System Settings"],
];

// LauncherIndex.scan on a Mac with the usual apps: [bundleID, name, folder]. Other is Utilities.
export const launcherApps = [
  ["com.apple.finder", "Finder", "/System/Library/CoreServices"], ["com.apple.Safari", "Safari", "/Applications"],
  ["com.google.Chrome", "Google Chrome", "/Applications"], ["com.microsoft.VSCode", "Visual Studio Code", "/Applications"],
  ["com.apple.mail", "Mail", "/System/Applications"], ["com.apple.Notes", "Notes", "/System/Applications"],
  ["com.apple.Passwords", "Passwords", "/System/Applications"], ["com.apple.mobilephone", "Phone", "/System/Applications"],
  ["com.apple.PhotoBooth", "Photo Booth", "/System/Applications"], ["com.apple.Photos", "Photos", "/System/Applications"],
  ["com.apple.podcasts", "Podcasts", "/System/Applications"], ["com.apple.reminders", "Reminders", "/System/Applications"],
  ["com.apple.Siri", "Siri", "/System/Applications"], ["com.apple.stocks", "Stocks", "/System/Applications"],
  ["com.apple.systempreferences", "System Settings", "/System/Applications"], ["com.apple.TV", "TV", "/System/Applications"],
  ["com.apple.VoiceMemos", "Voice Memos", "/System/Applications"], ["com.apple.weather", "Weather", "/System/Applications"],
  ["net.whatsapp.WhatsApp", "WhatsApp", "/Applications"], ["com.apple.Music", "Music", "/System/Applications"],
  ["com.apple.Terminal", "Terminal", "/System/Applications/Utilities"], ["com.apple.ActivityMonitor", "Activity Monitor", "/System/Applications/Utilities"],
  ["com.apple.airport.airportutility", "AirPort Utility", "/System/Applications/Utilities"], ["com.apple.audio.AudioMIDISetup", "Audio MIDI Setup", "/System/Applications/Utilities"],
  ["com.apple.BluetoothFileExchange", "Bluetooth File Exchange", "/System/Applications/Utilities"], ["com.apple.ColorSyncUtility", "ColorSync Utility", "/System/Applications/Utilities"],
  ["com.apple.Console", "Console", "/System/Applications/Utilities"],
].map(([bundleID, name, folder]) => ({
  id: bundleID, name, bundleID, path: `${folder}/${name}.app`, group: folder.endsWith("/Utilities") ? "other" : "applications", aliases: [],
  running: ["com.apple.finder", "com.apple.Safari", "com.google.Chrome", "com.apple.Terminal"].includes(bundleID),
})).sort((a, b) => a.name.localeCompare(b.name));

export function superKeyStatus({ settings, permissions }) {
  if (!settings.superKeyEnabled) return { superKeyReadiness: "off", superKeyMessage: "SuperKey is off" };
  if (!permissions.accessibilityGranted) return { superKeyReadiness: "failed", superKeyMessage: "Accessibility permission is required." };
  const key = settings.superKeyTrigger === "fn" ? "Fn" : "Caps Lock";
  return { superKeyReadiness: "ready", superKeyMessage: key + " is ready" };
}

export function snapshot() {
  return {
    app: { name: "ArfanMenu3", version: "preview", build: "preview", channel: "Beta", debug: true },
    permissions: { accessibilityGranted: true, screenRecordingGranted: false, waitingForRelaunch: [], splitAccessibility: false },
    diagnostics: { secureInput: null, centerSwitcher: null, touch: null, superKeyReadiness: "off", superKeyMessage: "SuperKey is off", warmScreen: null, finderColumns: null, windowCycleOverride: null },
    // AppSettings defaults
    settings: {
      keepAwakeEnabled: false, keepAwakeColor: "amber", appSwitcherEnabled: false, oledDimmerEnabled: false, oledDimmerStrength: 30, warmScreenStrength: 100,
      warmScreenEnabled: false, middleClickEnabled: true, windowCycleEnabled: true, superKeyEnabled: false, superKeyTrigger: "capsLock", superKeyNotificationsEnabled: true,
      dockWindowSort: "layout", windowCycleSort: "layout", windowCycleOrderShared: true, finderAutoFitColumnsEnabled: false, dockClickEnabled: false, dockMiddleClickNewWindowEnabled: true, gestureNotificationsEnabled: true,
      openWindowAtStartup: true, launchAtLogin: false, dockIconHidden: false, theme: "liquid", dockIconMode: "whileWindowOpen", functionKeysCaptureTopRow: false,
      backupFormat: "json",
    },
    statistics: { counts: { middleClicks: 412, superKeyUses: 0, gestures: 1287, shortcuts: 64, quickPanelOpens: 23, hotCorners: 9, windowCycles: 301, appLauncherOpens: 186, appLauncherLaunches: 171, appSwitcherOpens: 38, appSwitcherLaunches: 524, appPaletteActions: 57, functionKeys: 47, menuBarActions: 15, dockClicks: 92, launchGroups: 6 }, keepAwakeSeconds: 18 * 3600 + 1260, since: Date.now() / 1000 - 41 * 86400 },
    keepAwake: { isRunning: false, elapsedSeconds: 0, diagnostic: null },
    systemControls: { brightness: 70, volume: 40 },
    // StateSnapshot.Volume: apps holding audio now, and the ones saved at a volume of their own.
    volume: {
      supported: true, diagnostic: null, needsPermission: false,
      apps: [
        { bundleID: "com.apple.Music", name: "Music", playing: true, adjusted: true },
        { bundleID: "com.google.Chrome", name: "Google Chrome", playing: true, adjusted: false },
        { bundleID: "com.apple.Safari", name: "Safari", playing: false, adjusted: false },
        { bundleID: "com.apple.Notes", name: "Notes", playing: false, adjusted: false },
      ],
      adjusted: [
        { bundleID: "com.apple.Music", name: "Music", volume: 40, muted: false, running: true, playing: true },
        { bundleID: "us.zoom.xos", name: "zoom.us", volume: 100, muted: true, running: false, playing: false },
      ],
    },
    menuBarItems: [{
      id: uuid(101), title: "Dev", enabled: true, symbolName: "hammer", displayMode: "symbol", customText: null,
      entries: [
        { id: uuid(102), title: "GitHub", kind: "website", builtInAction: null, shortcutID: null, destination: "https://github.com" },
        { id: uuid(103), title: "", kind: "separator", builtInAction: null, shortcutID: null },
        { id: uuid(104), title: "Quick Panel", kind: "action", builtInAction: "quickPanel", shortcutID: null },
        { id: uuid(105), title: "Say hello", kind: "action", builtInAction: null, shortcutID: uuid(1) },
      ],
    }],
    // AppSwitcherConfiguration defaults
    appSwitcher: {
      configuration: { singleClickAction: "activateOrCycle", doubleClickAction: "none", middleClickAction: "quit", rightClickAction: "menu", mode: "persistent", displayID: "main",
        edge: "right", alignment: "start", iconSize: 40, spacing: 8, padding: 8, margin: 8, alignmentMargin: 8, autoShowDelay: 0, autoHideDelay: 0, windowSort: "layout", cycleFullScreen: true, windowNames: "full", appearance: "system",
        material: "hud", backgroundMode: "material", sort: "name", reverseSort: false, showRunningIndicator: true, showActiveIndicator: true, showPinnedSeparator: true,
        showAppCount: false, hoverRAM: false, hoverCPU: false, hoverDisk: false, hoverNetwork: false,
        centerEnabled: true, centerModifier: "option", centerIconSize: 96, centerShowWindows: true, centerWindowStyle: "previews", centerWindowScope: "selected", centerWindowSize: 176, centerCycleAllWindows: true, centerStopAtEnd: true,
        centerKeyActions: [{ keyCode: 13, action: "quit" }, { keyCode: 4, action: "hide" }],
        clickExceptions: [{ bundleID: "com.openai.sky.dive", name: "Skydive" }] },
      pins: apps.slice(0, 3).map(([bundleID, name]) => ({ bundleID, name })), exclusions: [],
      items: apps.map(([bundleID, name], index) => ({ bundleID, name, pid: 400 + index, pinned: index < 3, active: index === 1, hidden: false, installed: true, guarded: bundleID === "com.apple.finder", lastActivated: Date.now() / 1000 - index * 60, launchedAt: Date.now() / 1000 - 3600 })),
      displays: [{ id: "main", name: "Built-in Retina Display" }], hotkey: null, hotkeyDisplayName: null, doubleClickInterval: 0.5,
      background: { available: false, source: "", loading: false },
    },
    // StateSnapshot.AppPalette: on for Finder with the defaults, and for Chrome along the top as text.
    appPalette: {
      settings: {
        placement: { side: "left", anchor: "start", offset: 0, gap: 6 }, display: "icons", showWindowCount: true, hideWhileDragging: false, activeWindowOnly: true,
        apps: [
          { bundleID: "com.apple.finder", name: "Finder", enabled: true,
            actions: [...paletteActions.finder.slice(0, 2), { id: "group", kind: "divider" }, ...paletteActions.finder.slice(2, 4),
              { id: "gap", kind: "spacer" }, ...paletteActions.finder.slice(4),
              { id: "path-bar", kind: "menuItem", title: "Path Bar", symbol: "eye", menuPath: ["View", "Show Path Bar"] }] },
          { bundleID: "com.google.Chrome", name: "Google Chrome", enabled: true, placement: { side: "top", anchor: "start", offset: 0, gap: 6 }, display: "text",
            // A middle-click shortcut added in Settings, which no preset has.
            actions: paletteActions.chrome.map((entry, index) => index ? entry : { ...entry, middleClick: chord(17, COMMAND | SHIFT, "⇧⌘T") }) },
        ],
      },
      presets: [
        { name: "ChatGPT", bundleID: "com.openai.chat", installed: true, added: false },
        { name: "Google Chrome", bundleID: "com.google.Chrome", installed: true, added: true },
        { name: "Claude", bundleID: "com.anthropic.claudefordesktop", installed: true, added: false },
        { name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92", installed: false, added: false },
        { name: "Finder", bundleID: "com.apple.finder", installed: true, added: true },
      ],
      defaultActions: paletteActions.default, running: true, windows: 3, diagnostic: null,
    },
    // SettingsBackup.Part and Format
    backup: {
      parts: [
        ["appPalette", "App Palette", "The apps it is on for, their actions, and where it sits."],
        ["appSwitcher", "App Switcher", "Pins, exclusions, placement, appearance and hotkey."],
        ["appLauncher", "App Launcher", "Pins, categories, hidden apps, layout and hotkey."],
        ["shortcuts", "Shortcuts", "Custom Shortcuts, the Quick Panel hotkey and Launch Groups."],
        ["input", "Mouse, keyboard and trackpad", "MiddleClick, SuperKey, window cycling, DockClick, gestures, Hot Corners and function keys."],
        ["general", "Everything else", "Appearance, Menu Bar Items, Dock icon, screen tints, app volumes, screenshots, Clipboard History settings and startup."],
        ["statistics", "Usage statistics", "The totals on the Statistics page and the time kept awake. Importing replaces them."],
      ].map(([id, title, detail]) => ({ id, title, detail })),
      formats: ["json", "yaml"],
    },
    // StateSnapshot.Launcher with LauncherConfiguration defaults and a few pins.
    launcher: {
      configuration: { layout: "grid", material: "glass", appearance: "system", iconSize: 56 },
      hotkey: { keyCode: 49, modifiers: OPTION }, hotkeyDisplayName: "⌥Space",
      // LauncherCategory.seeded; every pin starts unassigned.
      categories: [{ id: "first", name: "first" }, { id: "second", name: "second" }, { id: "third", name: "third" }],
      pins: [["com.apple.Safari", "Safari"], ["com.microsoft.VSCode", "Visual Studio Code"], ["com.apple.Terminal", "Terminal"]]
        .map(([id, name]) => ({ id, name, bundleID: id, installed: true, categoryID: null })),
      hidden: [],
    },
    // StateSnapshot.Screenshots before a hotkey is recorded.
    // StateSnapshot.Clipboard, with ClipboardOptions' defaults and ⇧⌘V.
    clipboard: {
      hotkey: { keyCode: 9, modifiers: 1179648 }, hotkeyDisplayName: "⇧⌘V", watching: true, count: 8, pinnedCount: 1,
      options: { enabled: true, layout: "bottom", pasteOnReturn: true, pinnedInMain: false, boardResetMinutes: 3, tintBoards: true, keepCount: 200, keepDays: 0,
        ignoredApps: ["com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.apple.Passwords"],
        look: { size: "m", header: "app", radius: 14, lines: 6, showIcon: true, iconStyle: "inset", showTime: true, showDetails: true, showNumbers: true } },
      apps: [{ bundleID: "com.google.Chrome", name: "Google Chrome" }, { bundleID: "com.apple.mail", name: "Mail" }, { bundleID: "com.apple.Notes", name: "Notes" }, { bundleID: "com.apple.Terminal", name: "Terminal" }],
      ignored: [{ bundleID: "com.apple.keychainaccess", name: "Keychain Access" }, { bundleID: "com.1password.1password", name: "1Password" },
        { bundleID: "com.agilebits.onepassword7", name: "1Password 7" }, { bundleID: "com.bitwarden.desktop", name: "Bitwarden" }, { bundleID: "com.apple.Passwords", name: "Passwords" }],
    },
    screenshots: {
      hotkey: null, hotkeyDisplayName: null, folder: "~/Desktop", folderIsDefault: true, permissionGranted: true, notice: null, lastFile: null,
      // ScreenshotOptions' defaults.
      options: { saveWhen: "later", saveAfterCopy: false, copyEachShot: true, closeAction: "keep", cardSize: "medium", cardSide: "right", cardSeconds: 6, format: "png", fileName: "ArfanMenu3-Screenshot-{date} at {time}", playSound: true, playCopySound: true, playSaveSound: true, playDiscardSound: true, recentAreas: 3, timerSeconds: 5 },
      defaultFileName: "ArfanMenu3-Screenshot-{date} at {time}",
    },
    gestures: gestureDefaults(),
    dockPosition: "bottom",
    hotCorners: corners.map(([position, title, symbol]) => ({ enabled: false, builtInAction: null, id: position, position, title, symbol, keyboardShortcut: null, keyboardDisplayName: null, scriptShortcutID: null, openTarget: null })),
    // BuiltInAction.allCases
    builtInActions: [{ id: "quickPanel", title: "Quick Panel" }, { id: "appSwitcher", title: "Show/Hide App Switcher" }, { id: "launcher", title: "App Launcher" }, { id: "screenshot", title: "Take Screenshot" }, { id: "clipboard", title: "Clipboard History" }],
    // StateSnapshot.FunctionKeys on a Mac as it ships: the top row does brightness and sound, and F11 is Show Desktop.
    functionKeys: { standard: false, keys: Array.from({ length: 12 }, (_, index) => ({ number: index + 1, id: `f${index + 1}`, title: `F${index + 1}`, builtInAction: null, keyboardShortcut: null,
      keyboardDisplayName: null, scriptShortcutID: null, openTarget: null, enabled: false, conflict: null, systemConflict: null, chords: null })) },
    // LaunchGroupDefaults candidates, as if their apps were installed
    launchGroups: [
      { id: "daily", name: "Daily", apps: [["com.apple.Safari", "Safari"], ["com.apple.mail", "Mail"], ["com.apple.iCal", "Calendar"], ["com.apple.Notes", "Notes"]].map(([bundleID, name]) => ({ bundleID, name })) },
      { id: "media", name: "Media", apps: [["com.apple.Music", "Music"], ["com.apple.Photos", "Photos"], ["com.apple.TV", "TV"]].map(([bundleID, name]) => ({ bundleID, name })) },
    ],
    shortcuts: {
      items: [
        shortcut(1, "Say hello", "appleScript", "General", "blue", "sparkles", 'display notification "Hello from ArfanMenu3" with title "ArfanMenu3"', { isPinned: true, hotkey: { keyCode: 4, modifiers: CONTROL | OPTION }, hotkeyDisplayName: "⌃⌥H", hotkeyNotice: null }),
        shortcut(2, "Empty Downloads", "zsh", "Files", "orange", "trash", "#!/bin/zsh\nsetopt null_glob\nmv ~/Downloads/* ~/.Trash/ && echo \"Downloads emptied\"", { isPinned: true,
          lastResult: { stdout: "Downloads emptied\n", stderr: "", exitCode: 0, wasCancelled: false, succeeded: true, endedAt: iso(1) } }),
        shortcut(3, "Disk usage", "python", "Utilities", "teal", "internaldrive", "import shutil\ntotal, used, free = shutil.disk_usage('/')\nprint(f'{free / 1e9:.0f} GB free')"),
        shortcut(4, "Open GitHub", "zsh", "Web", "purple", "globe", "open https://github.com"),
      ],
      categories: ["General", "Apps", "Files", "Web", "System", "Utilities"], presetCategories: ["General", "Apps", "Files", "Web", "System", "Utilities"],
      symbolGroups, colors: Object.keys(colorHexes), colorHexes,
      // ScriptLanguage
      languages: [
        { id: "appleScript", title: "AppleScript", sample: 'tell application "Finder"\n    display dialog "Hello from ArfanMenu3"\nend tell' },
        { id: "zsh", title: "Zsh", sample: '#!/bin/zsh\necho "Hello from ArfanMenu3"' },
        { id: "python", title: "Python (uv)", sample: 'print("Hello from ArfanMenu3 via uv")' },
      ],
      loadError: null, panelHotkey: { keyCode: 49, modifiers: OPTION }, panelHotkeyDisplayName: "⌥Space",
    },
  };
}
