# welcome2

In RSCode, run **Extensions: Install from VSIX…** and select
the newest VSIX in `release/`. Open a new empty window or run **Welcome 2: Show**
from the Command Palette. No settings changes are needed.

- **Open Folder** runs the native **File > Open Folder…** action.
- **recents** reopens local repo folders, other folders and saved
  `.code-workspace` files. Use Tab or Shift+Tab to move and Enter or Space to open.

## Behavior and limits

At startup the extension opens only in a single empty editor group without a
folder or workspace. It can replace a lone active, clean, unpinned English
**Welcome** tab with unknown input, as reported by RSCode. Other layouts,
localized titles and different tab representations may leave stock Welcome
in place. The stock page can appear briefly during startup.

The stable extension API provides no recent list, and RSCode 1.151.0 exposed
no usable history reader in testing. History starts with windows observed
after installation. Each distinct normalized local path has one record in
the profile's extension storage (`local.welcome/recents`). Other windows pick
up changes when the page becomes visible or the window regains focus.
Order follows activation or folder changes, newest first. Restored windows
can move up. Aliases and different path casing can appear separately.

A saved workspace counts once, without listing its roots. Standalone files,
remote locations and untitled workspaces are skipped. Moved or deleted paths
can remain. Clearing the editor's Open Recent list does not clear these
records. To reset them, close the editor and remove only the extension's
`recents` directory from its global storage.

Targets desktop RSCode and compatible VS Code hosts (^1.110.0).
Run `npm ci`, `npm test` and `npm run package` here to rebuild.

## Extension metadata

Edit `metadata.jsonc` in this folder. The `prefix` appears before the display name in the Extensions list. Use `""` to remove it. Run `npm run package` here to update the manifest and build this extension. Install the new VSIX from `release/` and reload the editor.
