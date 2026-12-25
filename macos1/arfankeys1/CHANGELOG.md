# Changelog

## Unreleased

- Moved ArfanKeys1 to apps1 with a standalone build, isolated tests and a local preview. The keyboard keeps its existing settings and Keychain service.

- **Allow Accessibility access to type** puts ArfanKeys1 in the System Settings list, switched off, ready to switch on. macOS added it already, but a System Settings window that was open kept its old list; now that window is quit and the pane reopens once the app is in it.
- Apple Intelligence suggestions are better and quicker: a plain-text prompt with two examples, the likeliest words every time instead of sampled ones, and a model session loaded ahead of each request. When it ignores the letters typed so far, it is asked again and held to them, and only words the spelling service knows are kept. On 24 test sentences the right word was in the first three 19 times (was 17), with answers in 0.43 s instead of 0.66 s.
- AI suggestions no longer repeat one of the last two words typed ("so" after "thank you so") or end in punctuation ("doing?").
- **Settings › Suggestions › Show AI suggestions on their own line** puts the provider's words on a row above the local ones, with its badge at the right end; local vocabulary, dictionary and spelling words keep the row next to the keys, with room for 12 of their own. The keyboard grows by one row and keeps both while you type. Off at first, and only used while a provider is chosen and, if it needs one, has a saved key.
- Exports suggest `ArfanKeys1-data-26.10.29.json` and `ArfanKeys1-layout-<name>-26.10.29.json`: the app, the kind and the day as year.month.day.
- The bundle identifier is now `io.github.imarfanc.arfankeys1`, like every macos-apps1 app. Settings and saved web data carry over on the first launch; macOS asks again for permissions it had granted, such as Accessibility.
- The app icon is drawn into the macOS rounded-square shape at build time.
- `./build.sh` takes the same flags as every macos-apps1 app (`--selftest`, `--rosetta`, `--zip`, `--install`, `--open`), stops on an unknown flag, and builds for this Mac's architecture unless `--rosetta` is given. `build.py` now runs it.
- `--zip` writes `build/dist/ArfanKeys1-<version>-<arch>.zip` with a `.sha256` for each architecture. `--install` asks a running copy to quit and stops it after 5 seconds.

## 0.4.0

- The version this changelog starts from. Earlier changes are in the Git history.
