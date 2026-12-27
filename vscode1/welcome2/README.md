# welcome2

In RSCode, run **Extensions: Install from VSIX…** and select
the newest VSIX in `release/`. Open a new empty window or run **Welcome 2: Show**
from the Command Palette. No settings changes are needed.

- **Open Folder** runs the native **File > Open Folder…** action.
- **recents** reopens local folders and saved `.code-workspace` files. Hover
  over a shortened path to see the full path that will open.
- Use the pin beside an item to move it to **pinned**. Unpin it to return it
  to its original place by last-opened time. Tab or Shift+Tab moves between
  buttons. Enter or Space activates the focused button.

## Settings

Select **Settings** on the page or search for `@ext:local.welcome` in the
editor settings. Changes apply immediately.

| Setting | Default | Effect |
| --- | --- | --- |
| `welcome2.timeGroups` | Last half hour, Today, Yesterday, This week, This month, Older | Sets the order, labels and time ranges below **recents**. |
| `welcome2.fontFamily` | `Avenir Next` | One installed family name. Falls back to Avenir and the editor interface font. |
| `welcome2.fontWeight` | `300` | Base weight from 100 to 900. |
| `welcome2.fontSize` | `14` | Base text size in pixels. |
| `welcome2.shortenHome` | `true` | Shows the home folder as `~`, as in `~/Documents/GitHub/apps1`. |
| `welcome2.pageTitle` | `welcome` | Main heading inside the page. |
| `welcome2.pinnedTitle` | `pinned` | Heading above pins. |
| `welcome2.recentsTitle` | `recents` | Heading above time groups. |
| `welcome2.showPinned` | `true` | Turn off to hide pins. They stay saved and out of recents. |
| `welcome2.maxRecents` | `0` | Show the newest N unpinned entries across all groups. Zero shows all. |
| `welcome2.pageWidth` | `540` | Maximum width in pixels. The page shrinks to fit narrow windows. |

### Custom time groups

Copy this example into `settings.json`, merging the property into an existing
settings object if necessary.

```json
{
  "welcome2.timeGroups": [
    { "label": "Just opened", "range": "minutes", "amount": 15 },
    { "label": "Last two hours", "range": "hours", "amount": 2 },
    { "label": "Earlier today", "range": "today" },
    { "label": "Yesterday", "range": "yesterday" },
    { "label": "Past seven days", "range": "days", "amount": 7 },
    { "label": "Rest of this month", "range": "thisMonth" },
    { "label": "Archive", "range": "older" }
  ]
}
```

Each item goes in the first matching group. Empty groups disappear. Move
**Today** above rolling groups to give it priority. For example, at 12:05 am
the example above puts a folder opened at 11:55 pm in **Just opened**.

- `minutes`, `hours` and `days` take a positive integer `amount`. A rolling day
  is 24 hours. At the exact cutoff the item moves to the next matching group.
- `today`, `yesterday`, `thisWeek` and `thisMonth` use local calendar boundaries.
  Weeks start on Monday. Omit `amount` for these groups.
- Put `older` last to name the catch-all. Leave it out to use **Older**.
  An empty or invalid list restores the default groups.

Groups update at the next cutoff or local midnight, on returning to the page,
and within 30 seconds of a system clock change while visible.

## Behavior and limits

At startup the extension opens only in a single empty editor group without a
folder or workspace. It can replace a lone active, clean, unpinned English
**Welcome** tab with unknown input, as reported by RSCode. Other layouts,
localized titles and different tab representations may leave stock Welcome
in place. The stock page can appear briefly during startup.

The stable extension API provides no recent list, and RSCode 1.151.0 exposed
no usable history reader in testing. History starts with windows observed
after installation. Each distinct normalized local path has one record in
the profile's extension storage (`local.welcome/recents`). Pin markers live
separately in `local.welcome/pins`. Pinning never changes the history record.
Other windows pick up both kinds of changes when the page becomes visible or
the window regains focus.
Order follows activation or folder changes, newest first. Restored windows
can move up. Aliases and different path casing can appear separately.

A saved workspace counts once, without listing its roots. Standalone files,
remote locations and untitled workspaces are skipped. Moved or deleted paths
can remain. Clearing the editor's Open Recent list does not clear these
records. To reset both lists, close the editor and remove only this
extension's `recents` and `pins` directories from its global storage.

Targets desktop RSCode and compatible VS Code hosts (^1.110.0).
Run `npm ci`, `npm test` and `npm run package` here to rebuild.

## Extension metadata

Edit `metadata.jsonc` in this folder. The `prefix` appears before the display name in the Extensions list. Use `""` to remove it. Run `npm run package` here to update the manifest and build this extension. Install the new VSIX from `release/` and reload the editor.
