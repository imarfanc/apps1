# ArfanMenu3 preview

The app's real web surfaces (`Resources/Web/`) running in a browser with a sample state: the settings
window (Settings, Presets and Shortcuts), the menu bar popover, the Quick Panel, the App Switcher and the
App Launcher. App Palette's panels are native, so only its Settings Page is here.

## Run it

From `macos1/arfanmenu3`, run `./preview/preview.sh` and open http://127.0.0.1:8057/.

The launcher shows one state at a time in a frame. Each state is `app.html` with a query string, so
you can open those links directly too, at any window size.

| Parameter | Shows |
| --- | --- |
| `page=main\|popover\|quick\|switcher\|launcher\|clipboard\|permissions` | That surface (`main.html`, `popover.html`, `quick.html`, `switcher.html`, `launcher.html`, `clipboard.html`, `permissions.html`, the standalone Permissions window); the default is `main` |
| `access=none\|ready\|waiting\|all` | What macOS allows, for the Permissions window and page: nothing, control only (the default), screen recording waiting for a restart, or everything. Allow… and Restart walk through the rest |
| `macos=27.3` | macOS 27.3's names and steps, where Accessibility became System & App Protection Override |
| `layout=bottom\|left\|right\|window` | With `page=clipboard`, Clipboard History in that layout, at the panel's size for it; the default is `bottom` |
| `route=NAME` | A page of the settings window, by the routes `WindowManager` lists (`trackpad`, `corners`, `appSwitcher`, `statistics`, `shortcuts`, `launch`, `windows`, `browser`, …) |
| `theme=liquid\|classic` | That theme, for this load only |
| `reset` | Forget the settings and shortcuts changed in this browser |

`document.documentElement.dataset.preview` is `"ready"` once the requested state is showing.

`screenshot-picker.html` is different: the screenshot picker is native (`ScreenshotPicker.swift`), so
this page copies its look (the dim, the white border, the size label and the hint, with the same words)
over a pretend desktop, and answers the same keys: drag, click, Space, Escape and a right click. What a
shot would have been shows in a card in the corner. **S** is scrolling capture (`ScrollingCapture.swift`,
from 1.9.0): drag over the long page, scroll, then Return or Done; the stitched picture here is a copy
of the page, not real joining. **L**, **P** and **T** are copied too: L goes through the last areas (one
over the Safari page to start with, then whatever you shoot, 3 at most), P leaves a dragged area on
screen with handles and a Done button, and T counts down 5 seconds before the shot (Escape stops it).
The help card's words come from `PickerHint.make`. Change the page when the picker changes.

`screenshot-editor.html` copies the native editor the same way (`ScreenshotEditor.swift`): the panel a
click on the shot's corner card opens, with its toolbar (Pen, Arrow, Box, Text, Crop, Undo, Show in Finder,
Save, Copy) over a drawn sample shot. Marks use `ScreenshotMarkRenderer`'s numbers (red, 4 pt lines, 22 pt
bold text, the same arrow head), a click with no drag makes nothing, a click with Crop clears the crop, and
⌘Z, ⌘C, ⌘S and Escape work as in the app. Copy tries the real clipboard; Save shows the edited picture
with its would-be name and a Download link. Escape or ✕ leaves the corner card, which opens it again.
Change the page when the editor changes.

`center-switcher.html` copies the native center switcher (`AppSwitcherCenterPanel.swift`) over a pretend
desktop, with `AppSwitcherCenterLayout`'s sizes and six sample apps (Music is a pin that is not open, Mail
is hidden). Click the desktop, then hold Option and press Tab: it opens on the app in front with its
focused window highlighted, as the app does from 1.20.9. The keys are the app's: Tab or → next app,
Shift-Tab or ← back, ` through windows, ↓ and ↑ between apps and windows, W to quit and H to hide the
highlighted app (the starting Keys while it's open), letting go of Option or Return
to switch, Escape to close. Open switcher opens it without a key held, for a mouse. The bar picks Show
windows as, Windows shown, Appearance and Stop at the end while holding Tab, as on the Center switcher tab. Window pictures are drawn
stand-ins. Change the page when the panel changes.

## How it works

`app.mjs` installs `mock.mjs` as `window.webkit.messageHandlers.menu3` (and `chrome`), then loads the
page and its scripts through the shared `./page.mjs`. Nothing in `Resources/Web/` knows
about the preview. The popover, Quick Panel and App Switcher are shown at their native sizes on a plain
backdrop.

`sample.mjs` is a `StateSnapshot` built from the defaults in the Swift types (gestures, hot corners,
settings, App Switcher configuration, symbol groups and languages), plus a few sample shortcuts, a menu
bar item, running apps, and App Palette on for Finder and Chrome with their presets' actions. `mock.mjs` replies to each request the way `WebBridge.swift` does: settings,
gestures, hot corners and shortcuts change the snapshot, which is saved in `localStorage` under
`arfanmenu3:` and sent back as a `state` event. Running a shortcut reports a pretend result. SF Symbols
are drawn with the Lucide icons ArfanEdit1 bundles, and app icons are coloured letters. Context menus
are an HTML copy (`./menu.mjs`).

## What it can't show

- Anything that acts on the Mac: gestures, hotkeys, MiddleClick, SuperKey, Keep Awake, hot corners,
  running scripts, launching or quitting apps, the default browser and window sizes (sample rows).
- SF Symbols and real app icons.
- Native parts: the menu bar item, the drag strip, the Liquid Glass material, permission prompts and
  the hotkey recorder (the preview picks ⌃⌥⌘K).
- WebKit behaviour. The preview is whichever browser you open it in, not WKWebView.

When you add a request type or a snapshot field to the app, add it to `mock.mjs` or `sample.mjs` too.

`clipboard-history.html` is the first mock of the Clipboard History, kept as the proposal it was approved
from; the real page is the "Clipboard History" tab (`app.html?page=clipboard`), and Settings › Clipboard is
`app.html?route=clipboard`.
