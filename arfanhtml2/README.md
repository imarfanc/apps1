# ArfanHtml2

Swift and AppKit host three separate WKWebViews: the sidebar, Library Settings and the selected HTML app. The local interfaces use HTML, CSS and JavaScript with locally bundled Glisse and React under `Resources/Web/`. The viewer has no script message handler. No npm install is needed. Build on macOS 14.5 or newer using Apple's Swift 6 Command Line Tools.

- `./preview/preview.sh` serves the shared sidebar and Settings at http://127.0.0.1:8055/ with sample data, stand-in traffic lights and the sidebar toggle. Switch System, Light or Dark to check both appearances. Click Pick element, then a control to copy its reference. Reload to reset.
- `./build.sh --run` builds and opens `build/ArfanHtml2.app`.
- `./build.sh --install` installs or updates the signed, optimized app in `/Applications`, then opens it. Only an older version is replaced. Equal or newer versions open without rebuilding.
- `./build.sh --install-only` does the same installation without opening the app. Both commands accept `APPLICATIONS_DIR` for testing in another existing folder.
- `./build.sh --zip` builds and verifies both architecture-specific ZIPs in `build/release/`.
- `./build.sh --zip-arm` creates only `ArfanHtml2-<version>-arm64.zip` for Apple silicon Macs.
- `./build.sh --zip-x86` creates only `ArfanHtml2-<version>-x86_64.zip` for Intel Macs.
- `./build.sh --release --run` enables Swift optimization.
- `./build.sh --selftest` checks the URL policy, manifest, launcher and storage IDs offline.
- `./build.sh --ui-test` checks the live library, three views, sidebar toggle and local network filter. Start html-library1 first; the test expects Contrast. Test code only goes into `build/tests/`.

On macOS 14.5 or later, unzip the archive matching your Mac and drag `ArfanHtml2.app` into Applications. Libraries and their servers are separate. The default build is ad hoc signed, not notarized, so macOS may block it on another Mac.

The preview server uses Swift and Network.framework, not Python. The first launch compiles `preview/serve.swift` into `build/preview-server`; subsequent launches reuse it until the source or launcher changes. Use `b` for Chrome, `a` for Ardia, `c` to copy the link, and `x` or Ctrl-C to stop. Run `PORT=8056 ./preview/preview.sh` to use another port.

The build script shows the app version, step count and elapsed time. The local counter in `build/count` increments once per successfully signed and verified build, including test builds. Reopening an installed copy does not increment it.

Use ⌘B or click the sidebar button to toggle, or drag it to move the window. ⌘R refreshes the catalog. ⇧⌘R reloads the current page. ⌘1 brings back the main window. ⌘, opens Settings, including Libraries and About. ⌘Q quits.

The sidebar uses each app’s embedded SVG from `/catalog.json` and falls back to its initial if the icon is missing or invalid. No separate image requests are needed.

Click the magnifier to search all registered libraries with a reachable catalog. Results are grouped by library. Enter opens the first match, ↓ focuses the list and Escape closes search. ⌘R rechecks the servers while searching.

Edit or replace the monochrome icons in `Resources/svgs/` using the same filenames and view boxes. Reload the preview or rebuild the native app to see changes. The UI uses each icon’s alpha as a mask so it follows the current theme.

By default the app looks for html-library1 and html-library2pr under `~/Documents/github1`. It reads simple indented `library.name`, `server.port` and `server.preview` scalar fields from `_library.yaml`, not arbitrary YAML. Only folder paths are saved in `~/Library/Application Support/ArfanHtml2/libraries.json`. Existing library lists are copied on first launch after the rename. The internal bundle identifier stays unchanged to preserve WebKit storage. Removing an entry never removes files or stops a server.

No server runtime is bundled. The app can use a running compatible server directly. Optional Run in Rex uses macOS AppleScript to ask the separately installed Rex app to run `uv run serve.py` or `./serve.sh` after confirmation. The shell script must be executable. Stop waiting cancels the startup check, not the Rex server. Those external libraries have their own requirements. Only use trusted libraries: navigation checks and WebKit content rules are not an OS sandbox.

## Updating the web bundle

Only needed when changing `Resources/vendor/entry.js` or upgrading Glisse. Run from the project root with npm, in a temporary directory so the app stays dependency-free at build time:

```sh
vendor="$PWD/Resources/vendor"
(
  set -e
  cd "$(mktemp -d)"
  cp "$vendor/entry.js" .
  npm install --ignore-scripts --no-audit --no-fund glisse@1.0.2 react@19.3.1 react-dom@19.3.1 scheduler@0.28.0 esbuild@0.28.2
  node_modules/.bin/esbuild entry.js --bundle --minify --global-name=UI --outfile="$vendor/ui.js"
  for pkg in glisse react react-dom scheduler; do
    node -p "'$pkg '+require('./node_modules/$pkg/package.json').version"
    cat "node_modules/$pkg/LICENSE"
  done > "$vendor/LICENSES.txt"
)
```
