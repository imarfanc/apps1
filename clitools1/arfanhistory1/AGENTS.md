# arfanhistory1

Follow [the clitools1 guide](../AGENTS.md). Read [README.md](README.md) for behavior and the file map.

- local only: no network, sync, accounts, background process, telemetry or history file of its own.
- picking never runs a command. the plugin must not call `accept-line` or `eval`.
- the picker prints only an event number. the plugin looks the command up in zsh, so its text is never re-encoded.
- `src/main.swift` and `shell/arfanhistory.zsh` share the input format and the exit codes. change them together.
- the cursor must end where zsh left it, or the prompt repaints in the wrong place.
- read one byte at a time. keys typed after Enter belong to zsh.
- never read real history or source the plugin into a live shell while testing. use `--demo` and `--selftest`.
