# ArfanHtml3

`./build.sh --run` builds and opens the macOS app. `./build.sh --release --run` uses an optimized Rust build. Requires macOS 14+, Rust, and Xcode Command Line Tools.

Rune renders the full window, sidebar, search, library menu, and selection state. Rust fetches and validates loopback catalogs and checks navigation. Sources/PageHost.swift embeds only the selected page using native WKWebView with a per-app persistent store. No HTML sidebar, page message handler, or full-width title bar.

Click the library name to switch libraries or open the folder in Finder. Click the bottom status row to reload the catalog. Click the toggle to collapse or restore the sidebar. Drag it four points or more to move the window instead. Use ⌘Q to quit.

Open Library Settings with ⌘, or from the library dropdown. Add a folder with `_library.yaml` containing `library.name`, `server.port` and `server.preview`. The list is saved to `~/Library/Application Support/ArfanHtml3/libraries.json`. Removing an entry never removes its files or stops a server. Run in Rex checks for an existing catalog, then asks before starting `./serve.sh` or `uv run serve.py`. Only run trusted folders.

Alternatively, start a server manually:

- `cd ~/Documents/github1/html-library1 && ./serve.sh` (8123)
- `cd ~/Documents/github1/html-library2pr && ./serve.sh` (8124)

Tests live in `tests/unit/` (URL validation) and `tests/live/` (catalog and WebKit). `cargo test` checks URL rules. `./build.sh --selftest` also checks the live Python catalog. With the Contrast entry present, `ARFAN_TEST=1 build/ArfanHtml3.app/Contents/MacOS/ArfanHtml3` loads that page, checks its height and exits.

This version does not implement downloads, or the icon rail. Only use trusted library pages: navigation checks do not sandbox their network requests.
