// The test copy. It runs the real code, with made-up people instead of Google and a clock that can jump ahead.
// Only stowbird1-test uses this file. Every control needs a random key that's made for one test run.
import { jwtVerify, importJWK } from "jose";
import { hash, readSecret } from "../src/auth/keys.ts";
import { handle } from "../src/routes/app.ts";
import { type Caller, Registry as RealRegistry } from "../src/storage/registry.ts";
import type { SignIn } from "../src/auth/shoo.ts";
import { registry } from "../src/storage/store.ts";

export class Registry extends RealRegistry {
  private ahead = 0;
  /** Small, so the daily comparison goes through several batches. */
  protected override batch = 7;
  protected override now() {
    return Date.now() + this.ahead;
  }
  jump(ms: number) {
    this.ahead += ms;
  }
  async sweep() {
    await this.clean();
    return this.compare();
  }
  /** Makes the bucket disagree with the database: two objects too many and one too few. */
  async drift() {
    const { object } = this.ctx.storage.sql.exec<{ object: string }>("SELECT object FROM items ORDER BY object LIMIT 1 OFFSET 3").one();
    await Promise.all([this.env.FILES.put("0-stray", "x"), this.env.FILES.put("zz-stray", "x"), this.env.FILES.delete(object)]);
  }
  /** Counts database rows, to check the free allowance. */
  private failKey = false;
  failNextKey() {
    this.failKey = true;
  }
  private scans = 0;
  private cursors: SqlStorageCursor<Record<string, SqlStorageValue>>[] = [];
  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    const real = ctx.storage.sql;
    const exec = (query: string, ...values: SqlStorageValue[]) => {
      if (this.failKey && query.startsWith("INSERT INTO keys")) {
        this.failKey = false;
        throw new Error("Simulated key insert failure");
      }
      const cursor = real.exec(query, ...values);
      this.cursors.push(cursor);
      if (query.startsWith("SELECT * FROM usage WHERE day")) this.scans++;
      return cursor;
    };
    Object.assign(this, { sql: { exec } });
  }
  rowsSince() {
    const sum = (field: "rowsWritten" | "rowsRead") => this.cursors.reduce((total, cursor) => total + cursor[field], 0);
    const counted = { written: sum("rowsWritten"), read: sum("rowsRead"), scans: this.scans };
    this.cursors = [];
    this.scans = 0;
    return counted;
  }
  dump() {
    const tables = ["settings", "accounts", "invites", "sessions", "apps", "keys", "items", "trash", "uploads", "erase", "usage", "passes", "links"];
    return Object.fromEntries(tables.map((table) => [table, this.ctx.storage.sql.exec(`SELECT * FROM ${table}`).toArray()]));
  }
  async wipe() {
    for (const table of Object.keys(this.dump())) this.ctx.storage.sql.exec(`DELETE FROM ${table}`);
    this.ahead = 0;
    Object.assign(this, { misses: new Map(), grants: new Map() });
    for (;;) {
      const { objects } = await this.env.FILES.list({ limit: 500 });
      if (!objects.length) return;
      await this.env.FILES.delete(objects.map((object) => object.key));
    }
  }
}

type TestEnv = Env & { TEST_KEY?: string; TEST_JWK?: string; DEMO?: string };

/** For `vp run demo`: the sign-in button signs straight in as the made-up owner. Only on this computer. */
const demo: SignIn = {
  start: async (origin) => {
    const state = crypto.randomUUID();
    return { url: `${origin}/shoo/callback?code=demo&state=${state}`, state, verifier: "demo" };
  },
  finish: async () => ({ userId: "sub-owner@stowbird.test", claims: { email: "owner@stowbird.test", email_verified: true } }),
};
const signIn = (env: TestEnv): SignIn => env.DEMO && (env.ORIGIN as string) === "http://127.0.0.1:8076" ? demo : ({
  start: async (origin) => ({ url: `${origin}/#made-up`, state: crypto.randomUUID(), verifier: crypto.randomUUID() }),
  async finish(origin, code) {
    const { payload } = await jwtVerify(code, await importJWK(JSON.parse(env.TEST_JWK!), "ES256"), { algorithms: ["ES256"], issuer: "test", audience: `origin:${origin}` });
    return { userId: payload.sub!, claims: payload };
  },
});

export default {
  async fetch(request, env: TestEnv) {
    const url = new URL(request.url);
    if (url.pathname.startsWith("/api/test/")) {
      if (!env.TEST_KEY || request.headers.get("X-Test-Key") !== env.TEST_KEY) return new Response(null, { status: 404 });
      const store = registry(env) as unknown as { failNextKey(): Promise<void>; jump(ms: number): Promise<void>; sweep(): Promise<unknown>; rowsSince(): Promise<unknown>; dump(): Promise<unknown>; wipe(): Promise<void>; drift(): Promise<void> };
      if (url.pathname.endsWith("/fail-key")) await store.failNextKey();
      if (url.pathname.endsWith("/jump")) await store.jump(Number(url.searchParams.get("ms")));
      if (url.pathname.endsWith("/sweep")) return Response.json(await store.sweep());
      if (url.pathname.endsWith("/rows")) return Response.json(await store.rowsSince());
      if (url.pathname.endsWith("/dump")) return Response.json(await store.dump());
      if (url.pathname.endsWith("/wipe")) await store.wipe();
      if (url.pathname.endsWith("/drift")) await store.drift();
      // Starts an upload with a pass and never finishes it, as if the Worker had died. With an object, tries to finish that one late.
      if (url.pathname.endsWith("/strand")) {
        const { pass, origin, name, object } = await request.json<Record<string, string>>();
        const caller: Caller = { by: "pass", id: readSecret(pass!)!.id, hash: await hash(pass!), address: "test", origin: origin! };
        if (object) return Response.json(await registry(env).commit(caller, object));
        const made = crypto.randomUUID();
        return Response.json({ ...(await registry(env).begin(caller, "files", name!, 5, "text/plain", {}, made)), object: made });
      }
      return Response.json({});
    }
    if (!request.body || env.ORIGIN.startsWith("https:")) return handle(request, env, signIn(env));
    // Cloudflare reads the rest of a refused upload. The local server hangs up instead, so read it here.
    const rest = request.clone().body!.pipeTo(new WritableStream()).catch(() => {});
    const response = await handle(request, env, signIn(env));
    await rest;
    return response;
  },
} satisfies ExportedHandler<TestEnv>;
