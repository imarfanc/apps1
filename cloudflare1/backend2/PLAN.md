# backend2 — build plan

**Register a site once. Choose how people sign in, what they can save, and which APIs they can use.** A site can be a website, an HTML page or a Mac app. All of them use backend2 over HTTPS. **Backend and admin online only. The six standalone test pages run locally.**

Use four words in the admin panel and developer guide:

| Word | Question it answers | Example |
| --- | --- | --- |
| **Site** | Which app is this? Is it on? | Prism, running on a Mac and using the online backend |
| **Sign-in** | Who is using it? | One person with private work, or a group sharing the same work |
| **Collection** | Where does the app save something? | `drafts`, `favorites`, `settings` |
| **API** | What can the app ask backend2 to do? | `ai-image-gen1`, limited to 20 pictures a day |

A user sees **Sign in → My work → Sign out**. A developer gets a public site ID, a backend URL, and a working example. An admin can create, pause, or change a site without editing TypeScript or deploying anything.

## What to keep and what to change from backend1

| What backend1 does today | Decision for backend2 |
| --- | --- |
| `sites.ts` and `apply-sites.ts` choose one login per site, write three kinds of site rows, and special-case Cadence, Spool and Prism. | One site record with an immutable ID, editable name and on/off switch. Store settings in the admin panel's database. Register allowed addresses as settings, not exceptions in code. |
| `src/logins/` returns an owner string like `apps.ada`. Storage, quotas and admin code interpret parts of it. | Use separate `siteId` and `userId` everywhere. Neither an address nor a username is a storage key. |
| `/store` already has named collections, pagination and version checks. | Keep those. Don't make anyone provision a database to save a second kind of thing. |
| `src/tts.ts`, `stt.ts` and `images.ts` each combine models, limits, generation and a private library. The three apps load model choices with history. | Give each API its own inputs and provider code. Share model discovery, limits and saved results. Changing a model shouldn't require changing the admin panel. |

Keep one TypeScript Cloudflare Worker, a plain HTML/JS admin page, D1 for records, and private R2 for bytes. No local Worker, emulated storage, local server or offline fallback. Open the standalone HTML clients directly on the Mac. Only their API requests go online.

## Fast online testing

**Edit → `pnpm try images` → refresh the local page → keep or discard.** Never deploy the test sites. They live in a separate repository.

- **Try:** deploy the changed Worker and its admin assets to one reusable Cloudflare preview. The separate test sites call it over HTTPS. Run the relevant checks over HTTPS against that deployed build and print pass/fail, build ID and site ID. Keep the backend URL stable so the next edit only needs a refresh. A failed build leaves the previous preview available.
- **Check all:** `pnpm try` without a site runs the full online suite and opens the protected preview admin in Ardia when configured. Use disposable test accounts and fixtures. Check the deployed Worker over HTTPS, not a local Wrangler harness. Use small test budgets for live provider checks.
- **Discard:** `pnpm discard` restores the last good preview code and assets and rechecks the deployed version. This does not undo migrations or database writes. Never reset the working tree or touch live data. A developer can then drop the unwanted source changes separately.
- **Keep:** `pnpm publish:verified` releases the exact build that passed the full suite, not whatever is now in the working tree. Record the previous live version for rollback. Use backward-compatible migrations: reverting code does not undo database writes or provider charges.

Set up the preview once with its own D1, R2, test secrets and site registrations. It has no access to live storage. Both preview and live are online. The link selects the deployment; users never pick a server. Mark preview pages **TEST** so it's clear their data can be discarded.

## 1. Admin: one list, one switch

```text
Backend2                                  Search sites…    + New site

Site        Status   Sign-in          Collections   APIs / used today
Prism       On       Personal         2             Images  7/20      [Turn off]
Cadence     On       Personal         0             Speech 18/100     [Turn off]
Spool       Off      Personal         1             Listen  3/100     [Turn on ]
Family      On       Shared           3             —                 [Turn off]
```

