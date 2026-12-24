# Explorer 2

Two extra trees for VSRustium and VS Code, plus **Reveal in Explorer** icons in
the built-in Source Control. It replaces the separate Reveal Changed File
extension: uninstall `local.reveal-changed-file` so they do not clash.

- **EXPLORER 2**, in the Explorer sidebar: your files.
- **CHANGES 2**, in Source Control: your Git changes as folders.

Click a folder once to open it, again to open everything inside it, and a third
time to close it all. "Open everything" skips `.git` and `node_modules` and
stops at 500 folders. Folder icons come from the `icons 2` theme.

## EXPLORER 2

- Right-click for new file, new folder, rename, move to Trash, copy path and
  Reveal in Finder. F2 renames, Cmd+Backspace moves to the Trash.
- Names can include folders: `a/b/new.txt`.
- Drag to move files. Files dragged in from outside the workspace are copied.
  Nothing is ever overwritten.
- `files.exclude` is respected.

## CHANGES 2

- **All**, **Staged** and **Changes** at the top choose what is listed.
- Each file shows its status: M modified, A added, D deleted, R renamed,
  C copied, U untracked, T type changed, ! conflict.
- Click a file or folder to show its stage, unstage and discard buttons, or
  right-click any row. Groups always show theirs. (VSRustium keeps space for the
  buttons of every row that has them, which would cut off the file names.)
  You can also drag between Staged Changes and Changes.
- Commit asks for a message, then runs Git's own commit command.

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

- Each changed file and folder in the built-in Source Control list gets an icon
  that shows it in the built-in Explorer. For a deleted file it shows the
  closest folder that still exists. With several rows selected, it shows the first.
- **Shift+Space** on a folder in the built-in Explorer opens it, then expands
  everything inside, then collapses it. It stops at 200 folders and skips `.git`
  and `node_modules`. It borrows the clipboard for a moment, so a copied image
  or file (not text) can be lost.

| Setting | What it does | Default |
| --- | --- | --- |
| `revealChangedFile.icon` | `files`, `folder-opened`, `list-tree`, `target`, `location` or `eye` | `files` |
| `revealChangedFile.showOnFolders` | Also show the icon on folder rows in tree view | on |
| `revealChangedFile.hideOpenFileIcon` | Hide Git's own Open File icon. Kept opposite to `git.showInlineOpenFileAction` | off |

## Develop

    npm test
    npm run package

Install the result, then reload the window:

    /Applications/VSRustium.app/Contents/Resources/app/bin/code --install-extension release/explorer-2-0.4.0.vsix

To go back, install `release/explorer-2-0.2.0.vsix` with `--force`.
