#if SELFTEST
import AppKit

@MainActor
enum LauncherControlSelfTest {
    static func run(_ model: AppModel, defaults: UserDefaults) -> [String] {
        let settings = model.settings
        let original = settings.launcherPins
        let hidden = settings.launcherHidden
        defer { settings.launcherPins = original; settings.launcherHidden = hidden }
        var failures: [String] = []
        func expect(_ condition: Bool, _ message: String) {
            if !condition { failures.append("Launcher CLI: " + message) }
        }
        let notes = "com.apple.Notes", terminal = "com.apple.Terminal", finder = "com.apple.finder"
        settings.launcherPins = [.init(id: terminal, name: "Terminal"), .init(id: finder, name: "Finder")]
        settings.launcherHidden = [.init(id: "com.apple.Chess", name: "Chess")]
        let initial = settings.launcherPins
        let directory = URL(fileURLWithPath: LauncherSocket.directory)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: directory) }
            let server = try LauncherServer(handle: model.launcherControl)
            defer { withExtendedLifetime(server) {} }
            var info = stat()
            expect(lstat(LauncherSocket.path, &info) == 0 && info.st_mode & 0o777 == 0o600, "private socket")
            do {
                _ = try LauncherServer(handle: model.launcherControl)
                expect(false, "second listener rejected")
            } catch {}

            let file = directory.appendingPathComponent("plan.json")
            func cli(_ args: [String], group: String = "launcher", success: Bool = true) throws -> [String: Any] {
                let task = Process()
                task.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("arfanmenu")
                task.arguments = [group] + args
                var environment = ProcessInfo.processInfo.environment
                environment["LAUNCHER_TEST_ID"] = LauncherSocket.testID.uuidString
                task.environment = environment
                let output = directory.appendingPathComponent(UUID().uuidString)
                try Data().write(to: output)
                let handle = try FileHandle(forWritingTo: output)
                defer { try? handle.close() }
                task.standardOutput = handle
                task.standardError = handle
                try task.run()
                let deadline = Date().addingTimeInterval(12)
                while task.isRunning && Date() < deadline {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
                }
                if task.isRunning { task.terminate(); throw LauncherSocket.ioError }
                let data = try Data(contentsOf: output)
                expect((task.terminationStatus == 0) == success, "exit status for \(group) \(args[0])")
                return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            }
            func inspect() throws -> String {
                let response = try cli(["inspect", "--json"])
                guard let state = response["launcher"] as? [String: Any], state["scanned"] as? Bool == true,
                      state["usage"] == nil, let revision = response["revision"] as? String else {
                    throw ControlError("test", "Bad inspection")
                }
                return revision
            }
            let revision = try inspect()
            let rows = [["id": notes, "categoryID": "second"], ["id": terminal, "categoryID": "first"]]
            func plan(_ pins: [[String: Any]], _ expected: String) throws {
                try JSONSerialization.data(withJSONObject: ["version": 1, "expectedRevision": expected, "pins": pins]).write(to: file)
            }
            let apply = ["apply", file.path]
            for (row, code) in [(["id": terminal, "categoryID": "gone"], "unknownCategory"),
                                (["id": notes], "invalidID"), (["id": "missing"], "unknownApp"),
                                (["id": "com.apple.Chess"], "hidden"), (["id": terminal, "category": "first"], "invalidPlan")] {
                try plan([rows[0], row], revision)
                expect(try cli(apply, success: false)["code"] as? String == code, "reject \(code)")
                expect(settings.launcherPins == initial, "failed batch unchanged")
            }
            try plan(rows, revision)
            let preview = try cli(apply + ["--dry-run"])
            expect(preview["revision"] as? String == revision && settings.launcherPins == initial, "dry run")
            let result = try cli(apply)
            let after = try inspect()
            expect(after != revision && preview["plannedRevision"] as? String == after && result["revision"] as? String == after,
                   "preview and committed revision agree")
            expect(settings.launcherPins.map(\.id) == [terminal, finder, notes] &&
                   settings.launcherPins.map(\.categoryID) == ["first", nil, "second"], "merge and preserve order")
            expect(AppSettings(defaults: defaults).launcherPins == settings.launcherPins, "reload isolated defaults")
            expect(try cli(apply, success: false)["code"] as? String == "stale", "reject stale revision")
            try plan(rows, after)
            expect((try cli(apply)["changes"] as? [Any])?.isEmpty == true, "idempotent")
            try plan([["id": terminal], ["id": notes, "categoryID": NSNull()]], after)
            _ = try cli(apply)
            expect(settings.launcherPins.map(\.categoryID) == ["first", nil, nil], "omitted preserves, null clears")
            settings.launcherPins = (0..<200).map { .init(id: "saved.\($0)", name: "Saved") }
            try plan(rows, inspect())
            expect(try cli(apply, success: false)["code"] as? String == "limit", "pin capacity")

            settings.launcherPins = initial
            _ = try cli(["pin", notes])
            _ = try cli(["assign", notes, "second"])
            _ = try cli(["move", notes, "0"])
            expect(settings.launcherPins.first?.categoryID == "second", "move with category")
            _ = try cli(["move", notes, "3"], success: false)
            _ = try cli(["unassign", notes])
            _ = try cli(["sort"])
            expect(settings.launcherPins.map(\.id) == [finder, notes, terminal], "sorted")
            _ = try cli(["unpin", notes])
            _ = try cli(["hide", notes])
            _ = try cli(["pin", notes], success: false)
            _ = try cli(["unhide", notes])
            expect(settings.launcherHidden.count == 1 && settings.launcherPins.count == 2, "unhide without pin")

            let previousRouteHandler = model.openSettingsRoute
            defer { model.openSettingsRoute = previousRouteHandler }
            var opened: [String] = []
            model.openSettingsRoute = { opened.append($0) }
            for (name, route) in [("", "settings"), ("app-palette", "appPalette"), ("app-switcher", "appSwitcher"),
                                  ("quick-panel", "quickPanel"), ("screenshots", "screenshots"), ("clipboard", "clipboard")] {
                let response = try cli(name.isEmpty ? ["open"] : ["open", name], group: "settings")
                expect(response["route"] as? String == route && opened.last == route, "open native settings route")
            }
            _ = try cli(["open", "debug"], group: "settings", success: false)
            _ = try cli(["open", "clipboard", "extra"], group: "settings", success: false)
            expect(opened.count == 6, "unsupported pages rejected")

            let rs = "com.rokartur.rscode"
            _ = try cli(["enable", "not.indexed"], group: "palette", success: false)
            _ = try cli(["enable", rs], group: "palette")
            let apps = try cli(["inspect"], group: "palette")["apps"] as? [[String: Any]]
            expect(apps?.first?["name"] as? String == "RSCode" && apps?.first?["actions"] == nil, "palette metadata")
            guard let index = settings.appPalette.apps.firstIndex(where: { $0.bundleID == rs }),
                  !settings.appPalette.apps[index].actions.isEmpty else { throw LauncherSocket.ioError }
            settings.appPalette.apps[index].actions[0].title = "Custom"
            let customized = settings.appPalette
            _ = try cli(["disable", rs.uppercased()], group: "palette")
            expect(!settings.appPalette.apps[index].enabled, "case insensitive disable")
            _ = try cli(["enable", rs], group: "palette")
            expect(AppSettings(defaults: defaults).appPalette == customized, "preserve custom palette")

            _ = try cli(["disable", rs], group: "palette")
            _ = try cli(["enable", finder], group: "palette")
            let beforeEdits = settings.appPalette
            var ids = [String]()
            for args in [["add-action", rs.uppercased(), "Test", "command", "cmd+shift+p"], ["add-divider", rs], ["add-spacer", rs]] {
                guard let id = try cli(args, group: "palette")["itemID"] as? String else { throw LauncherSocket.ioError }
                ids.append(id)
            }
            let layout = AppSettings(defaults: defaults).appPalette.apps[index]
            expect(!layout.enabled && layout.actions.suffix(3).map(\.id) == ids &&
                   layout.actions.suffix(3).map(\.kind) == [.shortcut, .divider, .spacer] &&
                   layout.actions.suffix(3).first?.shortcut == AppPaletteKeys.shortcut("shift+cmd+p"), "persist edits without enabling")
            let metadata = try cli(["inspect"], group: "palette")["apps"] as? [[String: Any]]
            let items = metadata?.first?["items"] as? [[String: String]]
            expect(items?.suffix(3).compactMap { $0["id"] } == ids && items?.last?.count == 2, "discover stable IDs without chords")
            settings.appPalette.apps[index].actions.append(.init(id: "menu", title: "Zen", symbol: "star", menuPath: ["View", "Zen Mode"]))
            let withMenu = (try cli(["inspect"], group: "palette")["apps"] as? [[String: Any]])?.first
            expect((withMenu?["items"] as? [[String: String]])?.last == ["id": "menu", "kind": "menuItem"]
                   && withMenu?["actionCount"] as? Int == layout.actions.filter(\.isButton).count + 1, "inspect lists and counts a menu item without its path")
            _ = try cli(["remove", rs, "menu"], group: "palette")
            let edited = settings.appPalette
            for args in [["remove", finder, ids[0]], ["remove", rs, "unknown"], ["add-spacer", "unknown"], ["add-divider", rs, "extra"],
                         ["add-action", rs, " ", "command", "cmd+p"], ["add-action", rs, "Test", "command", "p"],
                         ["add-action", rs, "Test", "not.a.symbol", "cmd+p"], ["add-action", rs, String(repeating: "x", count: 65), "command", "cmd+p"]] {
                _ = try cli(args, group: "palette", success: false)
                expect(settings.appPalette == edited, "invalid edit is atomic")
            }
            for id in ids { _ = try cli(["remove", rs, id], group: "palette") }
            expect(settings.appPalette == beforeEdits, "removing stable IDs preserves other settings")
            settings.appPalette.apps[index].actions = (0..<24).map { .init(id: "slot-\($0)", decoration: .spacer) }
            expect(try cli(["add-divider", rs], group: "palette", success: false)["code"] as? String == "limit", "layout capacity")
            settings.appPalette = customized

            let board = ClipboardSelfTest.modelBoard
            let sample = "Synthetic " + UUID().uuidString
            board.clearContents()
            board.setString(sample, forType: .string)
            let history = model.clipboardHistory
            guard history.capture(app: "Fixture", bundleID: rs), let item = history.items.first else { throw LauncherSocket.ioError }
            let id = item.id.uuidString
            board.clearContents()
            expect(try cli(["inspect"], group: "clipboard")["count"] as? Int == 1, "history count")
            let list = try cli(["list"], group: "clipboard")["items"] as? [[String: Any]]
            expect(list?.first.map { Set($0.keys) } == ["id", "kind", "pinned", "trashed", "copiedAt"], "metadata only")
            _ = try cli(["get"], group: "clipboard", success: false)
            _ = try cli(["copy", UUID().uuidString], group: "clipboard", success: false)
            expect(try cli(["get", id], group: "clipboard")["text"] as? String == sample, "explicit content")
            expect(board.string(forType: .string) == nil, "reads leave pasteboard alone")
            _ = try cli(["copy", id], group: "clipboard")
            expect(board.string(forType: .string) == sample, "copy to isolated board")
            _ = try cli(["pin", id], group: "clipboard")
            _ = try cli(["trash", id], group: "clipboard")
            expect(history.items.first?.pinned == true && history.items.first?.trashedAt != nil, "pin and trash")
            _ = try cli(["restore", id], group: "clipboard")
            _ = try cli(["unpin", id], group: "clipboard")
            expect(history.items.first?.pinned == false && history.items.first?.trashedAt == nil, "restore and unpin")
            let image = ClipboardItem(kind: .image, text: "Fixture", fingerprint: "image:fixture")
            history.add(image)
            expect(try cli(["get", image.id.uuidString], group: "clipboard", success: false)["code"] as? String == "unsupported",
                   "no image data returned")
            history.saveNow()

            // Validate the positive picker request without invoking the real UI.
            try LauncherRequest(version: 1, command: .take, plan: nil, arguments: ["--interactive"]).validate()
            settings.screenshotFolder = directory.appendingPathComponent("missing").path
            defer { settings.screenshotFolder = nil }
            expect(try cli(["reveal", "folder"], group: "screenshots", success: false)["code"] as? String == "notFound",
                   "explicit missing destination fails instead of opening Desktop")
            let shot = try cli(["inspect", "--json"], group: "screenshots")
            expect(shot["format"] as? String == "png" && shot["folder"] == nil && shot["lastFile"] == nil && shot["busy"] as? Bool == false, "screenshot metadata")
            for args in [["take"], ["take", "auto"], ["reveal"], ["reveal", "last"], ["reveal", "/tmp"]] {
                _ = try cli(args, group: "screenshots", success: false)
            }
            for command in [LauncherRequest.Command.take, .get, .enable] {
                do {
                    _ = try model.launcherControl(.init(version: 1, command: command, plan: nil))
                    expect(false, "missing selector rejected by server")
                } catch {}
            }
        } catch { failures.append("Launcher CLI: unexpected fixture or transport failure") }
        return failures
    }
}
#endif
