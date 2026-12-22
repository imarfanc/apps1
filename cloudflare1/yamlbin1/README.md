# YAMLBin

One Cloudflare Worker serves the dashboard (`/`), API reference (`/#api`) and private bins (`/b`). A SQLite-backed Durable Object stores the latest document per bin. No separate database setup. The playground uses in-memory examples; it never syncs them to the Worker.

See the [YAMLBin glossary](docs/glossary.md) for common terms.

## Run locally

Use Node 24+ and pnpm. From this directory:

```sh
pnpm install
# First run only: create a local key in an ignored file.
(umask 077; set -C; printf 'YAMLBIN_KEY=%s\n' "$(openssl rand -hex 32)" > .dev.vars)
pnpm dev
```

Click **Connect** and paste the value from `.dev.vars`. Local bins are separate from deployed bins. Run `pnpm check` for type checking, local Worker integration tests and a deployment dry run. Wrangler builds the UI from `web/` automatically.

## Deploy and manage access

1. Use `pnpm exec wrangler login` and choose a unique Worker name in `wrangler.jsonc` if deploying a separate instance.
2. For a new instance, make a private, ignored `.secrets.json` file like the following, replacing **each** placeholder with a different long random value. `YAMLBIN_APPS` is optional and is a JSON-encoded **string**.

   ```json
   {
     "YAMLBIN_KEY": "<owner key>",
     "YAMLBIN_APPS": "{\"test1\":\"<first app key>\",\"test2\":\"<second app key>\"}"
   }
   ```

3. Run `pnpm exec wrangler deploy --secrets-file .secrets.json`. Subsequent code-only deploys use `pnpm run deploy`. Keep this file outside the asset directory; never commit it. Without the owner secret, the API fails closed.

The owner sees and edits all bins. Each app key can create, list, read, update and delete **only bins created for that app**. Create a bin using the key that will access it, not the owner key. To rotate a key, keep its app name and change the value. To revoke an app, remove its entry and redeploy the secret map (use the string `"{}"` for none). The dashboard remembers the connected key in tab session storage; **Disconnect** removes it.

## Owner console (`/admin`)

Open `/admin` and enter `YAMLBIN_KEY`, or click **Admin** from an owner-connected dashboard. The sign-in form is public, but the Worker checks the owner key on every admin request. An app key cannot list other apps, view the overview or reveal keys.

- **All bins** shows the app, ID, size, version and last update. Filter by app or open a bin in the editor. Bins created with the owner key are marked **Owner only**.
- **App keys** lists the configured apps, masked keys and bin counts. **Reveal** fetches just the chosen app key. The dialog hides it after 30 seconds or when you switch tabs. The owner key is never returned.
- **Disconnect** clears the current tab’s session. Use separate tabs if you want to work as an app and the owner at the same time.

## HTTP contract

Send `X-Access-Key: <key>` or `Authorization: Bearer <key>` on every request. `X-Master-Key` is accepted for compatibility. No cookies or URL keys. CORS supports browser clients. All bins are private; JSONBin privacy and version-history flags are not needed.

| Request | Result |
| --- | --- |
| `GET /b` | `{ bins: [metadata, ...] }` newest first |
| `POST /b` | Create, return `201 { metadata }` and `Location` |
| `GET /b/:id` | Stored YAML text and `X-Bin-Name` |
| `GET /b/:id/latest` | `{ record, metadata }` as JSON |
| `PUT /b/:id` | Replace the entire document, return `{ metadata }` |
| `DELETE /b/:id` | Permanently remove the bin, `204` |

Write one UTF-8 `application/yaml` document (128 KiB maximum, string keys, finite numbers, no aliases or custom tags). YAML comments and formatting are retained. `application/json` writes produce fresh YAML and **do not** preserve comments. Set `X-Bin-Name` on create or replace for a name (1–100 printable ASCII characters). Metadata includes `id`, `name`, `createdAt`, `updatedAt` and `version`. Send the read `ETag` back in `If-Match` on PUT or DELETE to prevent lost updates. On `412` reload and merge. Without this header the latest write wins. Errors are JSON `{ message }`.

## Local HTML examples

The separate HTML library's `HTML/yamlbin1/test1/` sends YAML directly. `test2/` uses the JSON adapter to maintain `users` and `todos` mappings. Run `python3 serve.py` from that library and open the apps at `http://127.0.0.1:8123/HTML/yamlbin1/test1/` and `http://127.0.0.1:8123/HTML/yamlbin1/test2/`. On a new checkout copy each `configs/config.example.js` to `configs/config.js`, point it at the Worker origin and use distinct scoped keys. With blank IDs the apps can create their own bins.

These are local learning apps. Their configs are accessible to the browser. Shoo separates the displayed lists, **not** API permissions between people. For a public app, keep the app key server-side, verify the identity token there, and only expose records the signed-in person is allowed to access.
