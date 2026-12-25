# ArfanKeys1 preview (look-alike)

ArfanKeys1 draws its keyboard natively in Swift and AppKit, so it has no web pages to show. This
preview is an **HTML re-creation** of the native interface, built by reading `Sources/`. It is not
the app's real interface. It uses the app's real layouts and word lists, and it types into a sample
text box on the page instead of into other apps.

## Run it

Run `./preview/preview.sh` from `macos1/arfankeys1`, then open <http://127.0.0.1:8058/>.
The first launch compiles the local Swift server. Set `PORT` to change the port. Use `b` for
Chrome, `a` for Ardia, `c` to copy the URL and `x` or Ctrl-C to stop.

The launcher shows one state at a time in a frame. Each state is `app.html` with a query string, so
you can open those links directly too, at any window size. A narrow window shrinks the keyboard to
fit, as the app does on a small screen.

| Parameter | Shows |
| --- | --- |
| `layout=<id>` | That layout, by file name: `mac-ansi`, `mac-full`, `mac-compact`, `numpad`, `shortcuts1`, `shortcuts2`, `shortcuts3`, `shortcuts2-full`, `youtube1`, `youtube2` |
| `text=<text>` | Puts this text in the sample box, caret at the end, so suggestions follow it |
| `provider=off\|apple\|haiku\|jev\|openai` | The AI suggestions choice. A provider that needs a key is marked as having one, unless `key=0` |
| `split=1` / `split=0` | Show AI suggestions on their own line, on or off |
| `suggestions=0` | Suggest words above the keys, off |
| `latch=shift,command` | Latch modifiers for one key (lit, no dot). Names: `shift`, `control`, `option`, `command`, `fn` |
| `lock=command` | Lock modifiers (lit, with the dot) |
| `caps=1` | Caps Lock on (green light) |
| `menu=1` | The ••• menu open |
| `tooltip=<label>` | The hover bubble of the key with that label, like `Paste` |
| `settings=general\|suggestions\|showhide\|advanced` | The Settings window on that pane |
| `sample=1` | Adds the same sample learning as the app's `--render-settings --advanced`, when nothing is learned yet |
| `trusted=0` | No Accessibility access: the yellow line in the header, and keys are dropped |
| `appearance=dark\|light\|system` | The keyboard's Appearance setting |
| `size=60…120` | A Resize preset |
| `hidden=1` | Start with the keyboard hidden |
| `reset` | Forget everything the preview saved in this browser |

Parameters set saved choices, as in the other previews, so a later state without that parameter
keeps it. **Reset saved state** in the launcher clears them (everything under `arfankeys1:` in
`localStorage`).

`document.documentElement.dataset.preview` is `"ready"` once the requested state is showing.

## How it works

| File | Re-creates |
| --- | --- |
| `keys.mjs` | `Keys.swift`, `Layout.swift`, `LayoutCatalog.swift`, the `KeyboardEngine` in `Typing.swift`, and `TooltipContent` in `Tooltip.swift`: the same layout parser, sticky modifiers, fn remapping, smart punctuation and labels |
| `words.mjs` | `WordTracker` (`Suggestions.swift`), `WordList` (`Words.swift`), `Learning.swift`, and the pause-then-ask `Predictor` in `Prediction.swift` |
| `panel.mjs` | The panel drawing: `KeyboardPanel.swift` (header), `KeyboardView.swift` (keys, sizes, gaps, radii, colours, icons, controls), `SuggestionBar`, the tooltip bubble, the sliders and the mute button |
| `settings.mjs` | `Settings.swift` and the Settings window (`SettingsWindow.swift`, `AdvancedLearningView.swift`) |
| `frontapp.mjs` | `SystemKeyOutput`: interprets the key codes and chords the keyboard sends, inside the sample box |
| `sound.mjs` | `Sound.swift`: the same synthesised clicks, played with Web Audio |
| `nsmenu.mjs` | An NSMenu look-alike with section headers and submenus |
| `symbols.mjs` | Hand-drawn stand-ins for the SF Symbols the layouts use |
| `app.mjs` | `App.swift` and `KeyboardPanelController`: settings sync, menus, sizing, the physical keyboard |

Nothing is copied from `Resources/`. At start the preview fetches `./Resources/Layouts/<id>.json`,
`./Resources/Words/english.txt` and `./Resources/Words/phrases.txt`. A browser cannot list a
folder, so the layout file names are kept in `LAYOUT_FILES` at the top of `app.mjs`. **When you add
a layout to `Resources/Layouts/`, add its name there too.** A layout file with a mistake shows its
error under Layout in Settings, as the app does. **Reload** in Settings reads the files again.

Settings, learned words, usage counts and the keyboard size are kept in `localStorage` under
`arfankeys1:`. API keys are never kept: Save throws the key away and remembers only that one was
saved.

**When the native interface changes, update the look-alike in the same turn**: the Swift file and
its counterpart above. Each `.mjs` file names the Swift it follows.

## What it can't show, and how it differs

Acted out (a notice says what the app would do):

- Typing into other apps. Keys go to the sample box. Shortcut keys act out what a text field does
  where they can (⌘A, ⌘C, ⌘X, ⌘V and ⌥⇧⌘V with a preview-only clipboard, ⌘Z, ⇧⌘Z, ⌘⌫, ⌘ and ⌥
  arrows, ⌃A, ⌃E); others, F-keys, Paste App (⇧⌘V) and esc only show a notice.
- YouTube layouts: their keys (K, J, L, arrows…) type into the sample box; in the app they reach
  YouTube in Chrome.
- Opening apps and web pages (`open`, `url` keys), the volume slider, the mute button and the
  YouTube speed slider: they move, but change nothing.
- Accessibility access. With `trusted=0` keys are dropped; clicking the yellow line pretends it
  was switched on after a moment.
- Caps Lock switches only the preview's own lock, not the Mac's.
- AI providers. Nothing is sent anywhere. Jev and OpenAI Decisions answer the way the app's own
  `--render-predictions --split` demo does (the last four candidates, reversed). Claude Haiku and
  Apple Intelligence answer with the first four local candidates. The badge light, the pause before
  asking, Test and the usage table behave as in the app.
- API keys and the Keychain, Open at login, Export… and Open Folder for layouts, and Quit (the
  keyboard and menu bar icon go away until you reload).
- The menu bar icon is a stand-in in the page's top bar. The shortcut (⌃⌥⌘K at first) works only
  while the page has the keyboard focus. Hot corners are saved but not watched.

Not in the preview:

- The macOS spelling service and the system dictionary (`/usr/share/dict/words`). Suggestions
  come from learning, the bundled phrases and `english.txt` only.
- Labels from your input source. The preview uses the US layout, Option layer included.
- App icons: an `open` key without its own icon shows the app's name, as the app does when the app
  is missing. SF Symbols are simple look-alikes.
- Resizing by dragging the panel's edges (use the Resize presets), the window level above
  launchers, latched modifiers reaching physical mouse clicks, and the key-repeat rates from System
  Settings (the preview uses the macOS defaults).
- Your own layouts folder (`~/Library/Application Support/ArfanKeys1/Layouts`).

Look: the panel is a translucent HTML box, not the HUD material, so its background differs a
little. Text is drawn with the browser's system font, so sizes are close but not exact. The app
starts in Dark appearance; the preview starts on Match system, so it follows your browser.
