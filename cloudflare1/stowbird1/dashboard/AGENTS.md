# dashboard: two layouts, one set of logic

Shared rules are in `../AGENTS.md`.

| Folder | Responsible for |
| --- | --- |
| `logic/` | Calls to `/api/`, sign-in, the address and the state behind each view. Hooks and functions, no layout |
| `parts/` | Pieces both dashboards show: dialogs, the file viewer, the chart, account and owner forms. Styled by `parts.css` |
| `ledger/` | The main dashboard, at `/` and `/ledger`: apps down the side, and each app on one page of tables |
| `classic/` | The dashboard at `/classic`: folder tabs, with a view for contents, keys, usage and connect |

## Conventions

- `classic/` and `ledger/` never import from each other. If both need something, move it to `logic/` or `parts/`.
- A layout folder has `main.tsx` (theme and styles), `App.tsx`, `AppPage.tsx`, `Owner.tsx` and `style.css`. `classic/` also has a file for each view.
- Both use the same addresses after the `#`, such as `#/<app id>/keys`, so switching dashboards keeps your place.
- A feature belongs in both dashboards, unless it's only about layout.
- Types come from the Registry's own methods in `logic/api.ts`. Import only types from `src/`.
- `parts.css` loads first. Each `style.css` sets `--deck`, `--paper`, `--soft` and the `--shiki` code colors for it.
- The page never scrolls, only `main` does. Don't use `window.scrollTo`, `100vh` or anything wider than `main`. Wide tables go in a `.scroll` box.
- Show code with `parts/Code.tsx`. It loads Shiki only when needed, and stays plain text if that fails or the text is over 50,000 characters. Never use it for a key. Editors stay plain text boxes.
- Call the server through `load`, `send` and `call`. Show errors with `useTell`. A 401 returns to the sign-in page by itself.
- Never keep a key in state longer than its "copy this" window. Never put one in the address or in storage.
- The security policy in `public/_headers` allows no outside scripts, fonts, pictures or requests, and no WebAssembly.

To add another dashboard: a folder here, a page beside `classic.html`, its name in `vite.config.ts`, and its name in `PAGES` in `src/routes/dashboard.ts`.

Check changes with `vp run demo`, wide, at 390 px and in a short window.
