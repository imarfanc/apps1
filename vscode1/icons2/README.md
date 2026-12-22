# Icons 2

A personal file icon theme for Cursor and VS Code. No extension code runs in the editor.

## Install

1. Run **Extensions: Install from VSIX...** and choose the `.vsix` file in `release/`.
2. Run **Preferences: File Icon Theme** and select **Icons 2**.

## Change icons

- To change an existing icon, replace its SVG in `icons/` using the same filename.
- For a new icon, put the SVG in `icons/custom1/`. In `theme.json`, give it a name under `iconDefinitions`, then use that name in `folderNames`, `fileNames` or `fileExtensions` (without the leading dot).
- For example, search for `custom-folder` in `theme.json` to see how `yamlbin1` uses `icons/custom1/custom-folder.svg`. Add another folder name with the same value to reuse it. Open and closed folders share one icon.
- Use an explicit SVG color instead of `currentColor` so the icon stays visible on dark backgrounds.

Run `npm run package` here to rebuild, then reinstall the VSIX and reload the window. No `npm install` step is needed.

Based on [Material Icon Theme 5.41.0](https://github.com/material-extensions/vscode-material-icon-theme) (MIT, see LICENSE).
