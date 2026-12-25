# ArfanKeys1

Rules for working in `macos1/arfankeys1/`. Read [README.md](README.md) for behavior and the file map.

- Keep it native Swift and AppKit: no web view, server, package manager or third-party library.
- The keyboard must never take keyboard focus or become the front app. Keep the panel non-activating.
- Layouts are JSON in `Resources/Layouts/`. A new layout should need no code; the self-tests check every bundled one.
- API keys live in the Keychain only, under the service name in `Prediction.swift`. Never log or store them elsewhere.
- Self-tests use isolated preferences, type nothing, play nothing, send nothing and leave the Keychain untouched. Keep it that way.
- Edit `Tools/draw-icon.swift` to change the artwork, then run it to rewrite `Resources/AppIcon.png`.

## Preview

`preview/` is a look-alike: an HTML re-creation of the native keyboard and its Settings window, built by reading `Sources/`, since
the app has no web pages. Read `preview/README.md`. It reads the real layouts (`Resources/Layouts/`) and word lists (`Resources/Words/`) from `Resources/` at run time; never copy
those files into `preview/`, and never make `Sources/` or `Resources/` depend on the preview. **When the
native interface changes (keys, colours, sizes, menus, suggestions, Settings, or a new layout file), update the look-alike in the same turn**, and note any difference
you leave in `preview/README.md`. Run it with `./preview/preview.sh`. It does not replace native checks.

## Build and test

- Keep test code in `tests/`. Run `./build.sh --selftest` and `./build.sh` to check both entry points. Warnings are errors.
- Use `./build.sh --zip` for packaging changes. Install only when asked.
- Report automated checks separately from what was verified in the running app.
