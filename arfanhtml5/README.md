# ArfanHtml5

Swift and AppKit host three separate WKWebViews: the sidebar, Library Settings and the selected HTML app. The local interfaces use plain HTML, CSS and JavaScript under `Resources/Web/`. The viewer has no script message handler. There are no package dependencies. Build on macOS 14 or newer using Apple's Command Line Tools.

- `./build.sh --run` builds and opens `build/ArfanHtml5.app`.
- `./build.sh --release --run` enables Swift optimization.
- `./build.sh --selftest` checks the URL policy, manifest, launcher and storage IDs offline.
- `./build.sh --ui-test` checks the live library, three views, sidebar toggle and local network filter. Start html-library1 first; the test expects Contrast. Test code only goes into `build/tests/`.

Use ⌘B or click the sidebar button to toggle, or drag it to move the window. ⌘R refreshes the catalog. ⌘, opens Settings, including Libraries and About. ⌘Q quits.

By default the app looks for html-library1 and html-library2pr under `~/Documents/github1`. It reads simple indented `library.name`, `server.port` and `server.preview` scalar fields from `_library.yaml`, not arbitrary YAML. Only folder paths are saved in `~/Library/Application Support/ArfanHtml5/libraries.json`. Removing an entry never removes files or stops a server.

No server runtime is bundled. The app can use a running compatible server directly. Optional Run in Rex uses macOS AppleScript to ask the separately installed Rex app to run `uv run serve.py` or `./serve.sh` after confirmation. Those external libraries have their own requirements. Only use trusted libraries: navigation checks and WebKit content rules are not an OS sandbox.
