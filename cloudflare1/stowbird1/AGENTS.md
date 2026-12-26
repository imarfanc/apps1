# stowbird1

Private storage for files and JSON bins: one Cloudflare Worker, one SQLite Durable Object (`Registry`) and one private R2 bucket. `README.md` covers setup, the owner secret and recovery. `../../../cf7/_plans/cf7-v3.html` is the plan, in the cf7 repo.

## Layout

| Path | What's there |
| --- | --- |
| `src/` | The Worker. See `src/AGENTS.md` |
| `dashboard/` | Two React dashboards on shared logic. See `dashboard/AGENTS.md` |
| `tests/` | Tests, the test-only Worker entry and the demo. See `tests/AGENTS.md` |
| `index.html`, `ledger.html`, `classic.html` | The pages at `/`, `/ledger` and `/classic`. The first two load the same dashboard. All are build inputs in `vite.config.ts` |
| `public/` | Docs page, OpenAPI file, `llms.txt`, 404 page and `_headers`, which holds the security policy |
| `wrangler.jsonc` | Top level is the local preview, `env.test` a throwaway copy, `env.production` the live site |

## Commands

Run these here. `vp` is Vite+, and packages come from `pnpm install`.

| Command | What it does |
| --- | --- |
| `vp run check` | Generates the Worker types, then type-checks |
| `vp run test` | Quick tests |
| `vp run test:local` | The whole service, tested on this computer at port 8075. Run it after any change to `src/` |
| `vp run build` | Type-checks and builds both dashboards |
| `vp run demo` | Both dashboards with sample data at http://127.0.0.1:8076. The sign-in button needs no Google account |
| `vp run dev` | Builds, then previews at http://127.0.0.1:8073 with real Google sign-in |
| `vp run test:live` | Creates a throwaway copy on Cloudflare, tests it, then deletes it |
| `vp run deploy` | Production |

`test:live` and `deploy` change Cloudflare. Run them only when asked.

## Rules for every change

- **Data stays readable both ways.** Production has a database. A new table or a new row in `settings` is safe. A new column isn't: the previous version inserts without column names, so rolling back would break it.
- **Answers are a contract.** Don't change the status, `code` or fields of anything under `/v1/` or `/api/`. Adding a field is fine. Update `public/docs.html`, `public/openapi.yaml` and `public/llms.txt` when `/v1/` changes.
- **Nothing private in logs.** Request logs are off because addresses hold file names. Never log or save a name, path, email address, key or error message for debugging.
- **Secrets are hashes.** Keys, passes, links, invites and sessions are stored only as SHA-256. The full text is shown once.
- **No secrets in Git.** `.dev.vars` is ignored. Never print one.
- Write what people read in plain, short sentences.
