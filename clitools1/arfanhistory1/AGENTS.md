# arfanhistory1

Follow [the clitools1 guide](../AGENTS.md). Read [README.md](README.md) for behavior and the file map.

- local only: no network, sync, accounts, background process, telemetry or history file of its own.
- only Enter runs a command, and only through `zle accept-line`. Tab must never run one. never use `eval`, or run anything the picker prints.
- the picker prints only an action and an event number. the plugin checks both. the plugin looks the command up in zsh, so its text is never re-encoded.
- `src/main.swift` and `shell/arfanhistory1.zsh` share the input format and the exit codes. change them together.
- the name is `arfanhistory1` everywhere. keep `shell/arfanhistory.zsh`, the `build/arfanhistory` link, the old config path and the two old variables working.
- deleting must leave every other command alone. rehearse before touching the shell's list, change the file before memory, and never let the panel claim more than what happened. run the `delete` tests in every saving mode.
- never use `fc -AI` or `fc -W` on the user's history file. they rewrite it whole and make up times.
- default colors are theme roles, never fixed numbers.
- never show a time zsh made up. see "ages" in the README before changing `parseTimes` or the plugin's startup window.
- keep `data/config.sample.yaml`, the defaults in `src/config.swift` and the README table the same. a test compares the first two. `build.sh` builds the sample into the picker.
- keep both columns when a time is unknown. an empty column says less than `--`.
- never overwrite the user's config, and create it only at the usual path.
- a broken or missing config file must never stop the picker from opening.
- the cursor must end where zsh left it, or the prompt repaints in the wrong place.
- read one byte at a time. keys typed after Enter belong to zsh.
- in the plugin, keep `$( … )` to one plain line and put the rest in a function. zsh parses that text again under the user's options, where `#` is not a comment by default.
- keep shell options out of `demo/zshrc`. test them in `test_shell_options`.
- never read real history or source the plugin into a live shell while testing. use `--demo` and `--selftest`.
