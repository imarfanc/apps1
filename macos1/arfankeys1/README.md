# ArfanKeys1

An on-screen keyboard for macOS. It floats over every app, never takes the
keyboard focus, and types into whatever you were working in. Layouts are JSON
files, so adding one needs no code.

Needs macOS 14 or newer. Native Swift and AppKit only: no web view, server,
package manager or third-party library.

Its `preview/` folder is an HTML look-alike of the keyboard for the browser,
rebuilt from the Swift; it is not the app's real interface (see `preview/README.md`).

## Build

From `macos1/arfankeys1` with Apple's Command Line Tools:

```sh
./build.sh                 # build/ArfanKeys1.app for this Mac
./build.sh --run           # build and open
./build.sh --release       # optimized build
./build.sh --release --run # optimized build and open
./build.sh --selftest      # build and run the isolated test app in build/tests/
./build.sh --install       # install or update, then open the installed app
./build.sh --install-only  # install or update without opening
./build.sh --zip           # both optimized ZIPs in build/release/
./build.sh --zip-arm       # only ArfanKeys1-<version>-arm64.zip
./build.sh --zip-x86       # only ArfanKeys1-<version>-x86_64.zip
./preview/preview.sh       # optional browser preview at http://127.0.0.1:8058/
```

Both install commands build an optimized app only if the installed copy is missing or older.
Use `--run` to try local changes at the same version. Set `APPLICATIONS_DIR` to an existing
folder to install there instead of `/Applications`. The bundle ID and settings are unchanged
from the previous ArfanKeys1 project. Quit a running copy before switching builds.

Run `--selftest` before packaging. Each ZIP is unpacked to verify the signature and architecture.
The default signature is ad hoc, not notarized; macOS may block the app on another Mac.
Set `SIGN_IDENTITY` to sign with a local code-signing identity instead.

## First run

macOS only lets an app type for you once it has **Accessibility** access. Until
then the keyboard shows a yellow **Allow Accessibility access to type** line in
its header. Click it: macOS adds ArfanKeys1 to the list in System Settings →
Privacy & Security → Accessibility, switched off, and that pane opens. Switch it
on. The keyboard notices by itself; no restart. If System Settings was already
open, it is quit first so the pane shows the new entry.

By default the build is signed ad hoc, so macOS treats every rebuild as a new app. After
rebuilding, click the yellow line again: the entry is reset to off for the new
build, and switching it on is enough.

## Using it

ArfanKeys1 has no Dock icon. It lives in the menu bar as a keyboard icon.

| To | Do |
| --- | --- |
| Show or hide the keyboard | Click the menu bar icon, press the shortcut (⌃⌥⌘K at first), or use a hot corner |
| Move it | Drag the strip above the keys |
| Resize it | Drag any edge, or use the menu’s Resize presets: 60%, 70%, 80%, 90%, Reset to 100%, 110%, 120% |
| Switch layout, open Settings, quit | Right-click the menu bar icon or the keys, or click ••• on the keyboard |
| Hold a modifier for one key or click | Click ⇧ ⌃ ⌥ ⌘ or fn once; it lights up and lets go after the next key or external selection click |
| Lock a modifier | Click it twice; a dot appears. Click again to let go |
| Repeat a key | Hold the mouse button down |

More that it does:

- Latched modifiers reach physical mouse clicks and keys: Shift-click extends a
  Finder selection, Command-click toggles files, and Option reveals Finder's
  **Copy as Pathname** menu item. Opening the menu bar or a right-click menu keeps
  a one-shot modifier until you choose an item or use a key. Lock a modifier for
  repeated clicks, or tap it off. Hiding the keyboard, opening its Settings,
  sleeping, or ending the session releases its global modifiers. Accessibility
  access is required. This uses a local event filter that changes modifier flags;
  it does not record input.
- Labels come from your current input source, so they show what will be typed
  on any keyboard language, and follow Shift, Option and Caps Lock.
- Keys with two characters show both, like `!` above `1`.
- fn turns ◀ ▶ ▲ ▼ into Home, End, Page Up and Page Down, and ⌫ into ⌦.
- Caps Lock switches the real Caps Lock. Its key has a green light that follows
  the lock, also when you press Caps Lock on the physical keyboard.