Show every site, including empty and disabled ones. Search by name or ID; filter by status. Click a row for **Sign-in**, **People**, **Collections**, **APIs & limits**, and **Connect**. Show counts and usage first, not private prompts or files.

**New site:** enter a name → choose sign-in and who can join → enable collections and/or specific APIs → review and turn on. Start off, with no access. Connect shows the site ID, registered callbacks and a copyable `fetch` example. Only `imarfanc` can register sites. No second `sites.ts` to overwrite changes.

### Admin login: Cloudflare Access, only `imarfanc`

Open the admin URL → sign in through Cloudflare Access → see the site list. No backend2 admin account or second login. A site session never grants admin access.

- Protect the **entire admin hostname** (HTML, assets and admin API) on both live and online preview, with separate Access applications. Don't expose admin routes on the public API, `workers.dev` or alternate preview URLs.
- At setup, confirm the exact verified email belonging to `imarfanc` and allow only that address in Cloudflare Access. Deny everyone else by default. Keep the address out of Git. Never authorize by display name, typed username, email domain or team membership.
- On every admin request, verify the signed Cloudflare Access assertion against the expected team issuer, application audience, expiry and owner email. Deny access if configuration or proof is missing. Require same-origin requests and CSRF protection for changes. Record actions without credentials or user content.
- No site can grant admin rights. The test apps use disposable site accounts, never an admin bypass. Verify manually that `imarfanc` can open the panel and make changes; confirm signed-out visitors, another identity and ordinary site tokens cannot read the page or call the admin API.

### What “Turn off” means

Confirm **“Turn off Prism? People won't be able to sign in or open saved work. Nothing will be deleted.”** One D1 change sets the site off and increments its access version. Keep the site, settings, users, collections, results and usage counters.

- Check current site state on the primary database for every site request, including sign-in, callbacks, existing sessions, API calls and private downloads. No cached permission or direct public R2 URL. A disabled site returns **403**:

  ```json
  {"error":{"code":"site_disabled","message":"This app is turned off. Your saved work is still here. Contact the app owner."}}
  ```

- Clients show that message, keep unsaved edits and stop automatic retries. Don't send people into a sign-in loop. Use `401 sign_in_required` for expired sessions, `403 api_disabled` for one unavailable API, `409 version_conflict` for stale edits and `429 limit_reached` with a retry time for quotas.
- Block new work after the switch. A provider call already sent might still cost money. Check the access version again before starting paid work and before publishing its result; discard late output and clean up staged files. Already downloaded files can't be recalled.
- Turn on restores access after a fresh sign-in. Old sessions and pending links stay invalid because their access version no longer matches. Test this with a live session, not just the login page.

## 2. Sign-in: what backend2 exposes to a site

A hosted site needs **one Sign in button**, not a separate integration for every login method. The button opens the site's hosted sign-in page. Changing the choices on that page doesn't change the site's code.

| What the site does | What backend2 returns |
| --- | --- |
| Open `GET /sites/{siteId}/sign-in` in the browser | The site's sign-in page. On success, backend2 sends a one-time code to the registered return URL. |
| Exchange the code and PKCE verifier at `POST /session` | A backend2 session token and `expiresAt`. The site uses this token for collections, APIs and saved results. |
| Call `GET /me` | The site ID, a stable user ID within this site, whether work is personal or shared, and the features available now. |
| Call `POST /sign-out` | The current session ends. Other devices stay signed in. |

For a standalone local HTML page, opt in to direct sign-in on the site. Send a key or password over HTTPS to `POST /sites/{siteId}/local-session` and receive the same session response. Keep the token only in memory. No bundled credentials, callbacks, file uploads to a web host or local server are required.

For example, `GET /me` in Prism might return:

```json
{
  "siteId": "prism",
  "userId": "u_42",
  "access": "personal",
  "collectionsEnabled": true,
  "apis": ["ai-image-gen1"]
}
```

