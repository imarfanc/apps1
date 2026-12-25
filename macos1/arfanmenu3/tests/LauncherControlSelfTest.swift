#if SELFTEST
import Foundation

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
            func cli(_ args: [String], success: Bool = true) throws -> [String: Any] {
                let task = Process()
                task.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("arfanmenu")
                task.arguments = ["launcher"] + args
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
                expect((task.terminationStatus == 0) == success, "exit status for \(args)")
                return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            }
            func inspect() throws -> String {
                let response = try cli(["inspect", "--json"])
                guard let state = response["launcher"] as? [String: Any], state["scanned"] as? Bool == true,
                      state["usage"] == nil, let revision = response["revision"] as? String else {
                    throw ControlError("test", "Bad inspection: \(response)")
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
        } catch { failures.append("Launcher CLI: \(error)") }
        return failures
    }
}
#endif
