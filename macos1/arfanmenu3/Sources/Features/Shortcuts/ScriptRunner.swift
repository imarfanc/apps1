import Foundation

@MainActor
final class ScriptRunner: ObservableObject {
    @Published private(set) var runningIDs: Set<UUID> = []
    @Published private(set) var results: [UUID: ScriptRunResult] = [:]
    private var processes: [UUID: Process] = [:]

    func run(_ shortcut: ScriptShortcut, completion: ((ScriptRunResult) -> Void)? = nil) {
        cancel(shortcutID: shortcut.id)
        let process = Process(); let input = Pipe(); let output = Pipe(); let errors = Pipe(); let started = Date()
        process.executableURL = shortcut.language.executable; process.arguments = shortcut.language.arguments
        process.environment = Self.executionEnvironment()
        process.standardInput = input; process.standardOutput = output; process.standardError = errors
        do { try process.run() } catch {
            let result = ScriptRunResult(id: UUID(), shortcutID: shortcut.id, stdout: "", stderr: error.localizedDescription, exitCode: -1, startedAt: started, endedAt: Date(), wasCancelled: false)
            results[shortcut.id] = result; completion?(result); return
        }
        processes[shortcut.id] = process; runningIDs.insert(shortcut.id)
        // Off the main thread: a source larger than the pipe buffer blocks until
        // the interpreter reads it. SIGPIPE is ignored app-wide, so an
        // interpreter that exits early makes this write fail rather than crash.
        let source = Data(shortcut.source.utf8), writer = input.fileHandleForWriting
        DispatchQueue.global(qos: .userInitiated).async {
            try? writer.write(contentsOf: source)
            try? writer.close()
        }
        // The process is held strongly: a run replaced before this block starts
        // must still be reaped and must still drain its pipes.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let group = DispatchGroup(); var out = Data(); var err = Data()
            group.enter(); DispatchQueue.global().async { out = output.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            group.enter(); DispatchQueue.global().async { err = errors.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            process.waitUntilExit(); group.wait()
            let cancelled = process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGTERM
            let result = ScriptRunResult(id: UUID(), shortcutID: shortcut.id, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self), exitCode: process.terminationStatus, startedAt: started, endedAt: Date(), wasCancelled: cancelled)
            DispatchQueue.main.async { self?.finish(result, process: process, completion: completion) }
        }
    }

    func cancel(shortcutID: UUID) { processes[shortcutID]?.terminate() }
    private static func executionEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let commonPaths = ["\(home)/.local/bin", "\(home)/.cargo/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let inheritedPaths = environment["PATH", default: ""].split(separator: ":").map(String.init)
        environment["PATH"] = (commonPaths + inheritedPaths).reduce(into: [String]()) { paths, path in
            if !paths.contains(path) { paths.append(path) }
        }.joined(separator: ":")
        if let bundleIdentifier = QuickPanelManager.shared.launchTargetBundleIdentifier {
            environment["MENU3_TARGET_APP_BUNDLE_ID"] = bundleIdentifier
        }
        return environment
    }
    /// Only the current run for a shortcut may clear its state. A run that was
    /// replaced by a newer one (Run pressed again) ends silently; clearing here
    /// would mark the newer run as finished and make it impossible to stop.
    private func finish(_ result: ScriptRunResult, process: Process, completion: ((ScriptRunResult) -> Void)?) {
        guard processes[result.shortcutID] === process else { return }
        processes[result.shortcutID] = nil; runningIDs.remove(result.shortcutID); results[result.shortcutID] = result; completion?(result)
    }
}
