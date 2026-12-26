// Runs against a throwaway copy with made-up people, on this computer (tests/local.sh) or on Cloudflare (tests/live.sh).
import { importJWK, SignJWT } from "jose";
import { afterAll, beforeAll, expect, test } from "vite-plus/test";

const URL_ = process.env.STOW_TEST_URL!;
const TEST_KEY = process.env.STOW_TEST_KEY!;
const PRIVATE = JSON.parse(process.env.STOW_TEST_JWK!);
const OWNER = "owner@stowbird.test";
const SITE = "https://recipes.example";
const DAY = 86_400_000;

type Any = any;
const control = async (path: string, body?: object) => (await fetch(`${URL_}/api/test/${path}`, { headers: { "X-Test-Key": TEST_KEY }, ...(body ? { method: "POST", body: JSON.stringify(body) } : {}) })).json() as Promise<Any>;
const status = async (answer: Promise<Response>) => (await answer).status;
const code = async (answer: Promise<Response>) => {
  const response = await answer;
  return `${response.status} ${((await response.json()) as Any).error?.code}`;
};

/** Goes through the real sign-in routes. Only Google is replaced. */
async function visit(email: string, { invite = "", verified = true, subject = `sub-${email}`, page = "", bad = false } = {}) {
  const start = await fetch(`${URL_}/api/login`, { method: "POST", headers: { Origin: URL_, "Content-Type": "application/json" }, body: JSON.stringify({ invite, page }) });
  const cookie = start.headers.getSetCookie()[0]!.split(";")[0]!;
  const state = decodeURIComponent(cookie.split("=")[1]!.split(".")[0]!);
  const token = await new SignJWT({ email, email_verified: verified })
    .setProtectedHeader({ alg: "ES256" }).setIssuer("test").setAudience(`origin:${URL_}`).setSubject(subject).setIssuedAt().setExpirationTime("5m").sign(await importJWK(PRIVATE, "ES256"));
  const done = await fetch(`${URL_}/shoo/callback?code=${bad ? "nonsense" : token}&state=${state}`, { headers: { Cookie: cookie }, redirect: "manual" });
  const session = done.headers.getSetCookie().find((one) => /session=\w/.test(one))?.split(";")[0] ?? "";
  return { to: done.headers.get("Location")!.slice(URL_.length), session };
}
class Person {
  readonly session: string;
  constructor(session: string) {
    this.session = session;
  }
  raw(path: string, init: RequestInit = {}) {
    return fetch(`${URL_}/api/${path}`, { ...init, headers: { Cookie: this.session, Origin: URL_, ...(init.headers as object) } });
  }
  post(path: string, body: object = {}) {
    return this.raw(path, { method: "POST", body: JSON.stringify(body), headers: { "Content-Type": "application/json" } });
  }
  async get(path: string): Promise<Any> {
    const response = await this.raw(path);
    if (!response.ok) throw new Error(`${path}: ${response.status}`);
    return response.json();
  }
  async made(path: string, body: object = {}): Promise<Any> {
    const response = await this.post(path, body);
    if (!response.ok) throw new Error(`${path}: ${response.status} ${await response.text()}`);
    const text = await response.text();
    return text ? JSON.parse(text) : null;
  }
  async app(name: string) {
    return (await this.made("apps", { name })).id as string;
  }
  async key(app: string, more: object = {}) {
    return (await this.made(`apps/${app}/keys`, { name: `key ${Math.random()}`, can: ["read", "write", "delete"], what: ["bins", "files"], folder: "", days: 90, origins: [], ...more })) as { id: string; secret: string };
  }
}
const v1 = (key: string, path: string, init: RequestInit = {}) => fetch(`${URL_}/v1/${path}`, { ...init, headers: { Authorization: `Bearer ${key}`, ...(init.headers as object) } });
const put = (key: string, path: string, body: BodyInit, headers: object = {}) => v1(key, path, { method: "PUT", body, headers: { "Content-Type": "application/json", ...headers } });
const inviteFor = async (email: string) => ((await owner.made("owner/invites", { email })).url as string).split("#invite=")[1]!;
const join = async (email: string) => new Person((await visit(email, { invite: await inviteFor(email) })).session);
const PNG = Uint8Array.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, ...Array.from({ length: 5000 }, (_, i) => i % 256)]);

let owner: Person, ada: Person, ben: Person;
let adaApp: string, adaOther: string, benApp: string;
let adaKey: string, benKey: string;

beforeAll(async () => {
  await control("wipe");
  expect((await visit("stranger@stowbird.test")).to).toBe("/#problem=invite_only");
  owner = new Person((await visit(OWNER)).session);
  ada = await join("ada@stowbird.test");
  ben = await join("ben@stowbird.test");
  adaApp = await ada.app("recipes");
  adaOther = await ada.app("other");
  benApp = await ben.app("recipes");
  adaKey = (await ada.key(adaApp)).secret;
  benKey = (await ben.key(benApp)).secret;
});
afterAll(() => control("wipe"));

test("signed-out callers get nothing", async () => {
  for (const path of ["bins", "files", "bins/a", "files/a", "usage"]) expect(await code(fetch(`${URL_}/v1/${path}`))).toBe("401 bad_key");
  for (const path of ["me", "owner", `apps/${adaApp}`, `apps/${adaApp}/items`]) expect(await code(fetch(`${URL_}/api/${path}`))).toBe("401 sign_in");
  expect(await status(fetch(`${URL_}/v1/passes`, { method: "POST", body: "{}" }))).toBe(401);
  expect(await status(fetch(`${URL_}/v1/open/${"x".repeat(43)}`))).toBe(404);
  // The API ignores cookies, and the dashboard ignores keys.
  expect(await status(fetch(`${URL_}/v1/bins`, { headers: { Cookie: ada.session } }))).toBe(401);
  expect(await status(fetch(`${URL_}/api/me`, { headers: { Authorization: `Bearer ${adaKey}` } }))).toBe(401);
});

