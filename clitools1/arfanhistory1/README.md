# arfanhistory1

An Up Arrow history picker for zsh. It opens under the prompt, filters as you type, and puts the command you choose back on the prompt to edit. Nothing leaves the Mac.

```text
demo % git

  13   git log --oneline --graph --all
  11   git switch main
   7 ▌ git diff --stat
   4   git status --short
 / git                                4/16  ⏎ edit  esc cancel
```

The newest match is at the bottom. The number is how many commands back it is. The panel keeps its height while you filter, so nothing jumps.

## try it

`./build.sh --demo` builds it and opens a throwaway zsh with fake history. Type `exit` to leave. Your own shell, history and settings are not used.

Needs macOS 14.5 and Apple's Swift 6 Command Line Tools.

## keys

| keys | |
| --- | --- |
| ↑ ↓, ⌃P ⌃N | older, newer |
| page up, page down | move by a panel |
| home, end | oldest, newest |
| any text | filter: every word must appear, in any order or case |
| ⌫, ⌃W, ⌃U | delete a letter, a word, everything |
| ⏎, tab | put the command on the prompt, without running it |
| esc, ⌃C, ⌃G, ⌃D | close and leave the prompt as it was |

- what you had typed becomes the first filter.
- repeated commands show once.
- in a multi-line command, ↑ moves the cursor as usual.
- on the prompt, ⌃P still steps through history one command at a time.

## install

Not installed by default. Build it, then add this to `~/.zshrc`, after Atuin or anything else that binds ↑:

```zsh
source ~/Documents/GitHub/apps1/clitools1/arfanhistory1/shell/arfanhistory.zsh
```

Remove the line and open a new shell to go back.

## limits

- it shows what zsh has in memory, up to `HISTSIZE`. commands from other open tabs appear only with `share_history`.
- no folder, exit code or duration, since zsh doesn't record them.
- in a short window, opening it near the bottom scrolls the screen up a few lines.

## test

`./build.sh --selftest` runs unit tests, then drives real zsh shells through a pseudo-terminal with fake history.

## files

- `shell/arfanhistory.zsh`: the ↑ binding, and what happens to the prompt
- `src/main.swift`: input, output and exit codes
- `src/history.swift`: reading records and filtering
- `src/picker.swift`: the panel
- `src/components/`: `keys`, `terminal` and `text`, usable in other tools
- `demo/`: fake history and the throwaway shell's settings
- `tests/`: unit and pseudo-terminal tests
