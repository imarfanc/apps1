# themes2

Nine color themes for RSCode and VS Code. The theme picker groups them under `themes2 - dark - <name>` and `themes2 - light - <name>`.

| Theme | Type | Look |
| --- | --- | --- |
| Red Dusk | Dark | Burgundy surfaces with the original Red syntax colors |
| Harbor Night | Dark | Deep blue-teal with aqua and amber |
| Moss Grove | Dark | Forest green with lime and clay |
| Violet Hour | Dark | Indigo with lilac and pink |
| Carbon Ink | Dark | Near-black with pale blue functions and muted lavender keywords |
| Copper Glow | Dark | Espresso brown with copper keywords, gold functions and sage strings |
| Electric Tide | Dark | Midnight blue with cyan functions, pink keywords and mint strings |
| Paper Lantern | Light | Warm cream with rust and olive |
| Glacier Day | Light | Cool white with blue and pine |

Run **Extensions: Install from VSIX...**, choose the newest package in `release`, then pick a theme in **Preferences: Color Theme**.

The package identifier is still `local.red-dusk`. Each theme has a stable settings ID, so renaming a theme preserves existing selections.

Red Dusk is based on Microsoft’s MIT-licensed Red theme as bundled with RSCode.

## Extension metadata

Edit only `metadata.jsonc` in this folder.

- Change a name under `themeNames` to rename a single theme. Keep its file path.
- Change `themeLabelFormat` once for all picker labels. For example, `"{mode} · {name}"` gives `dark · Carbon Ink`.
- The `prefix` applies to the Extensions list. Use `""` to remove it.

Run `npm run package` here to update the manifest and theme names and build the extension. Install the new VSIX from `release/` and reload the editor.