test("an invite works once, only for its address, and only until it expires", async () => {
  const invite = await inviteFor("cleo@stowbird.test");
  expect((await visit("thief@stowbird.test", { invite })).to).toBe("/#problem=invite_other");
  expect((await visit("cleo@stowbird.test", { invite, verified: false })).to).toBe("/#problem=unverified");
  const both = await Promise.all([visit("cleo@stowbird.test", { invite, subject: "cleo-1" }), visit("cleo@stowbird.test", { invite, subject: "cleo-2" })]);
  expect(both.map((one) => one.to).sort()).toEqual(["/", "/#problem=invite_gone"]);
  expect((await control("dump")).accounts.filter((one: Any) => one.email === "cleo@stowbird.test")).toHaveLength(1);
  const cancelled = await inviteFor("dan@stowbird.test");
  const { invites } = await owner.get("owner");
  await owner.made(`owner/invites/${invites.find((one: Any) => one.email === "dan@stowbird.test").id}/cancel`);
  expect((await visit("dan@stowbird.test", { invite: cancelled })).to).toBe("/#problem=invite_gone");
  // Someone who already has an account doesn't need an invite. A forged state is refused.
  expect((await visit("ada@stowbird.test")).to).toBe("/");
  expect((await fetch(`${URL_}/shoo/callback?code=x&state=y`, { redirect: "manual" })).headers.get("Location")).toContain("old_link");
});

test("only the owner has owner controls", async () => {
  expect(await status(ada.raw("owner"))).toBe(404);
  expect(await status(ada.post("owner/pause", { on: true }))).toBe(404);
  expect(await status(ada.post("owner/invites", { email: "x@stowbird.test" }))).toBe(404);
  const seen = JSON.stringify(await owner.get("owner"));
  expect(seen).not.toContain("recipes");
  // The owner can't open someone else's app either.
  expect(await status(owner.raw(`apps/${adaApp}`))).toBe(404);
});

test("changes from another site are refused", async () => {
  expect(await status(ada.raw("apps", { method: "POST", body: '{"name":"x"}', headers: { Origin: "https://evil.example" } }))).toBe(403);
  expect(await status(fetch(`${URL_}/api/apps`, { method: "POST", body: '{"name":"x"}', headers: { Cookie: ada.session } }))).toBe(403);
});

const plan = { format: "stowbird1", version: 1, app: "recipes", key: { name: "server", folder: "todo", can: ["read", "write"] } };

test("the public setup examples agree and the server accepts them", async () => {
  const schema = await (await fetch(`${URL_}/setup.schema.json`)).json() as Any;
  const guide = await (await fetch(`${URL_}/docs`)).text();
  const agents = await (await fetch(`${URL_}/llms.txt`)).text();
  const example = JSON.parse(agents.split("```json")[1]!.split("```")[0]!);
  expect(schema.properties.version.const).toBe(example.version);
  expect(schema.properties.format.const).toBe(example.format);
  expect(agents).toContain(schema.$id);
  const shown = guide.split('id="setup"')[1]!.split('<pre tabindex="0"><code>')[1]!.split("</code>")[0]!;
  expect(JSON.parse(shown)).toEqual(example);
  expect(await owner.made("setup/preview", example)).toEqual({ app: example.app, key: { ...example.key, origins: [] } });
});

test("setup requires a session and origin, and rejects hostile input even without preview", async () => {
  for (const path of ["setup/preview", "setup"]) {
    expect(await code(new Person("").post(path, plan))).toBe("401 sign_in");
    expect(await code(owner.raw(path, { method: "POST", body: JSON.stringify(plan), headers: { Origin: "https://other.example" } }))).toBe("403 wrong_origin");
    expect(await code(owner.raw(path, { method: "POST", body: "{" }))).toBe("400 bad_json");
    expect(await code(owner.post(path, { ...plan, appId: adaApp }))).toBe("400 bad_setup");
    expect(await code(owner.post(path, { ...plan, key: { ...plan.key, secret: "chosen" } }))).toBe("400 bad_setup");
    expect(await code(owner.post(path, { ...plan, key: { ...plan.key, can: ["read", "admin"] } }))).toBe("400 bad_setup");
    expect(await code(owner.post(path, { ...plan, key: { name: "server" } }))).toBe("400 bad_setup");
  }
  expect((await owner.get("me")).apps).toHaveLength(0);
});

test("a failed key insert rolls back setup", async () => {
  const before = await control("dump");
  await control("fail-key");
  expect(await status(owner.post("setup", plan))).toBe(500);
  const after = await control("dump");
  expect(after.apps).toEqual(before.apps);
  expect(after.keys).toEqual(before.keys);
});

