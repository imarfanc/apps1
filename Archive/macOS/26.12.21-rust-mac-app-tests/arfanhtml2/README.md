# ArfanHtml2

macOS 14+, Rust and Xcode Command Line Tools. From this directory:

- `./build.sh --run` builds and opens `build/ArfanHtml2.app`.
- `./build.sh --selftest` builds and runs the native checks.
- `build/ArfanHtml2.app/Contents/MacOS/ArfanHtml2 --snap /tmp/toolbar.png` renders only the Rune layer, not the native web views.

Rune (pinned in Cargo.toml) owns the desktop window and toolbar. Sources/Bridge.swift installs an AppKit split view under the toolbar. The local sidebar has its own WKWebView with a message handler. The page viewer uses a separate WKWebView without that handler and a persistent data store per library and app ID. Run the bundle, not `cargo run`: it includes the native library and sidebar files.

Select html-library1 (port 8123) or html-library2pr (8124). Sources/Config.swift defines the library folders and launch commands. Starting a server requires Rex and confirmation. Servers stay running after the window closes.

Shortcuts: ⌘B sidebar, ⇧⌘F controls, ⌘, settings, ⌘R reload, ⌘[ / ⌘] history, ⌥⌘↑ / ⌥⌘↓ previous/next app. Drag the macOS title bar to move the window.

Libraries are under `~/Documents/github1/`. Use the sidebar’s Library selector. In icon rail mode click Apps to open the selector. The title bar has one sidebar toggle. Navigation stays under the selected server’s `/HTML/` URLs; external hyperlinks open in the system browser. External frames, inline data/blob navigations and non-library downloads are blocked. This is not a network sandbox: only open trusted libraries.

Use `./build.sh --release --run` for an optimized build. Local builds are ad-hoc signed. Set `SIGN_IDENTITY` to an installed Apple signing identity for hardened runtime signing of both the executable and Swift library.

Run `./build.sh --window-test` with a nonempty catalog running to verify the live WebKit list and sidebar toggle.
