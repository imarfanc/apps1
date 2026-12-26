# src: the Worker

Shared rules are in `../AGENTS.md`.

| Folder | Responsible for |
| --- | --- |
| `routes/` | `app.ts` sends each request to `api.ts` (`/v1/`) or `dashboard.ts` (`/api/` and `/shoo/callback`) |
| `auth/` | `keys.ts` makes and reads secrets. `shoo.ts` is Google sign-in |
| `storage/` | `registry.ts` is the database and every decision. `store.ts` moves bytes. `names.ts` checks names, `limits.ts` holds the limits |
| `http/` | `http.ts` builds and reads answers. `refuse.ts` is every answer other than yes. `failure.ts` records what broke |

`index.ts` is the entry. `worker-types.d.ts` is generated and ignored by Git.

## Access

- `/v1/` takes `Authorization: Bearer` and ignores cookies. `/api/` takes the session cookie and ignores keys. Keep them apart.
- A key (`stowbird1_…`) sent with an `Origin` header is refused, even if it's wrong. A pass (`stowp_…`) works only from its own web page.
- Changes under `/api/` need `Origin` to equal `ORIGIN`.
- Shoo only proves who someone is. `Registry.signIn` decides who gets in: the owner once, by `OWNER_EMAIL_HASH`, and everyone else by invite. Sessions last an hour.
- A sign-in returns to the dashboard it started from: `/`, or a page listed in `PAGES` in `routes/dashboard.ts`. Never return to an address the browser sent.

## Storage

- Only the Registry decides. Each public method is one or more `step()`s, and a step that refuses undoes what it wrote. Nothing inside a step can wait.
- To add a caller-facing method, use `ask()` for keys, passes and app contents, `act()` for a signed-in person and `ownerAct()` for the owner. They check access and count the request.
- Use `this.now()`, not `Date.now()`, so tests can move the clock.
- Saving is `begin`, then the bucket, then `commit` or `abort`. `begin` sets the space aside. An upload with no ending is dropped after 10 minutes, by the hourly cleanup or the next save.
- Bucket objects have random names. People's names for things exist only in the Registry. Nothing is deleted from the bucket directly: put it in `erase`.
- Files need a `Content-Length` because they stream to the bucket. Bins don't, because they're read first.
- Database row writes are the free plan's tightest limit, and an index adds some to every save. `tests/live.test.ts` checks the count.

## Errors

- Throw `Refuse` for anything the caller can fix or expect. Its message is shown to people.
- Anything else becomes a plain 500. `report()` saves only the time, the part and the error's kind, for the owner's page. Don't call it for something an anonymous visitor can cause.
