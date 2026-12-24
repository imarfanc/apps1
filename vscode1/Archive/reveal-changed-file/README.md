# Reveal changed file

Adds an icon on each changed file in Cursor's Source Control list. The icon is the leftmost one on that row. Click it and the Explorer sidebar opens with that file selected.

## Install

The install file is `release/reveal-changed-file-0.5.0.vsix`.

1. Open Cursor on the computer where you want the icon.
2. Open the Extensions panel.
3. Click the `...` menu at the top of that panel and choose **Install from VSIX...**
4. Pick `reveal-changed-file-0.5.0.vsix` from the `release/` folder.
5. Press `Cmd+Shift+P`, type `Reload Window`, and press Enter.

Hover a changed file. The new icon looks like two overlapping pages, the same mark as the Explorer sidebar. It sits to the left of Open, Discard, and Stage.

If Source Control is in tree view (the list/tree button at the top of the panel), folder rows get the same icon. Click it and the Explorer opens with that folder selected.

To install or force an update from a terminal:

```sh
cursor --install-extension ~/Documents/GitHub/apps1/vscode1/reveal-changed-file/release/reveal-changed-file-0.5.0.vsix --force
```

Then reload the window the same way. If the version in `package.json` changes, update the filename in the command.

## Cycle a folder with Shift+Space

Select a folder in the Explorer and press `Shift+Space`: first press opens it, second expands everything inside, third collapses everything. It skips the insides of `.git` and `node_modules`, and stops at 200 folders. It borrows the clipboard for a moment to learn which folder is selected, so copied images or files (not text) can be lost.

## Settings

Open Cursor's settings (`Cmd+,`) and search for **Reveal Changed File**. Changes take effect straight away.

| Setting | What it does | Choices | Default |
| --- | --- | --- | --- |
| Icon | Which picture the icon uses | `files` (two pages), `folder-opened`, `list-tree`, `target`, `location` (map pin), `eye` | `files` |
| Show On Folders | Also put the icon on folder rows in tree view | on / off | on |
| Hide Open File Icon | Hides Git's own **Open File** icon on changed files | on / off | off |

**Hide Open File Icon** is the same switch as Cursor's own **Git › Show Inline Open File Action**, the other way round. Ticking one changes the other, so either works. It's the only setting the extension ever changes on its own, and only when you tick or untick it.

A value the extension doesn't know (a typo in `settings.json`) falls back to the default icon, so the icon never disappears.

## Special cases

- **Deleted file:** it's no longer in the Explorer, so the icon shows the closest folder that still exists, and the status bar at the bottom says so for a few seconds.
- **File outside the open folders** (for example a repository Cursor found in a parent folder): a short message says the Explorer can't show it.
- **Several rows selected:** the first one is shown. The Explorer can highlight only one file at a time.
- **Hidden files:** a file hidden by the `files.exclude` setting can't be shown, because the Explorer leaves it out.

The icon only appears for Git. Other source control tools don't get it.

## Rebuild the install file

Do this after a change to `extension.js` or `package.json`. From this folder:

```sh
npx --yes @vscode/vsce package --allow-missing-repository --skip-license --out release/
```

That writes a new `.vsix` to `release/`. Install that file the same way as above. If the version in `package.json` changed, the file name changes with it.

## Turn it off

Open Extensions, search for Reveal Changed File, and choose Disable.
