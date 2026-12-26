# clitools1

Small command-line tools. Each one lives in its own folder and builds without the others.

Check the tool's own `AGENTS.md` before editing it. `arfanhistory1/` is the working example of everything below.

## layout

```text
clitools1/
  <tool><n>/              lowercase, with a generation number: arfanhistory1
    AGENTS.md             rules an agent must not break
    README.md             what it does, keys or options, how to install
    build.sh              the only entry point: build, demo, test
    .gitignore            /build/
    src/
      main.swift          arguments, input, output, exit codes
      version.swift       the name and version, kept in one place
      <feature>.swift     what only this tool does
      components/         parts another tool could use
    shell/                shell plugins and completions, if any
    data/                 words and a sample config as YAML, if any
    demo/                 fake input for trying it safely, if useful
    tests/                unit tests, and tests of the built tool
    build/                output, never committed
```

- use lowercase names for folders and source files. `AGENTS.md` and `README.md` keep their usual names.
- make only the folders the tool needs.
- before adding a folder, look for one the file already belongs in.

## components

- name a component for what it is: `keys.swift`, `terminal.swift`, `text.swift`.
- it must build by itself, with no mention of the tool around it. `--selftest` checks this.
- decisions about this tool stay in `src/`, outside `components/`.
- copy a component into the next tool. don't link between tool folders.

## code

- default to Swift and the system libraries, with no package manager. use another language when the job calls for it, and say why in the README.
- import `Darwin` instead of `Foundation` when a tool must start instantly.
- send results to stdout and messages to stderr. give each outcome its own exit code.
- keep private text out of process arguments. send it through a pipe.
- leave the terminal as you found it after success, cancel, errors and signals.
- escape text from outside before drawing it.
- keep controls and columns still while content changes, and never wrap or scroll sideways.
- respect `NO_COLOR`. don't rely on color alone.
- use the terminal's 16 theme colors by default. in Rex, 16 to 255 don't follow the theme.

## build.sh

- `./build.sh` builds `build/<tool>`.
- `./build.sh --demo` tries it with fake data in a temporary folder.
- `./build.sh --selftest` builds it and runs every test.
- it works from any folder, treats warnings as errors and exits nonzero on failure.
- install only when asked. never edit shell startup files from a script.

## tests

- keep logic apart from the terminal, so unit tests can call it directly.
- test the built tool the way a person uses it. for keys and screens, use a pseudo-terminal.
- use fake data, a temporary home and a clean environment. never read or change real history, settings or accounts.
- test shell plugins with the shell's default options, and set no options in the demo that could hide a problem.
- run independent tests at the same time, and timing tests alone. give each one a time limit.
- report automated checks separately from what you tried by hand.

## docs

- short lists, one idea per line.
- README: what it does, try it, keys or options, install and remove, limits, file map.
- AGENTS: only rules the code can't show by itself.

## a new tool

1. make `<tool>1/` with `src/main.swift`, `build.sh`, `.gitignore`, `README.md` and `AGENTS.md`.
2. copy `build.sh` from `arfanhistory1/`, change `name` and drop what doesn't apply.
3. copy the components you need.
4. write the tests with the feature.
5. run `./build.sh --selftest`, then try it by hand.
