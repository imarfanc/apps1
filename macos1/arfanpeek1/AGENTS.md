# ArfanPeek1

- Swift and Apple frameworks only. The Picked Element and New Window windows are local pages in `Resources/Web/` (`panel.css` is shared), shown by `Sources/WebPanel.swift` with no network. Text from web pages only ever goes in as text, never as markup. Shiki (`Resources/vendor/shiki.js`) is the only library.
- Never put a PNG and text in one clipboard item: clipboard histories keep only the picture. See `Sources/Clipboard.swift`.
- The DOM code in `Sources/PickerScript.swift` runs in its own content world and must never change the page.
- One window shows one page. No title bar, traffic lights or other chrome; keep the native frame and shadow. The window must not be draggable, on purpose: no grip, no ⌘-drag. Presets place it and the edges resize it. ⌘W, ⌘M, ⇧⌘C and ⇧⌘I must work even when a page grabs every key.
- Input and highlighting while picking stay native (`PickOverlay`), so pages never see a pick and screenshots stay clean.
- Presets are YAML in `Resources/presets/`, copied to the user's folder on first launch. Upgrades from the legacy layouts add the new layout file once. Never overwrite the user's copies. The reader (`Sources/Presets.swift`) skips a bad preset and says why.
- The CLI (`Tools/arfanpeek.swift`) and `Sources/Control.swift` are two ends of one protocol. Change them together, with the CLI's help text.
- Run `./build.sh --selftest` after changes. It opens windows and needs an unlocked Mac; don't type during its few seconds.
