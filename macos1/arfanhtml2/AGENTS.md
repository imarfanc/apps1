# ArfanHtml2

- Use Swift and Apple frameworks only. Web UI exception: local Glisse/React bundle in `Resources/vendor/`.
- Keep both windows full-height and titlebar-free. Preserve sidebar dragging.
- Edit sidebar and Settings in `Resources/Web/`. Never expose the native bridge to library pages.
- Keep tests in `tests/`. Run `./build.sh --selftest`; for UI changes, run `./build.sh --ui-test` with `libraries1/library1` available. The app serves it directly.
