# ArfanHtml5

- Use Swift, AppKit and WebKit only. No third-party dependencies.
- Keep both windows full-height and titlebar-free. Preserve sidebar dragging.
- Edit sidebar and Settings in `Resources/Web/`. Never expose the native bridge to library pages.
- Keep tests in `tests/`. Run `./build.sh --selftest`; for UI changes, run `./build.sh --ui-test` with html-library1 serving Contrast.
