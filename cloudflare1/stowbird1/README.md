# stowbird1

Private storage for files and JSON, for the apps you build. It has its own accounts, dashboard and API, and depends on no other project. The plan is [`cf7/_plans/cf7-v3.html`](../../../cf7/_plans/cf7-v3.html), in the cf7 repo.

- **Live:** https://stowbird1.arfanc.workers.dev, with docs at [`/docs`](https://stowbird1.arfanc.workers.dev/docs)
- **On Cloudflare:** the Worker `stowbird1`, its `Registry` Durable Object, and the private R2 bucket `stowbird1-files`

## Commands

```sh
pnpm install
vp run dev        # build, then preview at http://127.0.0.1:8073
vp run demo       # both dashboards with sample data at http://127.0.0.1:8076, no Google account needed
vp run test       # quick tests
vp run test:local # the whole service, tested on this computer
vp run test:live  # deploys a throwaway copy, tests it, then deletes it. About a minute and a half
vp run deploy     # production
```

`test:live` creates `stowbird1-test` and `stowbird1-test-files` with random keys and made-up people. It never touches production.

## The owner

The first person to sign in whose verified Google address matches the `OWNER_EMAIL_HASH` secret becomes the owner. It works once. Everyone else needs an invite, made in the dashboard's owner tab.

The secret is the SHA-256 hash of the address in lowercase. To set it without leaving it in your shell history:

```sh
read -rs "address?Google address: "
printf %s "$address" | shasum -a 256 | cut -d' ' -f1 | tr -d '\n' | node_modules/.bin/wrangler secret put OWNER_EMAIL_HASH --name stowbird1
```

For local use, put the same hash in `.dev.vars` as `OWNER_EMAIL_HASH=…`.

## Where things are

| Place | What it does |
| --- | --- |
| `src/routes/` | Sends requests to the public API (`/v1/`) or the dashboard's own (`/api/`) |
| `src/auth/` | Keys and passes, and Google sign-in through Shoo |
| `src/storage/` | Decides who can do what, moves the bytes, and holds the starting limits |
| `src/http/` | Answers, refusals and the owner's record of problems |
| `dashboard/ledger/` | The main dashboard, at `/` and `/ledger`, with each app on one page |
| `dashboard/classic/` | The other dashboard, at `/classic`, with a tab for each app |
| `dashboard/logic/`, `dashboard/parts/` | What both dashboards share |
| `public/` | Docs page, OpenAPI file, `llms.txt` and security headers |
| `tests/` | Tests, and the test copy's entry, which production never includes |

`AGENTS.md` here, and in `src/`, `dashboard/` and `tests/`, has the conventions for changing things.

## If something goes wrong

- **Stop everything:** owner tab, "pause everything". Nothing is deleted.
- **A key leaked:** revoke it. The next request fails, and so do its passes and links.
- **Going back to an older deploy:** `node_modules/.bin/wrangler rollback --name stowbird1`
- **Restoring the database:** Cloudflare can take a Durable Object back up to 30 days, but there's no button for it here. An old copy could bring back revoked keys, so revoke every key and end every session before turning the service back on.

Request logs are off, because they would contain file names. The owner tab lists recent problems instead: when, which part broke and the kind of error.