test("setup previews without creating, handles a double press and isolates identical names", async () => {
  const other = await ada.get(`apps/${adaApp}`);
  const preview = await owner.made("setup/preview", plan);
  expect(preview).toEqual({ app: plan.app, key: { ...plan.key, days: 30, what: ["bins"], origins: [] } });
  expect((await owner.get("me")).apps).toHaveLength(0);
  const both = await Promise.all([owner.post("setup", plan), owner.post("setup", plan)]);
  expect(both.map((one) => one.status).sort()).toEqual([201, 409]);
  const { id, secret } = await both.find((one) => one.ok)!.json() as Any;
  expect(id).not.toBe(adaApp);
  expect(await code(owner.post("setup", { ...plan, app: "RECIPES" }))).toBe("409 name_taken");
  expect(await code(owner.post("setup/preview", plan))).toBe("409 name_taken");
  expect((await owner.get("me")).apps).toHaveLength(1);
  const { keys } = await owner.get(`apps/${id}`);
  expect(keys).toHaveLength(1);
  expect(keys[0]).toMatchObject({ ...plan.key, what: ["bins"], origins: [] });
  expect(keys[0].expires - keys[0].created).toBe(30 * DAY);
  expect(JSON.stringify([keys, await control("dump")]).includes(secret)).toBe(false);
  expect(await status(put(secret, "bins/todo/list", "[]"))).toBe(201);
  expect(await status(v1(secret, "bins/todo/list"))).toBe(200);
  expect(await status(v1(secret, "bins/todo/list", { method: "DELETE" }))).toBe(403);
  expect(await status(put(secret, "bins/other", "[]"))).toBe(403);
  expect(await status(put(secret, "files/todo/list", "[]"))).toBe(403);
  expect((await ada.get(`apps/${adaApp}`)).keys).toEqual(other.keys);
  expect(await status(v1(adaKey, "bins/todo/list"))).toBe(404);
});

test("a bin comes back exactly, and two saves can't both win", async () => {
  const text = '{ "theme":"light",  "n": 1.0, "é": "🍲" }';
  const made = await put(adaKey, "bins/users/mira", text);
  expect(made.status).toBe(201);
  const back = await v1(adaKey, "bins/users/mira");
  expect(await back.text()).toBe(text);
  const etag = back.headers.get("ETag")!;
  expect(etag).toBe(made.headers.get("ETag"));
  const race = await Promise.all([1, 2].map((n) => status(put(adaKey, "bins/users/mira", `{"n":${n}}`, { "If-Match": etag }))));
  expect(race.sort()).toEqual([200, 412]);
  expect(await status(put(adaKey, "bins/users/mira", "{}", { "If-None-Match": "*" }))).toBe(412);
  expect(await code(put(adaKey, "bins/bad", "{nope"))).toBe("400 bad_json");
  expect(await code(put(adaKey, "bins/bad", new Uint8Array([0x22, 0xff, 0x22])))).toBe("400 bad_json");
  expect(await status(v1(adaKey, "bins/bad"))).toBe(404);
  expect(await status(put(adaKey, "bins/big", `"${"x".repeat(1024 * 1024)}"`))).toBe(413);
  const random = (await (await v1(adaKey, "bins?folder=users", { method: "POST", body: "[1]" })).json()) as Any;
  expect(random.name).toMatch(/^users\/\w{16}$/);
  expect(await (await v1(adaKey, `bins/${random.name}`)).text()).toBe("[1]");
});

test("a bin keeps five old versions, and one can be restored", async () => {
  for (let n = 0; n < 8; n++) expect((await put(adaKey, "bins/history", `{"n":${n}}`)).ok).toBe(true);
  const { versions } = (await (await v1(adaKey, "bins/history?versions")).json()) as Any;
  expect(versions).toHaveLength(6);
  expect(await (await v1(adaKey, `bins/history?version=${versions[5].version}`)).text()).toBe('{"n":2}');
  await ada.made(`apps/${adaApp}/restore`, { kind: "bins", name: "history", version: versions[2].version });
  expect(await (await v1(adaKey, "bins/history")).text()).toBe('{"n":5}');
  // What was there before is still there.
  const after = ((await (await v1(adaKey, "bins/history?versions")).json()) as Any).versions;
  expect(after.some((one: Any) => one.version === versions[0].version)).toBe(true);
});

test("files come back byte for byte and never open as pages", async () => {
  const bytes = crypto.getRandomValues(new Uint8Array(60_000));
  expect(await status(put(adaKey, "files/photos/%F0%9F%8D%B2%20soup.bin", bytes, { "Content-Type": "application/x-thing" }))).toBe(201);
  const back = await v1(adaKey, "files/photos/%F0%9F%8D%B2%20soup.bin");
  expect(new Uint8Array(await back.arrayBuffer())).toEqual(bytes);
  expect(back.headers.get("Content-Type")).toBe("application/x-thing");
  expect(await status(put(adaKey, "files/page.html", "<script>alert(1)</script>", { "Content-Type": "text/html" }))).toBe(201);
  const page = await v1(adaKey, "files/page.html");
  expect(page.headers.get("Content-Disposition")).toMatch(/^attachment/);
  expect(page.headers.get("X-Content-Type-Options")).toBe("nosniff");
  expect(page.headers.get("Content-Security-Policy")).toContain("sandbox");
  // A file and a bin can share a name. An empty file is fine.
  expect(await status(put(adaKey, "files/users/mira", "not json", { "Content-Type": "text/plain" }))).toBe(201);
  expect(await status(put(adaKey, "files/empty", ""))).toBe(201);
  expect((await (await v1(adaKey, "files/empty")).arrayBuffer()).byteLength).toBe(0);
  expect(await status(put(adaKey, "files/huge", new Uint8Array(25 * 1024 * 1024 + 1)))).toBe(413);
  for (const name of ["a%2Fb", "a%5Cb", "a//b", "a%01"]) expect(await code(put(adaKey, `files/${name}`, "x"))).toBe("400 bad_name");
});

test("a 25 MB file fits", async () => {
  const bytes = new Uint8Array(25 * 1024 * 1024).fill(7);
  expect(await status(put(adaKey, "files/large.bin", bytes, { "Content-Type": "application/octet-stream" }))).toBe(201);
  expect((await (await v1(adaKey, "files/large.bin")).arrayBuffer()).byteLength).toBe(bytes.length);
  expect(await status(v1(adaKey, "files/large.bin", { method: "DELETE" }))).toBe(204);
});

