import Foundation

/// File › Start Server in Rex: asks Rex, the terminal app, to open a new tab and run a folder's command there,
/// like `uv run serve.py` in ~/Documents/github1/html-library1. The server then runs in that tab, where you can read and type into it,
/// and the window uses it like any server started outside this app: quitting ArfanHtml2 leaves it running.
/// The first time, macOS asks whether ArfanHtml2 may control Rex (Info.plist's NSAppleEventsUsageDescription says
/// why). cf6's Python and Swift script runners send Rex the same script (tools/macOS/rex/scripts.ts).
enum Rex {
    /// osascript's arguments. The command and the folder go in as the script's arguments, never into its text, so
    /// a quote or a backslash in them can't change what the script does.
    static func arguments(command: String, folder: String) -> [String] {
        ["-e", "on run argv", "-e", "tell application \"Rex\"", "-e", "activate",
         "-e", "run command (item 1 of argv) at (item 2 of argv)", "-e", "end tell", "-e", "end run",
         command, folder]
    }

    /// Runs `command` in a new Rex tab at `folder`. Returns nil when Rex took it, or a sentence saying what went wrong.
    static func run(_ command: String, in folder: URL) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = arguments(command: command, folder: folder.path)
        let errors = Pipe()
        p.standardOutput = FileHandle.nullDevice; p.standardError = errors
        do { try p.run() } catch { return "Couldn’t ask Rex: \(error.localizedDescription)" }
        let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return p.terminationStatus == 0 ? nil : problem(in: text)
    }

    /// A plain sentence for osascript's error output.
    static func problem(in text: String) -> String {
        if text.contains("-1743") {
            return "macOS didn’t let ArfanHtml2 control Rex. Turn it on in System Settings › Privacy & Security › Automation, then try again."
        }
        if text.contains("-10814") || text.contains("-1728") || text.contains("-600") || text.contains("Can’t get application") || text.contains("Can't get application") {
            return "Couldn’t find Rex. Is it in Applications?"
        }
        return "Rex didn’t open the tab."
    }
}
