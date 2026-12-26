import Foundation

/// Everything a page may ask the native side to do. Decoding is exhaustive:
/// an unknown `type`, or a payload that does not match its type, is rejected
/// before it reaches the App Model.
enum BridgeRequest: Equatable {
    case systemControlsSet(kind: String, value: Int)
    case volumeSet(bundleID: String, volume: Int, muted: Bool)
    case volumeRemove(bundleID: String)
    case volumeOpenPrivacy
    case appSwitcherToggle
    case appSwitcherDismiss
    case appSwitcherHover(SwitcherHover?)
    case appSwitcherDropTargets([SwitcherHover])
    case appSwitcherSettingsMenu
    case appSwitcherBackgroundFile
    case appSwitcherBackgroundURL(URL)
    case appSwitcherBackgroundRemove
    case appSwitcherChoose(excluding: Bool)
    /// An app given by id and name, or nil to pick apps from a file panel.
    case appSwitcherAddClickException(SwitcherSavedApp?)
    case appSwitcherList(bundleID: String, action: SwitcherListAction)
    case appSwitcherMovePin(bundleID: String, index: Int)
    case appSwitcherSortPins
    case appSwitcherWindows(bundleID: String, pid: Int32, token: String?)
    case appSwitcherAction(bundleID: String, pid: Int32?, action: SwitcherAction, hidePrevious: Bool)
    case appPaletteAddApps
    case appPaletteAddPreset(bundleID: String)
    case appPaletteResetActions(bundleID: String)
    case appPaletteMenuItems(bundleID: String)
    case actionsChooseFile
    case stateGet
    case settingsSet(key: String, value: SettingValue)
    /// A nil format uses the one saved on the Import & Export Page.
    case settingsExport(parts: Set<SettingsBackup.Part>, format: SettingsBackup.Format?)
    case settingsImport
    case gesturesSet([GestureDefinition])
    case gesturesRestore
    case hotCornersSet([HotCornerDefinition])
    case functionKeysSet([FunctionKeyBinding])
    case superKeyReset
    case permissionsRequest
    case permissionsScreenRecording
    case permissionsWatch(Bool)
    case permissionsRelaunch(window: Bool)
    case permissionsShow
    case permissionsClose
    case permissionsOpenAccessibility
    case permissionsOpenTrackpad
    case permissionsOpenKeyboard
    case permissionsOpenPrivacy(PrivacyPane)
    case hotkeyRecord
    case hotkeyConflict(hotkey: KeyShortcut, excludingShortcutID: UUID?, includePanel: Bool)
    case shortcutsUpsert(ScriptShortcut)
    case shortcutsDelete(UUID)
    case shortcutsDuplicate(UUID)
    case shortcutsRun(UUID)
    case shortcutsStop(UUID)
    case shortcutsTogglePin(UUID)
    case shortcutsImport
    case shortcutsExport
    case presetsLaunch(bundleID: String)
    case presetsLaunchGroup(id: String)
    case presetsGroupsSet([LaunchGroup])
    case presetsChooseApps(groupID: String)
    case presetsApps
    case presetsQuit(pid: Int32)
    case presetsWindows(filter: String)
    case presetsAppIcon(bundleID: String, pointSize: Double)
    case presetsBrowsers
    case presetsSetBrowser(bundleID: String)
    case windowOpen(name: String, route: String?)
    case quickPanelOpen
    case contextMenuShow([ContextMenuItem])
    case symbolImage(name: String, pointSize: Double)
    case testPadWatch(name: String, on: Bool)
    case popoverHeight(Double)
    case popoverClose
    case quickPanelClose
    case launcherOpen
    case launcherClose
    case launcherApps
    case launcherLaunch(id: String)
    case launcherReveal(id: String)
    case launcherEdit(id: String, action: LauncherEditAction)
    case launcherMovePin(id: String, index: Int)
    case launcherCategories([LauncherCategory])
    case launcherPinCategory(id: String, categoryID: String?)
    case launcherChoosePins
    case launcherSortPins
    case launcherLayout(LauncherLayout)
    case screenshotsTake
    case screenshotsChooseFolder
    case screenshotsResetFolder
    case screenshotsReveal
    case screenshotsOpenPrivacy
    case screenshotsPlaySound(ScreenshotSound.Kind)
    case clipboardOpen
    case clipboardClose
    case clipboardItems
    case clipboardPaste(id: UUID)
    case clipboardCopy(id: UUID)
    case clipboardDelete(id: UUID)
    case clipboardTrash(id: UUID)
    case clipboardRestore(id: UUID)
    case clipboardEmptyTrash
    case clipboardRename(id: UUID, name: String?)
    case clipboardPin(id: UUID, pinned: Bool)
    case clipboardClear
    case debugReport
    case debugClear
    case debugCopy
    case feedbackOpen
    case appDragIcon
    case appRestart
    case appQuit