test("a delete can be undone", async () => {
  await put(adaKey, "files/oops.txt", "keep me", { "Content-Type": "text/plain" });
  expect(await status(v1(adaKey, "files/oops.txt", { method: "DELETE" }))).toBe(204);
  expect(await status(v1(adaKey, "files/oops.txt"))).toBe(404);
  const row = (await ada.get(`apps/${adaApp}/trash`)).find((one: Any) => one.name === "oops.txt");
  await ada.made(`apps/${adaApp}/restore`, { kind: "files", name: "oops.txt", version: row.etag });
  expect(await (await v1(adaKey, "files/oops.txt")).text()).toBe("keep me");
});

test("people and apps can't reach each other", async () => {
  await put(adaKey, "bins/secret", '"ada"');
  await put(adaKey, "files/secret.txt", "ada", { "Content-Type": "text/plain" });
  const other = (await ada.key(adaOther)).secret;
  for (const key of [benKey, other]) {
    expect(await status(v1(key, "bins/secret"))).toBe(404);
    expect(await status(v1(key, "bins/secret?versions"))).toBe(404);
    expect(await status(v1(key, "files/secret.txt"))).toBe(404);
    expect(await status(v1(key, "bins/secret", { method: "DELETE" }))).toBe(404);
    expect(((await (await v1(key, "bins")).json()) as Any).items).toEqual([]);
    expect(((await (await v1(key, "files")).json()) as Any).items).toEqual([]);
  }
  // The same name is a separate thing for someone else.
  expect(await status(put(benKey, "bins/secret", '"ben"'))).toBe(201);
  expect(await (await v1(adaKey, "bins/secret")).text()).toBe('"ada"');
  const keys = (await ada.get(`apps/${adaApp}`)).keys;
  const tries: [string, RequestInit?][] = [
    [`apps/${adaApp}`], [`apps/${adaApp}/items`], [`apps/${adaApp}/trash`], [`apps/${adaApp}/bins/secret`], [`apps/${adaApp}/files/secret.txt`],
    [`apps/${adaApp}/bins/secret`, { method: "PUT", body: "1" }], [`apps/${adaApp}/bins/secret`, { method: "DELETE" }],
    [`apps/${adaApp}/delete`, { method: "POST", body: '{"name":"recipes"}' }], [`apps/${adaApp}/links`, { method: "POST", body: '{"file":"secret.txt"}' }],
    [`apps/${adaApp}/keys/${keys[0].id}/revoke`, { method: "POST", body: "{}" }], [`apps/${adaApp}/keys/${keys[0].id}/rotate`, { method: "POST", body: "{}" }],
    // Ada's key through Ben's own app.
    [`apps/${benApp}/keys/${keys[0].id}/revoke`, { method: "POST", body: "{}" }],
  ];
  for (const [path, init] of tries) expect(`${path} ${await status(ben.raw(path, init))}`).toBe(`${path} 404`);
  expect(await status(v1(adaKey, "bins/secret"))).toBe(200);
});

test("a key does only what it was given", async () => {
  const reader = (await ada.key(adaApp, { can: ["read"], what: ["files"], folder: "users/42" })).secret;
  await put(adaKey, "files/users/42/a.txt", "a", { "Content-Type": "text/plain" });
  await put(adaKey, "files/users/420/b.txt", "b", { "Content-Type": "text/plain" });
  await put(adaKey, "bins/users/42/c", "1");
  expect(await status(v1(reader, "files/users/42/a.txt"))).toBe(200);
  expect(await code(v1(reader, "files/users/420/b.txt"))).toBe("403 not_allowed");
  expect(await code(v1(reader, "bins/users/42/c"))).toBe("403 not_allowed");
  expect(await code(put(reader, "files/users/42/a.txt", "x"))).toBe("403 not_allowed");
  expect(await code(v1(reader, "files/users/42/a.txt", { method: "DELETE" }))).toBe("403 not_allowed");
  expect(((await (await v1(reader, "files")).json()) as Any).items.map((one: Any) => one.name)).toEqual(["users/42/a.txt"]);
  expect(await code(v1(reader, "files?folder=users"))).toBe("403 not_allowed");
  expect(await code(v1(reader, "links", { method: "POST", body: '{"file":"users/42/a.txt"}' }))).toBe("403 not_allowed");
  const { keys } = await ada.get(`apps/${adaApp}`);
  await ada.made(`apps/${adaApp}/keys/${keys.at(-1).id}/revoke`);
});

test("rotating and revoking", async () => {
  const app = await ben.app("rotation");
  const [one, two] = [await ben.key(app), await ben.key(app)];
  const next = (await ben.made(`apps/${app}/keys/${one.id}/rotate`)).secret;
  expect([await status(v1(one.secret, "bins")), await status(v1(next, "bins"))]).toEqual([200, 200]);
  await ben.made(`apps/${app}/keys/${one.id}/stop`);
  expect([await status(v1(one.secret, "bins")), await status(v1(next, "bins"))]).toEqual([401, 200]);
  await ben.made(`apps/${app}/keys/${one.id}/revoke`);
  expect([await status(v1(next, "bins")), await status(v1(two.secret, "bins"))]).toEqual([401, 200]);
  // The secret is never stored or shown again.
  const everything = JSON.stringify([await control("dump"), await ben.get(`apps/${app}`)]);
  for (const secret of [one.secret, two.secret, next]) expect(everything).not.toContain(secret.split("_")[2]);
  for (let n = 0; n < 4; n++) await ben.key(app);
  expect(await code(ben.post(`apps/${app}/keys`, { name: "sixth", can: ["read"], what: ["bins"], days: 90 }))).toBe("409 too_many");
  await ben.made(`apps/${app}/delete`, { name: "rotation" });
  expect(await status(v1(two.secret, "bins"))).toBe(401);
  await ben.made(`apps/${app}/keep`);
  expect(await status(v1(two.secret, "bins"))).toBe(200);
});

