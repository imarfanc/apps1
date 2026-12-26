# ArfanMenu3

A macOS menu bar app with the same features as Menu1 — MiddleClick, SuperKey, DockClick, trackpad gestures, hot corners, and script shortcuts — behind a settings interface built from local HTML pages in a `WKWebView` rather than SwiftUI.

Three web surfaces carry the interface, each on a real AppKit container so the translucency and materials are the system's own:

- **Popover** — left-click the Menu Bar Icon. Display and sound levels with each app's volume, feature switches, pinned shortcuts, a default browser switcher with links to the Preset Shortcuts pages, and status, each tab grouped under labels, with a row of icon-only buttons into the window above Restart and Quit.
- **Window** — from the Popover, the Menu Panel, or ⌘,. One window with three sections, each with its own grouped sidebar:
  - **Settings** — feature pages including Finder, plus startup, permissions, statistics, and About, whose app icon can be dragged into System Settings to allow a permission (see [Permissions](#permissions)).
  - **Preset Shortcuts** — four pages the app already knows how to do: launch groups of apps, quit what is running, survey every window's position and size, and pick the default web browser.
  - **Custom Shortcuts** — the script library, grouped by category with counts and a search field, and an editor split into five tabs — Shortcut, Appearance, Hotkey, Script, Last run — for the scripts you wrote. The editor saves itself, so there is no Save button. Scripts are syntax-highlighted for Zsh, AppleScript, and Python.
- **Quick Panel** — a summoned search grid for running any shortcut by keyboard.
- **App Launcher** — a Spotlight-style search for your apps, with pins. See [App Launcher](#app-launcher).
- **App Palette** — a small row of buttons for shortcuts and menu items beside every window of the apps you choose. See [App Palette](#app-palette).
- **Screenshots** — shoot an area or a window, then mark it up. See [Screenshots](#screenshots).
- **Clipboard History** — everything you copy, kept on this Mac, to search and paste again: a shelf along the bottom, a column on the left or right, or a window in the middle. See [Clipboard History](#clipboard-history).

The tools strip along the bottom of the sidebar switches sections: seven icon-only buttons — Settings, Preset Shortcuts, Custom Shortcuts, Quick Panel, App Launcher, Screenshot, Clipboard History — with the section you are in disabled rather than left out.

Right-click the Menu Bar Icon for the Menu Panel: Settings, feature toggles, pinned shortcuts, the Custom Shortcuts submenu, the two shortcut sections, Launch at Login, Hide Dock Icon, Feedback…, Restart, and Quit. See [Feedback](#feedback).

ArfanMenu3 can stay out of the Dock entirely — set **Dock icon** to **Never** and the menu bar becomes the only way in. The other choices are **Always** and **While a window is open**, the default.

ArfanMenu3 runs beside Menu1: separate bundle id (`io.github.imarfanc.arfanmenu3`), separate settings, separate `~/Library/Application Support/io.github.imarfanc.arfanmenu3/`, and its own settings store. It does not read Menu1's data.

## App Launcher

Press **⌥Space**, or choose **Open App Launcher…** in the Menu Panel, for a search field over every
installed app: the ones you pinned first, then **Applications**, then **Other** (utilities). It opens on
the screen with the pointer and leaves the app you were in at the front, so closing it puts you back
where you were.

Type to filter. A match on the start of the name comes first, then the start of any word, the initials
(`vsc` for Visual Studio Code), anywhere in the name, and finally the letters in order (`tmnl`). Among
equal matches, the apps you open from the App Launcher often and recently come first. A localized app also
answers to its file name.

| Key | Does |
| --- | --- |
| Arrows, Tab | Move the selection (left and right move the text cursor in List layout) |
| Return | Open the app, or bring it forward with a new window if it has none |
| ⌘Return | Show the app in Finder |
| ⌘1 – ⌘9 | Open the first nine apps shown |
| ⌘P | Pin or unpin the selected app |
| ⌥⌘← ⌥⌘→ | Move a pinned app earlier or later |
| ⌘⇧H | Hide the app from the App Launcher |
| ⌘L | Switch between Grid and List |
| ⌘, | Open Settings › App Launcher |
| Escape | Clear the search, then close |

Pinned apps start unassigned, under **Pinned**. Assign one to a category to show it in that section, above
**Pinned**: **first**, **second** and **third** to start with. Rename, reorder, add and remove categories in
**Settings › App Launcher › Apps**, where each pin also picks its category. An empty category stays out of
sight, and removing one leaves its apps unassigned.

Right-click an app for the same actions, and a pin to move it to a category or remove it from one; drag pinned apps, in the App Launcher or in Settings, to reorder them. Dropped on a pin in another section of the App Launcher, an app joins that section. **Settings › App Launcher** sets
the hotkey, the layout, icon size, background material and appearance, and lists pinned and hidden apps;
**Sort by name** puts the pins back in name order.
To open it with ⌘Space, first turn off Spotlight's shortcut in System Settings › Keyboard › Keyboard
Shortcuts › Spotlight, then record ⌘Space there. The global hotkey needs Accessibility permission, like
every ArfanMenu3 hotkey.

Apps are found in `/Applications`, `/System/Applications`, `~/Applications` (two folders deep) and
`/System/Library/CoreServices/Applications`, plus Finder, and the folders are read again each time the
App Launcher opens. What you open is counted on this Mac, for ranking, and left out of settings backups.

## Bundled CLI

Run the bundled Swift client while ArfanMenu3 is running. Relaunch once after upgrading from an
older build. For a local build, substitute `build` for `/Applications`. Use `"$cli" --help`
for syntax. Results are JSON (`--json` is optional for reads); errors are JSON on stderr
with a nonzero exit. The socket response limit is 16 MiB.

**Privacy:** the private local Unix socket checks the peer UID in both directions. Any
process running as your user can issue these commands, including fetching an individual
clipboard item or requesting the screenshot picker. Explicit selectors prevent accidents,
not access by other same-user processes. There is no general WebKit bridge, script,
hotkey or launcher usage-history access. Avoid logging CLI output or running content
commands in recorded terminals.

### Launcher CLI

```sh
cli=/Applications/ArfanMenu3.app/Contents/MacOS/arfanmenu
"$cli" launcher inspect --json
```

Wait for `launcher.scanned` to be true. Use the returned top-level `revision`, app IDs from
`launcher.apps` and existing category IDs from `launcher.categories`. The app list reflects the
last launcher scan. The response also includes ordered `launcher.pins` and `launcher.hidden`.
For example, save this as `plan.json`, substituting the revision and IDs from your inspection.

```json
{
  "version": 1,
  "expectedRevision": "replace-with-current-revision",
  "pins": [
    {"id": "com.apple.Notes", "categoryID": "first"},
    {"id": "com.apple.Terminal", "categoryID": "second"}
  ]
}
```

```sh
"$cli" launcher apply plan.json --dry-run
"$cli" launcher apply plan.json
"$cli" launcher inspect --json
```

Use `-` in place of a filename to read stdin (1 MiB maximum). Omit `categoryID` to keep the
current assignment, or pass JSON `null` to unassign. New pins append in request order.
Existing pins retain their positions. Only pins change. Plans with duplicate, hidden or
unindexed apps, unknown categories, stale revisions, or more than 200 resulting pins fail
as a whole. Supply 1–200 entries per request. Category creation and removal stay in Settings.

Both modes return JSON with `changes` (before and after), `dryRun`, current `revision` and
`plannedRevision`. Check the preview before applying and compare the resulting revision with
a fresh inspection. Reapplying unchanged rows with the latest revision yields no changes.
Errors exit nonzero with JSON `code` and `message` on stderr. After a stale revision or a
transport failure, inspect again before planning a retry.

For immediate, single edits (no revision check or preview), use:

```sh
"$cli" launcher pin APP_ID          # or unpin, hide, unhide
"$cli" launcher move APP_ID 0       # zero-based position in all pins
"$cli" launcher assign APP_ID CATEGORY_ID
"$cli" launcher unassign APP_ID
"$cli" launcher sort                # by app name
```

These return a fresh launcher inspection. Hiding does not remove a pin; unhide before
pinning a hidden app. Use `apply` above for atomic batches with stale-state protection.

### Open Settings from the CLI

```sh
"$cli" settings open                 # last Settings page
"$cli" settings open app-palette
"$cli" settings open app-switcher
"$cli" settings open quick-panel
"$cli" settings open screenshots
"$cli" settings open clipboard
```

These bring the native Settings window forward. The JSON `route` acknowledges navigation;
this does not open the tools themselves, take a screenshot or read clipboard content.

### App Palette CLI

```sh
"$cli" palette inspect
"$cli" palette enable com.rokartur.rscode
"$cli" palette add-divider com.rokartur.rscode
"$cli" palette add-action com.rokartur.rscode 'Command Palette' command 'cmd+shift+p'
"$cli" palette add-spacer com.rokartur.rscode
"$cli" palette remove com.rokartur.rscode ITEM_ID
"$cli" palette disable com.rokartur.rscode
```

Use the bundle ID, not the display name (RSCode here). IDs match case-insensitively.
Enabling a new app requires it in the launcher's index and adds its bundled preset or
the generic actions (64 apps maximum). Disable keeps the entry; re-enable preserves
custom actions and placement. Responses list configured apps, enabled flags and action
counts, not shortcut bindings. `apps[].items` lists stable `id` and `kind` values in
layout order; `kind` is `shortcut`, `menuItem`, `divider` or `spacer`. `actionCount` counts
shortcut and menu item buttons. A visible palette requires Accessibility and at least one
button. Menu item buttons are added in Settings, not by the CLI.

Add commands append to a configured app, even if disabled. `add-action` takes a title
(1–64 characters), an available SF Symbol name, and a preset-style chord: one or more
modifiers (`cmd`, `shift`, `ctrl`, `option`) followed by a named key, joined with `+`.
Use the returned `itemID` or an exact ID from that app's inspection, not an index or
title, to remove any kind of item. Each palette holds at most 24 items including
decorations. Invalid edits don't change settings. Reorder in the Actions editor.

### Clipboard History CLI

```sh
"$cli" clipboard inspect             # enabled, watching and total count
"$cli" clipboard list                # newest first, including Trash
"$cli" clipboard get UUID            # sensitive: prints selected text or file paths
"$cli" clipboard copy UUID           # replaces the clipboard, never pastes
"$cli" clipboard pin UUID            # or unpin, trash, restore
```

Use an exact item ID from `list`. Rows contain only ID, kind, copy time (Unix ms),
pin and Trash flags. Reads query saved/in-memory history, not the current pasteboard;
stopping monitoring doesn't erase it. `get` does not export images; use `copy` for
those. Copy uses the app's normal write path, moves the item to the front and restores
it from Trash. Trash is reversible for up to 30 days. No bulk clear or permanent delete.

### Screenshots CLI

```sh
"$cli" screenshots inspect           # permission, options and session flags only
"$cli" screenshots take --interactive
"$cli" screenshots reveal last       # select this session's last saved file in Finder
"$cli" screenshots reveal folder     # open the configured destination
```

Inspection returns no images, paths or recent selections. `take` needs existing Screen
Recording permission and an idle screenshot UI. It requests the normal picker; choose
the target there or cancel. Success acknowledges the request, not a saved file. Normal
save, timer and clipboard preferences apply. No unattended capture, directory listing
or arbitrary path argument. `last` fails rather than opening the folder if unavailable.

## App volume

The Popover's first tab, **Sound & display**, sets a volume for each app on its own. The **Volume**
card holds the Mac's own volume and, under it, the apps you have adjusted, and
**Add an app** shows the apps that hold a sound connection right now,
with a dot on the ones playing; click one to give it its own slider, then turn it down or mute it.
An app that has never opened a sound connection cannot be adjusted, so it is not offered.

Each app keeps its volume by bundle id. While ArfanMenu3 is running, it applies whenever the app plays,
after it quits or the Mac restarts, until you press × beside it, which puts it back at 100%. If
ArfanMenu3 quits, every app is heard at its normal volume again. The slider is perceptual:
halfway is about half as loud. Apps at 100% are left alone entirely.

It needs macOS 14.2 or later. The first time an app is turned down, macOS asks to let ArfanMenu3
record system audio; that is how it takes the app's sound and plays it back quieter. The sound stays
on the Mac and is never recorded. If the request was declined, the tab shows **Allow System Audio
Recording**, which opens System Settings › Privacy & Security › Screen & System Audio Recording. A
turned-down app plays through the current output device; when that changes, ArfanMenu3 follows it.

## MiddleClick

**Settings › Mouse › MiddleClick** turns a physical three-finger press into a middle click.
Your fingers can rest at an angle. If two are already steady, the third can land just before the
click. All three must touch the glass. Try the **Test pad** on the Mouse page.

A swipe or a two- or four-finger press stays a normal click. MiddleClick pauses while macOS
three-finger drag is on.

## SuperKey

In **Settings › Keyboard › SuperKey**, turn on SuperKey and choose Caps Lock or Fn. ArfanMenu3
checks the key automatically. Hold it with another key to send ⌃⌥⇧⌘ with that key. A tap on
Caps Lock alone still toggles capitals.

## Trackpad gestures

**Settings › Trackpad** lists three- and four-finger swipes in four directions, a five-finger
**Pinch** and **Spread**, and two-finger **edge swipes**: left from the right edge, right from the
left edge, down from the top edge and up from the bottom edge. Each runs a keyboard shortcut, one of
your script shortcuts, the Quick Panel, the App Launcher or App Switcher. The pinch, the spread and the
edge swipes start off with nothing assigned: turn one on and choose what it runs.

A pinch or spread is the five fingers closing on, or opening from, the point between them, with that
point staying put. Five fingers moving together are a swipe, so they run neither, and the fingers
left on the trackpad as a pinch lifts never count as a three- or four-finger swipe.

An edge swipe starts with both fingers landing within a tenth of the trackpad of an edge and moves away
from it. Two fingers are also how you scroll, so a scroll that starts anywhere else never counts, even
when it reaches an edge, and neither do fingers that slide to an edge before the second one lands, or
two left behind by a three-finger touch.

A row warns when its shortcut is already taken: by another enabled gesture with the same finger count,
by any gesture when one of them is a pinch, a spread or an edge swipe, or by a script shortcut's hotkey.
Rows also say when macOS uses the same motion for one of its own gestures: **Apps** (Launchpad before
macOS 26) for the pinch, **Show Desktop** for the spread, **Notification Center** for the swipe from the
right edge, and **Swipe between pages** for the left and right edges. ArfanMenu3 cannot stop macOS's
gesture, so both run; turn it off in System Settings › Trackpad › More Gestures to use the motion only
here. ArfanMenu3 reads those settings and never changes them.

Click a row's shortcut to record a new one. While it says **Type shortcut…**, macOS's own keyboard
shortcuts are paused, so the ones macOS keeps for itself can be recorded too, such as ⌃← and ⌃→
(Mission Control's Move left a space and Move right a space). Every shortcut field in ArfanMenu3 works
this way. They come back as soon as the recording stops: on a recorded key, Escape, closing the window,
switching to another app, or quitting. Pausing them needs Accessibility permission; without it macOS
still takes those keys and nothing is recorded.

A gesture sends its shortcut exactly as the keyboard would, so one of macOS's own shortcuts runs just
as if you pressed it: a gesture on ⌃← or ⌃→ moves a Space, and one on ⌘Space opens Spotlight. macOS
takes the chord, and the front app never gets it. The row says when its shortcut is one of macOS's.
ArfanMenu3 reads those keyboard settings and never changes them.

A gesture that sends a keyboard shortcut needs Accessibility permission. Made without it, the gesture
sends nothing and macOS asks for the permission instead, at most once every five minutes.

## Function keys

**Settings › Keyboard › Function keys** puts an action on any of F1 through F12, from the same picker Hot
Corners, gestures and Menu Bar Items use, with a switch on each row. A key that is off is not touched, and
remembers its action. A key that is on runs its action for the key alone and does not reach the front app; ⌘F5 and other chords stay free. A saved hotkey on the bare
key keeps it: the key refuses to turn on, and the row says why. This needs Accessibility permission.

How the key gets here depends on a macOS setting, **Use F1, F2, etc. keys as standard function keys**
(System Settings › Keyboard › Keyboard Shortcuts › Function Keys):

- **On:** press the key alone to run its action. Fn with the key still does brightness and sound.
- **Off, as a Mac ships:** the top row does brightness and sound, so hold Fn with the key. An option on the
  tab runs the actions on F1, F2 and F7–F12 from the brightness, media and sound keys in those places, in
  place of what they do. It cannot tell keyboards apart, so dedicated media keys on another keyboard count too.
  F3 to F6 still need Fn. With Fn as the SuperKey, Fn with a function key is a Hyper chord and runs no action.

macOS's own shortcuts on a function key, such as Show Desktop on F11, may run as well; the row says when
one is on. Turn it off in Keyboard Shortcuts. Actions do not run in password fields, where macOS hides keys
from every app.

## Import & Export

**Settings › Import & Export** saves settings to a file and reads them back, as **JSON** or **YAML**:
pick the format at the top of the page. A YAML file says what it is first, then lists each part's
settings under a comment naming the part. Export takes the parts you tick, all of them to start with:

| Part | Holds |
| --- | --- |
| App Palette | The apps it is on for, their actions, and where it sits |
| App Switcher | Pins, exclusions, placement, appearance and hotkey |
| App Launcher | Pins, categories, hidden apps, layout and hotkey |
| Shortcuts | Custom Shortcuts (the Shortcut Library), the Quick Panel hotkey and Launch Groups |
| Mouse, keyboard and trackpad | MiddleClick, SuperKey, window cycling, DockClick, gestures, Hot Corners and function keys |
| Everything else | Appearance, Menu Bar Items, Dock icon, screen tints, app volumes, screenshots and startup |
| Usage statistics | The totals on the Statistics page and the time kept awake |

Import reads either format, by the file's extension or, failing that, its first character. It checks
the whole file first, each value against the setting it is for, and a file with any problem changes
nothing: the page says what was wrong, down to the YAML line. A good file replaces only the parts it
holds, after asking, then ArfanMenu3 restarts. Files exported by 1.6.0 and earlier, from About › Settings
backup, still import, and replace everything they held as they always did; they leave your usage
statistics alone. Window positions, the App Switcher background image, Finder's own column setting
and what the App Launcher has opened stay on this Mac.

## App Palette

App Palette puts a small translucent panel of buttons beside every window of the apps you turn it on
for, near the traffic lights. Each button sends that app a keyboard shortcut or runs one of its menu bar
items: the window comes forward, then the shortcut or menu item acts on it. The palette follows its window as it moves and resizes, frame by frame
while you drag it, hides while the window is minimized, in full screen or in another Space, and goes
when the window closes. Turn on **Hide while dragging** to put it away during a drag instead and show
it where the window lands. The last thing on each palette is the app's window count: click it to
bring the app's next window forward, in layout order (left to right, then top to bottom). Turn off
**Window count** to hide it. **Start gap** sets the space between the traffic-light corner and the
palette, down the window's edge or in along its top.

Right-click a palette's background or count for its menu: **Next Window**; this app's **Side** and
**Show**; every app's **Start Gap**, **Window Count** and **Hide While Dragging**; **Edit Actions…**,
**Turn Off** for this app, **All Settings…**, and **Quit** and **Restart** ArfanMenu3.

Turn it on per app in **Settings › App Palette › Apps**, with **Add apps…** or one of the presets. An
app starts with its preset's actions:

| App | Actions |
| --- | --- |
| Finder | New Window ⌘N, New Folder ⇧⌘N, New Tab ⌘T, Go to Folder ⇧⌘G, Hide ⌘H, Close Window ⌘W |
| Google Chrome | New Tab ⌘T, New Window ⌘N, New Incognito Window ⇧⌘N, Reopen Closed Tab ⇧⌘T, Hide ⌘H, Quit ⌘Q |
| ChatGPT, Claude | New Chat ⌘N, Settings ⌘,, Hide ⌘H, Quit ⌘Q |
| Cursor | New File ⌘N, New Window ⇧⌘N, Quick Open ⌘P, Command Palette ⇧⌘P, Toggle Sidebar ⌘B, Hide ⌘H, Quit ⌘Q |
| Any other app | Hide ⌘H, Quit ⌘Q, New ⌘N, New ⇧⌘N |

Finder cannot be quit, so its preset closes the window instead. **Actions** edits an app's list: record
a shortcut to add one, rename it, change its SF Symbol, drag to reorder, remove, or **Reset to preset**.
Each action can also send a shortcut of its own on a **right-click** or a **middle-click**. Right-click
an action that has none to open the palette's menu instead.

**Pick menu item…** makes a button from the app's own menus, so a command without a shortcut can be one.
It lists the items with their path, such as View > Appearance > Zen Mode, and their shortcut, and has a
search box. The new button has the item's name and a symbol guessed from it. Click its path to pick
another item. It can also send shortcuts on a right-click and a middle-click.

- The app must be open for its menus to be read. If it isn't, the picker says so and offers to open it.
- The Apple menu, Services and separators are left out. Submenus that fill in when opened, such as Open
  Recent, may be incomplete. Reading stops after about 4 seconds, and the picker says if it stopped early.
- A click finds the item by its exact path of names, and runs it without opening the menu. If the item is
  missing or turned off, nothing runs and a small message says why.
- **Names that change**: a Show Sidebar button works only while the item is called Show Sidebar. Once it
  says Hide Sidebar, a click says it isn't there. Use the item's shortcut if it has one, or add both.
  Changing the app's language changes the names too.
- **Two items with the same path**, such as Finder's Option-key versions of Eject, can't be told apart. The
  picker shows them but doesn't let you pick them. If a second one appears later, a click runs neither.
- ArfanMenu3 1.5 and earlier can't read settings or a backup that hold a menu item button.

Select an app by its labelled icon (Tab or arrow keys to focus, Space or Return to choose).
**Add divider** draws a line between groups. **Add spacer** leaves one blank button slot
(26 points). Neither accepts clicks. Use the arrows or drag to move an item; **Remove**
deletes it. Older settings and backups without `kind` load as shortcuts in their original
order with the same IDs and right/middle-click bindings.

Single-app edits save immediately. To share one layout, choose the source app first, then
**Select multiple** and pick additional apps. Edit the draft or keep the source layout as-is.
**Apply to selected…** shows all destinations and warns when their layouts differ. Only
**Replace layouts** writes the shared list, including the source. Cancel or Escape in the
confirmation dialog discards the draft. Each app keeps its enabled state, side and display;
unselected apps are untouched.

**Placement & look** sets every app's side, **Left** (a column down the window's left edge, the
default) or **Top** (a row above the title bar), and whether buttons show **Icons**, **Text**, or
**Icons and text**. An
app can keep its own side and display on its Actions tab. With no room beside the window, against
a screen edge or the menu bar, the palette moves just inside it, clear of the traffic lights.

The presets are YAML files in `Resources/AppPalettePresets/`, one per app, with `default.yaml` for
every other app. Each action is a `title`, an SF Symbol name in `symbol`, and `keys` such as
`shift+cmd+n`, with optional `rightClick` and `middleClick` chords; a new file there is a new preset. App Palette needs Accessibility permission, to see
other apps' windows, send them keys and run their menu items.

## App Switcher

App Switcher was called App Palette up to 1.6.0. Its settings, pins, statistics, background image and
any gesture, corner or menu that opened it carry over under the new name.

In **Settings › App Switcher › Appearance › Placement**, set the distance from the chosen edge
and the distance from the Start or End edge independently (0–64 points). For example, Top + Start
uses top and left; Right + End uses right and bottom. Center keeps the switcher centered and uses
the second distance as a minimum gap at both ends. Both distances inherit your previous setting.

Drag a pinned app onto another pinned app to move it there, on the switcher or in
**Settings › App Switcher › Apps**. Drag files or folders onto an app icon to open them with that app, like the Dock.
The icon highlights as a drop target; missing apps and empty space do not accept
drops. Multiple items are sent together, and a pinned app can launch to receive
them. Each app decides how to handle the items: ArfanTerminal1 opens terminals in the
dropped folders or files' parent folders and prefills its file-opening command.

Hover an icon to see its app name in a native Dock-style label. Right-click
the switcher's padding, separator, or count to open its settings menu: Sort
windows, Visibility, Edge, Alignment, Background, Icon size, App count, Hover usage, All
settings, Quit ArfanMenu3, and Restart ArfanMenu3. Icon clicks retain their
configured actions and app menus. An app's menu has **Quit**, which lets the app ask about unsaved
work, and **Force Quit…**, which asks you first and then ends the app at once.

Enable optional **RAM**, **CPU**, **Disk activity**, and **Network activity** in
**Hover usage**, or **Settings > App Switcher > Appearance > Hover usage**.
Each is off by default. Readings update about every two seconds while the label
is visible and include the app and its child processes; detached or shared
helpers may be excluded. CPU uses 100% per core. Disk shows read/write rates,
not storage space; network shows TCP/UDP receive/send rates. Rates initially
show **Measuring…**, inaccessible counters show **Unavailable**, and closed
pinned apps show **Not running**. Sampling stops when the label closes.

Choose **Background > Choose image…** or **Image URL…**, or open
**Settings > App Switcher > Appearance > Custom image**. Image URLs must
use HTTPS. Selected images are saved locally and work offline; switching to
a translucent material keeps the image available for later use, until you
choose **Remove**. Images are limited to 25 MB and normalized to at most
2400 pixels on the longer side. The saved image and its source live in
`AppSwitcher/background.plist` under the app's Application Support
directory. Existing switcher backgrounds and other saved settings are
preserved.

### Center switcher

A stand-in for ⌘Tab, off by default: turn it on in **Settings › App Switcher › Center switcher**. Hold
**Option** and press **Tab** to show App Switcher's apps, large, in the middle of the screen with the
pointer: the same apps in the same order, pins and exclusions included. It starts on the app you used
before this one, so a quick Option-Tab flips between the last two.

| While holding the key | Does |
|---|---|
| Tab or → | Moves to the next app |
| Shift-Tab or ← | Moves to the app before |
| ` (the key above Tab) | Moves through the highlighted app's windows; Shift-` goes back |
| ↓ / ↑ | Moves into the window row / back to the apps |
| Let go, or Return | Switches to the highlighted window, or to the app with all its windows |
| Esc | Closes without switching |
| Click an app or a window | Switches to it |

Pressing Option-` with nothing open starts on the front app's next window, like ⌘`. A pinned app that is
not open is opened when chosen.

**Show windows** (on) puts windows under the icons, in the order chosen in **Settings › App Switcher ›
Clicks & windows › Window order › Sort windows** (App order, Name or Layout order), the same order as
App Switcher's app menu. Option-` with nothing open starts on the window after the one in front, in
that order. Minimized windows are marked. Windows in other Spaces are listed only when they are full
screen, as in App Switcher's app menu, and only with **Full-screen windows** on.

| Setting | Choices |
|---|---|
| **Show windows as** | **Previews** (default): a picture of each window over its name. Pictures need Screen Recording permission, which the switcher never asks for; without it each preview shows the app's icon. **Text list**: names only, in compact rows |
| **Windows shown** | **Highlighted app only** (default), or **Every app**. With Every app, a Text list goes in a column under each app's icon (six rows, then "+N more"; the highlighted app's column scrolls as ` moves). When the columns would be narrower than 100 points or the screen too short, that opening shows the highlighted app's list instead. Previews go in one row grouped by app, the highlighted app's group bright and the rest dimmed |
| **` goes through every app's windows** | On (default): with Every app, ` goes on from one app's last window to the next app's first (Shift-` back), in row order, skipping apps with no windows and wrapping at the ends; the app it reaches becomes the highlighted one. Off, or with Highlighted app only, ` stays within the highlighted app |
| **App icon size** | 48–160 points, 96 to start; icons shrink when many apps are open |
| **Window size** | Width of each preview, 120–320 points, 176 to start. No effect with Text list |

Every app's windows are read after the panel is up, one app at a time from the highlighted one onward,
and pictures arrive in the background, the highlighted app's first, at most 60 per opening.

**Hold key** can be Option (default), Control or Command. Command takes over macOS's own ⌘Tab while
the center switcher is on and gives it back when you turn it off or quit ArfanMenu3; with Show windows on
it also takes ⌘` from Window cycling. It uses App Switcher's appearance and background, works with the edge switcher off, and
needs Accessibility permission.

While Command holds ⌘Tab, macOS's own ⌘Tab comes back whenever macOS Secure Input is on (see below). If
ArfanMenu3 crashes or is force-quit while holding it, a small helper process it starts for this (a
second **ArfanMenu3** in Activity Monitor, with no window or Dock icon) turns ⌘Tab back on at once; the
next launch checks again.

**When Option-Tab does nothing.** macOS **Secure Input** hides every key press from other apps while a
password box has focus, and some apps leave it on by mistake, most often **loginwindow** after the screen
was locked or the Mac woke. While it is on, the center switcher and every keyboard shortcut in ArfanMenu3
do nothing, with no error from macOS. ArfanMenu3 checks twice a second and shows a **Needs attention** note
at the top of the Popover (and on the Home Page and the Center switcher tab) naming the app that holds it:

| Held by | Do this |
|---|---|
| loginwindow | Lock the screen with ⌃⌘Q (Control-Command-Q), then unlock it |
| Terminal, iTerm or another app | Close its password prompts, turn off **Secure Keyboard Entry** in its app menu, or quit it |

If the note instead says the center switcher could not start listening for Tab, restart ArfanMenu3; if
that doesn't help, remove ArfanMenu3 from System Settings › Privacy & Security › Accessibility with the −
button, add it again, and restart it.

## Clipboard History

A simpler take on Paste (pasteapp.io): no folders, no cloud, no phone or iPad app. ArfanMenu3 looks at
the clipboard twice a second and keeps what you copy — text, code, links (with the page title when the app
gives one), pictures, files and colours — with the app it came from and when. Press **⇧⌘V** (change it on
**Settings › Clipboard**), click the clipboard button beside Quick Panel, App Launcher and Screenshot, or put
the **Clipboard History** action on a Hot Corner, gesture, Menu Bar Item or F-key.

| Key | Does |
|---|---|
| Type | Search everything copied |
| Arrows | Pick a card (← → on the shelf, ↑ ↓ in a column, all four in the window) |
| Return, or a double-click | Paste it into the app you were in (or only copy it, if Return pastes is off) |
| ⌘1 – ⌘9 | Paste one of the first nine |
| Space | Show it larger |
| ⌘P | Pin or unpin: pinned items stay first and are never dropped |
| ⌘C | Copy it without closing |
| ⌫ | Delete it (with the search empty) |
| Escape | Clear the search, then close |

The chips along the top show only Text (code too), Links, Images, Files, Colours or Pinned. Right-click a
card for the same actions.

**Settings › Clipboard** turns it on or off, records the hotkey, picks where it appears (Bottom, Left,
Right or Window), and whether Return pastes. **How each item looks** has a live preview: card size,
header colour (each app's own, one per kind, or none), corners, text lines, and whether the app icon, the
time, the details line and the ⌘1–9 numbers show. **What is kept**: how many items (200 to start; pinned
ones don't count), whether old ones are forgotten after a day, a week, 30 or 90 days, apps whose copies
are never kept, and Clear History.

Nothing leaves the Mac. The history is in `~/Library/Application Support/io.github.imarfanc.arfanmenu3/Clipboard/`
(`history.json` and an `images` folder); Import & Export carries the settings but never the history.
Anything an app marks as private (password managers do) is never kept, and Keychain Access, 1Password,
Bitwarden and Passwords are ignored to start with. Pasting needs the Accessibility permission ArfanMenu3
already asks for. ⇧⌘V is also Paste and Match Style in many apps; record another hotkey to give it back.
The defaults are at the top of `ClipboardOptions` in `Sources/Features/Clipboard/ClipboardModels.swift`,
and how often it looks and the size limits at the top of `ClipboardHistory.swift`.

## Screenshots

Record a hotkey in **Settings › Screenshots**, or press **Take Screenshot** there, or put the **Take
Screenshot** action on a Hot Corner, gesture, Menu Bar Item or F-key. A dimmed layer covers every display:

| Do this | To |
|---|---|
| Drag | Pick an area |
| Click | Take the whole display |
| Space | Switch between picking an area and picking a window |
| Click a window (after Space) | Take that window |
| S | Switch between picking an area and a scrolling capture; with an area chosen (L or P), start a scrolling capture of it |
| Drag (after S), then scroll | Take a scrolling capture: see below |
| L | Bring back the last area shot; again for the one before. Return or **Done** shoots it |
| P | Precise, on or off: a dragged area stays with handles to move and resize it (arrow keys move it, Shift by 10), then Return or **Done** |
| T | Timer, on or off: the shot is taken after a countdown, which Escape stops |
| Escape or right-click | Close without a shot |

The shot, at the display's own pixels with the pointer left out, is copied to the clipboard and shown as a
card in the bottom-right corner. While the pointer is on it, ✕ and **Copy** above **Save** appear; while
it is away, a small ring in its corner counts down the seconds until it leaves. It becomes a file, named like
`ArfanMenu3-Screenshot-26.11.08 at 03.01.04.png` on the Desktop (or the folder you choose), when you click
Save, or when the card leaves: by itself after six seconds unless the pointer is on it, through ✕, or by
dragging it into another app. Copy on the card puts it on the clipboard and makes no file. Click the card
to open the editor; closing the editor saves the shot too, unless you copied it or threw it away.

The editor has Crop (first, on its own; a finished crop has handles to resize it or move it), Pen, Arrow
(a filled arrow that widens from a thin tail to a broad head), Box and Text in five colours, Undo, a red
Trash button (⌘⌫), Show in Finder, Save and Copy (with a soft tick). Under the picture it shows the file's
name, its size in pixels and its size on disk.

### Scrolling capture

For anything taller than the screen: a long web page, a chat, a document. Open the picker, press **S**,
and drag over the part that scrolls. The rest of the screen dims, an orange dashed frame stays around the
area, and a bar appears under it. Now scroll the content as you normally would (the frame lets the
scrolling through to the app). ArfanMenu3 shoots the area about ten times a second and joins the pieces
into one tall picture; the strip beside the area shows it growing and the bar counts how tall it is.

| Do this | To |
|---|---|
| Scroll down, slowly | Add to the picture |
| Return, **Done**, or the screenshot hotkey again | Keep the picture: it is saved, copied and shown in the card like any shot |
| Escape or **Cancel** | Throw it away |

Each new piece is lined up with the last one, and only the rows that scrolled into view are added. The
line-up compares an outline of each piece (where text and shapes have edges) with a little tolerance, an
approach taken from the open-source ScrollSnap and written afresh: a picture behind the text (as in
ArfanTerminal1), a blinking cursor or a still sidebar does not stop it, yet lines that differ only in a
number still line up exactly. Parts that do not move at all (a sticky header, a toolbar, a footer) are kept
once, at the top and at the bottom, and the right edge is left out so an overlay scroll bar does not spoil
it. If you scroll too far at once, or upward, the bar says "Scroll back a little" and that stretch is
skipped until the next piece lines up again. Video or animation filling the area can stop pieces from
lining up, and so can a jump that lands inside one big solid block, where every position looks the same:
that piece is skipped rather than guessed. A still picture behind scrolling text shows joins in the
picture; the text itself is joined cleanly. Only the capture's own frame, bar and strip are left out of
the pieces, so ArfanMenu3's own windows can be captured too.
A picture can be up to 16,384 pixels tall (about 8,000 points on a Retina display). How often it shoots,
that limit, the ignored edge and the strip's width are at the top of
`Sources/Features/Screenshots/ScrollingCapture.swift`; the joining, and its tolerances, are at the top of
`ScrollingStitcher.swift` beside it, tested by the self-test with made-up pages (including text over a
still picture with a blinking cursor).

The Screenshots Page changes each of these:

| Setting | Choices | Default |
|---|---|---|
| File name | Any text. `{date}` is year.month.day (26.11.08), `{time}` is hour.minute.second (03.01.04), `{app}` is the app the shot shows. A name already taken gets (2), (3) and so on | `ArfanMenu3-Screenshot-{date} at {time}` |
| Format | PNG, JPEG, HEIC or TIFF. JPEG and HEIC are smaller and put a window's see-through corners on white | PNG |
| Card size | Small (up to 160 × 110 points), Medium (220 × 150) or Large (320 × 220) | Medium |
| Card position | The bottom-left or bottom-right corner of the display the pointer is on | Right |
| Card stays for | 3, 6, 10 or 30 seconds, 1 minute, or until you close it. It always stays while the pointer is on it | 6 seconds |
| Save each shot | When I save it or the card goes, or Right away (as soon as it is taken) | When I save it or the card goes |
| Copy also saves | Whether Copy on the card or in the editor saves the shot too | Off |
| Copy each shot | Put every shot on the clipboard as it is taken | On |
| When you click ✕ | Keep the shot (saving it if it wasn't yet), throw it away (a saved file goes to the Trash; Finder's Put Back restores it), or ask each time | Keep the shot |
| Sounds | Four, each with **Play** and its own switch: Shot (a soft two-note chime), Copy (a quiet tick), Save (two notes going up, on Save), Discard (two notes going down, when a shot is thrown away) | All on |
| Last areas | How many areas L goes through, newest first: Off or 1–10. Kept on this Mac only; Import & Export leaves them out | 3 |
| Timer | How long T waits: 3, 5, 10, 15 or 30 seconds | 5 seconds |

The defaults, with what each one means, are at the top of `ScreenshotOptions` in
`Sources/Features/Screenshots/ScreenshotModels.swift`. The chime is made in code, not read from a file:
its two notes, length, fade and volume are at the top of `ScreenshotSound.swift` beside it. **Import &
Export** carries these settings under Everything else.

The editor has a pen, an arrow, a box, text and a crop, drawn in red, with Undo (⌘Z). **Copy** (⌘C) puts
the edited shot on the clipboard, and **Save** (⌘S) writes it beside the first as `… edited`, in the
chosen format; neither changes the first file. Escape closes it.

macOS keeps ⌘⇧3, ⌘⇧4 and ⌘⇧5 and sees them before any app. To use one of them here, turn it off in
System Settings › Keyboard › Keyboard Shortcuts › Screenshots first; **Open Keyboard Settings…** on the
Screenshots Page goes straight to Keyboard. Taking a shot needs **Screen
Recording** permission; macOS reads it only at launch, so restart ArfanMenu3 after turning it on.

## Feedback

Right-click the Menu Bar Icon and choose **Feedback…** (or press **Feedback…** in Settings › About, or choose **ArfanMenu3 › Feedback…** or **Help › Send Feedback…** in the menu bar while an ArfanMenu3 window is in front) for a small window with a message box, an optional name, and **Send** (⌘Return). Feedback is **public**: the window says so, and anyone can read it at **View Public Feedback**. A message can be up to 4,000 characters and a name up to 100. The window says whether it was sent, or what went wrong in plain words (offline, too many in a minute, too many today), and keeps the text when it fails. Pressing Send again on the same text reuses the message's id, so a retry that the server already received is not posted twice. Closing the window keeps a half-written message for next time.

Messages go to cf4's **Mac App Feedback** (`cf4/APPS/app_feedback1`, admins read and remove them there under ArfanMenu3), at the address in `Resources/Feedback.yaml`, a commented file bundled into the app. Only an `https://` address is used; leave it empty to build a copy that cannot send feedback. The window sends only `{id, message, name}` when you press Send: no usage counts, settings or anything else. Code: `Sources/Features/Feedback/` (`FeedbackService.swift` builds the request and reads the reply; `FeedbackWindow.swift` is the window).

## Finder column widths

Enable **Settings > Finder > Auto-adjust column widths**, or **Fit Finder columns** in the Popover. On macOS 26.1 or later, this controls Finder’s native **Resize columns to fit filenames** option. Switch Finder to column view with ⌘3. Finder adjusts widths as you navigate across all Finder windows, without synthetic mouse clicks, title polling, or Accessibility permission.

The feature starts off and remembers your choice. Leaving it unused preserves any existing Finder preference. Once enabled through ArfanMenu3, turning it off restores the setting Finder had before, including after an app restart. If you untick the option in Finder while the feature is on, ArfanMenu3 enables it again the next time its settings change. Finder stores the native setting, so fitting continues while ArfanMenu3 is closed. Narrow windows can still leave long filenames truncated. Older macOS versions show an unsupported-version message and do not attempt mouse automation.

## Build

From `macos1/arfanmenu3` on macOS 14 or newer with Apple Command Line Tools:

```sh
./build.sh                 # build/ArfanMenu3.app for this Mac
./build.sh --run           # build and open
./build.sh --selftest      # separate test app under build/tests/
./build.sh --release       # optimized build
./build.sh --release --run # optimized build and open
./build.sh --install       # install or update, then open the installed app
./build.sh --install-only  # install or update without opening
./build.sh --zip           # build both optimized ZIPs in build/release/
./build.sh --zip-arm       # only ArfanMenu3-<version>-arm64.zip (Apple silicon)
./build.sh --zip-x86       # only ArfanMenu3-<version>-x86_64.zip (Intel)
./preview/preview.sh       # optional local browser preview with sample data
```

The app uses Apple frameworks and local web resources. It builds without downloading dependencies.
The Swift compiler runs in Swift 5 language mode for the existing callback-based engines.
Run tests in a graphical login session with `uv` available for the Python shortcut test.
When Node is on PATH the build also runs all `tests/*.test.cjs` checks.

Both install commands build an optimized app when the installed copy is missing or older.
They also replace an equal version if the app or CLI fails signature or signer verification.
A newer version stays in place. A matching, correctly signed version skips the build.
Use `--release --run` to try source changes at the same version. Set `APPLICATIONS_DIR` to target
an existing folder instead of `/Applications`. Quit and reopen the app after replacing a running copy.

Each ZIP is unpacked to verify the signature and executable architecture before publication.
To install manually, unzip the archive for your Mac and drag `ArfanMenu3.app` into Applications.
ZIPs default to ad hoc signing and are not notarized, so macOS may block them on another Mac.

## Debug Page

The Debug Page in Settings shows what the input engines see. It is hidden unless turned on, and the
change applies at the next launch:

```sh
defaults write io.github.imarfanc.arfanmenu3 debug -bool true
```

Up to 1.4.5 this was `debug: true` in `config.yaml` in Application Support; 1.5.0 carries that over
once and removes the file.

## Permissions

ArfanMenu3 needs **Accessibility** (System Settings → Privacy & Security → Accessibility) to read trackpad gestures, send key presses, record shortcuts macOS keeps for itself, and control windows, App Palette's included. Features stay inactive until it is granted, and recover on their own once it is. Running a shortcut that talks to another app may also prompt for **Automation**. Turning an app down in the Sound & display tab asks for **System Audio Recording** (see App volume above). Screenshots need **Screen Recording** (see Screenshots above).

To add ArfanMenu3 to one of those lists, open **Settings › About**, press **Open** beside Screen & System Audio Recording or Accessibility in the Permissions card, and drag the big app icon at the top of About into the list System Settings shows. macOS asks for your Mac password, then lists ArfanMenu3 with its switch on. The icon carries the app itself, as a drag from Finder does (`QuietWebView.armAppDrag` in `Sources/Windows/WebContent.swift`, started by the page's `app.dragIcon` request).

### Keeping permissions across rebuilds

Normal builds, runs and installs sign the bundled CLI first, then the app, with the same
persistent keychain identity. The script prints the selected certificate and checks both signatures
and identifiers. It tries **ArfanMenu3 Local Signing**, then the older **t1 Local Signing**.
An explicit `SIGN_IDENTITY` (exact certificate name or full SHA-1 fingerprint) overrides discovery.
Missing or ambiguous identities stop the build. Local builds reject `SIGN_IDENTITY=-`.
Self-tests and ZIPs explicitly report ad hoc signing by default and accept an identity override.

On a new Mac, use Keychain Access to create a dedicated self-signed Code Signing identity
named **ArfanMenu3 Local Signing** in the login keychain, or select an existing code-signing
identity. Keep the same certificate and key across builds. No change to system trust is required.
Run `security find-identity -p codesigning` without `-v` to include local self-signed identities.
Run builds in your login session with keychain access. If macOS asks, confirm the named key and
`/usr/bin/codesign` before authorizing its use.

After switching from ad hoc signing or changing certificates, grant Accessibility once for
`/Applications/ArfanMenu3.app` and reauthorize other features as needed. Recreating a certificate
with the same name changes its identity. Compare `codesign -d -r- /Applications/ArfanMenu3.app`
between builds to check the designated requirement. The local certificate identifies builds on
this Mac and does not provide distribution trust or notarization.

Local statistics stay on this Mac. This build has no automatic crash reporting or usage analytics.
The Feedback window sends your message to a public page only when you press Send (see [Feedback](#feedback)).

## License

MIT. See `LICENSE`.

