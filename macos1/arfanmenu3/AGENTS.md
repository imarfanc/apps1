# ArfanMenu3

- Swift and Apple frameworks only. Keep the local WebKit UI in `Resources/Web/`; never expose `Sources/Bridge/` to remote pages.
- `Sources/App/AppModel.swift` wires the engines in `Sources/Features/`. Preserve permission recovery, saved settings and shortcut migrations. Never change the user's system hotkeys during tests.
- Update `preview/mock.mjs` and `preview/sample.mjs` with bridge or snapshot changes. `./preview/preview.sh` serves sample data, not the native app.
- Keep test code in `tests/`. Run `./build.sh --selftest` with `uv` and Node on PATH. Check the regular build too: the test bundle uses its own entry point and identifier.
- Keep `CHANGELOG.md` current for user-visible changes; the About page reads it from the bundle.
