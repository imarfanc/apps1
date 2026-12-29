# explorer2

Two extra trees for VSRustium and VS Code, plus **Reveal in Explorer** icons in
the built-in Source Control. It replaces the separate Reveal Changed File
extension: uninstall `local.reveal-changed-file` so they do not clash.

- **EXPLORER 2**, in the Explorer sidebar: your files.
- **CHANGES 2**, in Source Control: your Git changes as folders.

Click a folder once to open it, again to open everything inside it, and a third
time to close it all. "Open everything" skips `.git` and `node_modules` and
stops at 500 folders. Folder icons come from the `icons 2` theme.

Both views use a custom tree. Click below the rows to clear the selection.
Right-click a local HTML, SVG, PDF or supported image file and choose **Open
in Browser** to open it in the default browser. Select up to ten files at once.
Dragging also offers shell-quoted paths as text. The receiving app decides
whether to accept them. For Ardia, use the menu if a drop does nothing.

## Options

To change the defaults that ship with Explorer 2, edit `defaults.jsonc`
in the extension source. Comments beside each option list its choices. Run
`npm run package` from this folder, install the new VSIX and reload the editor.
Packaging checks all nine values and updates the defaults in `package.json`
automatically. If a value is already set in your personal file, remove that
key to inherit the new source default.

Choose **More Actions (…) → Open Options** in EXPLORER 2 or CHANGES 2,
including their Activity Bar copies. You can also run **Explorer 2: Open Options**
from the Command Palette. Running it again brings the same editor tab forward.

The page shows the current editor settings. Changes save immediately to
**User** settings. **Reset** removes just that user value, so the editor
supplies the default again. Changes made in Settings or settings.json also
appear in the open tab.

A workspace or folder override takes precedence. Its control is read-only here.
Use **Edit in Settings** and select the scope shown to change the override.
This also applies when Git’s linked Open File setting has an override.
**Open in Settings** shows the extension settings in the editor’s Settings UI.

Choose **Edit Defaults** to open your personal `defaults.json` in the editor.
Save it to update all settings that have no explicit user or workspace value.
Use **Reset** on a setting to remove its user value and use your default.
The file lives in the extension's storage for this editor and survives updates.
Remove a key to inherit its bundled default. Invalid edits leave the last
valid values active for the current session. The setting names and allowed
values are listed below. Use JSON booleans `true` and `false` for switches.

| Explorer 2 setting | What it does | Default |
| --- | --- | --- |
| `explorer2.confirmDelete` | Ask before moving files or folders to the Trash | on |
| `explorer2.filesInActivityBar` | Give EXPLORER 2 its own Activity Bar entry | on |
| `explorer2.changesInActivityBar` | Give CHANGES 2 its own Activity Bar entry | on |
| `explorer2.filesActivityBarIcon` | `folder`, `tree` or `layers` | `folder` |
| `explorer2.changesActivityBarIcon` | `branch`, `diff` or `history` | `branch` |

