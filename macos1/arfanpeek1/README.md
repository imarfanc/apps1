# ArfanPeek1

A Mac window that shows exactly one page, made for telling an agent precisely which element you mean. AppKit and WKWebView, Swift only. Needs macOS 14.5 and Apple's Swift 6 Command Line Tools.

- `./build.sh --run` builds and opens `build/ArfanPeek1.app`. Add `--release` first to optimize.
- `./build.sh --selftest` runs the tests against a separate copy, with its own clipboard and settings.

## Window

It opens http and https URLs, `localhost:8000`, `:8000` and local HTML files. A link to another page, or one that opens a new tab, gets its own window. Redirects, forms and page scripts stay in the same window.

There is no title bar and there are no buttons. Drag the top 10 pixels or hold ⌘ and drag anywhere to move it; drag an edge to resize; double-click the top edge to zoom.

| Keys | |
| --- | --- |
| ⇧⌘C | Pick an element |
| ⇧⌘P | Turn the preview before copying on or off |
| ⇧⌘I | Web Inspector |
| ⌘R | Reload |
| ⌘N, ⌘O | Open a URL, open a file |
| ⌘W, ⌘M | Close, minimize |

## Picking

Move the pointer to highlight. ↑ goes to the parent, ↓ goes back down or to the first child. Click or press Return to choose, Escape to cancel. The page never receives the click.

A pick copies text with the URL, selector, path, text, box, main styles, screenshot file and outer HTML, plus the screenshot itself as a PNG. With **Page → Show Preview Before Copying** on, a window shows all of that first, with Copy, Pick Again and Cancel.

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
```

`-w` can be left out when one window is open. The command talks to the app over a Unix socket that only your Mac user can open, the same approach as ArfanTerminal1's `arfanterm1`. `eval` runs with the page's own access, including your sign-ins there.
