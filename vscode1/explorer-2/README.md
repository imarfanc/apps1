# Explorer 2

Two extra trees for VSRustium and VS Code. The built-in Explorer and Source
Control stay as they are.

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

The refresh button in each title bar says **Refreshing…**, then **✓ Refreshed at**
and the time for five seconds, even if nothing changed. It waits for Git, or for
the folders to be read. If that fails, **✗ Refresh failed** and the reason stay
until you refresh again.

## Activity bar

Both trees also have their own activity bar entry: a folder for EXPLORER 2, a
square with plus and minus for CHANGES 2. There is no need to drag the views
there, and a dragged view would get the plain Explorer or Source Control icon.
If you already dragged one, run **Explorer 2: Put Dragged Views Back** from the
Command Palette.

Turn the entries off with `explorer2.filesInActivityBar` and
`explorer2.changesInActivityBar`.

## Develop

    npm test
    npm run package

Install the result, then reload the window:

    /Applications/VSRustium.app/Contents/Resources/app/bin/code --install-extension release/explorer-2-0.3.2.vsix

To go back, install `release/explorer-2-0.2.0.vsix` with `--force`.