- A strip above the keys suggests ways to finish the word you are typing, on
  this keyboard or the physical one. Click one to finish the word and add a
  space. The word exactly as typed comes first, in quotes, so a word you have
  already finished is one click too. Local statistics offer completions and next
  words immediately. Completed words and short sequences can be learned on this
  Mac; **Advanced** lets you inspect, pause or delete them. An AI provider can add to this; see
  [AI suggestions](#ai-suggestions).
- Each key press makes a short click; bigger keys sound lower.
- Modifiers held on the physical keyboard combine with keys you click.
- Keys pressed on the physical keyboard light up, if that option is on.

## Settings

Settings has three panes: **General**, **Suggestions**, and **Show & Hide**.

| Setting | What it does |
| --- | --- |
| Layout | The layout shown. **Export…** saves a copy of it to edit, **Open Folder** opens your own layouts, **Reload** rereads the files |
| Appearance | Dark, Light, or Match system |
| Opacity | 30% to 100% |
| Show the keyboard when ArfanKeys1 opens | Off keeps it hidden until you ask |
| Open ArfanKeys1 at login | Works once the app is in `/Applications` |
| Play a sound when a key is pressed | On at first. The clicks are synthesised in `Sources/Sound.swift` |
| Show tooltips when hovering over icons | General pane; on at first. Turns the custom icon hover bubbles on or off immediately |
| Tooltip delay | How long the pointer rests on an icon before its tooltip shows: right away, or 0.15 s to 1.5 s. 0.35 s at first |
| Keep keyboard above launchers and floating apps | General pane; on at first. Uses the assistive-technology window level, yielding to the keyboard’s own menus and Settings |
| Move the space before . , ; : ! ? to after it | General pane, under Typing; on at first. When the last thing the keyboard typed was a space, from the space key or a picked suggestion, one of these marks takes the space's place and the space follows it: `word |` and `.` make `word. |`. A physical key, a click elsewhere or another app coming forward in between leaves the space alone. With **Read the text before the cursor** on, it also checks the space is really there |
| Suggest words above the keys | On at first. Suggestions for physical typing need Accessibility access |
| AI suggestions | Off at first. See [AI suggestions](#ai-suggestions) |
| Show AI suggestions on their own line | Off at first. Puts the provider's words on a second row above the local ones; see [AI suggestions](#ai-suggestions) |
| Predict the word being typed, after each letter | On at first. Off asks the provider only for the next word |
| Predict the next word | On at first. Suggests a word before you type a letter of it |
| Show macOS spelling suggestions too | On at first. With AI on, off skips the spelling service while retaining local vocabulary and provider predictions |
| Read the text before the cursor from the app in front | On at first. Needs Accessibility access. See [What is sent, and when](#what-is-sent-and-when) |
| API key | For the chosen provider. Saved in your login Keychain; **View Key / Hide Key** reveals or hides it in Settings, and **Test** proves it works |
| Light up keys pressed on the physical keyboard | Needs Accessibility access |
| Shortcut | Click, then type a chord. Esc cancels, **Clear** removes it. It needs a modifier unless it is an F-key |
| Hot corners | Click corners of the drawing to switch them on. Each one shows or hides the keyboard |
| Corner delay | How long the pointer must rest in the corner |

A corner that macOS Hot Corners also uses does both things. A drag into a
corner does not count.

## AI suggestions

Local word/sequence statistics and the macOS spelling service supply suggestions.
In **Settings → Suggestions** you can add one AI provider. AI is off until chosen;
local next-word prediction works without one.

| Provider | What it does | Needs |
| --- | --- | --- |
| Apple Intelligence | Predicts the word you are typing and the next one, on this Mac. It takes the likeliest words, and when it ignores the letters typed it is asked again and held to them | macOS 26 or newer with Apple Intelligence switched on |
| Claude Haiku 5.5 (Anthropic) | Predicts the word you are typing and the next one | An Anthropic API key |
| Jev (Typesafe) | Ranks a context-sensitive shortlist built from learned words, sequences, spelling and the dictionary | A Typesafe API key |
| OpenAI Decisions | Ranks the same expanded local shortlist | An OpenAI API key |

Jev and Decisions answer questions about text and do not write any, so they
cannot think of words. They choose among words they are given:

| When | They choose among |
| --- | --- |
| A word is being typed | Learned prefix matches, contextual starter examples, enabled spelling suggestions and dictionary completions |
| No word is being typed | Learned two-/three-word sequences, contextual starter examples, recent/frequent personal words and common vocabulary |

The combined pool is deduplicated and capped at 64 choices per cloud request.
Local suggestions appear immediately; the provider’s ranked choices arrive later.
For example, “a major …” includes “upgrade”, “update”, “change” and “improvement”
from the bundled examples even before personal learning has started.

The app's own list is `Resources/Words/english.txt`: about a thousand common
words, one per line, most common first. Add your own names and jargon to it
and rebuild. When it has fewer than 48 matches for three or more typed
letters, the system dictionary at `/usr/share/dict/words` fills in, shortest
words first; that dictionary is old and has no word frequencies, so its
additions are lower-priority fallback candidates.

What the provider adds comes first in the strip with a tinted outline; the
local candidates follow. Local suggestions appear at once, and
the provider's arrive after a pause in typing of about a third of a second.

With **Show AI suggestions on their own line**, the strip has two rows: the
provider's words and its badge on top, and the local ones (the word as typed,
learned words, the dictionary and spelling) on the row next to the keys. The
keyboard grows by one row, and both rows keep their height while empty or while
a request is out. It takes effect only while a provider is chosen and, if it
needs one, has a saved key; otherwise the strip stays one row.

Five options sit under the provider:

- **Show AI suggestions on their own line.** Described above.
- **Predict the word being typed, after each letter.** Off, the provider is
  asked only between words.
- **Predict the next word.** Off, the provider is asked only while a word is
  being typed, which means fewer requests.
- **Show macOS spelling suggestions too.** With AI on, off skips the spelling
  service while keeping local vocabulary and provider predictions.
- **Read the text before the cursor from the app in front.** Described below.

### Local learning and Advanced

Learning starts enabled and runs while the keyboard and suggestions are visible.
It counts completed typed/accepted words and sequences of two or three words.
The ranking favors matching context, then frequency and recency. App switches,
cursor moves and shortcuts break learning sequences. Secure input, this app’s own
fields, numbers and token-like strings (such as URLs and email addresses) are
excluded. Existing documents read through Accessibility are used as temporary
prediction context, never imported as learning data.

**Settings → Advanced** shows word and sequence counts with last-used timestamps,
plus the full **Raw JSON**. You can pause learning, forget an individual word
(also deleting its sequences), or clear all learned data. Pausing retains existing
data for predictions. There is no transcript or per-keystroke log.

**Export…** saves a portable JSON backup of learned words and sequences, including
their counts and last-used dates. **Include all-time usage** is checked by default:
it includes requests sent, answers received, and input/output token totals for
each prediction provider. Uncheck it for a learning-only export or import.
API keys, settings, custom layouts, and this session's counters are not included.

**Import…** validates the file and previews its contents before applying it.
It accepts these exported backups, the existing `learned-words.json` file, or
Raw JSON saved as a `.json` file. Import adds missing words and sequences. For
existing entries it keeps the higher count and newest timestamp; usage also keeps
the higher value of each counter. Reimporting the same backup therefore does not
double-count, but separate devices' counts are **not summed**. Existing entries
remain subject to the normal size limits and oldest-entry pruning. Usage missing
from a file, or excluded with the checkbox, stays unchanged. Imported totals are
available immediately in Suggestions → Usage and survive relaunch.

The versioned backup contains `format`, `version`, `exportedAt`, `learned`, and
optional `usageTotals`. Unsupported versions, invalid entries/counters and files
larger than 10 MB are rejected before changing data. An import that cannot save
the learned-data file does not update the in-memory model or usage totals.

The file is `~/Library/Application Support/ArfanKeys1/learned-words.json`, written
atomically with owner-only permissions. It is capped at 5,000 words and 12,000
sequences, pruning the oldest entries. Counts may include words later edited or
deleted from the target app; use Forget Word to remove unwanted learning.
`Resources/Words/phrases.txt` contains the small bundled starter corpus, separate
from personal data. Local statistics improve repeated wording; they are not a
general language model or a guarantee of the intended next word.

When a cloud ranking provider is enabled, the selected candidate words can
include learned words. The entire personal data file is never uploaded.

### Seeing that it works

- A badge at the right end of the strip, or of its top row, names the provider. Its light is grey
  when idle, yellow while a request is out, green after an answer and red
  after a failure. Click it to open Settings.
- Settings shows a usage table for the chosen provider, to compare with the
  provider's own usage page, which can lag:

  | Row | Counts |
  | --- | --- |
  | Requests sent | Every request, including key tests |
  | Answered | Requests the provider answered without an error |
  | Tokens sent, Tokens received | What the provider reported for those answers. Hidden when it reports none, as Apple Intelligence does |
  | Last answer | How long it took and how many words it held. "no words" means the reply was empty or not understood |

  Each count is shown for **This session** (since the app opened) and **All
  time** (since first use, kept in the app's settings).

### What is sent, and when

- While suggestions are on, the app keeps up to 300 characters of the text before
  the cursor, in memory only. That text and the word being typed are what a
  selected cloud provider receives, along with ranking candidates where applicable.
  With AI off this context stays local. Apple Intelligence runs on this Mac and sends
  nothing.
- With **Read the text before the cursor** on, that text is read from the
  field you are typing in, through the Accessibility API. So it includes what
  was already there, what you pasted and what autocorrect changed, not only
  what this app saw you type. It is read again after each key, click and app
  switch. To make their text readable, Chromium and Electron apps are asked to
  switch their accessibility support on.
- With it off, or in an app whose text cannot be read, the app goes by the
  keys it saw. That text is dropped when you click elsewhere, switch apps,
  press Return or Tab, use a shortcut or an arrow key, or hide the keyboard.
- Password fields are never read, and nothing typed while one has the
  keyboard is kept or sent. ArfanKeys1's own windows are never read.
- With the provider off, only the current word is kept, as before.
- Each request is billed to your own API key. One goes out per pause in
  typing, not per keystroke, and an answer already received is not asked for
  again.

### API keys

Type or paste the key into **API key** and click **Save**. It goes into your
login Keychain as "ArfanKeys1 API key for …" and the field empties. Because the
build is signed ad hoc, macOS may ask to allow Keychain access again after a
rebuild.

Click **View Key** beside Save to show the full saved key in a
selectable, read-only row. **Hide Key**, changing panes/providers, closing Settings,
or switching away hides it again. The first explicit **View Key** or **Test**
reads the secret; repeated clicks reuse that key in memory. The replacement
field remains separate, and revealing a key does not save or test anything.

Opening Settings only checks whether an entry exists without allowing a password
prompt. Until you click **Test**, the row says **Saved key — click Test**, without
key characters or a remembered success icon. Saving does not test automatically.
Automatic predictions use a non-prompting Keychain lookup; if macOS requires
authorization, click **Test** or **View Key** to unlock it for this session.

**Test** sends one small real request, billed like any other. The line under the
field then shows the first and last few characters of the
key, such as `sk-ant…wXyZ`, and how the test went:

| Mark | Meaning |
| --- | --- |
| Green tick | The provider answered with this key |
| Red cross | The test failed; the reason is in red below |
| Clock | Test in progress |

**Test** runs it again and **Remove** deletes the key. Test status is shown only
after testing in this Settings session. Apple Intelligence has no key, but
**Test** works for it too.

A problem shows in red under the provider: a missing or refused key, a rate
limit, or Apple Intelligence not being ready. A refused key stops requests
until you save a new one or a test passes.

## Layouts

Nine come with the app:

| Layout | What it is |
| --- | --- |
| Mac ANSI | A Mac laptop keyboard |
| Mac Compact | The same without the function row |
| Mac Full | A full-size keyboard: F1 to F19, Home and End, and a number pad |
| Mac Shortcuts (`shortcuts1`) | No function row. A top row of shortcuts instead: Undo, Select All, Cut, Copy, Paste, Paste App (⇧⌘V), Save, Reload, Hide, Quit, and a key that opens Chrome |
| shortcuts2 | The same shortcuts in a borderless, icon-only bottom row, with SF Symbols and your inline Copy and colored Paste SVGs. Gaps follow Paste and Save. Hover an icon for its action name and shortcut |
| shortcuts3 | A wider shortcuts2 variant: Copy between Select All and Paste, Paste App beside Paste, tilde at the top left, red-tinted Escape below Command Delete, purple-tinted Fn beside right Option, wider Control/Option/Command keys, full-size arrows with right Shift removed, a tall system-volume slider at the right edge that snaps in 10% steps, with a mute button below it, a rounded red Command Delete beside Delete, a rounded blue Shift Enter beside Enter, subtle blue arrow keycaps, and Dictation (⌃⇧⌘L) beside Chrome. Most key sizes are preserved |
| shortcuts2-full | Mac Full with the shortcuts2 icon row along the bottom. Under the arrows and number pad it adds Find, New Tab, Close Tab, Reopen Tab, Minimize, Full Screen and Screenshot. The YouTube icon switches to youtube1; right-click it to pick youtube2 |
| Number Pad | The number pad alone |
| youtube1 | A remote for YouTube: play/pause, ±10 s and ±5 s, frame steps, speed, volume and mute, captions, theater, miniplayer, full screen, 0%–90% jumps, search, and browser Back/Forward. Middle-click ±10 s for ±5 s. The keyboard key goes back to shortcuts2-full; right-click it for youtube2 |
| youtube2 | A minimal YouTube remote of borderless Material Symbols icons: a big red play/pause between back 5 s and forward 5 s (middle-click either for 10 s, right-click for a menu of 30 s to 5 min skips), then ±30 s and ±5 s, then a red playback-speed slider (0.7×, 0.9×, 1×, 1.35×, 1.7×, 2×), then captions, full screen, next, search and the keyboard key back to shortcuts2-full (middle-click for shortcuts3, right-click to pick either), then links that open YouTube, your watch history and your channels page in Chrome. An upright system-volume slider runs down the right side from the top, above a mute button |

The keyboard’s ••• menu, key right-click menu, and menu bar right-click menu show
the three most recent layouts and two most recent size presets. Each section’s
**All** submenu holds every choice, including the recent ones. Layouts are grouped
by category, with categories and layout names sorted alphabetically. Resize → All
runs from 60% to 120%, with Reset to 100% in its numeric position. Recent choices survive relaunch;
before enough choices have been made, the menu fills the available slots with defaults.
Settings still lists all layouts. **Reset to 100%** restores the default 54-point
key size in both dimensions, including after a manual stretch. Presets keep the
top-left corner when space allows and shrink uniformly if needed to fit the screen.

### Making your own

The quickest start is a copy of a layout that is close to what you want:

1. Open Settings and choose that layout.
2. Click **Export…** and save. The copy goes to your layouts folder unless you
   pick another place, and it joins the Layout list under the name you gave it.
3. Edit the file, then click **Reload**.

A layout is one JSON file. The file name is its id. Bundled layouts are in
`Resources/Layouts/`; your own go in
`~/Library/Application Support/ArfanKeys1/Layouts/`, where a file with the same
name replaces a bundled one. A file that cannot be read is skipped and
Settings says why, by row and key.

```json
{
  "name": "Tiny",
  "rows": [
    { "h": 0.75, "keys": ["esc", "f1", "f2", { "gap": 0.5 }, "forwarddelete"] },
    ["q", "w", "e", { "key": "delete", "w": 1.5 }],
    [{ "key": "shift", "w": 2 }, { "stack": ["up", "down"] }, { "text": "¯\\_(ツ)_/¯", "label": "shrug" }],
    [{ "key": "c", "mods": ["cmd"], "label": "Copy" }, { "key": "space", "w": 3 }]
  ]
}
```

- `"category": "Work"` next to `"name"` groups layouts under **All → Work** and
  under a Work heading in Settings. Use any nonempty category name. Without this
  field, a layout appears under **Other**. Bundled layouts use Keyboards,
  Shortcuts and YouTube. Category changes do not change the layout's id or recents.
- `"suggestions": false` next to `"name"` leaves the suggestion strip out while
  this layout is shown, as youtube1 and youtube2 do. Other layouts keep following
  the Settings checkbox.
- A row is a list of keys, or `{ "h": height, "keys": [ … ] }` for a row that
  is not one key tall.
- Sizes are in key units; `w` is 1 unless given.
- Every row is stretched to the width of the widest row, so rows need not add
  up exactly.
- A key with `"h": 2` reaches down into the next row. Leave a `gap` under it
  there, as Mac Full does for the number pad's Enter.

A key is a name in quotes, or an object:

| Object | Meaning |
| --- | --- |
| `{ "key": "a" }` | A named key. Add `"w"` for width, `"h"` to span that many rows whatever their heights, `"label"` to rename it |
| `{ "key": "c", "mods": ["cmd"] }` | A shortcut key. Modifiers: `shift`, `ctrl`, `opt`, `cmd`, `fn`. It shows ⌘C; with a `"label"` it shows the label and ⌘C small above it |
| `{ "key": "z", "mods": ["cmd"], "label": "Undo", "symbol": "arrow.uturn.backward" }` | An SF Symbol replaces the visible label. The label remains in the hover tooltip and the shortcut hint stays visible |
| `{ "key": "c", "mods": ["cmd"], "label": "Copy", "svg": "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\">…</svg>" }` | A self-contained SVG string. Explicit colors are preserved; `currentColor` follows the theme. See `shortcuts2.json` for working examples that also survive Export |
| `{ "key": "k", "svg": "…", "iconScale": 1.8 }` | Grows or shrinks an icon, 0.5 to 3, within its cell. 1 is the usual size |
| `{ "key": "up", "backgroundTint": "#78A6C8" }` | Adds a subtle keycap tint using a six-digit hex color, preserving hover and press feedback |
| `{ "code": 50 }` | A key by macOS virtual key code, 0 to 127 |
| `{ "text": "…" }` | Types the text as it is |
| `{ "open": "Google Chrome" }` | Opens an app, given by name, bundle identifier or path. It shows the app's icon, or its name if the app is missing |
| `{ "url": "https://www.youtube.com/", "open": "Google Chrome" }` | Opens a web page, in the app named by `"open"`, or in the default browser without it. Add a `"label"` and an icon; without them the key shows the site's name |
| `{ "key": "l", "times": 3 }` | Sends the key that many times per click, 1 to 60, like L three times to skip 30 seconds on YouTube. It does not repeat while held |
| `{ "layout": "youtube1" }` | Switches the keyboard to another layout, given by its file name. Add a `"label"` and an icon; without them the key shows the id. An unknown id beeps |
| `{ "control": "volume", "h": 4 }` | System output-volume slider, snapping from 0% to 100% in 10% steps. It stands upright in a cell taller than wide. Takes only `"w"` and `"h"`. Disabled for outputs without software volume control |
| `{ "control": "mute" }` | A speaker button that mutes and unmutes the system output. Its icon shows which, turning red while muted. Disabled for outputs that cannot be muted |
| `{ "control": "youtube-speed", "w": 3.5 }` | YouTube playback-speed slider snapping to 0.7×, 0.9×, 1×, 1.35×, 1.7× and 2×, with the current speed beside it. It sets the speed in the active YouTube tab of Google Chrome, which needs Chrome's **View → Developer → Allow JavaScript from Apple Events** and permission to control Chrome, asked the first time. When it cannot, it beeps and its tooltip says why |
| `{ "gap": 0.5 }` | Empty space |
| `{ "stack": ["up", "down"] }` | Keys sharing one slot, top to bottom. `null` leaves a slot empty |

For an icon-only row with no shortcut text, key background, or border, use a row
object with `"iconOnly": true`:

```json
{
  "iconOnly": true,
  "keys": [
    { "key": "v", "mods": ["cmd"], "label": "Paste", "symbol": "clipboard" },
    { "gap": 0.5 },
    { "key": "s", "mods": ["cmd"], "label": "Save", "symbol": "square.and.arrow.down" },
    { "gap": 0.5 }
  ]
}
```

You can also set `"iconOnly": true` on just one key, or `false` on a key to
override its row. The full cell remains clickable; hovering shows the action
name and shortcut, and hovering/pressing subtly changes the icon size. Plain
text keys and missing-icon fallbacks keep their normal keycaps. Gaps are empty,
unclickable space; increase or decrease their number to change their width.
To deliberately make a colored SVG monochrome, add `"tintIcon": true` to its key.
SF Symbols continue to follow the theme automatically.

Icons show a custom hover bubble after a short pause, set by **Settings → General →
Tooltip delay**. The bubble has the action as its title and a small table below,
one row per click: **Click**, **Right-click** and **Middle-click**, each with
what it does and its shortcut drawn as a keycap. A key with only a shortcut shows
the keycap beside the title instead.

Set `"tooltip"` on a key to write the bubble yourself, one line per part (write
the newline as `\n` in JSON):

| Line | Becomes |
| --- | --- |
| The first | The title |
| A shortcut, like `⌘V`, `⇧N` or `K`, optionally with `(…)` after it | The Click row's keycap; `(<)` becomes small print beside it |
| `Right-click: Paste options`, `Middle-click: Cut ⌘X` | A row. A trailing shortcut becomes its keycap |
| Anything else | A line of description under the title |

Rows the text leaves out are filled in from the key: its shortcut, and its
`rightClick` and `middleClick` actions with their shortcuts. For example,
`"Copy\n⌘C\nMiddle-click: Cut"` shows Cut's ⌘X keycap without spelling it out.
Without `"tooltip"`, the bubble shows the label and shortcut.
Set `"tooltip": ""` to hide just that key’s tooltip. **Settings → General → Show
tooltips when hovering over icons** disables all of them. Tooltips never take
keyboard focus or intercept key clicks.

### Right-click and middle-click actions

Each key can have optional `rightClick` and `middleClick` actions. Left-click
keeps the key's normal behavior. Alternate clicks send a single tap (no hold or
repeat) through the same engine, including sticky modifiers, sounds and predictions.
Middle-click means mouse button 3 / the wheel button; extra side buttons are ignored.

The bundled icon layout includes these examples:

| Key | Right-click | Middle-click |
| --- | --- | --- |
| Undo | Redo, ⇧⌘Z | Unassigned |
| Copy | Keyboard menu | Cut, ⌘X |
| Paste | Paste options menu | Paste and Match Style, ⇧⌥⌘V |

Shortcut behavior depends on the destination app. These examples send the shown
shortcuts; Paste App uses your existing ⇧⌘V binding.

For one alternate action, use a key name or an action object:

```json
{
  "key": "z",
  "mods": ["cmd"],
  "label": "Undo",
  "rightClick": { "key": "z", "mods": ["cmd", "shift"], "label": "Redo" },
  "middleClick": { "text": "Example text" }
}
```

For a custom right-click menu, use `menu` instead of a single action:

```json
{
  "key": "v",
  "mods": ["cmd"],
  "label": "Paste",
  "rightClick": {
    "menu": [
      { "key": "v", "mods": ["cmd"], "label": "Paste", "symbol": "clipboard" },
      { "key": "v", "mods": ["cmd", "opt", "shift"], "label": "Paste and Match Style" },
      { "separator": true },
      { "open": "Paste", "label": "Open Paste" },
      { "text": "Thanks!", "label": "Insert Thanks!" }
    ]
  }
}
```

Actions support exactly one of `key`, `code`, `text`, `open`, or `layout`, plus optional
`mods`, `label`, `symbol`/`svg`, and `tintIcon`. A menu holds 1–32 entries, including
separators, with at least one action. Nested click actions, custom submenus, and
menus on middle-click are not supported. Choosing a menu entry acts after the
menu closes; dismissing it sends nothing. The keyboard yields its high window
level while the menu is open, keeping the menu accessible.

Unassigned right-clicks (including on gaps) show the usual keyboard menu.
Custom menus append a **Keyboard** submenu with those same controls. Unassigned
middle-clicks do nothing. Remove an alternate field to restore that default.
Edit your layout JSON and use **Settings → General → Reload** to apply changes; exported copies
keep the click actions. Add alternate-click hints to the key's `tooltip` as desired.

Key names:

| Group | Names |
| --- | --- |
| Characters | `a` to `z`, `0` to `9`, `` ` `` `-` `=` `[` `]` `\` `;` `'` `,` `.` `/` `§` |
| Modifiers | `shift` `rshift` `ctrl` `rctrl` `opt` `ropt` `cmd` `rcmd` `fn` `caps` |
| Editing | `esc` `tab` `return` `space` `delete` `forwarddelete` |
| Moving | `left` `right` `up` `down` `home` `end` `pageup` `pagedown` |
| Function | `f1` to `f20` |
| Number pad | `kp0` to `kp9` `kp.` `kp+` `kp-` `kp*` `kp/` `kp=` `kpenter` `kpclear` |

Character keys are named by what they type on a US keyboard, but they send a
key position, not a character. On another input source the same key shows and
types that source's character.

To see a layout without opening the app, draw it to a PNG:

```sh
build/ArfanKeys1.app/Contents/MacOS/ArfanKeys1 --render Resources/Layouts/mac-ansi.json /tmp/layout.png 800
```

The last number is the width in points; append `--light` to preview the light theme.
Append `--tooltip` to preview the Paste hover bubble, or `--tooltip <label>` for another key's. For a Settings preview with
an explicitly fake API key, use `--render-settings /tmp/settings.png --light`;
append `--general` to inspect the tooltip checkbox or `--advanced` to inspect
sample learned data. Use `--render-predictions /tmp/predictions.png` for the
synthetic “i want to do a major” example with local predictions; append `--split`
to show a demo Jev answering on its own row. These briefly
open preview windows with isolated data, never the Keychain or live provider requests.
Use either `symbol` or `svg` per key. An icon that cannot load falls back to the
normal text label, without changing what the key does.
A layout with a mistake prints the
error instead. `./build.sh --selftest` also checks that every bundled layout
loads, fills its rows and has no overlapping keys.

## Files

| Path | Holds |
| --- | --- |
| `Sources/Keys.swift` | Every key name and the key code it sends |
| `Sources/Layout.swift` | The layout format, its parser, and the layout list |
| `Sources/Typing.swift` | Sticky modifiers, fn, Caps Lock, labels, posting keys to macOS, and opening apps and web pages |
| `Sources/SystemModifiers.swift` | Global modifier events and physical mouse/key flag handling |
| `tests/ModifierTests.swift` | Modifier click, menu, physical key and release regressions |
| `Sources/KeyboardView.swift` | Drawing the keys and handling clicks |
| `Sources/SystemVolume.swift` | Layout controls, the system-volume slider and the mute button |
| `Sources/YouTubeSpeed.swift` | The YouTube speed slider and running JavaScript in Chrome's YouTube tab |
| `Sources/Tooltip.swift` | Reading tooltip text into a title and click table, and drawing the bubble |
| `Sources/KeyboardPanel.swift` | The floating panel, its header, and physical-key highlighting |
| `Sources/Suggestions.swift` | Following the typed word, and the suggestion strip |
| `Sources/FocusedText.swift` | Reading the text before the cursor from the app in front |
| `Sources/Words.swift` | The app's own word list |
| `Sources/Learning.swift` | Local word/sequence counts, persistence, and candidate ranking |
| `Sources/AdvancedLearningView.swift` | Learning controls and raw data inspector |
| `Sources/DataBackup.swift` | Versioned JSON backups, validation, and repeat-safe import merging |
| `tests/DataBackupTests.swift` | Round-trip, usage, merge, legacy-file and failure tests |
| `tests/LearningTests.swift` | Learning, privacy boundaries, candidate, and window-level tests |
| `tests/ClickActionsTests.swift` | Alternate-click parsing, dispatch, menu selection and compatibility tests |
| `Sources/Prediction.swift` | The AI providers: each one's request and reply, the pause-then-ask logic, and the Keychain |
| `Sources/Sound.swift` | Key sounds; `samples(for:)` is where recorded sounds would go |
| `Sources/Triggers.swift` | The global shortcut and hot corners |
| `Sources/Settings.swift` | Saved settings |
| `Sources/SettingsWindow.swift` | The Settings window |
| `Sources/App.swift` | Menu bar icon, menus, and wiring |
| `Sources/Render.swift` | Offline rendering tools and recording output |
| `tests/SelfTests.swift` | Layout, keyboard, settings and prediction checks |
| `Resources/Layouts/` | Bundled layouts |
| `Resources/Words/english.txt` | Common words for a ranking provider to choose from |
| `Resources/Words/phrases.txt` | Bundled starter sequences, separate from personal learning |
| `Tools/draw-icon.swift` | Redraws the artwork, `Resources/AppIcon.png`: `xcrun swift Tools/draw-icon.swift` |
| `Tools/make-icon.swift` | Shapes the artwork into the macOS icon during the build |

Settings are in UserDefaults for `io.github.imarfanc.arfankeys1`. The self-tests use a
throwaway settings domain and a recording output, so they type nothing, open
nothing, play nothing, send nothing and leave the Keychain alone. The provider
requests and replies are checked against the shapes in each provider's
documentation, not against the live services.

## Not here yet

- Keys supplied with the app. For now each provider needs your own.
- A choice of key sounds, or a volume control.
- Media keys on the F-row.

### Future app-based layout selection

`Sources/LayoutCatalog.swift` separates grouping from a pure selection resolver.
It has explicit frontmost-app and running-app conditions using exact bundle ids
(for example `com.google.Chrome` and `com.apple.finder`). Conditions in one rule
are combined with AND; separate rules express alternatives. Higher priority wins,
then rule order. Disabled rules, missing target layouts and empty conditions are
ignored; no match returns the manual selection without changing recent history.

This is preparation only: no app monitoring, automatic switching, settings UI or
JSON rule fields are enabled yet. A future controller can feed application context
into the resolver while keeping the user's manual layout as the fallback.

Shortcuts3 uses SVGs from the [Iconify API](https://api.iconify.design/) in the Material Symbols set: `backspace-outline-rounded`, `keyboard-return-rounded`, and `mic`. Command Delete and Shift Enter each use a single icon.
