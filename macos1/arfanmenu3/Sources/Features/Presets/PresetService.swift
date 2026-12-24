import AppKit
import Foundation

/// The window survey behind the Window sizes Preset Page. Launching, quitting,
/// icons and the app picker come straight from `ApplicationTool`, which App
/// Switcher shares.
///
/// Nothing is stored — the page asks again after each change rather than
/// keeping a model of the system.
@MainActor
enum PresetService {
    // MARK: Windows

    /// Every on-screen window with its origin and size, through System Events.
    ///
    /// Two things the AppleScript has to respect: `title` is reserved System
    /// Events terminology and cannot be a variable name, and every property is
    /// fetched for all of an app's windows at once, so the cost is three Apple
    /// events per app rather than three per window. When a filter is supplied it
    /// is applied inside AppleScript, which skips the Accessibility round trips
    /// for every other app entirely.
    static func windows(filter: String, completion: @escaping (Result<[[String]], Error>) -> Void) {
        let escaped = filter.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let guardClause = filter.isEmpty
            ? "if (item i of allBackground) is false then"
            : "if (item i of allBackground) is false and (item i of allNames) contains \"\(escaped)\" then"
        let source = """
        with timeout of 120 seconds
          tell application "System Events"
            set allNames to name of every process
            set allBackground to background only of every process
            set output to ""
            repeat with i from 1 to count of allNames
              \(guardClause)
                set appName to item i of allNames
                try
                  set winNames to name of windows of process i
                  set winPositions to position of windows of process i
                  set winSizes to size of windows of process i
                  repeat with j from 1 to count of winNames
                    set pos to item j of winPositions
                    set sz to item j of winSizes
                    if pos is not missing value and sz is not missing value then
                      set winName to item j of winNames
                      if winName is missing value then set winName to ""
                      set output to output & appName & tab & winName & tab & (item 1 of pos) & tab & (item 2 of pos) & tab & (item 1 of sz) & tab & (item 2 of sz) & linefeed
                    end if
                  end repeat
                end try
              end if
            end repeat
          end tell
        end timeout
        return output
        """
        osascript(source) { result in
            completion(result.map { text in
                text.split(separator: "\n").map { line in
                    let fields = line.components(separatedBy: "\t")
                    return (0..<6).map { fields.indices.contains($0) ? fields[$0] : "" }
                }
            })
        }
    }

    /// Runs AppleScript out of process. `NSAppleScript` would block the main
    /// thread for as long as the survey takes, and this one walks every window
    /// of every app.
    private static func osascript(_ source: String, completion: @escaping (Result<String, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let output = Pipe()
            let errors = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-"]
            let input = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = errors
            do { try process.run() } catch {
                return DispatchQueue.main.async { completion(.failure(error)) }
            }
            // Drain both pipes at once. Reading stdout to the end first would
            // deadlock if osascript filled the stderr pipe before exiting.
            let group = DispatchGroup(); var out = Data(); var err = Data()
            group.enter(); DispatchQueue.global().async { out = output.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            group.enter(); DispatchQueue.global().async { err = errors.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            try? input.fileHandleForWriting.write(contentsOf: Data(source.utf8))
            try? input.fileHandleForWriting.close()
            process.waitUntilExit(); group.wait()
            let status = process.terminationStatus
            DispatchQueue.main.async {
                if status == 0 { return completion(.success(String(decoding: out, as: UTF8.self))) }
                let message = String(decoding: err, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                completion(.failure(PresetError.message(message.isEmpty
                    ? "The window survey failed."
                    : "\(message)\n\nSystem Events needs Automation access: System Settings › Privacy & Security › Automation.")))
            }
        }
    }

    enum PresetError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let value) = self { value } else { nil } }
    }
}