    /// One line of a native context menu a page asked for. A separator has
    /// no id and no title; everything else needs both.
    struct ContextMenuItem: Equatable {
        var id: String
        var title: String
        var symbol: String?
        var checked = false
        var disabled = false
        var separator = false

        init?(raw: Any) {
            guard let body = raw as? [String: Any] else { return nil }
            if body["separator"] as? Bool == true {
                self.init(id: "", title: "", separator: true)
                return
            }
            guard let id = body["id"] as? String, !id.isEmpty,
                  let title = body["title"] as? String, !title.isEmpty else { return nil }
            self.init(id: id, title: title, symbol: body["symbol"] as? String,
                      checked: body["checked"] as? Bool ?? false, disabled: body["disabled"] as? Bool ?? false)
        }

        init(id: String, title: String, symbol: String? = nil, checked: Bool = false, disabled: Bool = false, separator: Bool = false) {
            self.id = id; self.title = title; self.symbol = symbol
            self.checked = checked; self.disabled = disabled; self.separator = separator
        }
    }

    /// The union of the value types `settings.set` accepts. A `KeyShortcut` is
    /// nullable on purpose: clearing the Quick Panel hotkey sends `null`.
    enum SettingValue: Equatable {
        case menuBarItems([CustomMenuBarItem])
        case switcher(AppSwitcherConfiguration)
        case palette(AppPaletteSettings)
        case launcher(LauncherConfiguration)
        case screenshots(ScreenshotOptions)
        case clipboard(ClipboardOptions)
        case integer(Int)
        case bool(Bool)
        case string(String)
        case hotkey(KeyShortcut?)
    }
}

enum BridgeRequestError: LocalizedError, Equatable {
    case unknownType(String)
    case malformedPayload(String)

    var errorDescription: String? {
        switch self {
        case .unknownType(let type): "Unknown request type “\(type)”."
        case .malformedPayload(let type): "The payload for “\(type)” is not valid."
        }
    }
}

extension BridgeRequest {
    /// Settings keys carrying a boolean: every `AppSettings.BoolKey`, plus
    /// Launch at Login, which lives with the App Model rather than in defaults.
    /// Every other key is handled by name below.
    static let booleanSettingKeys: Set<String> = Set(AppSettings.BoolKey.allCases.map(\.rawValue)).union(["launchAtLogin"])

