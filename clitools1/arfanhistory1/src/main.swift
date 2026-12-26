import Darwin

// Exit codes the plugin relies on: 0 picked, 1 cancelled, 2 could not open.
let version = "0.1.0"

func fail(_ message: String) -> Never {
    fputs("arfanhistory: \(message)\n", stderr)
    exit(2)
}

if CommandLine.arguments.count > 1 {
    guard CommandLine.arguments == [CommandLine.arguments[0], "--version"] else {
        fail("takes no arguments. Source shell/arfanhistory.zsh and press Up Arrow.")
    }
    print("arfanhistory \(version)")
    exit(0)
}
guard isatty(STDIN_FILENO) == 0 else { fail("reads history from arfanhistory.zsh, not from the keyboard.") }

var input: [UInt8] = []
var chunk = [UInt8](repeating: 0, count: 1 << 16)
while true {
    let count = read(STDIN_FILENO, &chunk, chunk.count)
    if count > 0 { input += chunk[..<count] } else if count == 0 || errno != EINTR { break }
}
guard let (query, entries) = parseInput(input) else { fail("could not read the history sent by the plugin.") }
if entries.isEmpty { exit(1) }

guard let terminal = Terminal() else { fail("no terminal.") }
var picker = Picker(entries: entries, query: query, color: getenv("NO_COLOR") == nil)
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
terminal.close()
if case .picked(let id) = outcome {
    print(id)
    exit(0)
}
exit(1)
