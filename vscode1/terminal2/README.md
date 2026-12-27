# terminal2

Install the VSIX from `release/` in RSCode. Run **View: Open View… → Right Terminal** in a trusted window. The view opens in the secondary sidebar (right by default). The built-in bottom terminal stays independent.

One login shell starts in the first local workspace folder, or your home directory. Hide the sidebar to keep working in the same session. Type `exit` to end it, then press Enter for a fresh shell.

Requires RSCode’s bundled `node-pty` on macOS. To rebuild, run `npm ci` and `npm run package`.

## Extension metadata

Edit `metadata.jsonc` in this folder. The `prefix` appears before the display name in the Extensions list. Use `""` to remove it. Run `npm ci` once to install the terminal libraries. Run `npm run package` here to update the manifest and build this extension. Install the new VSIX from `release/` and reload the editor.
