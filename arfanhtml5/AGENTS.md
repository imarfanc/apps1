# ArfanHtml5

- Use Swift, AppKit and WebKit only. Web UI exception: local Glisse/React bundle in `Resources/vendor/`.
- Keep both windows full-height and titlebar-free. Preserve sidebar dragging.
- Edit sidebar and Settings in `Resources/Web/`. Never expose the native bridge to library pages.
- Keep tests in `tests/`. Run `./build.sh --selftest`; for UI changes, run `./build.sh --ui-test` with html-library1 serving Contrast.
