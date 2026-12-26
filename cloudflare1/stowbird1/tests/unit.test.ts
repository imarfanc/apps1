import { expect, test, vi } from "vite-plus/test";
import { highlight } from "../dashboard/logic/highlight.ts";
import { hash, makeSecret, random, readSecret } from "../src/auth/keys.ts";
import { setup } from "../src/routes/setup.ts";
import { handle } from "../src/routes/app.ts";
import { save } from "../src/storage/store.ts";
import { checkFolder, inFolder, nameFromPath } from "../src/storage/names.ts";

test("keys have the right shape, and typing mistakes are caught", async () => {
  const { id, text, hash: digest } = await makeSecret("stowbird1");
  expect(text).toMatch(/^stowbird1_[0-9A-Za-z]{12}_[0-9A-Za-z]{43}_[0-9a-f]{4}$/);
  expect(readSecret(text)).toEqual({ prefix: "stowbird1", id });
  expect(digest).toBe(await hash(text));
  const wrong = text.slice(0, 30) + (text[30] === "a" ? "b" : "a") + text.slice(31);
  expect(readSecret(wrong)).toBeNull();
  expect(readSecret("stowbird1_")).toBeNull();
  expect(readSecret((await makeSecret("stowp")).text)?.prefix).toBe("stowp");
  expect(new Set(Array.from({ length: 200 }, () => random(12))).size).toBe(200);
});

test("names keep folders, spaces and any language", () => {
  expect(nameFromPath("photos/lentil%20soup.jpg")).toBe("photos/lentil soup.jpg");
  expect(nameFromPath("%F0%9F%8D%B2/caf%C3%A9")).toBe("🍲/café");
  // Decoded once only.
  expect(nameFromPath("a%2520b")).toBe("a%20b");
});

test.each(["", "a//b", "/a", "a/", "..", "a/%2e%2e/b", "%2E", "a%2Fb", "a%5Cb", "a%00", "%E0%A4%A", "x".repeat(513)])("refuses the name %j", (name) => {
  expect(() => nameFromPath(name)).toThrow();
});

test("folders compare whole parts", () => {
  expect(inFolder("users/42/a", "users/42")).toBe(true);
  expect(inFolder("users/420", "users/42")).toBe(false);
  expect(inFolder("anything", "")).toBe(true);
  expect(checkFolder("photos/")).toBe("photos");
  expect(() => checkFolder("../x")).toThrow();
});

/** A database and bucket that do only what a test says. */
function fake(answers: Record<string, unknown>, FILES: object = {}) {
  const failed = vi.fn(async (_part: string, _name: string) => {});
  const store = { failed, ...answers };
  const env = { REGISTRY: { get: () => store, idFromName: () => "main" }, FILES, PER_ADDRESS: { limit: async () => ({ success: true }) }, ORIGIN: "https://stow.example" } as unknown as Env;
  return { env, failed };
}
const yes = (value: unknown) => async () => ({ ok: true, value });

test("a missing body with a length saves nothing", async () => {
  const [abort, commit, put] = [vi.fn(async () => {}), vi.fn(), vi.fn(async (_: string, bytes: Uint8Array) => ({ size: bytes.length }))];
  const { env, failed } = fake({ begin: yes({ sniff: false }), abort, commit }, { put });
  const request = (length: string) => ({ headers: new Headers({ "Content-Length": length }), body: null }) as unknown as Request;
  const caller = { by: "key", id: "k", hash: "h", address: "a" } as const;
  await expect(save(env, request("500"), caller, "files", "a.txt")).rejects.toMatchObject({ refusal: { status: 400, code: "cut_off" } });
  expect([put.mock.calls.length, commit.mock.calls.length, abort.mock.calls.length, failed.mock.calls.length]).toEqual([0, 0, 1, 0]);
  // An empty file is still fine.
  commit.mockResolvedValue({ ok: true, value: { name: "a.txt", etag: "v_1", size: 0, saved: 0, created: true } });
  expect((await save(env, request("0"), caller, "files", "a.txt")).status).toBe(201);
});

