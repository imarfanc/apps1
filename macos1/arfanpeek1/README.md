# ArfanPeek1

A Mac window that shows exactly one page, made for telling an agent precisely which element you mean. AppKit and WKWebView, Swift only. Needs macOS 14.5 and Apple's Swift 6 Command Line Tools.

- `./build.sh --run` builds and opens `build/ArfanPeek1.app`. Add `--release` first to optimize.
- `./build.sh --install` builds an optimized app and puts it in `/Applications`, replacing the one there. Quit the old one first. `APPLICATIONS_DIR` picks another folder.
- `./build.sh --selftest` runs the tests against a separate copy, with its own clipboard and settings.

## Window

It opens http and https URLs, `localhost:8000`, `:8000` and local HTML files. A link to another page, or one that opens a new tab, gets its own window. Redirects, forms and page scripts stay in the same window.

There is no title bar and there are no buttons. Drag an edge to resize. The window can't be dragged around; the **Presets** menu puts it where you want it.

| Keys | |
| --- | --- |
| ⇧⌘C | Pick an element |
| ⇧⌘P | Turn the preview before copying on or off |
| ⇧⌘I | Web Inspector |
| ⌘R | Reload |
| ⇧⌘R | Hard reload: skip every cache |
| ⌘N, ⌘O | Open a URL, open a file |
| ⌘W, ⌘M | Close, minimize |

⌘N shows an address field and your recents: the last 30 pages opened from there, from Finder or by an agent, with their icons. Click one, or press ↓ and Return. Delete takes one off the list. A page is listed once it has loaded; links you follow are not. They are kept in `~/Library/Application Support/ArfanPeek1/recents.json`.

## Presets

Each preset in the **Presets** menu sets the window's size and location. They are YAML files in `~/Library/Application Support/ArfanPeek1/presets`; **Presets → Edit Presets…** opens that folder. The notes in `1-layouts.yaml` explain the values. Save a file and the menu shows the change the next time you open it, with no restart. A preset with a mistake is left out, and the menu says which line is wrong. Every `.yaml` file there is a section of the menu.

```yaml
presets:
  - name: "Left reference panel"
    x: left        # left, center, right, points or per cent
    y: top         # top, center, bottom, points or per cent
    width: 30%     # points or per cent
    height: 100%   # points, per cent or a width:height ratio
```

**Presets → Next Preset** (⌘⌥→) cycles the front window through valid presets in menu order and wraps to the first. Cycling starts at the first preset for a window that has yet to apply one.

The default layouts include 30% left and right reference panels, a centered 900-point reading window, a centered 16:9 video window that scales to fit the usable screen, a 360 × 640 phone preview, and an 1180 × 820 landscape tablet preview. The three device sizes are also available.

The app copies the bundled presets on first launch. When upgrading a folder with `1-halves.yaml`, it adds `1-layouts.yaml` once if that filename is available. An exact copy of the old stock file stays on disk and is skipped by the menu and CLI. Edited legacy files continue to appear, and existing files are never overwritten.

## Picking

Move the pointer to highlight. ↑ goes to the parent, ↓ goes back down or to the first child. Click or press Return to choose, Escape to cancel. The page never receives the click.

A pick copies text: the URL, selector, path, text, box, main styles, screenshot file and outer HTML. With **Page → Show Preview Before Copying** on, the Picked Element window shows all of that first, with the HTML colored by Shiki. Its Parent and Child buttons, or ↑ and ↓, move to another element before you copy.

That window opens to the right of the page. Without room there it gets narrower, then goes left, below or above. Over a page that fills the screen it takes the corner that hides least.

- **Copy Text** (Return) copies only the text.
- **Copy Image** copies only the screenshot.
- **Copy Both** copies the picture, and 1.2 seconds later the text, so a clipboard history gets one entry for each. The text also has a rich version with the picture inside: rich text apps can paste both at once, and plain text fields and terminals paste the text. If you copy something else in between, the text is not written.

- `>>>` in a selector steps into a shadow root or a same-origin iframe. A cross-origin iframe can only be picked as a whole.
- An element larger than the window is captured as far as it fits, and the text says so.
- Outer HTML over 20,000 characters is cut, and the text gives a file with all of it.
- Screenshots collect in `~/Library/Application Support/ArfanPeek1/shots`. Nothing removes them.
- A local file outside your home folder can load only files from its own folder.

## For agents

`build/arfanpeek` controls the app, and `open` and `mode` start it if needed. `arfanpeek --help` lists everything.

```sh
w=$(build/arfanpeek open localhost:8000)
build/arfanpeek get '#save' -w "$w" --json      # one element by selector
build/arfanpeek get --at 120,340 --up 1 -w "$w" # or by position
build/arfanpeek pick -w "$w"                    # ask the person to click one
build/arfanpeek eval 'document.querySelector("#save").click()' -w "$w"
build/arfanpeek shot page.png -w "$w"
build/arfanpeek preset "Left reference panel" -w "$w"
build/arfanpeek reload --hard -w "$w"
```

`-w` can be left out when one window is open. The command talks to the app over a Unix socket that only your Mac user can open, the same approach as ArfanTerminal1's `arfanterm1`. `eval` runs with the page's own access, including your sign-ins there.

## Icon

`Resources/AppIcon.png` is the icon. macOS remembers an app's icon by the date of the app's folder, and copying a build over an installed app keeps the old date, so the Dock can go on showing an old or blank icon. `./build.sh --install` replaces the whole app and avoids that. After copying by hand, run `touch /Applications/ArfanPeek1.app` and reopen the app.

## Updating Shiki

Only needed when changing `Resources/vendor/entry.js` or upgrading. Builds don't need npm.

```sh
vendor="$PWD/Resources/vendor"
cd "$(mktemp -d)" && cp "$vendor/entry.js" .
npm install --ignore-scripts --no-audit --no-fund shiki@4.8.2 esbuild@0.28.2
node_modules/.bin/esbuild entry.js --bundle --minify --charset=utf8 --target=safari17 --format=iife --outfile="$vendor/shiki.js"
```

`Resources/vendor/LICENSES.txt` holds the licenses of what is bundled; update it with the versions.


### Layout control for agents

These commands require a running ArfanPeek1 and return one JSON object on stdout, including on refusal.

```sh
arfanpeek layout inspect --json
arfanpeek layout apply plan.json --dry-run
arfanpeek layout apply plan.json
arfanpeek layout next --window w1
```

Inspection returns a revision, the current pick mode, valid presets in menu order, and window IDs, frames, visible screen frames, minimum sizes, and last selected preset indices. Geometry is in AppKit points from the bottom left. A null visible frame means the window cannot currently be positioned. Preset labels come from the menu. Layout responses omit page URLs, titles, page content, preset file paths, and raw YAML diagnostics.

Supply the revision from inspection and use zero-based preset indices from that same response. Pass `-` for a plan on stdin.

```json
{
  "expectedRevision": "paste the current revision here",
  "changes": [
    {"op": "preset", "window": "w1", "preset": 2},
    {"op": "mode", "mode": "preview"}
  ]
}
```

Plans accept 1 to 128 changes, with at most one preset selection per window and one mode change. The app validates the whole plan before making changes. A stale revision requires a new inspection. A dry run reports the intended changes and current state without moving windows or saving mode. Applying returns the requested changes and resulting state, including its revision. Refusals include a code and, for an invalid change, its zero-based index. Layout commands only read the preset files.

`layout next` uses the same cycle as **Next Preset** and returns the resulting state. Specify a window ID when multiple windows are open.
