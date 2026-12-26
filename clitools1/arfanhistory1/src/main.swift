import Darwin

// Exit codes the plugin relies on: 0 picked, 1 cancelled, 2 could not open, 3 delete.
// Picked prints an action and an event number, "edit 12" or "run 12", and never the command itself.
// With --delete-from: 0 done, 2 could not change the file, 3 the file is busy.

func fail(_ message: String) -> Never {
    fputs("\(Tool.name): \(message)\n", stderr)
    exit(2)
}

func environment(_ name: String) -> String? { getenv(name).map { String(cString: $0) } }

func number(_ name: String) -> Int { environment(name).flatMap(Int.init) ?? 0 }

let location = Config.location(environment)
var config = Config.load(location)

switch Array(CommandLine.arguments.dropFirst()) {
case []: break
case ["--version"]:
    print(Tool.title)
    exit(0)
case ["--check-config"]:
    print(location?.path ?? "no config path: HOME is not set")
    if let location, !location.isNamed, access(location.path, F_OK) != 0 {
        let old = location.old.flatMap(Config.oldSettings) == nil ? nil : location.old
        print(old.map { "no file there yet, using " + $0 } ?? "no file there yet, using the defaults")
    }
    for problem in config.problems { print(problem) }
    if config.problems.isEmpty { print("ok") }
    exit(config.problems.isEmpty ? 0 : 1)
case let arguments where arguments.first == "--delete-from" && (2...3).contains(arguments.count):
    guard isatty(STDIN_FILENO) == 0, let command = readAll(STDIN_FILENO), !command.isEmpty else { fail("no command to delete.") }
    do {
        let result = try HistoryFile.delete(command, from: arguments[1], adding: arguments.count == 3 ? arguments[2] : nil)
        print("\(result.removed) \(result.left)")
        exit(0)
    } catch {
        exit(error == .busy ? 3 : 2)
    }
default:
    fail("takes --check-config or --version. To use it, source shell/arfanhistory1.zsh and press Up Arrow.")
}
guard isatty(STDIN_FILENO) == 0 else { fail("reads history from arfanhistory1.zsh, not from the keyboard.") }

guard let (query, entries) = readAll(STDIN_FILENO).flatMap(parseInput) else { fail("could not read the history sent by the plugin.") }
let notice = environment("ARFANHISTORY1_NOTICE") ?? ""
if entries.isEmpty, notice.isEmpty { exit(1) }

guard let terminal = Terminal() else { fail("no terminal.") }
// The usual config file appears on first use.
if let location, let problem = Config.createIfMissing(location) { config.problems = [problem] }
// A plugin from before Enter could run a command knows only a bare number, and takes it as one to edit.
let canRun = number("ARFANHISTORY1_RUN") == 1
var picker = Picker(entries: entries, query: query, config: config, level: .detect(environment), now: time(nil),
                    canDelete: number("ARFANHISTORY1_DELETE") == 1,
                    canRun: canRun, notice: notice, row: number("ARFANHISTORY1_ROW"))
var keys = KeyReader { terminal.byte($0) }
var outcome = Outcome.open
picker.resize(terminalRows: terminal.size.rows)
terminal.draw(picker.lines(width: terminal.size.columns))

while outcome == .open {
    if let key = keys.next() { outcome = picker.handle(key) }
    if terminal.interrupted { outcome = .cancelled }
    if terminal.takeResize() { picker.resize(terminalRows: terminal.size.rows) }
    // With more keys waiting, such as a held arrow, skip straight to the latest state.
    if outcome == .open, !terminal.hasInput { terminal.draw(picker.lines(width: terminal.size.columns)) }
}
if case .delete(let id, let row) = outcome {
    // The plugin deletes, then opens the picker again over this panel to say how it went.
    terminal.close(keepingPanel: true)
    print("\(id)\n\(row)\n\(picker.query)")
    exit(3)
}
terminal.close()
switch outcome {
case .edit(let id): print(canRun ? "edit \(id)" : "\(id)")
case .run(let id): print("run \(id)")
default: exit(1)
}
exit(0)
