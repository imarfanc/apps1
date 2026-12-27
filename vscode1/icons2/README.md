# icons2

A personal file icon theme for Cursor and VS Code. No extension code runs in the editor.

## Install

1. Run **Extensions: Install from VSIX...** and choose the `.vsix` file in `release/`.
2. Run **Preferences: File Icon Theme** and select **icons 2**.

To install or force an update from a terminal:

```sh
cd ~/Documents/GitHub/apps1/vscode1/icons2
cursor --install-extension "release/icons2-$(node -p 'require("./package.json").version').vsix" --force
```

Then run **Developer: Reload Window**.

Edit `metadata.jsonc` here to change this extension's prefix, display name,
description, version and theme label. Use the same prefix as Explorer 2 to
keep the entries together. Run `npm run package` here to rebuild Icons 2.

## Change icons

- To change an existing icon, replace its SVG in `icons/` using the same filename.
- For a new icon, put the SVG in `icons/custom1/`. In `theme.json`, give it a name under `iconDefinitions`, then use that name in `folderNames`, `fileNames` or `fileExtensions` (without the leading dot).
- For examples, search for `custom-cloudflare1` and `custom-yamlbin1` in `theme.json`. They map the `cloudflare1` and `yamlbin1` folders to the matching SVGs in `icons/custom1/`. Open and closed folders share one icon.
- Use an explicit SVG color instead of `currentColor` so the icon stays visible on dark backgrounds.

Run `npm run package` here to rebuild, then reinstall the VSIX and reload the window. No `npm install` step is needed.

Based on [Material Icon Theme 5.41.0](https://github.com/material-extensions/vscode-material-icon-theme) (MIT, see LICENSE).
