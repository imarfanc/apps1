# arfanhistory1

An Up Arrow history picker for zsh. It opens under the prompt, filters as you type, and runs the command you choose or puts it back on the prompt to edit. Nothing leaves the Mac.

```text
demo % line
 arfanhistory1 0.1.0
  15   3mo  git log --oneline --graph --all
  11    --  echo "café, 日本語 and 🎉 all line up"
▌ 10    1d  for n in 1 2 3; do↵  echo "line $n"↵done
 / line         3/16  ⏎ run  tab edit  ^d delete  esc cancel
 │ for n in 1 2 3; do
 │   echo "line $n"
 │ done
```

- the newest match is at the bottom.
- the first column is how many commands back it is.
- the second is how long ago it ran. `--` means zsh doesn't know.
- the program, its flags and quoted text each have a color. letters that match the filter stand out.
- below the filter is the selected command in full, with its own lines and indentation. long lines wrap.
- the panel opens to fit the matches and grows when there are more. it doesn't shrink while you filter, so nothing jumps.
- a narrow window drops the version and the numbers, then the ages. a short one drops the preview, then the header.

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
| ⏎ | run the command |
| tab | put the command on the prompt to edit, without running it |
| ⌃D, then y | delete the selected command from the history |
| esc, ⌃C, ⌃G | close and leave the prompt as it was |

- ⏎ runs the command as if you had typed it: it joins the history, and tools that watch the prompt see it. it runs all lines of a multi-line command.
- with no match, ⏎ and tab do nothing.
- what you had typed becomes the first filter.
- repeated commands show once.
- in a multi-line command, ↑ moves the cursor as usual.
- on the prompt, ⌃P still steps through history one command at a time.

## deleting

⌃D turns the row red and asks. Only y deletes. Any other key, or a paste, keeps it. The panel then says what really happened.

- it deletes every copy of that exact command, since repeats show as one row. the question says how many.
- it goes from this shell and from `$HISTFILE`. there is no undo.
- every other line of the file stays exactly as it was. it uses zsh's own lock, and swaps the new file in whole.
- commands this shell had yet to save are saved at the same time.
- if the file is busy or can't be changed, nothing is deleted anywhere.
- other open shells keep their copy until they close. one that runs without `append_history`, or that ran the command itself and has yet to save it, can write it back.
- zsh numbers the remaining commands again, so `%!` in a prompt jumps.
- Atuin and other tools keep their own history. this doesn't touch it.

## install

Not installed by default. Build it, then add this to `~/.zshrc`, after Atuin or anything else that binds ↑:

```zsh
source ~/Documents/GitHub/apps1/clitools1/arfanhistory1/shell/arfanhistory1.zsh
```

`shell/arfanhistory.zsh`, the name before the rename, still works.

After updating the plugin, shells already open keep the old one, where ⏎ still only edits. Run the same `source` line in each, or `exec zsh`.

Remove the line and open a new shell to go back.

## settings

The first time the picker opens, it saves its settings with their defaults to `~/.config/arfanhistory1/config.yaml`. After that the file is yours: it is never overwritten. Delete it to start over.

| setting | default | |
| --- | --- | --- |
| `height` | `24` | most commands to show, 1 to 100 |
| `preview` | `4` | lines of the selected command to show, 0 to 20. `0` turns it off |
| `numbers` | `true` | show how many commands back each one is |
| `ages` | `true` | show how long ago each command ran |
| `color` | `auto` | `never` turns color off |
| `number-color` | `dim` | the numbers |
| `age-color` | `blue` | the ages |
| `program-color` | `green` | the program in a command |
| `flag-color` | `cyan` | flags such as `--all` |
| `string-color` | `magenta` | quoted text |
| `match-color` | `red` | letters that match the filter |
| `selected-color` | `blue` | background of the selected row |
| `selected-text-color` | `auto` | text of the selected row. `auto` is the theme's background |

- colors are a name such as `blue`, `bright-blue`, `default` or `dim`, or a number from 0 to 255.
- changes apply the next time you press ↑.
- a line with a mistake keeps its default, and the panel says which line. `./build/arfanhistory1 --check-config` lists every mistake and the path it read.
- if the file can't be created, the picker still opens with the defaults, and the panel says why.
- a window always keeps 3 lines free, down to one command, so a tall panel shrinks to fit.
- `XDG_CONFIG_HOME` moves the folder. `ARFANHISTORY1_CONFIG` names a file, if exported. that file is never created for you.
- `ARFANHISTORY1_CONFIG=my.yaml ./build.sh --demo` tries a file in the demo.

### themes

Every default is one of the terminal's 16 theme colors, so the panel follows the theme.

- in Rex, names and 0 to 15 follow the light or dark theme you picked. 16 to 255 are fixed, unless **Use Extended Theme Palette** is on for that theme.
- Rex's **Improve Text Contrast**, **Bold Text Uses Bright Colors** and **Force Theme Palette for Text** also change what you see.
- the selected row is reversed, so its text is the theme's background color. set `selected-text-color` to choose your own.

### from the old name

- settings in `~/.config/arfanhistory/config.yaml` are copied over the first time the picker opens. the old file stays, and is no longer read.
- a file you never changed is replaced by the new defaults instead, because its colors were fixed ones that ignore the theme.
- if the copy can't be made, the old settings still apply.
- `ARFANHISTORY_CONFIG` and `ARFANHISTORY_BIN` still work. the new names win.

A color the terminal can't show falls back to its default. With `NO_COLOR`, or a terminal without color, the selected row is reversed instead.

## ages

- commands run since this shell started always have a time. older ones have one only if zsh saved it.
- **if you mostly see `--`**, zsh isn't saving times, which is its default. add `setopt extended_history` to `~/.zshrc`. commands from then on keep theirs. older ones stay `--`, since the time was never saved.
- for a command saved without a time, zsh reports the moment it loaded the history file. the plugin spots those and shows `--`.
- a command that ran in another tab while this shell was starting can also show `--`.
- after reloading a history file by hand with `fc -R` or `fc -p`, commands without a time show the age of the reload. nothing tells them apart.

## limits

- it shows what zsh has in memory, up to `HISTSIZE`. commands from other open tabs appear only with `share_history`.
- no folder, exit code or duration, since zsh doesn't expose them.
- in a short window, opening it near the bottom scrolls the screen up a few lines.

## test

`./build.sh --selftest` runs unit tests, then drives real zsh shells through a pseudo-terminal with fake history.

## files

- `shell/arfanhistory1.zsh`: the ↑ binding, what happens to the prompt, and deleting
- `shell/arfanhistory.zsh`: loads it under the old name
- `src/main.swift`: input, output and exit codes
- `src/version.swift`: the name and version, for the header and `--version`
- `src/history.swift`: reading records and filtering
- `src/history_file.swift`: deleting from a history file
- `src/picker.swift`: the panel
- `src/config.swift`: settings and the look they give
- `src/components/`: `color`, `keys`, `shell_text`, `terminal` and `text`, usable in other tools
- `data/config.sample.yaml`: every setting, with its default. it is built into the picker
- `demo/`: fake history and the throwaway shell's settings
- `tests/`: unit and pseudo-terminal tests