test("failures are recorded by part, without names, and the answer stays the same", async () => {
  const { text } = await makeSecret("stowbird1");
  const ask = (env: Env, init: RequestInit = {}) => handle(new Request("https://stow.example/v1/files/private-name.txt", { ...init, headers: { Authorization: `Bearer ${text}`, ...(init.headers as object) } }), env, {} as never);
  const item = { object: "o", etag: "v_1", size: 1, type: "text/plain", saved: 0 };
  const broken = async () => { throw new TypeError("private-name.txt"); };

  const database = fake({ read: broken });
  const answer = await ask(database.env);
  expect([answer.status, await answer.json()]).toEqual([500, { error: { code: "error", message: "Something went wrong. Try again." } }]);
  expect(database.failed.mock.calls).toEqual([["database", "TypeError"]]);

  const bucket = fake({ read: yes(item) }, { get: broken });
  expect((await ask(bucket.env)).status).toBe(500);
  expect(bucket.failed.mock.calls).toEqual([["bucket", "TypeError"]]);

  // Everything arrived, so this one is the bucket's fault. The caller still sees what they did before.
  const saving = fake({ begin: yes({ sniff: false }), abort: async () => {} }, { put: broken });
  const put = await handle(new Request("https://stow.example/v1/bins/a", { method: "PUT", body: "1", headers: { Authorization: `Bearer ${text}`, "Content-Length": "1" } }), saving.env, {} as never);
  expect([put.status, ((await put.json()) as { error: { code: string } }).error.code]).toEqual([400, "cut_off"]);
  expect(saving.failed.mock.calls).toEqual([["bucket", "TypeError"]]);

  // If recording fails too, the caller still gets an answer.
  const all = fake({ read: broken, failed: broken });
  expect((await ask(all.env)).status).toBe(500);
});

test("highlighting colors code and never changes its text", async () => {
  const samples = [
    ["json", JSON.stringify({ a: [1, true, null], "<b>": "x\\n</script>", long: "é🐦".repeat(300) }, null, 2)],
    ["json", '{"broken": [1, "half'],
    ["json", "Loading…"],
    ["shellscript", "curl -X PUT https://x.example \\\n  -H \"Authorization: Bearer $KEY\" \\\n  -d '{\"m\":\"hi\"}'"],
  ] as const;
  for (const [lang, text] of samples) {
    const lines = await highlight(text, lang);
    expect(lines.map((line) => line.map((piece) => piece.content).join("")).join("\n")).toBe(text);
    if (text !== "Loading…") expect(new Set(lines.flat().map((piece) => piece.color)).size).toBeGreaterThan(1);
  }
});

test("setup defaults to read-only bins, a short expiry and no browser access", () => {
  const plan = { format: "stowbird1", version: 1, app: "Notes", key: { name: "<b>server</b>", folder: "notes" } };
  expect(setup(plan)).toEqual({ app: "Notes", key: { ...plan.key, can: ["read"], what: ["bins"], days: 30, origins: [] } });
  const key = { name: "server", folder: "", can: ["read", "write", "delete"], what: ["files", "bins"], days: null, origins: ["http://localhost:3000", "https://recipes.example"] };
  expect(setup({ ...plan, key }).key).toEqual(key);
});

test("setup rejects extra fields, coercion, misleading names and invalid scopes", () => {
  const key = { name: "server", folder: "notes" };
  const plan = { format: "stowbird1", version: 1, app: "Notes", key };
  for (const bad of [null, [], {}]) expect(() => setup(bad)).toThrow();
  for (const bad of [{ format: "other" }, { version: "1" }, { version: 2 }, { app: 1 }, { app: "a".repeat(41) },
    { app: "a\u202eb" }, { key: [] }, { key: null }, { id: "another" }, { bins: [] }, JSON.parse('{"__proto__":{}}')]) {
    expect(() => setup({ ...plan, ...bad })).toThrow();
  }
  for (const bad of [
    { name: "" }, { name: "a\0b" }, { hash: "chosen" }, { secret: "chosen" }, { constructor: {} }, { folder: null },
    { folder: "/" }, { folder: "../other" }, { folder: "a//b" }, { folder: "🍲".repeat(129) }, { folder: " " },
    { days: "30" }, { days: 0 }, { days: true }, { can: [] }, { can: ["read", "admin"] }, { can: ["read", "read"] },
    { what: ["bins", "all"] }, { what: "bins" }, { origins: true }, { origins: [null] }, { origins: ["https://user@recipes.example"] },
    { origins: ["https://recipes.example/a"] }, { origins: ["javascript:alert(1)"] }, { origins: ["http://recipes.example"] },
    { origins: Array.from({ length: 11 }, (_, i) => `https://site${i}.example`) },
  ]) expect(() => setup({ ...plan, key: { ...key, ...bad } })).toThrow();
});