The [Reveal Changed File](#reveal-changed-file) section below lists the other
settings. In each picker, use the arrow keys to change the selection.

## EXPLORER 2

- Right-click a file's editor tab and choose **Reveal in Explorer 2** to select
  that file, even on an inactive tab. This always uses Explorer 2 regardless
  of the Reveal Changed File destination.
- Right-click for new file, new folder, rename, move to Trash, copy path and
  Reveal in Finder. F2 renames, Cmd+Backspace moves to the Trash.
  Set `explorer2.confirmDelete` to `false` to skip confirmation for both actions.
- Names can include folders: `a/b/new.txt`.
- Drag to move files. Files dragged in from outside the workspace are copied.
  Nothing is ever overwritten.
- `files.exclude` is respected.
- Files and folders that Git ignores are dimmed and italic, with everything
  inside them. Git's own rules apply, so a tracked file is never dimmed.
- Click the empty space below the rows to clear the selection. The open editor
  stays as it is. With nothing selected, new files go in the workspace folder.
- Click previews a file, double-click keeps it open, Option-click opens it to
  the side. Cmd-click and Shift-click select several.
- Keys: arrows, Home, End, Page Up and Page Down move, with Shift to select.
  Left and Right close and open folders. Space previews, Enter opens, Cmd+A
  selects all, Escape clears, Shift+F10 opens the menu, and typing a name jumps
  to it. F2 and Cmd+Backspace act on the row with the outline.

This tree is drawn by the extension (`lib/webtree.js` and `media/tree.js`),
because VS Code's own trees cannot do italics or clear their selection. So:

- Its file icons come from `icons 2`. With another icon theme, files get a plain icon.
- Files dragged in from Finder are copied by their contents, up to 100 MB at a
  time, so dates and permissions are not kept.
- VS Code's own list features, such as Find in the tree, sticky folders and
  `workbench.list` settings, do not apply to it.

## CHANGES 2

- **All**, **Staged** and **Changes** at the top choose what is listed.
- Each file shows its status: M modified, A added, D deleted, R renamed,
  C copied, U untracked, T type changed, ! conflict.
- Use **+** to stage files or folders, **−** to unstage, and **Discard** to
  discard unstaged changes. The eye reveals a file or folder in your chosen tree.
  You can also drag between Staged Changes and Changes.
- Commit asks for a message, then runs Git's own commit command.
- Discard confirms the original list of files. If a selected change disappears
  or changes Git status during a refresh before confirmation, the operation
  stops. New files appearing inside a selected folder are excluded.

## Refresh

The refresh buttons report in the status bar at the bottom of the window:
**refreshing…**, then **refreshed at** and the time for five seconds, even if
nothing changed. It waits for Git, or for the folders to be read. If that fails,
**refresh failed** and the reason stay until you refresh again. Hover it for the
full reason.

## Activity bar

Both trees have their own Activity Bar entry. The defaults are the numbered
folder and the branch. Choose a preview under **Explorer 2 icon** or
**Changes 2 icon** to change either independently. Each design has its own
Activity Bar position, so you may need to drag a new icon into place once.
There is no need to drag the views
there, and a dragged view would get the plain Explorer or Source Control icon.
If you already dragged one, run **Explorer 2: Put Dragged Views Back** from the
Command Palette.

In each view, open **More Actions (…)** and choose **Show or Hide EXPLORER 2
in the Activity Bar** or **Show or Hide CHANGES 2 in the Activity Bar**.
Each command toggles only its own entry.

## Reveal Changed File

- Each changed file and folder in Changes 2 and Source Control gets an icon
  that highlights it in the tree selected under **Reveal in**. Explorer 2
  uses its dedicated shortcut when enabled, or its embedded view when hidden.
  For a deleted file it shows the
  closest folder that still exists. With several rows selected, it shows the first.
- **Shift+Space** on a folder in the built-in Explorer opens it, then expands
  everything inside, then collapses it. It stops at 200 folders and skips `.git`
  and `node_modules`. It borrows the clipboard for a moment, so a copied image
  or file (not text) can be lost.

| Setting | What it does | Default |
| --- | --- | --- |
| `revealChangedFile.destination` | `explorer` (built-in) or `explorer2` | `explorer` |
| `revealChangedFile.icon` | `files`, `folder-opened`, `list-tree`, `target`, `location` or `eye` | `eye` |
| `revealChangedFile.showOnFolders` | Also show the icon on folder rows in tree view | on |
| `revealChangedFile.hideOpenFileIcon` | Hide Git's own Open File icon. Kept opposite to `git.showInlineOpenFileAction` | off |

## Develop

Edit `metadata.jsonc` here to change this extension's prefix, display name,
description, version and labels. Use the same prefix as Icons 2 to keep
the entries together. Packaging updates this extension's manifest only.

    npm test
    npm run package

Install the result, then reload the window:

    rscode --install-extension "release/explorer-2-$(node -p 'require("./package.json").version').vsix"

To go back, install `release/explorer-2-0.8.3.vsix` with `--force`.

### Measure tree switching

With Chrome installed and `playwright-core` available to Node, run
`node scripts/bench-switch.js release/explorer-2-0.8.2.vsix` and repeat with
the new VSIX. Omit the path to test the checkout. Use trusted local builds only.

The benchmark runs the tree providers and their pages in headless Chrome
with a simulated editor bridge, 1,000 temporary files and 100 Git changes.
It reports median time to layout over 15 runs after two warmups for a new
Explorer 2 page, a return from Changes 2 and revealing a file. This includes
message transport and layout, excluding editor startup and screen painting.
Retaining a page uses more memory while hidden and avoids recreating its
document on each switch. Hidden tree changes are applied when shown.