test("passes follow their rules", async () => {
  const { id: keyId, secret: key } = await ada.key(adaApp, { can: ["read", "write"], folder: "visitors", origins: [SITE] });
  const make = (more: object = {}) => v1(key, "passes", { method: "POST", body: JSON.stringify({ folder: "visitors/42", origin: SITE, rules: { maxFiles: 2, maxBytes: 6000, types: ["image/png"] }, ...more }) });
  const { pass, id } = (await (await make()).json()) as Any;
  const up = (name: string, body: BodyInit, headers: object = {}) => put(pass, `files/${name}`, body, { "Content-Type": "image/png", Origin: SITE, ...headers });

  expect(await code(make({ folder: "elsewhere" }))).toBe("403 not_allowed");
  expect(await code(make({ can: ["delete"] }))).toBe("403 not_allowed");
  expect(await code(make({ origin: "https://evil.example" }))).toBe("403 not_allowed");
  expect(await status(make({ seconds: 3601 }))).toBe(400);
  expect(await code(up("visitors/42/a.png", PNG, { Origin: "https://evil.example" }))).toBe("403 not_allowed");
  expect(await code(put(pass, "files/visitors/42/a.png", PNG, { "Content-Type": "image/png" }))).toBe("403 not_allowed");
  expect(await code(up("visitors/43/a.png", PNG))).toBe("403 not_allowed");
  expect(await code(up("visitors/42/a.png", "<script>", {}))).toBe("415 wrong_type");
  expect(await code(up("visitors/42/a.gif", PNG, { "Content-Type": "image/gif" }))).toBe("415 wrong_type");
  expect(await code(up("visitors/42/a.png", new Uint8Array(6001)))).toBe("413 too_large");
  expect(await status(v1(pass, "files/visitors/42/a.png", { headers: { Origin: SITE } }))).toBe(403);
  for (const path of ["passes", "links"]) expect(await status(v1(pass, path, { method: "POST", headers: { Origin: SITE }, body: JSON.stringify({ folder: "visitors/42", origin: SITE, file: "visitors/42/a.png" }) }))).toBe(403);
  expect(await status(v1(pass, "usage", { headers: { Origin: SITE } }))).toBe(403);

  // Failed uploads didn't use up the two allowed files.
  const first = await up("visitors/42/a.png", PNG);
  expect([first.status, first.headers.get("Access-Control-Allow-Origin")]).toEqual([201, SITE]);
  expect(new Uint8Array(await (await v1(key, "files/visitors/42/a.png")).arrayBuffer())).toEqual(PNG);
  expect(await status(up("visitors/42/b.png", PNG))).toBe(201);
  expect(await code(up("visitors/42/c.png", PNG))).toBe("403 not_allowed");

  expect(await code(v1(key, "files", { headers: { Origin: SITE } }))).toBe("403 key_in_browser");
  const preflight = await fetch(`${URL_}/v1/files/x`, { method: "OPTIONS", headers: { Origin: SITE, "Access-Control-Request-Method": "PUT" } });
  expect([preflight.status, preflight.headers.get("Access-Control-Allow-Credentials")]).toEqual([204, null]);

  const reading = { can: ["read"], rules: {} };
  const ended = ((await (await make(reading)).json()) as Any);
  expect(await status(v1(ended.pass, "files", { headers: { Origin: SITE } }))).toBe(200);
  expect(await status(v1(benKey, `passes/${ended.id}`, { method: "DELETE" }))).toBe(404);
  expect(await status(v1(key, `passes/${ended.id}`, { method: "DELETE" }))).toBe(204);
  expect(await status(v1(ended.pass, "files", { headers: { Origin: SITE } }))).toBe(401);

  // Links and passes stop with their key.
  const other = ((await (await make(reading)).json()) as Any).pass;
  const { url } = (await (await v1(key, "links", { method: "POST", body: '{"file":"visitors/42/a.png"}' })).json()) as Any;
  const opened = await fetch(url);
  expect([opened.status, opened.headers.get("Content-Disposition")!.split(";")[0]]).toEqual([200, "inline"]);
  await ada.made(`apps/${adaApp}/keys/${keyId}/revoke`);
  expect([await status(fetch(url)), await status(v1(other, "files", { headers: { Origin: SITE } })), id.startsWith("pass_")]).toEqual([404, 401, true]);
});

test("links to anything but a picture download", async () => {
  await put(adaKey, "files/drawing.svg", "<svg xmlns='http://www.w3.org/2000/svg'><script>1</script></svg>", { "Content-Type": "image/svg+xml" });
  const { url } = await ada.made(`apps/${adaApp}/links`, { file: "drawing.svg" });
  expect((await fetch(url)).headers.get("Content-Disposition")).toMatch(/^attachment/);
});

test("lists come in pages of 100", async () => {
  for (let n = 0; n < 101; n += 4) await Promise.all(Array.from({ length: Math.min(4, 101 - n) }, (_, i) => put(benKey, `bins/many/${String(n + i).padStart(3, "0")}`, "1")));
  const first = (await (await v1(benKey, "bins?folder=many")).json()) as Any;
  expect(first.items).toHaveLength(100);
  const second = (await (await v1(benKey, `bins?folder=many&cursor=${first.cursor}`)).json()) as Any;
  expect([second.items.map((one: Any) => one.name), second.cursor]).toEqual([["many/100"], null]);
  // Someone else's cursor shows nothing of theirs.
  expect(((await (await v1(adaKey, `bins?folder=many&cursor=${first.cursor}`)).json()) as Any).items).toEqual([]);
});