Show **My work** for `personal` and **Shared work** for `shared`. With shared access, everyone using that sign-in can see and change the same work. Say so before they sign in. Neither mode exposes another account's work.

The public site ID only selects the sign-in page. Send `Authorization: Bearer …` on subsequent requests. Backend2 derives ownership from the session; the site never supplies a user ID to read or write data. The site doesn't need provider tokens, passwords, email addresses or an account database. On `401 sign_in_required`, offer sign-in again. On `403 site_disabled`, show the message and stop.

## 3. Data: collections, not a database per feature

A collection is a named set of JSON records. When storage is enabled, the first successful write creates the collection for that user. No setup request, schema editor, or Cloudflare access. For example, a developer can save two kinds of data with the same session:

```js
// request adds the bearer token, sends JSON and surfaces error.code / error.message.
await request('PUT', '/collections/drafts/cover', { data: { prompt: 'A red kite' } });
await request('PUT', '/collections/settings/editor', { data: { theme: 'dark' } });
const draft = await request('GET', '/collections/drafts/cover');
await request('PUT', '/collections/drafts/cover', {
  data: { prompt: 'A blue kite' }, version: draft.version
});
```

- `GET /collections` lists names and counts. `GET /collections/drafts` pages through records. Create without a version; update and delete with the last version read. Check it atomically. Preserve unsaved edits on a conflict.
- Private by default: two users can both have `drafts/cover`. A shared sign-in gives a shared set without adding sharing rules to each record. Cap names, record size (start at 100 KB), collection count and total stored bytes per user and site.
- **Auth is separate from app data.** Collections never expose credentials or sessions. Apps can keep preferences in `settings`, but writing `admin: true` there grants nothing. An admin can disable a user, reset access or rotate a key without reading a secret.

One D1 per online deployment is enough initially. Key records by `(site_id, user_id, collection, record_id)`. Use the same site/user pair for API results and private R2 prefixes. Centralize scoped reads and writes, including lists and deletes. This is logical separation, not independent database backups; add a per-site export before migration. Defer raw SQL, public media, general uploads and temporary KV until an app needs them.

## 4. APIs: one way to discover, run and reopen work

An admin enables an API, selects models and sets daily limits. An app doesn't need general storage permission to keep AI results. Start with backend1's limits, adjustable down per site:

| API | Input | Saved result | Site budget per UTC day |
| --- | --- | --- | --- |
| `ai-tts1` | Text, voice, optional delivery | Private WAV; reuse identical requests by the same user | 100 attempts and 20,000 characters |
| `ai-stt1` | Validated WAV, up to two minutes | Editable transcript with version; never save source audio | 100 attempts and 3,600 seconds |
| `ai-image-gen1` | Prompt and supported settings | Private image and settings | 20 attempts |

```text
GET    /apis/{api}                 available models, supported inputs, defaults, limits
POST   /apis/{api}                 run once; return result metadata as JSON
GET    /results?api={api}          page through my saved results
GET    /results/{id}               metadata and text, if any
GET    /results/{id}/file          authenticated image or audio download
PUT    /results/{id}               edit text with version, for transcripts only
DELETE /results/{id}               remove my result and its file
```

Send JSON for speech and images; send `audio/wav` with `?model=…` for transcription. A run returns an ID, API, model, applied settings and the text or private file path. Empty speech detection returns no saved transcript. Turning off **generation** or retiring a model leaves previous results readable; turning off the **site** blocks everything. Make that distinction visible in admin.

### Example: add aspect ratio without breaking Prism

`GET /apis/ai-image-gen1` could include these illustrative model entries:

```json
{
  "defaultModel": "classic",
  "models": [
    {"id":"classic", "label":"Classic", "options":{}},
    {"id":"studio", "label":"Studio", "options":{"aspectRatio":{"choices":["1:1","16:9","9:16"],"default":"1:1"}}}
  ]
}
```

