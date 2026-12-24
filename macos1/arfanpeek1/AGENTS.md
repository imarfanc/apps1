# ArfanPeek1

- Swift and Apple frameworks only, no web UI. One exception: Shiki (`Resources/vendor/shiki.js`) colors HTML, in JavaScriptCore.
- The DOM code in `Sources/PickerScript.swift` runs in its own content world and must never change the page.
- One window shows one page. No title bar, traffic lights or other chrome; keep the native frame and shadow. The window must not be draggable, on purpose: no grip, no ⌘-drag. Presets place it and the edges resize it. ⌘W, ⌘M, ⇧⌘C and ⇧⌘I must work even when a page grabs every key.
- Input and highlighting while picking stay native (`PickOverlay`), so pages never see a pick and screenshots stay clean.
- Presets are YAML in `Resources/presets/`, copied once to the user's folder. Never overwrite the user's copies. The reader (`Sources/Presets.swift`) skips a bad preset and says why.
- The CLI (`Tools/arfanpeek.swift`) and `Sources/Control.swift` are two ends of one protocol. Change them together, with the CLI's help text.
- Run `./build.sh --selftest` after changes. It opens windows and needs an unlocked Mac; don't type during its few seconds.