/** Sends a body in pieces, so there's no Content-Length. */
const pieces = (...parts: string[]) => ({ body: new ReadableStream({ start(to) { for (const part of parts) to.enqueue(new TextEncoder().encode(part)); to.close(); } }), duplex: "half" }) as RequestInit;

test("a bin can be sent without a length, and a file can't", async () => {
  const saved = await v1(adaKey, "bins/pieces", { method: "PUT", ...pieces('{"a":', "1}") });
  expect([saved.status, ((await saved.json()) as Any).size]).toEqual([201, 7]);
  expect(await (await v1(adaKey, "bins/pieces")).text()).toBe('{"a":1}');
  expect((await control("dump")).items.find((one: Any) => one.name === "pieces").size).toBe(7);
  expect(await status(v1(adaKey, "bins?folder=pieces", { method: "POST", ...pieces("[1]") }))).toBe(201);
  expect(await code(v1(adaKey, "bins/pieces-bad", { method: "PUT", ...pieces("{nope") }))).toBe("400 bad_json");
  expect(await code(v1(adaKey, "bins/pieces-big", { method: "PUT", ...pieces('"', "x".repeat(700_000), "x".repeat(700_000), '"') }))).toBe("413 too_large");
  expect(await code(v1(adaKey, "files/pieces", { method: "PUT", ...pieces("abc") }))).toBe("411 length_required");
  // The key is still checked before what's inside is judged.
  expect(await code(v1("nope", "bins/pieces", { method: "PUT", ...pieces("{nope") }))).toBe("401 bad_key");
  const reader = await ada.key(adaApp, { can: ["read"] });
  expect(await code(v1(reader.secret, "bins/pieces", { method: "PUT", ...pieces("{nope") }))).toBe("403 not_allowed");
  await ada.made(`apps/${adaApp}/keys/${reader.id}/revoke`);
});

test("a pass gets an upload back when its request dies", async () => {
  const { id: keyId, secret: key } = await ada.key(adaApp, { can: ["write"], origins: [SITE] });
  const { pass, id } = (await (await v1(key, "passes", { method: "POST", body: JSON.stringify({ folder: "stranded", origin: SITE, seconds: 3600, rules: { maxFiles: 1 } }) })).json()) as Any;
  const used = async () => (await control("dump")).passes.find((one: Any) => `pass_${one.id}` === id).used;
  const up = (name: string) => code(put(pass, `files/stranded/${name}`, "hello", { "Content-Type": "text/plain", Origin: SITE }).then((r) => (r.ok ? Response.json({ error: { code: "saved" } }, { status: r.status }) : r)));
  const strand = (more: object = {}) => control("strand", { pass, origin: SITE, name: "stranded/a", ...more });
  const uploaded = async () => (await control("dump")).usage.filter((one: Any) => one.key === keyId).reduce((sum: number, one: Any) => sum + one.uploaded, 0);

  const { object } = await strand();
  expect(await used()).toBe(1);
  expect(await up("b")).toBe("403 not_allowed");
  await control("jump?ms=601000");
  // The hourly cleanup gives it back, once, and finishing late doesn't give back another.
  await control("sweep");
  expect(await used()).toBe(0);
  expect((await strand({ object })).refusal.code).toBe("upload_expired");
  expect(await used()).toBe(0);
  // So does the next upload, without waiting for the cleanup.
  await strand();
  await control("jump?ms=601000");
  expect(await up("b")).toBe("201 saved");
  expect(await used()).toBe(1);
  expect(await up("c")).toBe("403 not_allowed");
  // The day's bytes stay counted for the two that died.
  expect(await uploaded()).toBe(15);
  await ada.made(`apps/${adaApp}/keys/${keyId}/revoke`);
});

test("a refused request doesn't add up the day's usage again", async () => {
  await v1(adaKey, "bins");
  await control("rows");
  for (let n = 0; n < 5; n++) expect(await status(v1(adaKey, "bins/not-here"))).toBe(404);
  expect(await status(put(adaKey, "bins/not-here", "1", { "If-Match": '"v_old"' }))).toBe(412);
  expect((await control("rows")).scans).toBe(0);
});

test("the ledger is at / and /ledger, and classic is at /classic", async () => {
  const script = async (path: string) => {
    const response = await fetch(URL_ + path);
    expect(response.status).toBe(200);
    expect(response.headers.get("Content-Security-Policy")).toContain("script-src 'self';");
    return /src="(\/assets\/[^"]+\.js)"/.exec(await response.text())![1];
  };
  const [main, ledger, classic] = [await script("/"), await script("/ledger"), await script("/classic")];
  expect(ledger).toBe(main);
  expect(classic).not.toBe(main);
});

test("llms.txt is plain text and points to the docs", async () => {
  const response = await fetch(`${URL_}/llms.txt`);
  expect([response.status, response.headers.get("Content-Type")]).toEqual([200, expect.stringMatching(/^text\/plain/)]);
  const text = await response.text();
  for (const path of ["/docs", "/openapi.yaml"]) expect(text).toContain(`https://stowbird1.arfanc.workers.dev${path}`);
  expect(text).not.toMatch(/stowbird1_\w|stowp_\w/);
});