```js
await request('POST', '/apis/ai-image-gen1', {
  model: 'studio', prompt: 'A red kite', aspectRatio: '16:9'
});
```

Prism shows the picker only for Studio. Old requests without `aspectRatio` keep their old behavior. The server rejects an unsupported ratio or unknown option **before charging**, e.g. `400 unsupported_option` with `field: "aspectRatio"` and “Classic doesn't support aspect ratio. Choose Studio or remove this setting.” The provider adapter translates the value to provider-specific dimensions. Save the applied settings with the result so history still makes sense later.

### What a developer changes

- **New model, existing provider:** add a stable model ID, label, upstream ID and supported options to that API's model list. Reuse the adapter. No new route, table or admin checkbox code. New paid models require opt-in; don't silently change the default or substitute a different model.
- **New optional field:** define it once in the API module. Use that definition for validation, discovery and examples. Declare which models support it and implement the translation. Test old payloads, valid new payloads and unsupported combinations. Apps can ignore unfamiliar controls.
- **Breaking change:** if old calls would mean something different, require new input or return a different result shape, ship `ai-image-gen2` alongside `ai-image-gen1`. Opt sites in separately. Keep old results readable. Share the image budget across versions unless explicitly increased.
- **New API:** add `src/apis/<name>.ts` and one entry in `src/apis/index.ts`. Export the ID, label, input rules, models, metering unit, result type and `run` function. The router, admin options and developer guide read that registry. Start with ordinary TypeScript functions, not a plugin framework.

The Worker handles the common steps: verify session and permission → validate input and configured model → check for reusable work → atomically reserve budget → call provider → validate and save result. Bound request/response sizes and timeouts. Count attempted provider calls even on failure, not rejected inputs or cache hits. Never forward login tokens, expose provider keys or log prompts. Use provider fixtures in the online preview for repeatable failure and quota checks; never enable them on live sites.

## 5. Build order and proof it works

Start with the online preview and deploy/check/discard commands. Exercise each step through a local standalone site and HTTPS checks. Keep online backend1 running during development. Remove it only after steps 5–7 pass.

| Step | Build | Done when |
| --- | --- | --- |
| 1. One working site | Worker, numbered D1 migrations, owner-only Cloudflare Access, site list, shared key, sessions, collections, on/off. | Create Family from the panel, save two collections from the local `shared-list` site, turn it off, see `site_disabled` with the existing token, turn it on and sign in again. Both collections return. A second site can't read them. |
| 2. Personal accounts | Hosted sign-in, session exchange, `/me`, sign-out and People controls. | Two users save the same record ID independently. Change sign-in choices without editing the site. Check the same account on web and Mac, rejected code reuse and revoked access. |
| 3. First API | `ai-image-gen1`, model discovery, private results, R2 cleanup, quotas and a Prism-style demo. | Add the ratio option without changing the old client. Two simultaneous requests for the last slot make only one paid call. Pausing mid-run can't publish output. |
| 4. Two more APIs | `ai-tts1` and `ai-stt1`; extract only the common code the three actually share. | Replay a WAV without spending twice, edit a transcript safely, verify no source audio persists and reject another user's file ID. |
| 5. Verify standalone sites | Run all six local sites against the online preview. Rehearse discarding a failed change. Publish Connect examples and `/llms.txt`. | All checks below pass without backend1. Record the results for each site and deployed build. |
| 6. Move existing work | Rehearse export, import and rollback, then move each retained site and its data. | Every old client is migrated or explicitly retired. Nothing still depends on backend1. |
| 7. Verify the cutover | Stop backend1 reversibly and repeat the checks. | New sites and migrated clients still work, data matches and backups have been restored successfully in isolation. |
| 8. Remove backend1 and all old tests | Follow the cleanup list below. | Only backend2 and its new tests remain. Repeat the smoke tests after removal. |

