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
- `./build.sh --selftest` checks folder and manifest parsing, static file access, URL policy and storage IDs offline.
- `./build.sh --ui-test` checks the embedded server, sidebar, Settings and network rules with Contrast and Markdown page in `library1`. If `pr-library1` is present alongside it, the test also switches libraries and opens the private apps in nonpersistent WebKit views. No separate server is needed. Test code only goes into `build/tests/`.

On macOS 14.5 or later, unzip the archive matching your Mac and drag `ArfanHtml2.app` into Applications. Copy the library folder separately and add it in Settings. The default build is ad hoc signed, not notarized, so macOS may block it on another Mac.

The preview server uses Swift and Network.framework, not Python. The first launch compiles `preview/serve.swift` into `build/preview-server`; subsequent launches reuse it until the source or launcher changes. Use `b` for Chrome, `a` for Ardia, `c` to copy the link, and `x` or Ctrl-C to stop. Run `PORT=8056 ./preview/preview.sh` to use another port.

The build script shows the app version, step count and elapsed time. The local counter in `build/count` increments once per successfully signed and verified build, including test builds. Reopening an installed copy does not increment it.

Use ⌘B or click the sidebar button to toggle the sidebar, or drag the button to move the window. ⌘S hides the sidebar, its button and the window traffic lights so the page fills the window. Press ⌘S again to restore the previous layout.

⌘R refreshes the catalog. ⇧⌘R reloads the current page. ⌘1 brings back the main window. ⌘, opens Settings, including Libraries and About. ⌘Q quits.

**Help → ArfanHtml2** shows the running version and opens the About tab. Enable **Settings → Developer → Dev Mode** to show the Dev menu and WebKit’s right-click **Inspect Element** action in the sidebar, Settings and the open app. Dev Mode is off by default and remembered across launches.

**Dev → Inspect Current App** (⌥⌘I) opens Web Inspector for the selected HTML app. **Inspect Sidebar** (⇧⌥⌘I) reveals the sidebar if needed and inspects it separately. **Open Rex** launches or activates Rex without running a command.

## Folder libraries

On first use, ArfanHtml2 looks for `~/Documents/GitHub/libraries1/library1` and `~/Documents/GitHub/libraries1pr/pr-library1` if present. To add another library, choose **Settings → Libraries → Add Library…** and select the folder containing `_meta` and `APPS`, not `APPS` itself. Only paths are saved in `~/Library/Application Support/ArfanHtml2/folders-v2.json`. Previous library lists are not imported or overwritten.

```text
library1/
  _meta/_library.yaml          # schema_version: 2, library.name
  APPS/
    loom1/                     # _app.yaml, index.html, svgs/favicon.svg
    test1/
      _meta/_group.yaml        # schema_version: 2, group.name
      contrast1/               # _app.yaml, index.html, svgs/favicon.svg
```

The viewer reads the simple schema-2 YAML subset used by `libraries1`: `app.name`, `app.description`, inline `catalog.tags`, `appearance.favicon`, and `runtime` fields `runs` (frame), `entry_point` (default `index.html`) and optional `secondary_links` (label/path pairs). Assets and links use relative paths. Invalid apps are skipped. The sidebar shows each app’s SVG or its initial. ⌘R rescans the folders; no generated catalog is required.

Each registered folder gets a read-only Swift HTTP server bound to `127.0.0.1` while the app runs. A stable port derived from the folder path preserves browser storage across launches. If that port is occupied, Settings reports the error instead of trusting a different server. Free the port and press ⌘R. Removing a library stops its server without deleting files. Quitting stops all servers.

Shared scripts, styles, fonts and images live in `_shared/` beside `APPS/`. Reference `../../_shared/` from a direct app and `../../../_shared/` from a grouped app. YAML datasets are served only under the app’s `data/` folder. Hidden paths, symlinks, manifests and directory listings are excluded. Regular resources are limited to 32 MiB. Audio and video stream in chunks and support byte ranges for seeking.

Each app has its own WebKit data store. WebKit can load assets from that app and `_shared/`, not sibling app data. A clicked link to another app’s entry page switches to its isolated viewer. Only add trusted folders: network and navigation rules are not an OS sandbox.

### Cadence, Spool and Prism · Google sign-in

**Spool** transcribes a sample, audio file or microphone recording. Only its main page can request microphone access, with permission. The signed app requires the audio-input entitlement and NSMicrophoneUsageDescription; the build checks the entitlement. If permission was denied, enable ArfanHtml2 under System Settings → Privacy & Security → Microphone. Transcribe sends up to two minutes of audio to `https://backend1.arfanc.com/stt`. New transcripts are stored privately on backend1. Use Save edits after changing text. Its callback uses `http://localhost:26359/shoo/callback` and the matching preview is `pnpm spool`.

In `library1` → **Backend1 tests** → **Cadence**, click **Continue with Google**. The app runs locally but uses only the deployed backend1 speech API. No local Worker or preview command is needed. New scripts and audio are stored online; older local recordings are not uploaded. macOS opens Shoo and Google in `ASWebAuthenticationSession`; sign in there, not in the library viewer. Each app keeps its own sign-in in memory across page reloads and app switches. Sign out, quit ArfanHtml2 or let the Shoo token expire (up to one hour) to end it. Nothing is saved to disk by the native login.

**Prism** uses only the private `/images` API. Its callback is `http://localhost:26360/shoo/callback` and its preview is `pnpm prism`.

Only `cadence/index.html`, `prism/index.html` and `spool/index.html` in `~/Documents/GitHub/libraries1/library1/APPS/tests2/` get these exceptions. A clicked link starts a fixed authorization request. No script message handler is installed. Only Cadence may fetch `https://backend1.arfanc.com/tts` and its subpaths. A copied manifest or another library with the same name cannot opt in.

The Cadence return address is `http://localhost:26355/shoo/callback`, the same origin as the standalone preview so recordings belong to the same user. ArfanHtml2 briefly serves just `cadence/shoo/callback/index.html` there, or checks that an existing `pnpm speech` preview serves the same file. The page sends native codes to `arfanhtml2-shoo://callback`. Swift checks the per-login state and exchanges the code using PKCE. Normal browser logins still use Shoo's script. Run `TEST_SPEECH_ONLY=1 ./build.sh --ui-test` to test login restoration, logout and recording with a generated tone instead of the microphone. Set `TEST_LIVE_SPEECH=1` when running `./build.sh --ui-test` to check the production endpoint filter without signing in or generating audio.

Click the magnifier to search all registered libraries by name, description, group, path or tag. Results are grouped by library. Enter opens the first match, ↓ focuses the list and Escape closes search.

Edit or replace the monochrome icons in `Resources/svgs/` using the same filenames and view boxes. Reload the preview or rebuild the native app to see changes. The UI uses each icon’s alpha as a mask so it follows the current theme.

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