test("signing in comes back to the dashboard it started from", async () => {
  for (const page of ["", "ledger", "classic"]) {
    const { to, session } = await visit("ada@stowbird.test", { page });
    expect(to).toBe(`/${page}`);
    expect((await new Person(session).get("me")).email).toBe("ada@stowbird.test");
    expect(await visit("stranger@stowbird.test", { page })).toEqual({ to: `/${page}#problem=invite_only`, session: "" });
  }
  for (const page of ["//evil.example", "docs", "https://evil.example", "classic/", "/classic", "Classic", "classic#x"]) expect((await visit("ada@stowbird.test", { page })).to).toBe("/");
  const broken = await fetch(`${URL_}/shoo/callback?code=x&state=y`, { headers: { Cookie: "stowbird1_login=%E0%A4.%zz; __Host-stowbird1_login=%E0%A4.%zz" }, redirect: "manual" });
  expect([broken.status, broken.headers.get("Location")]).toEqual([303, `${URL_}/#problem=old_link`]);
});

test("the owner sees that something broke, and no private details", async () => {
  const before = Object.values((await owner.get("owner")).failures.days as Record<string, number>).reduce((a, b) => a + b, 0);
  expect((await visit("ada@stowbird.test", { bad: true })).to).toBe("/#problem=sign_in_failed");
  const { failures } = await owner.get("owner");
  expect(Object.values(failures.days as Record<string, number>).reduce((a, b) => a + b, 0)).toBe(before + 1);
  expect(failures.recent[0]).toEqual({ at: expect.any(Number), part: "sign-in", name: expect.stringMatching(/^[A-Za-z]+$/) });
  // Ordinary refusals aren't failures.
  await v1(adaKey, "bins/not-here");
  expect((await owner.get("owner")).failures).toEqual(failures);
});

test("twenty uploads at once can't pass the space limit", async () => {
  const before = (await owner.get("owner")).limits;
  await owner.made("owner/limits", { ...before, space: 3 });
  const eve = await join("eve@stowbird.test");
  const key = (await eve.key(await eve.app("full"))).secret;
  const results = await Promise.all(Array.from({ length: 20 }, (_, n) => status(put(key, `files/${n}`, new Uint8Array(900_000).fill(n), { "Content-Type": "application/x-a" }))));
  expect(results.filter((one) => one === 201).length).toBeLessThanOrEqual(3);
  for (let n = 0; n < 6; n++) await put(key, `files/more-${n}`, new Uint8Array(900_000), { "Content-Type": "application/x-a" });
  const usage = (await (await v1(key, "usage")).json()) as Any;
  expect(usage.account.items).toBe(3);
  expect(usage.account.bytes).toBeLessThanOrEqual(3 * 1024 * 1024);
  expect(await code(put(key, "files/another", new Uint8Array(900_000)))).toBe("429 over_space");
  // Full, but reading and deleting still work, and trash makes way for a new save.
  const { items } = (await (await v1(key, "files")).json()) as Any;
  expect(await status(v1(key, `files/${items[0].name}`))).toBe(200);
  expect(await status(v1(key, `files/${items[0].name}`, { method: "DELETE" }))).toBe(204);
  expect(await status(put(key, "files/another", new Uint8Array(900_000)))).toBe(201);
  expect(((await (await v1(key, "usage")).json()) as Any).account.bytes).toBeLessThanOrEqual(3 * 1024 * 1024);
  await owner.made("owner/limits", before);
});

test("daily limits hold, and the dashboard still works", async () => {
  const before = (await owner.get("owner")).limits;
  const fay = await join("fay@stowbird.test");
  const app = await fay.app("busy");
  const key = (await fay.key(app)).secret;
  await owner.made("owner/limits", { ...before, requests: 5, uploads: 1 });
  const results = await Promise.all(Array.from({ length: 12 }, () => status(v1(key, "bins"))));
  expect(results.filter((one) => one === 200)).toHaveLength(5);
  const refused = await v1(key, "bins");
  expect([refused.status, Number(refused.headers.get("Retry-After")) > 0]).toEqual([429, true]);
  expect((await fay.raw(`apps/${app}/files/a`, { method: "PUT", body: new Uint8Array(800_000) })).status).toBe(201);
  expect(await code(fay.raw(`apps/${app}/files/b`, { method: "PUT", body: new Uint8Array(800_000) }))).toBe("429 daily_limit");
  expect((await fay.raw(`apps/${app}/files/a`, { method: "DELETE" })).status).toBe(200);
  const { chart } = await fay.get(`apps/${app}`);
  expect(chart.series[0].days.at(-1)).toBe(5);
  await owner.made("owner/limits", before);
  expect(await status(v1(key, "bins"))).toBe(200);
  expect(await status(owner.post("owner/limits", { ...before, space: 999_999 }))).toBe(400);
});

test("wrong keys are slowed down, and right ones aren't", async () => {
  const { makeSecret } = await import("../src/auth/keys.ts");
  const fakes = await Promise.all(Array.from({ length: 14 }, () => makeSecret("stowbird1")));
  const seen: number[] = [];
  for (const fake of fakes) seen.push(await status(v1(fake.text, "bins")));
  expect(seen[0]).toBe(401);
  expect(seen.at(-1)).toBe(429);
  expect(await status(v1(adaKey, "bins"))).toBe(200);
  await control("jump?ms=61000");
});

test("a cut-off upload changes nothing", async () => {
  await put(adaKey, "files/half.txt", "whole", { "Content-Type": "text/plain" });
  const { request } = await import(URL_.startsWith("https:") ? "node:https" : "node:http");
  await new Promise<void>((resolve) => {
    const sending = request(`${URL_}/v1/files/half.txt`, { method: "PUT", headers: { Authorization: `Bearer ${adaKey}`, "Content-Length": "200000", "Content-Type": "text/plain" } });
    sending.on("error", () => resolve());
    sending.on("response", () => resolve());
    sending.write("x".repeat(100_000));
    setTimeout(() => { sending.destroy(); resolve(); }, 1500);
  });
  await new Promise((resolve) => setTimeout(resolve, 2000));
  expect(await (await v1(adaKey, "files/half.txt")).text()).toBe("whole");
});