    /// Decodes one `{id, type, payload}` envelope body. `body` is the raw
    /// dictionary WebKit handed over, re-encoded so `Codable` models decode.
    static func decode(type: String, payload: Any?) throws -> BridgeRequest {
        func object() throws -> [String: Any] {
            guard let value = payload as? [String: Any] else { throw BridgeRequestError.malformedPayload(type) }
            return value
        }
        func model<T: Decodable>(_ kind: T.Type, from value: Any) throws -> T {
            guard JSONSerialization.isValidJSONObject([value]),
                  let data = try? JSONSerialization.data(withJSONObject: [value]),
                  let decoded = try? Self.decoder().decode([T].self, from: data),
                  let first = decoded.first
            else { throw BridgeRequestError.malformedPayload(type) }
            return first
        }
        func launcherID() throws -> String {
            guard let id = try object()["id"] as? String, LauncherSavedApp.isValidID(id) else { throw BridgeRequestError.malformedPayload(type) }
            return id
        }
        func clipboardID() throws -> UUID {
            guard let raw = try object()["id"] as? String, let id = UUID(uuidString: raw) else { throw BridgeRequestError.malformedPayload(type) }
            return id
        }
        func paletteBundleID() throws -> String {
            guard let id = try object()["bundleID"] as? String, !id.isEmpty, id.count <= 512 else { throw BridgeRequestError.malformedPayload(type) }
            return id
        }
        func identifier() throws -> UUID {
            guard let raw = try object()["id"] as? String, let value = UUID(uuidString: raw) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return value
        }

        switch type {
        case "systemControls.set":
            let body = try object()
            guard let kind = body["kind"] as? String, ["brightness", "volume"].contains(kind),
                  let number = body["value"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  number.doubleValue.isFinite, number.doubleValue == Double(number.intValue),
                  (0...100).contains(number.intValue) else { throw BridgeRequestError.malformedPayload(type) }
            return .systemControlsSet(kind: kind, value: number.intValue)
        case "volume.set":
            let body = try object()
            guard let id = body["bundleID"] as? String, !id.isEmpty, id.count <= 512,
                  let number = body["volume"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  number.doubleValue.isFinite, number.doubleValue == Double(number.intValue), (0...100).contains(number.intValue),
                  let muted = body["muted"] as? NSNumber, CFGetTypeID(muted) == CFBooleanGetTypeID() else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .volumeSet(bundleID: id, volume: number.intValue, muted: muted.boolValue)
        case "volume.remove":
            guard let id = try object()["bundleID"] as? String, !id.isEmpty, id.count <= 512 else { throw BridgeRequestError.malformedPayload(type) }
            return .volumeRemove(bundleID: id)
        case "volume.openPrivacy": return .volumeOpenPrivacy
        case "actions.chooseFile": return .actionsChooseFile
        case "appSwitcher.toggle": return .appSwitcherToggle
        case "appSwitcher.dismiss": return .appSwitcherDismiss
        case "appSwitcher.settingsMenu": return .appSwitcherSettingsMenu
        case "appSwitcher.backgroundFile": return .appSwitcherBackgroundFile
        case "appSwitcher.backgroundRemove": return .appSwitcherBackgroundRemove
        case "appSwitcher.backgroundURL":
            guard let text = try object()["url"] as? String else { throw BridgeRequestError.malformedPayload(type) }
            guard let url = AppSwitcherBackgroundStore.imageURL(text) else { throw SwitcherBackgroundError.message("Enter a valid HTTPS image URL.") }
            return .appSwitcherBackgroundURL(url)
        case "appSwitcher.dropTargets":
            guard let entries = try object()["targets"] as? [[String: Any]], entries.count <= 2048 else {
                throw BridgeRequestError.malformedPayload(type)
            }
            let targets = try entries.map { entry -> SwitcherHover in
                guard case .appSwitcherHover(let target?) = try decode(type: "appSwitcher.hover", payload: entry) else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return target
            }
            return .appSwitcherDropTargets(targets)
        case "appSwitcher.hover":
            let body = try object()
            guard let raw = body["bundleID"], !(raw is NSNull) else { return .appSwitcherHover(nil) }
            guard let id = raw as? String, !id.isEmpty, id.count <= 256,
                  let rect = body["rect"] as? [String: Any] else { throw BridgeRequestError.malformedPayload(type) }
            func coordinate(_ name: String) -> Double? {
                guard let number = rect[name] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
                      abs(number.doubleValue) <= 100_000 else { return nil }
                return number.doubleValue
            }
            guard let x = coordinate("x"), let y = coordinate("y"), let width = coordinate("width"), let height = coordinate("height"),
                  width > 0, width <= 256, height > 0, height <= 256 else { throw BridgeRequestError.malformedPayload(type) }
            return .appSwitcherHover(SwitcherHover(bundleID: id, x: x, y: y, width: width, height: height))
        case "appSwitcher.choose":
            guard let value = try object()["excluding"] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .appSwitcherChoose(excluding: value.boolValue)
        case "appSwitcher.addClickException":
            let body = try object()
            guard let raw = body["bundleID"], !(raw is NSNull) else { return .appSwitcherAddClickException(nil) }
            guard let id = raw as? String, !id.isEmpty, id.count <= 512,
                  let name = body["name"] as? String, name.count <= 256 else { throw BridgeRequestError.malformedPayload(type) }
            return .appSwitcherAddClickException(SwitcherSavedApp(bundleID: id, name: name.isEmpty ? id : name))
        case "appSwitcher.list":
            let body = try object()
            guard let id = body["bundleID"] as? String, !id.isEmpty, id.count <= 512,
                  let raw = body["action"] as? String, let action = SwitcherListAction(rawValue: raw) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .appSwitcherList(bundleID: id, action: action)
        case "appSwitcher.sortPins": return .appSwitcherSortPins
        case "appSwitcher.movePin":
            let body = try object()
            guard let id = body["bundleID"] as? String, !id.isEmpty, id.count <= 512,
                  let number = body["index"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  number.doubleValue == Double(number.intValue), (0..<10_000).contains(number.intValue) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .appSwitcherMovePin(bundleID: id, index: number.intValue)
        case "appSwitcher.windows":
            let body = try object()
            guard let id = body["bundleID"] as? String, !id.isEmpty, id.count <= 512,
                  let n = body["pid"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue > 0, n.doubleValue <= Double(Int32.max), n.doubleValue == Double(n.int32Value),
                  body["token"] == nil || (body["token"] as? String).flatMap(UUID.init(uuidString:)) != nil else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .appSwitcherWindows(bundleID: id, pid: n.int32Value, token: body["token"] as? String)
        case "appSwitcher.action":
            let body = try object()
            guard let id = body["bundleID"] as? String, !id.isEmpty, id.count <= 512,
                  let raw = body["action"] as? String, let action = SwitcherAction(rawValue: raw),
                  let hide = body["hidePrevious"] as? NSNumber, CFGetTypeID(hide) == CFBooleanGetTypeID() else {
                throw BridgeRequestError.malformedPayload(type)
            }
            var pid: Int32?
            if let rawPID = body["pid"], !(rawPID is NSNull) {
                guard let n = rawPID as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                      n.doubleValue > 0, n.doubleValue <= Double(Int32.max), n.doubleValue == Double(n.int32Value) else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                pid = n.int32Value
            }
            return .appSwitcherAction(bundleID: id, pid: pid, action: action, hidePrevious: hide.boolValue)
        case "state.get": return .stateGet
        case "settings.export":
            // No payload exports every part, as the About Page's button did.
            guard let payload, !(payload is NSNull) else { return .settingsExport(parts: Set(SettingsBackup.Part.allCases), format: nil) }
            let body = try object()
            var parts = Set(SettingsBackup.Part.allCases)
            if let list = body["parts"] {
                guard let names = list as? [String], !names.isEmpty else { throw BridgeRequestError.malformedPayload(type) }
                let known = names.compactMap(SettingsBackup.Part.init(rawValue:))
                guard known.count == names.count else { throw BridgeRequestError.malformedPayload(type) }
                parts = Set(known)
            }
            var format: SettingsBackup.Format?
            if let raw = body["format"] {
                guard let name = raw as? String, let value = SettingsBackup.Format(rawValue: name) else { throw BridgeRequestError.malformedPayload(type) }
                format = value
            }
            return .settingsExport(parts: parts, format: format)
        case "appPalette.addApps": return .appPaletteAddApps
        case "appPalette.addPreset": return .appPaletteAddPreset(bundleID: try paletteBundleID())
        case "appPalette.resetActions": return .appPaletteResetActions(bundleID: try paletteBundleID())
        case "appPalette.menuItems": return .appPaletteMenuItems(bundleID: try paletteBundleID())
        case "settings.import": return .settingsImport
        case "screenshots.take": return .screenshotsTake
        case "screenshots.chooseFolder": return .screenshotsChooseFolder
        case "screenshots.resetFolder": return .screenshotsResetFolder
        case "screenshots.reveal": return .screenshotsReveal
        case "screenshots.openPrivacy": return .screenshotsOpenPrivacy
        case "screenshots.playSound":
            // No payload plays the shot's chime, as before 1.13.1.
            let raw = (payload as? [String: Any])?["sound"] as? String ?? "shot"
            guard let kind = ScreenshotSound.Kind(rawValue: raw) else { throw BridgeRequestError.malformedPayload(type) }
            return .screenshotsPlaySound(kind)
        case "debug.report": return .debugReport
        case "debug.clear": return .debugClear
        case "debug.copy": return .debugCopy

        case "settings.set":
            let body = try object()
            guard let key = body["key"] as? String else { throw BridgeRequestError.malformedPayload(type) }
            let raw = body["value"]
            if booleanSettingKeys.contains(key) {
                // A JSON true or false only: `as? Bool` would also take 0 and 1.
                guard let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .bool(number.boolValue))
            }
            if key == "warmScreenStrength" || key == "oledDimmerStrength" {
                guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let value = raw as? Int, number.doubleValue == Double(value),
                      value >= 0, value <= (key == "oledDimmerStrength" ? 90 : 100), (key == "oledDimmerStrength" || value % 10 == 0) else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .integer(value))
            }
            if key == "windowCycleSort" {
                guard let value = raw as? String, ["layout", "stacks", "columns", "appOrder"].contains(value) else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .string(value))
            }
            if key == "superKeyTrigger" {
                guard let value = raw as? String, SuperKeyTrigger(rawValue: value) != nil else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .string(value))
            }
            if key == "theme" {
                guard let value = raw as? String, AppTheme(rawValue: value) != nil else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .string(value))
            }
            if key == "keepAwakeColor" {
                guard let value = raw as? String, KeepAwakeColor(rawValue: value) != nil else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .string(value))
            }
            if key == "dockWindowSort" {
                guard let value = raw as? String, WindowSort(rawValue: value) != nil else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .string(value))
            }
            if key == "dockIconMode" {
                guard let value = raw as? String, DockIconMode(rawValue: value) != nil else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .string(value))
            }
            if key == "menuBarItems" {
                let items = try model([CustomMenuBarItem].self, from: raw as Any)
                guard CustomMenuBarItem.isValid(items) else { throw BridgeRequestError.malformedPayload(type) }
                return .settingsSet(key: key, value: .menuBarItems(items))
            }
            if key == "appSwitcher" {
                let configuration = try model(AppSwitcherConfiguration.self, from: raw as Any)
                guard configuration.isValid else { throw BridgeRequestError.malformedPayload(type) }
                return .settingsSet(key: key, value: .switcher(configuration))
            }
            if key == "appPalette" {
                let settings = try model(AppPaletteSettings.self, from: raw as Any)
                guard settings.isValid else { throw BridgeRequestError.malformedPayload(type) }
                return .settingsSet(key: key, value: .palette(settings))
            }
            if key == SettingsBackup.Format.defaultsKey {
                guard let value = raw as? String, SettingsBackup.Format(rawValue: value) != nil else {
                    throw BridgeRequestError.malformedPayload(type)
                }
                return .settingsSet(key: key, value: .string(value))
            }
            if key == "launcher" {
                let configuration = try model(LauncherConfiguration.self, from: raw as Any)
                guard configuration.isValid else { throw BridgeRequestError.malformedPayload(type) }
                return .settingsSet(key: key, value: .launcher(configuration))
            }
            if key == "screenshotOptions" {
                let options = try model(ScreenshotOptions.self, from: raw as Any)
                guard options.isValid else { throw BridgeRequestError.malformedPayload(type) }
                return .settingsSet(key: key, value: .screenshots(options))
            }
            if key == "clipboardOptions" {
                let options = try model(ClipboardOptions.self, from: raw as Any)
                guard options.isValid else { throw BridgeRequestError.malformedPayload(type) }
                return .settingsSet(key: key, value: .clipboard(options))
            }
            if key == "shortcutPanelHotkey" || key == "appSwitcherHotkey" || key == "launcherHotkey" || key == "screenshotHotkey" || key == "clipboardHotkey" {
                if raw == nil || raw is NSNull { return .settingsSet(key: key, value: .hotkey(nil)) }
                return .settingsSet(key: key, value: .hotkey(try model(KeyShortcut.self, from: raw as Any)))
            }
            throw BridgeRequestError.malformedPayload(type)

        case "gestures.set":
            guard let list = try object()["definitions"] as? [Any] else { throw BridgeRequestError.malformedPayload(type) }
            let definitions = try list.map { try model(GestureDefinition.self, from: $0) }
            guard definitions.allSatisfy({ $0.openTarget?.isValid != false }) else { throw BridgeRequestError.malformedPayload(type) }
            return .gesturesSet(definitions)

        case "gestures.restore": return .gesturesRestore

        case "hotCorners.set":
            guard let list = try object()["definitions"] as? [Any] else { throw BridgeRequestError.malformedPayload(type) }
            let definitions = try list.map { try model(HotCornerDefinition.self, from: $0) }
            guard definitions.allSatisfy({ $0.openTarget?.isValid != false }) else { throw BridgeRequestError.malformedPayload(type) }
            return .hotCornersSet(definitions)

        case "functionKeys.set":
            guard let list = try object()["definitions"] as? [Any] else { throw BridgeRequestError.malformedPayload(type) }
            let definitions = try list.map { try model(FunctionKeyBinding.self, from: $0) }
            guard definitions.allSatisfy(\.isValid), Set(definitions.map(\.number)).count == definitions.count else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .functionKeysSet(definitions)

        case "superKey.reset": return .superKeyReset
        case "permissions.request": return .permissionsRequest
        case "permissions.screenRecording": return .permissionsScreenRecording
        case "permissions.relaunch": return .permissionsRelaunch(window: (try? object())?["window"] as? Bool ?? false)
        case "permissions.show": return .permissionsShow
        case "permissions.close": return .permissionsClose
        case "permissions.watch":
            guard let on = try object()["on"] as? Bool else { throw BridgeRequestError.malformedPayload(type) }
            return .permissionsWatch(on)
        case "permissions.openAccessibility": return .permissionsOpenAccessibility
        case "permissions.openTrackpad": return .permissionsOpenTrackpad
        case "permissions.openKeyboard": return .permissionsOpenKeyboard
        case "permissions.openPrivacy":
            guard let raw = try object()["pane"] as? String, let pane = PrivacyPane(rawValue: raw) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .permissionsOpenPrivacy(pane)
        case "hotkey.record": return .hotkeyRecord

        case "hotkey.conflict":
            let body = try object()
            guard let raw = body["hotkey"], !(raw is NSNull) else { throw BridgeRequestError.malformedPayload(type) }
            let excluded = (body["excludingShortcutID"] as? String).flatMap(UUID.init(uuidString:))
            return .hotkeyConflict(hotkey: try model(KeyShortcut.self, from: raw),
                                   excludingShortcutID: excluded,
                                   includePanel: body["includePanel"] as? Bool ?? true)

        case "shortcuts.upsert":
            guard let raw = try object()["shortcut"] else { throw BridgeRequestError.malformedPayload(type) }
            return .shortcutsUpsert(try model(ScriptShortcut.self, from: raw))

        case "shortcuts.delete": return .shortcutsDelete(try identifier())
        case "shortcuts.duplicate": return .shortcutsDuplicate(try identifier())
        case "shortcuts.run": return .shortcutsRun(try identifier())
        case "shortcuts.stop": return .shortcutsStop(try identifier())
        case "shortcuts.togglePin": return .shortcutsTogglePin(try identifier())
        case "shortcuts.import": return .shortcutsImport
        case "shortcuts.export": return .shortcutsExport

        case "presets.launch":
            guard let bundleID = try object()["bundleID"] as? String, !bundleID.isEmpty else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .presetsLaunch(bundleID: bundleID)

        case "presets.launchGroup":
            guard let id = try object()["id"] as? String, !id.isEmpty else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .presetsLaunchGroup(id: id)

        case "presets.groups.set":
            guard let list = try object()["groups"] as? [Any] else { throw BridgeRequestError.malformedPayload(type) }
            return .presetsGroupsSet(try list.map { try model(LaunchGroup.self, from: $0) })

        case "presets.chooseApps":
            guard let id = try object()["groupID"] as? String, !id.isEmpty else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .presetsChooseApps(groupID: id)

        case "presets.apps": return .presetsApps

        case "presets.quit":
            guard let pid = (try object()["pid"] as? NSNumber)?.int32Value, pid > 0 else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .presetsQuit(pid: pid)

        case "presets.windows":
            return .presetsWindows(filter: (try object()["filter"] as? String) ?? "")

        case "presets.appIcon":
            let body = try object()
            guard let bundleID = body["bundleID"] as? String, !bundleID.isEmpty else {
                throw BridgeRequestError.malformedPayload(type)
            }
            let size = (body["pointSize"] as? NSNumber)?.doubleValue ?? 44
            guard size > 0, size <= 512 else { throw BridgeRequestError.malformedPayload(type) }
            return .presetsAppIcon(bundleID: bundleID, pointSize: size)

        case "presets.browsers": return .presetsBrowsers

        case "presets.setBrowser":
            guard let bundleID = try object()["bundleID"] as? String, !bundleID.isEmpty, bundleID.count <= 512 else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .presetsSetBrowser(bundleID: bundleID)

        case "window.open":
            let body = try object()
            guard let name = body["name"] as? String, MainWindow.accepts(name: name) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .windowOpen(name: name, route: body["route"] as? String)

        case "quickPanel.open": return .quickPanelOpen

        case "contextMenu.show":
            guard let list = try object()["items"] as? [Any], !list.isEmpty, list.count <= 256 else {
                throw BridgeRequestError.malformedPayload(type)
            }
            let items = list.compactMap(ContextMenuItem.init(raw:))
            guard items.count == list.count, items.contains(where: { !$0.separator }) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .contextMenuShow(items)

        case "symbol.image":
            let body = try object()
            guard let name = body["name"] as? String, !name.isEmpty else { throw BridgeRequestError.malformedPayload(type) }
            // JSON numbers arrive as NSNumber, so read through that rather than
            // casting to Double and silently falling back on a whole number.
            let raw = body["pointSize"]
            guard raw == nil || raw is NSNull || raw is NSNumber else { throw BridgeRequestError.malformedPayload(type) }
            let size = (raw as? NSNumber)?.doubleValue ?? 15
            guard size > 0, size <= 512 else { throw BridgeRequestError.malformedPayload(type) }
            return .symbolImage(name: name, pointSize: size)

        case "testpad.watch":
            let body = try object()
            guard let name = body["name"] as? String, name == "superkey",
                  let on = body["on"] as? Bool else { throw BridgeRequestError.malformedPayload(type) }
            return .testPadWatch(name: name, on: on)

        case "popover.height":
            let raw = try object()["height"]
            guard let height = (raw as? NSNumber)?.doubleValue, height > 0, height <= 2000 else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .popoverHeight(height)

        case "popover.close": return .popoverClose
        case "quickPanel.close": return .quickPanelClose

        case "clipboard.open": return .clipboardOpen
        case "clipboard.close": return .clipboardClose
        case "clipboard.items": return .clipboardItems
        case "clipboard.clear": return .clipboardClear
        case "clipboard.paste": return .clipboardPaste(id: try clipboardID())
        case "clipboard.copy": return .clipboardCopy(id: try clipboardID())
        case "clipboard.delete": return .clipboardDelete(id: try clipboardID())
        case "clipboard.trash": return .clipboardTrash(id: try clipboardID())
        case "clipboard.restore": return .clipboardRestore(id: try clipboardID())
        case "clipboard.emptyTrash": return .clipboardEmptyTrash
        case "clipboard.rename":
            let raw = try object()["name"]
            guard raw == nil || raw is NSNull || (raw as? String).map({ $0.count <= 1000 }) == true else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .clipboardRename(id: try clipboardID(), name: raw as? String)
        case "clipboard.pin":
            guard let pinned = try object()["pinned"] as? Bool else { throw BridgeRequestError.malformedPayload(type) }
            return .clipboardPin(id: try clipboardID(), pinned: pinned)

        case "launcher.open": return .launcherOpen
        case "launcher.close": return .launcherClose
        case "launcher.apps": return .launcherApps
        case "launcher.choosePins": return .launcherChoosePins
        case "launcher.sortPins": return .launcherSortPins
        case "launcher.launch": return .launcherLaunch(id: try launcherID())
        case "launcher.reveal": return .launcherReveal(id: try launcherID())
        case "launcher.edit":
            let body = try object()
            guard let id = body["id"] as? String, LauncherSavedApp.isValidID(id),
                  let raw = body["action"] as? String, let action = LauncherEditAction(rawValue: raw) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .launcherEdit(id: id, action: action)
        case "launcher.movePin":
            let body = try object()
            guard let id = body["id"] as? String, LauncherSavedApp.isValidID(id),
                  let number = body["index"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  number.doubleValue == Double(number.intValue), (0..<LauncherSavedApp.maximumCount).contains(number.intValue) else {
                throw BridgeRequestError.malformedPayload(type)
            }
            return .launcherMovePin(id: id, index: number.intValue)
        case "launcher.categories":
            guard let list = try object()["categories"] as? [Any] else { throw BridgeRequestError.malformedPayload(type) }
            let categories = try list.map { try model(LauncherCategory.self, from: $0) }
            guard LauncherCategory.isValid(categories) else { throw BridgeRequestError.malformedPayload(type) }
            return .launcherCategories(categories)
        case "launcher.pinCategory":
            let body = try object()
            guard let id = body["id"] as? String, LauncherSavedApp.isValidID(id), let raw = body["categoryID"] else {
                throw BridgeRequestError.malformedPayload(type)
            }
            if raw is NSNull { return .launcherPinCategory(id: id, categoryID: nil) }
            guard let categoryID = raw as? String, LauncherSavedApp.isValidID(categoryID) else { throw BridgeRequestError.malformedPayload(type) }
            return .launcherPinCategory(id: id, categoryID: categoryID)
        case "launcher.layout":
            let body = try object()
            func number(_ value: Any?, in range: ClosedRange<Double>) -> Double? {
                guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                      value.doubleValue.isFinite, range.contains(value.doubleValue) else { return nil }
                return value.doubleValue
            }
            guard let width = number(body["width"], in: LauncherLayout.sizes),
                  let height = number(body["height"], in: LauncherLayout.sizes),
                  let entries = body["surfaces"] as? [[String: Any]], entries.count <= LauncherLayout.maximumSurfaces else {
                throw BridgeRequestError.malformedPayload(type)
            }
            let surfaces = try entries.map { entry -> LauncherSurface in
                guard let x = number(entry["x"], in: 0...width), let y = number(entry["y"], in: 0...height),
                      let w = number(entry["width"], in: 1...width), let h = number(entry["height"], in: 1...height),
                      let radius = number(entry["radius"], in: 0...200) else { throw BridgeRequestError.malformedPayload(type) }
                return LauncherSurface(x: x, y: y, width: w, height: h, radius: radius)
            }
            return .launcherLayout(LauncherLayout(width: width, height: height, surfaces: surfaces))
        case "feedback.open": return .feedbackOpen
        case "app.dragIcon": return .appDragIcon
        case "app.restart": return .appRestart
        case "app.quit": return .appQuit

        default: throw BridgeRequestError.unknownType(type)
        }
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
