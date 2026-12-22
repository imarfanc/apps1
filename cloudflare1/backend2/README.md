# backend2

One HTTPS Worker, D1 and private R2. The separate local HTML apps do not ship with it.

## Try it on this Mac

1. Open **Backend2 tests** in ArfanHtml2 (refresh with ⌘R), or open any `index.html` under `~/Documents/GitHub/libraries1/library1/APPS/backend2-tests/`. No build, local server or redirect.
2. Open the ignored `.backend2/test-logins.json` file in this backend directory. For **Shared list**, paste `shared-list` → `tester` as the key. For other pages use `tester` or `second` as the username and the matching value in that site's section as the password. Keep this file private. Refresh signs you out.
3. All six call `https://backend2-preview.arfanc.workers.dev`. The preview starts with **test models only**: a placeholder pixel, a tone and sample text. Real providers need both a key and an explicit model grant in admin. No backend1 data is connected.

## Owner setup

`keys.env` is the private input file. If missing, copy `.env.example` to `keys.env` with mode 600. Never commit it. Blank optional provider fields are not uploaded. To revoke a previously uploaded key, remove it from Cloudflare Worker secrets too. Wrangler's CLI login does not grant browser admin access.

1. In Cloudflare Zero Trust → Access → Applications, add a **self-hosted application** covering the whole dedicated hostname (for example `admin-backend2-preview.arfanc.com`). Allow only the single verified Cloudflare sign-in email for `imarfanc`, using email OTP or your configured identity provider. No wildcard, bypass, service token or group policy. Use a hostname in the same Cloudflare account.
2. Set `ACCESS_ISSUER` to the team's `https://<team>.cloudflareaccess.com` URL (no trailing slash), `PREVIEW_ADMIN_HOST` to the hostname only and `PREVIEW_ACCESS_AUD` to the Access application's AUD tag. Check `ADMIN_EMAIL` matches the verified owner. Do **not** use a username as an email.
3. `pnpm try` deploys and runs online checks. When configured it checks that Access intercepts the admin hostname, then opens it in **Ardia**. `pnpm admin` reopens it. The public Worker never serves the dashboard. In admin, select a site → Settings → choose models and daily limits. Saving settings signs that site's users out.

## Development

`pnpm install` then `pnpm check` for TypeScript and JS syntax. `pnpm try images` deploys and exercises just images; `pnpm try` exercises all six. `pnpm test` runs checks over HTTPS without deploying. These use the test logins, fixture models and actual preview quotas. `pnpm discard` redeploys a previous verified code snapshot, **not** a data rollback. Keep `.backend2/` private and backed up: it records the provisioned resources, preview credentials and snapshots.

Live is separate. Do not promote or remove backend1 until the manual checks and migration gates in PLAN.md pass. Live needs its own hostname and Access application. No automatic migration of private data or registrations.

See `/llms.txt` on the API host for the HTTP interface and `src/apis/` for the registry and model options. Direct sign-in is opt-in: `POST /sites/<id>/local-session` with JSON `{method: "password", username, secret}` or `{method: "shared", secret}` returns `{token, expiresAt}`. Use `Authorization: Bearer <token>` for subsequent requests. Never put credentials in HTML.
