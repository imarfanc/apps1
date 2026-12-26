import Darwin

// Exit codes the plugin relies on: 0 picked, 1 cancelled, 2 could not open.

func fail(_ message: String) -> Never {
    fputs("\(Tool.name): \(message)\n", stderr)
    exit(2)
}

func environment(_ name: String) -> String? { getenv(name).map { String(cString: $0) } }

let configPath = Config.path(environment)
let isNamedConfig = environment("ARFANHISTORY_CONFIG")?.isEmpty == false
var config = Config.load(configPath, isNamed: isNamedConfig)

switch Array(CommandLine.arguments.dropFirst()) {
case []: break
case ["--version"]:
    print(Tool.title)
    exit(0)
case ["--check-config"]:
    print(configPath ?? "no config path: HOME is not set")
    if let configPath, access(configPath, F_OK) != 0 { print("no file there yet, using the defaults") }
    for problem in config.problems { print(problem) }
    if config.problems.isEmpty { print("ok") }
    exit(config.problems.isEmpty ? 0 : 1)
default:
    fail("takes --check-config or --version. To use it, source shell/arfanhistory.zsh and press Up Arrow.")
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
// The usual config file appears on first use. A file the user named is theirs to create.
if let configPath, !isNamedConfig, let problem = Config.createIfMissing(configPath) { config.problems = [problem] }
var picker = Picker(entries: entries, query: query, config: config, level: .detect(environment), now: time(nil))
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
