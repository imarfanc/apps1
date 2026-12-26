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

## EXPLORER 2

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
  discard unstaged changes. The eye reveals a file or folder in Explorer.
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

Both trees also have their own activity bar entry: a folder for EXPLORER 2, a
square with plus and minus for CHANGES 2. There is no need to drag the views
there, and a dragged view would get the plain Explorer or Source Control icon.
If you already dragged one, run **Explorer 2: Put Dragged Views Back** from the
Command Palette.

Turn the entries off with `explorer2.filesInActivityBar` and
`explorer2.changesInActivityBar`.

## Reveal Changed File

- Each changed file and folder in Changes 2 and Source Control gets an icon
  that shows it in the built-in Explorer. For a deleted file it shows the
  closest folder that still exists. With several rows selected, it shows the first.
- **Shift+Space** on a folder in the built-in Explorer opens it, then expands
  everything inside, then collapses it. It stops at 200 folders and skips `.git`
  and `node_modules`. It borrows the clipboard for a moment, so a copied image
  or file (not text) can be lost.

| Setting | What it does | Default |
| --- | --- | --- |
| `revealChangedFile.icon` | `files`, `folder-opened`, `list-tree`, `target`, `location` or `eye` | `eye` |
| `revealChangedFile.showOnFolders` | Also show the icon on folder rows in tree view | on |
| `revealChangedFile.hideOpenFileIcon` | Hide Git's own Open File icon. Kept opposite to `git.showInlineOpenFileAction` | off |

## Develop

    npm test
    npm run package

Install the result, then reload the window:

    rscode --install-extension release/explorer-2-0.6.0.vsix

To go back, install `release/explorer-2-0.5.0.vsix` with `--force`.