test("suspending and pausing stop keys at once and keep the data", async () => {
  const { accounts } = await owner.get("owner");
  const id = accounts.find((one: Any) => one.email === "ben@stowbird.test").id;
  await owner.made(`owner/accounts/${id}/suspend`, { on: true });
  expect(await code(v1(benKey, "bins/secret"))).toBe("403 suspended");
  expect(await status(ben.raw("me"))).toBe(401);
  expect((await visit("ben@stowbird.test")).to).toBe("/#problem=suspended");
  await owner.made(`owner/accounts/${id}/suspend`, { on: false });
  expect(await (await v1(benKey, "bins/secret")).text()).toBe('"ben"');
  await owner.made("owner/pause", { on: true });
  expect(await code(v1(adaKey, "bins/secret"))).toBe("503 paused");
  expect(await status(ada.raw(`apps/${adaApp}/bins/secret`))).toBe(503);
  await owner.made("owner/pause", { on: false });
  expect(await status(v1(adaKey, "bins/secret"))).toBe(200);
});

test("one more account than there are places is refused", async () => {
  const before = (await owner.get("owner")).limits;
  const { accounts } = await owner.get("owner");
  await owner.made("owner/limits", { ...before, accounts: accounts.length + 1 });
  const [a, b] = [await inviteFor("g1@stowbird.test"), await inviteFor("g2@stowbird.test")];
  const both = await Promise.all([visit("g1@stowbird.test", { invite: a }), visit("g2@stowbird.test", { invite: b })]);
  expect(both.map((one) => one.to).sort()).toEqual(["/", "/#problem=no_places"]);
  await owner.made("owner/limits", before);
});

test("database rows stay inside the free allowance", async () => {
  await control("rows");
  // This works on its own too, when only this test runs.
  await put(adaKey, "bins/secret", '"ada"');
  await control("rows");
  const measure = async (work: () => Promise<Response>) => {
    for (let n = 0; n < 10; n++) expect((await work()).ok).toBe(true);
    return ((await control("rows")) as { written: number }).written / 10;
  };
  const each = {
    read: await measure(() => v1(adaKey, "bins/secret")),
    replace: await measure(() => put(adaKey, "bins/rows", String(Math.random()))),
  };
  let n = 0;
  const create = await measure(() => put(adaKey, `bins/new-${n++}`, "1"));
  console.log("rows written per request:", JSON.stringify({ ...each, create }));
  expect(each.read).toBeLessThanOrEqual(2);
  expect(Math.max(each.replace, create) * 8000).toBeLessThan(100_000);
});

test("time runs out for sessions, keys, rotations, trash and deleted accounts", async () => {
  const app = await ada.app("clock");
  const { id, secret: old } = await ada.key(app, { origins: [SITE], days: 30 });
  const secret = (await ada.made(`apps/${app}/keys/${id}/rotate`)).secret;
  await put(secret, "files/a.png", PNG, { "Content-Type": "image/png" });
  await put(secret, "files/gone.txt", "bye", { "Content-Type": "text/plain" });
  await v1(secret, "files/gone.txt", { method: "DELETE" });
  const { url } = (await (await v1(secret, "links", { method: "POST", body: '{"file":"a.png"}' })).json()) as Any;
  const late = await inviteFor("late@stowbird.test");
  await ada.made("account/delete", { email: "ada@stowbird.test" });
  expect(await status(v1(secret, "files/a.png"))).toBe(401);
  await ada.made("account/keep");
  expect([await status(v1(secret, "files/a.png")), await status(v1(old, "files/a.png")), await status(fetch(url))]).toEqual([200, 200, 200]);

  await control(`jump?ms=${6 * 60_000}`);
  expect(await status(fetch(url))).toBe(404);
  await control(`jump?ms=${60 * 60_000}`);
  expect(await status(ada.raw("me"))).toBe(401);
  await control(`jump?ms=${DAY}`);
  expect([await status(v1(secret, "files/a.png")), await status(v1(old, "files/a.png"))]).toEqual([200, 401]);

  const ben2 = new Person((await visit("ben@stowbird.test")).session);
  await ben2.made("account/delete", { email: "ben@stowbird.test" });
  await control(`jump?ms=${7 * DAY + 60_000}`);
  expect(await control("sweep")).toMatchObject({ missing: 0, extra: 0 });
  // The comparison notices both kinds of difference, across batches.
  expect((await control("dump")).items.length).toBeGreaterThan(14);
  await control("drift");
  expect(await control("sweep")).toMatchObject({ missing: 1, extra: 2 });
  expect((await visit("late@stowbird.test", { invite: late })).to).toBe("/#problem=invite_gone");
  const left = await control("dump");
  expect(left.accounts.some((one: Any) => one.email === "ben@stowbird.test")).toBe(false);
  expect(left.apps.some((one: Any) => one.id === benApp)).toBe(false);
  expect(left.trash).toEqual([]);
  expect(left.erase).toEqual([]);
  // The saved totals still match what's stored.
  for (const account of left.accounts) {
    const apps = left.apps.filter((one: Any) => one.account === account.id).map((one: Any) => one.id);
    const items = left.items.filter((one: Any) => apps.includes(one.app));
    expect([account.live, account.items, account.trash]).toEqual([items.reduce((sum: number, one: Any) => sum + one.size, 0), items.length, 0]);
  }
  await control(`jump?ms=${31 * DAY}`);
  expect(await status(v1(secret, "files/a.png"))).toBe(401);
});