### Standalone test sites — build alongside steps 1–4

Keep the six clients in the separate `libraries1` repository, under `library1/APPS/backend2-tests/`. Each is a standalone site. No backend2 source, files, SDK imports, shared scripts or build steps are needed. The backend does not read or deploy that folder. Each folder has its own `index.html` with inline JS and CSS, manifest and icon. Each opens independently without a parent page, backend1 code or old callback files. Give each its own registration and only the permissions it needs. No bundled secrets or fallback to backend1.

| New site | Try it as a user |
| --- | --- |
| `shared-list` | Enter a key or passphrase on two devices. Save tasks and settings separately, see shared edits, then rotate the secret. |
| `private-notes` | Open the local page, use two test accounts and verify that notes stay separate. Try a conflicting edit in two tabs. |
| `sign-in` | Open the same HTML file in a browser and the Mac viewer. Sign in to the same account on both, compare `/me`, then sign out on one and check that the other still works. |
| `speech` | Choose a model and voice, generate speech, replay, download and delete it. Check that reuse doesn't spend twice. |
| `transcribe` | Record or select a clip, transcribe, edit, reload and delete. Verify only the transcript was saved. |
| `images` | Switch models, check when aspect ratio appears, generate with and without it, reopen and delete an image. |

**Verification checklist:** record the backend2 build, HTTPS URL, client and pass/fail for each site. From a clean browser or Mac session, sign in, save, reload and sign out. Check isolation between sites and users. Turn the site off from admin while it's open: login, reads, writes, downloads and AI calls must show `site_disabled` where applicable. Turn it on, sign in again and confirm the work survived. Run automated checks on the deployed preview with provider fixtures, then one small real request per AI API under a test budget. Confirm no requests go to backend1.

### Move data, then remove the old system

**Step 6 — migrate one site at a time.** Inventory both old backend1 copies (including any saved data on the Mac), consumers, exact sign-in origins, users, grants, limits, D1 records, KV and R2 objects. Include public `/media` links, file uploads and scripts outside the old tests folder. Move any still-needed features or files before retiring their endpoints. Map old owners explicitly; don't split the shared `apps` namespace by guessing. Keep existing HTTPS audiences where possible. For old loopback callbacks, verify the identity mapping to the hosted callback before cutover. Require fresh sign-in and rotate credentials as needed.

Rehearse on an isolated online copy, separate from the disposable preview. Pause writes, export, import into separate backend2 resources and compare counts, versions and file checksums. Check access as two users. For retained clients, account for contract changes: Cadence reads WAV bytes from POST today; backend2 returns a file path. Spool and Prism should fetch models separately from history. Keep a rollback path and reconcile any new writes before switching back.

**Step 7 — turn off before deleting.** Back up the old source, configuration and retained data securely and test restoring them to isolated online resources. Temporarily disable online backend1 routes without deleting resources. Rerun the full checklist and open migrated work. If anything fails or still calls backend1, restore service, fix it and repeat. Do not proceed on partial results.

**Step 8 — remove all old tests and backend1.** Once the checks pass, confirm the deletion list against the inventory:

1. Remove the old Backend1 tests group in `libraries1/library1/APPS/tests2` (`test`, `test2`, `test3-neocities`, `test5`, `cadence`, `spool`, `prism`, old guides and group metadata), its hosted test copies, launchers and obsolete callbacks. Keep the new standalone sites and any migrated work outside that group.
2. Remove backend1's Worker, routes, old admin panel, test registrations and dedicated secrets. Remove its D1, KV and R2 resources only after verifying their IDs are exclusive to backend1 and the restore check passed. Don't delete shared domains, provider accounts or backend2 resources.
3. Remove the old `~/Documents/github1/backend1` project, including its automated tests and local state. Remove stale references in active docs, scripts and menus. Verify old endpoints are retired and rerun the online backend2 suite and local standalone sites.
