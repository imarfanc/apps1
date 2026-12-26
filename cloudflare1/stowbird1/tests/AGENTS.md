# tests

Shared rules are in `../AGENTS.md`.

| File | What it's for |
| --- | --- |
| `unit.test.ts` | Names, keys, and failures that are hard to cause for real. It uses made-up storage |
| `live.test.ts` | The whole service over HTTP. It must work on this computer and on Cloudflare |
| `local.sh` | Runs `live.test.ts` against a copy on this computer (`vp run test:local`), or keeps it open with sample data (`vp run demo`) |
| `live.sh` | Runs `live.test.ts` against a throwaway copy on Cloudflare (`vp run test:live`), then deletes it |
| `worker.ts` | The entry both copies use. It's the real code with made-up sign-in, a clock that jumps and controls under `/api/test/` |
| `sample.mjs` | Fills the demo |

## Conventions

- `worker.ts` must never be in the production build. Every control needs the random `X-Test-Key` made for that run.
- `live.test.ts` runs in order and shares its people, apps and clock. Put back any limit you change. The last test jumps days ahead, so add new ones before it.
- The clock only goes forward: `control("jump?ms=…")`. Jump past a minute after using up a per-minute limit.
- Use made-up people at `stowbird.test`. Never use a real address, key or file.
- Test what a caller sees. Use `control("dump")` only for what callers can't see, such as saved totals.
- For a bug fix, undo the fix and see the test fail before trusting it.

To run one test, use `tests/local.sh -t "part of its name"`. A few need data from earlier tests, so run them all if one fails alone. `PORT` changes the port.
