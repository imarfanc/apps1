// The one place that decides who can do what. It holds accounts, apps, key hashes, item names and usage.
// It handles one change at a time, so limits are exact and a revoked key fails on the next request.
import { DurableObject } from "cloudflare:workers";
import { CEILINGS, DASHBOARD_REQUESTS, DAY, DEFAULTS, KEPT_VERSIONS, type Limits, MAX_APPS, MAX_BIN, MAX_FILE, MAX_KEYS, MB, TRASH_DAYS } from "./limits.ts";
import { checkFolder, inFolder } from "./names.ts";
import type { Part } from "../http/failure.ts";
import { type Refusal, Refuse } from "../http/refuse.ts";

export type Kind = "bins" | "files";
export type Action = "read" | "write" | "delete";
/** Who is asking. Every hash was made from a secret the caller sent. */
export type Caller =
  | { by: "key"; id: string; hash: string; address: string }
  | { by: "pass"; id: string; hash: string; address: string; origin: string }
  | { by: "session"; hash: string; app: string };
export type Conditions = { ifMatch?: string; ifNoneMatch?: boolean };
export type Rules = { maxFiles: number; maxBytes: number; types: string[] };
export type Profile = { subject: string; email: string; verified: boolean; emailHash: string };
export type NewKey = { id: string; hash: string; name: string; can: Action[]; what: Kind[]; folder: string; origins: string[]; days: number | null };
export type Answer<T> = { ok: true; value: T } | { ok: false; refusal: Refusal };

/** Problems that weren't the caller's fault. It never holds a name, path, message or address. */
export type Failures = { days: Record<string, number>; recent: { at: number; part: Part; name: string }[] };

type Row = Record<string, SqlStorageValue>;
/** What a caller may touch, after every check has passed. */
type Grant = {
  account: string; app: string; key: string; keyName: string; can: string; what: string; folder: string;
  browser: boolean; origins: string[]; pass?: { id: string; rules: Rules };
};

const TABLES = `
CREATE TABLE IF NOT EXISTS settings (name TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS accounts (id TEXT PRIMARY KEY, subject TEXT UNIQUE, email TEXT, owner INT, suspended INT DEFAULT 0, created INT, delete_at INT,
  live INT DEFAULT 0, trash INT DEFAULT 0, items INT DEFAULT 0);
CREATE TABLE IF NOT EXISTS invites (id TEXT PRIMARY KEY, hash TEXT, email TEXT, created INT, expires INT, used INT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS sessions (hash TEXT PRIMARY KEY, account TEXT, expires INT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS apps (id TEXT PRIMARY KEY, account TEXT, name TEXT, color INT, created INT, delete_at INT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS keys (id TEXT PRIMARY KEY, app TEXT, name TEXT, can TEXT, what TEXT, folder TEXT, origins TEXT, hash TEXT, old_hash TEXT, old_until INT,
  created INT, expires INT, revoked INT, used INT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS items (app TEXT, kind TEXT, name TEXT, object TEXT, etag TEXT, size INT, type TEXT, by_key TEXT, saved INT, PRIMARY KEY (app, kind, name)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS trash (app TEXT, kind TEXT, name TEXT, object TEXT, etag TEXT, size INT, type TEXT, by_key TEXT, saved INT, removed INT, deleted INT,
  PRIMARY KEY (app, kind, name, object)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS uploads (object TEXT PRIMARY KEY, account TEXT, app TEXT, kind TEXT, name TEXT, size INT, type TEXT, conditions TEXT, started INT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS erase (object TEXT PRIMARY KEY) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS usage (day TEXT, account TEXT, app TEXT, key TEXT, requests INT, uploaded INT, PRIMARY KEY (day, account, app, key)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS passes (id TEXT PRIMARY KEY, hash TEXT, key TEXT, can TEXT, what TEXT, folder TEXT, origin TEXT, rules TEXT, used INT, expires INT) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS links (hash TEXT PRIMARY KEY, app TEXT, name TEXT, key TEXT, expires INT) WITHOUT ROWID;
`;

const UPLOAD_MINUTES = 10;
const FAILURE_DAYS = 7;
const nothing = () => new Refuse(404, "not_found", "There’s nothing here, or it isn’t yours.");
const badKey = () => new Refuse(401, "bad_key", "This key or pass doesn’t work.");
const letters = (values: string[]) => values.map((value) => value[0]).join("");
const words = (value: string, all: string[]) => all.filter((word) => value.includes(word[0]!));

export class Registry extends DurableObject<Env> {
  private sql = this.ctx.storage.sql;
  /** Today's totals, so each request doesn't have to add up the usage table. Always saved in the same step. */
  private today = { day: "", requests: 0, uploaded: 0, accounts: new Map<string, { requests: number; uploaded: number; dashboard: number }>() };
  /** Set when this step added to those totals, so they're only read again if it is undone. */
  private counted = false;
  private misses = new Map<string, { count: number; since: number }>();
  private grants = new Map<string, { count: number; since: number }>();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    void ctx.blockConcurrencyWhile(async () => {
      this.sql.exec(TABLES);
      if ((await ctx.storage.getAlarm()) === null) await ctx.storage.setAlarm(Date.now() + 3_600_000);
    });
  }

  /** The test copy moves this forward to check expiry. */
  protected now() {
    return Date.now();
  }

  private rows<T = Row>(query: string, ...values: SqlStorageValue[]): T[] {
    return this.sql.exec(query, ...values).toArray() as T[];
  }
  private row<T = Row>(query: string, ...values: SqlStorageValue[]): T | undefined {
    return this.rows<T>(query, ...values)[0];
  }

  /** Runs one step. If it refuses, everything it wrote is undone. */
  private step<T>(work: () => T): Answer<T> {
    this.counted = false;
    try {
      return { ok: true, value: this.ctx.storage.transactionSync(work) };
    } catch (error) {
      if (this.counted) this.today.day = "";
      if (error instanceof Refuse) return { ok: false, refusal: error.refusal };
      throw error;
    }
  }

  // ---- Settings and totals

  private setting(name: string): string | undefined {
    return this.row<{ value: string }>("SELECT value FROM settings WHERE name = ?", name)?.value;
  }
  private save(name: string, value: string) {
    this.sql.exec("INSERT INTO settings VALUES (?, ?) ON CONFLICT DO UPDATE SET value = excluded.value", name, value);
  }
  private limits(): Limits {
    return { ...DEFAULTS, ...JSON.parse(this.setting("limits") ?? "{}") };
  }
  private day() {
    return new Date(this.now()).toISOString().slice(0, 10);
  }

  private totals(account: string) {
    const day = this.day();
    if (this.today.day !== day) {
      this.today = { day, requests: 0, uploaded: 0, accounts: new Map() };
      for (const row of this.rows<{ account: string; key: string; requests: number; uploaded: number }>("SELECT * FROM usage WHERE day = ?", day)) {
        this.add(row.account, row.key, row.requests, row.uploaded);
      }
    }
    let mine = this.today.accounts.get(account);
    if (!mine) this.today.accounts.set(account, (mine = { requests: 0, uploaded: 0, dashboard: 0 }));
    return mine;
  }
  private add(account: string, key: string, requests: number, uploaded: number) {
    let mine = this.today.accounts.get(account);
    if (!mine) this.today.accounts.set(account, (mine = { requests: 0, uploaded: 0, dashboard: 0 }));
    mine.uploaded += uploaded;
    this.today.uploaded += uploaded;
    if (key === "dashboard") mine.dashboard += requests;
    else {
      mine.requests += requests;
      this.today.requests += requests;
    }
  }

  private count(account: string, app: string, key: string, requests: number, uploaded = 0) {
    const mine = this.totals(account);
    const limits = this.limits();
    const midnight = Math.ceil((DAY - (this.now() % DAY)) / 1000);
    if (key === "dashboard" ? mine.dashboard + requests > DASHBOARD_REQUESTS : mine.requests + requests > limits.requests) {
      throw new Refuse(429, "daily_limit", "Your account has used today’s requests. They start again at midnight UTC.", midnight);
    }
    if (key !== "dashboard" && this.today.requests + requests > limits.serviceRequests) {
      throw new Refuse(429, "daily_limit", "The whole service has used today’s requests. They start again at midnight UTC.", midnight);
    }
    if (uploaded && (mine.uploaded + uploaded > limits.uploads * MB || this.today.uploaded + uploaded > limits.serviceUploads * MB)) {
      throw new Refuse(429, "daily_limit", "That would go past today’s upload limit. It starts again at midnight UTC.", midnight);
    }
    this.sql.exec(
      "INSERT INTO usage VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT DO UPDATE SET requests = requests + excluded.requests, uploaded = uploaded + excluded.uploaded",
      this.today.day, account, app, key, requests, uploaded,
    );
    this.counted = true;
    this.add(account, key, requests, uploaded);
  }

  /** Slows down an address after 10 wrong keys or invites in a minute. Kept in memory only. */
  private miss(address: string, refusal: Refuse): Refuse {
    const now = this.now();
    if (this.misses.size > 5000) this.misses.clear();
    const seen = this.misses.get(address);
    if (!seen || now - seen.since > 60_000) {
      this.misses.set(address, { count: 1, since: now });
      return refusal;
    }
    seen.count++;
    return seen.count > 10 ? new Refuse(429, "slow_down", "Too many wrong tries. Wait a minute.", 60) : refusal;
  }

  // ---- Who is asking

  private grant(caller: Caller): Grant {
    const now = this.now();
    if (caller.by === "session") {
      const { account } = this.person(caller.hash);
      const app = this.row("SELECT id FROM apps WHERE id = ? AND account = ? AND delete_at IS NULL", caller.app, account.id as string);
      if (!app) throw nothing();
      if (this.setting("paused")) throw new Refuse(503, "paused", "Stowbird is paused right now. Your data is safe.");
      return { account: account.id as string, app: caller.app, key: "dashboard", keyName: "dashboard", can: "rwd", what: "bf", folder: "", browser: true, origins: [] };
    }
    const pass = caller.by === "pass" ? this.row("SELECT * FROM passes WHERE id = ?", caller.id) : undefined;
    if (caller.by === "pass" && (!pass || pass.hash !== caller.hash || (pass.expires as number) <= now)) throw this.miss(caller.address, badKey());
    const key = this.row(
      `SELECT keys.*, apps.account, apps.delete_at AS app_gone, accounts.delete_at AS account_gone, accounts.suspended FROM keys
       JOIN apps ON apps.id = keys.app JOIN accounts ON accounts.id = apps.account WHERE keys.id = ?`,
      pass ? pass.key! : caller.id,
    );
    const matches = key && (pass || key.hash === caller.hash || (key.old_hash === caller.hash && (key.old_until as number) > now));
    if (!key || !matches || key.revoked || (key.expires && (key.expires as number) <= now) || key.app_gone || key.account_gone) {
      throw this.miss(caller.address, badKey());
    }
    if (key.suspended) throw new Refuse(403, "suspended", "This account is suspended.");
    if (this.setting("paused")) throw new Refuse(503, "paused", "Stowbird is paused right now. Your data is safe.");
    if (caller.by === "pass" && caller.origin !== pass!.origin) throw new Refuse(403, "not_allowed", "This pass is for a different web address.");
    const origins = JSON.parse(key.origins as string) as string[];
    const from = pass ?? key;
    return {
      account: key.account as string, app: key.app as string, key: key.id as string, keyName: key.name as string,
      can: from.can as string, what: from.what as string, folder: from.folder as string, browser: origins.length > 0, origins,
      ...(pass ? { pass: { id: pass.id as string, rules: JSON.parse(pass.rules as string) } } : {}),
    };
  }

  private allow(grant: Grant, action: Action, kind: Kind, name: string, isFolder = false) {
    if (!grant.can.includes(action[0]!)) throw new Refuse(403, "not_allowed", `This key can’t ${action}.`);
    if (!grant.what.includes(kind[0]!)) throw new Refuse(403, "not_allowed", `This key can’t use ${kind}.`);
    // A key for "photos" can list that folder, but can't touch an item that is itself called "photos".
    if (!inFolder(name, grant.folder) || (grant.folder && name === grant.folder && !isFolder)) {
      throw new Refuse(403, "not_allowed", "This key can’t reach that folder.");
    }
  }

  /** Checks the caller and counts one request, as its own step, so a refused request still counts. */
  private enter(caller: Caller): Answer<Grant> {
    return this.step(() => {
      const grant = this.grant(caller);
      this.count(grant.account, grant.app, grant.key, 1);
      // Once a minute is enough for "last used", and saves a write on most requests.
      if (grant.key !== "dashboard") this.sql.exec("UPDATE keys SET used = ? WHERE id = ? AND (used IS NULL OR used < ?)", this.now(), grant.key, this.now() - 60_000);
      return grant;
    });
  }
  private ask<T>(caller: Caller, work: (grant: Grant) => T): Answer<T> {
    const entered = this.enter(caller);
    return entered.ok ? this.step(() => work(entered.value)) : entered;
  }

  // ---- Files and bins

  read(caller: Caller, kind: Kind, name: string, version?: string) {
    return this.ask(caller, (grant) => {
      this.allow(grant, "read", kind, name);
      const fields = "object, etag, size, type, saved";
      const found =
        this.row(`SELECT ${fields} FROM items WHERE app = ? AND kind = ? AND name = ?${version ? " AND etag = ?" : ""}`, grant.app, kind, name, ...(version ? [version] : [])) ??
        (version ? this.row(`SELECT ${fields} FROM trash WHERE app = ? AND kind = ? AND name = ? AND etag = ?`, grant.app, kind, name, version) : undefined);
      // Old files are only for the dashboard. The API has history for bins.
      if (!found || (version && kind === "files" && grant.key !== "dashboard")) throw nothing();
      return found as { object: string; etag: string; size: number; type: string; saved: number };
    });
  }

  versions(caller: Caller, kind: Kind, name: string) {
    return this.ask(caller, (grant) => {
      this.allow(grant, "read", kind, name);
      const now = this.row("SELECT etag, size, saved, by_key FROM items WHERE app = ? AND kind = ? AND name = ?", grant.app, kind, name);
      const old = this.rows("SELECT etag, size, saved, by_key FROM trash WHERE app = ? AND kind = ? AND name = ? ORDER BY removed DESC, saved DESC", grant.app, kind, name);
      if (!now && !old.length) throw nothing();
      return [...(now ? [{ ...now, current: true }] : []), ...old].map((row) => {
        const { etag, by_key, ...rest } = row as Row;
        return { version: etag as string, by: by_key as string, ...(rest as unknown as { size: number; saved: number; current?: boolean }) };
      });
    });
  }

  list(caller: Caller, kind: Kind, folder: string | null, after: string) {
    return this.ask(caller, (grant) => {
      const root = folder === null ? grant.folder : checkFolder(folder);
      this.allow(grant, "read", kind, root, true);
      // "0" comes straight after "/", so this covers exactly the names inside the folder.
      const from = root ? `${root}/` : "";
      const to = root ? `${root}0` : "\u{10ffff}";
      const found = this.rows<{ name: string; size: number; type: string; etag: string; saved: number }>(
        "SELECT name, size, type, etag, saved FROM items WHERE app = ? AND kind = ? AND name >= ? AND name > ? AND name < ? ORDER BY name LIMIT 101",
        grant.app, kind, from, after, to,
      );
      return { items: found.slice(0, 100), next: found.length > 100 ? found[99]!.name : null };
    });
  }

  /** Sets the space aside before any bytes are stored. */
  begin(caller: Caller, kind: Kind, name: string, size: number, type: string, conditions: Conditions, object: string) {
    return this.ask(caller, (grant) => {
      this.allow(grant, "write", kind, name);
      const most = kind === "bins" ? MAX_BIN : MAX_FILE;
      if (size > most) throw new Refuse(413, "too_large", `The limit is ${most / MB} MB.`);
      this.dropStale();
      if (grant.pass) {
        const { rules, id } = grant.pass;
        const { used } = this.row<{ used: number }>("SELECT used FROM passes WHERE id = ?", id)!;
        if (size > rules.maxBytes) throw new Refuse(413, "too_large", `This pass allows up to ${rules.maxBytes} bytes.`);
        if (rules.types.length && !rules.types.includes(type.split(";")[0]!)) throw new Refuse(415, "wrong_type", "This pass doesn’t allow that type.");
        if (used >= rules.maxFiles) throw new Refuse(403, "not_allowed", "This pass has no uploads left.");
        this.sql.exec("UPDATE passes SET used = used + 1 WHERE id = ?", id);
      }
      const old = this.current(grant.app, kind, name);
      this.meets(conditions, old?.etag);
      const going = this.row<{ mine: number; bytes: number; all_bytes: number; total: number }>(
        "SELECT COALESCE(SUM(account = ?1), 0) AS mine, COALESCE(SUM(IIF(account = ?1, size, 0)), 0) AS bytes, COALESCE(SUM(size), 0) AS all_bytes, COUNT(*) AS total FROM uploads",
        grant.account,
      )!;
      if (going.mine >= 4) throw new Refuse(429, "slow_down", "Your account can do 4 uploads at once. Try again when one finishes.", 2);
      if (going.total >= 20) throw new Refuse(429, "slow_down", "The service is busy with other uploads. Try again shortly.", 5);
      this.fits(grant.account, size - (old?.size ?? 0) + going.bytes, (old ? 0 : 1) + going.mine, size + going.all_bytes);
      this.count(grant.account, grant.app, grant.key, 0, size);
      this.sql.exec("INSERT INTO uploads VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", object, grant.account, grant.app, kind, name, size, type, JSON.stringify({ ...conditions, pass: grant.pass?.id }), this.now());
      return { sniff: Boolean(grant.pass?.rules.types.length) };
    });
  }

  /** Checks the key again, then swaps the new version in. */
  commit(caller: Caller, object: string) {
    const answer = this.step(() => {
      const up = this.row("SELECT * FROM uploads WHERE object = ?", object);
      if (!up) throw new Refuse(409, "upload_expired", "That upload took too long. Try again.");
      const grant = this.grant(caller);
      const [kind, name, size] = [up.kind as Kind, up.name as string, up.size as number];
      const old = this.current(grant.app, kind, name);
      this.meets(JSON.parse(up.conditions as string), old?.etag);
      this.fits(grant.account, size - (old?.size ?? 0), old ? 0 : 1, 0);
      this.sql.exec("DELETE FROM uploads WHERE object = ?", object);
      const etag = `v_${object.slice(-12)}`;
      const saved = this.now();
      this.put(grant, kind, { name, object, etag, size, type: up.type as string, by_key: grant.keyName, saved });
      return { name, etag, size, saved, created: !old };
    });
    if (!answer.ok) this.abort(object);
    return answer;
  }

  /** Forgets an upload that failed. Its bytes, if any, are erased by the hourly cleanup. */
  abort(object: string) {
    this.ctx.storage.transactionSync(() => this.drop(object));
  }
  /** A browser pass gets its upload back. The day's upload bytes stay counted. */
  private drop(object: string) {
    // The pass is kept with the conditions, so the table didn't have to change.
    const up = this.row<{ pass: string | null }>("SELECT conditions ->> 'pass' AS pass FROM uploads WHERE object = ?", object);
    if (up?.pass) this.sql.exec("UPDATE passes SET used = MAX(used - 1, 0) WHERE id = ?", up.pass);
    this.sql.exec("DELETE FROM uploads WHERE object = ?", object);
    this.sql.exec("INSERT OR IGNORE INTO erase VALUES (?)", object);
  }
  /** Uploads whose request died without saying so. */
  private dropStale() {
    for (const { object } of this.rows<{ object: string }>("SELECT object FROM uploads WHERE started <= ?", this.now() - UPLOAD_MINUTES * 60_000)) this.drop(object);
  }

  remove(caller: Caller, kind: Kind, name: string, conditions: Conditions) {
    return this.ask(caller, (grant) => {
      this.allow(grant, "delete", kind, name);
      const old = this.current(grant.app, kind, name);
      if (!old) throw nothing();
      this.meets(conditions, old.etag);
      this.sql.exec("DELETE FROM items WHERE app = ? AND kind = ? AND name = ?", grant.app, kind, name);
      this.discard(grant, kind, old, true);
      this.sql.exec("UPDATE accounts SET live = live - ?, items = items - 1 WHERE id = ?", old.size, grant.account);
      this.tidy(grant.account);
    });
  }

  private current(app: string, kind: Kind, name: string) {
    return this.row<{ name: string; object: string; etag: string; size: number; type: string; by_key: string; saved: number }>(
      "SELECT name, object, etag, size, type, by_key, saved FROM items WHERE app = ? AND kind = ? AND name = ?", app, kind, name,
    );
  }

  private meets({ ifMatch, ifNoneMatch }: Conditions, etag: string | undefined) {
    const changed = () => new Refuse(412, "changed", "Someone else saved first. Read it again, then retry.");
    if (ifNoneMatch && etag) throw new Refuse(412, "changed", "Something already has that name.");
    if (ifMatch !== undefined && (ifMatch === "*" ? !etag : ifMatch !== `"${etag}"`)) throw changed();
  }

  /** Trash doesn't count here, because it makes way when a save needs the room. */
  private fits(account: string, bytes: number, items: number, serviceBytes: number) {
    const limits = this.limits();
    const mine = this.row<{ live: number; items: number }>("SELECT live, items FROM accounts WHERE id = ?", account)!;
    if (bytes > 0 && mine.live + bytes > limits.space * MB) throw new Refuse(429, "over_space", `Your account has used its ${limits.space} MB.`);
    if (items > 0 && mine.items + items > limits.items) throw new Refuse(429, "over_space", `Your account can hold ${limits.items} files and bins.`);
    const all = this.row<{ bytes: number; items: number }>("SELECT SUM(live + trash) AS bytes, SUM(items) AS items FROM accounts")!;
    if (serviceBytes > 0 && all.bytes + serviceBytes > limits.serviceSpace * MB) throw new Refuse(429, "over_space", "The whole service is full right now.");
    if (items > 0 && all.items + items > limits.serviceItems) throw new Refuse(429, "over_space", "The whole service is full right now.");
  }

  private put(grant: Pick<Grant, "account" | "app">, kind: Kind, item: { name: string; object: string; etag: string; size: number; type: string; by_key: string; saved: number }) {
    const old = this.current(grant.app, kind, item.name);
    if (old) this.discard(grant, kind, old, false);
    this.sql.exec("INSERT OR REPLACE INTO items VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", grant.app, kind, item.name, item.object, item.etag, item.size, item.type, item.by_key, item.saved);
    this.sql.exec("UPDATE accounts SET live = live + ?, items = items + ? WHERE id = ?", item.size - (old?.size ?? 0), old ? 0 : 1, grant.account);
    if (old && kind === "bins") {
      const extra = this.rows<{ object: string; size: number }>(
        "SELECT object, size FROM trash WHERE app = ? AND kind = 'bins' AND name = ? ORDER BY removed DESC, saved DESC LIMIT -1 OFFSET ?", grant.app, item.name, KEPT_VERSIONS,
      );
      for (const row of extra) this.erase(grant.account, grant.app, kind, item.name, row);
    }
    this.tidy(grant.account);
  }

  private discard(grant: Pick<Grant, "account" | "app">, kind: Kind, old: NonNullable<ReturnType<Registry["current"]>>, deleted: boolean) {
    this.sql.exec("INSERT INTO trash VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", grant.app, kind, old.name, old.object, old.etag, old.size, old.type, old.by_key, old.saved, this.now(), deleted ? 1 : 0);
    this.sql.exec("UPDATE accounts SET trash = trash + ? WHERE id = ?", old.size, grant.account);
  }

  private erase(account: string, app: string, kind: Kind, name: string, { object, size }: { object: string; size: number }) {
    this.sql.exec("DELETE FROM trash WHERE app = ? AND kind = ? AND name = ? AND object = ?", app, kind, name, object);
    this.sql.exec("INSERT OR IGNORE INTO erase VALUES (?)", object);
    this.sql.exec("UPDATE accounts SET trash = trash - ? WHERE id = ?", size, account);
  }

  /** Empties the oldest trash until the account fits its space again. */
  private tidy(account: string) {
    const limit = this.limits().space * MB;
    let { used } = this.row<{ used: number }>("SELECT live + trash AS used FROM accounts WHERE id = ?", account)!;
    if (used <= limit) return;
    for (const row of this.rows<{ app: string; kind: Kind; name: string; object: string; size: number }>(
      "SELECT app, kind, name, object, size FROM trash WHERE app IN (SELECT id FROM apps WHERE account = ? AND delete_at IS NULL) ORDER BY removed", account,
    )) {
      if (used <= limit) return;
      this.erase(account, row.app, row.kind, row.name, row);
      used -= row.size;
    }
  }

  usage(caller: Caller) {
    return this.ask(caller, (grant) => {
      if (grant.pass) throw new Refuse(403, "not_allowed", "A pass can’t read usage.");
      const limits = this.limits();
      const account = this.row<{ live: number; trash: number; items: number }>("SELECT live, trash, items FROM accounts WHERE id = ?", grant.account)!;
      const app = this.row<{ bytes: number; items: number }>("SELECT COALESCE(SUM(size), 0) AS bytes, COUNT(*) AS items FROM items WHERE app = ?", grant.app)!;
      const today = this.row<{ requests: number; uploaded: number }>(
        "SELECT COALESCE(SUM(requests), 0) AS requests, COALESCE(SUM(uploaded), 0) AS uploaded FROM usage WHERE day = ? AND account = ? AND app = ?", this.day(), grant.account, grant.app,
      )!;
      const mine = this.totals(grant.account);
      return {
        app: { ...app, requestsToday: today.requests, uploadedToday: today.uploaded },
        account: { bytes: account.live + account.trash, items: account.items, requestsToday: mine.requests, uploadedToday: mine.uploaded },
        limits: { bytes: limits.space * MB, items: limits.items, requestsPerDay: limits.requests, uploadedPerDay: limits.uploads * MB },
      };
    });
  }

  // ---- Passes and links

  private hurry(account: string) {
    const now = this.now();
    const seen = this.grants.get(account);
    if (!seen || now - seen.since > 60_000) this.grants.set(account, { count: 1, since: now });
    else if (++seen.count > 30) throw new Refuse(429, "slow_down", "You can make 30 passes and links a minute.", 60);
  }

  makePass(caller: Caller, pass: { id: string; hash: string; folder: string; can: Action[]; what: Kind[]; origin: string; seconds: number; rules: Rules }) {
    return this.ask(caller, (grant) => {
      if (grant.pass || !grant.browser) throw new Refuse(403, "not_allowed", "This key can’t make passes. Turn on browser access when you create a key.");
      if (!grant.origins.includes(pass.origin)) throw new Refuse(403, "not_allowed", "That web address isn’t on this key’s list.");
      for (const action of pass.can) for (const kind of pass.what) this.allow(grant, action, kind, pass.folder, true);
      this.hurry(grant.account);
      const key = this.row<{ expires: number | null }>("SELECT expires FROM keys WHERE id = ?", grant.key)!;
      const expires = Math.min(this.now() + pass.seconds * 1000, key.expires ?? Infinity);
      this.sql.exec("INSERT INTO passes VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?)", pass.id, pass.hash, grant.key, letters(pass.can), letters(pass.what), pass.folder, pass.origin, JSON.stringify(pass.rules), expires);
      return { expires };
    });
  }

  endPass(caller: Caller, id: string) {
    return this.ask(caller, (grant) => {
      if (grant.pass || !this.row("SELECT id FROM passes WHERE id = ? AND key = ?", id, grant.key)) throw nothing();
      this.sql.exec("DELETE FROM passes WHERE id = ?", id);
    });
  }

  makeLink(caller: Caller, name: string, hash: string, seconds: number) {
    return this.ask(caller, (grant) => {
      if (grant.pass || !grant.browser) throw new Refuse(403, "not_allowed", "This key can’t make links. Turn on browser access when you create a key.");
      this.allow(grant, "read", "files", name);
      if (!this.current(grant.app, "files", name)) throw nothing();
      this.hurry(grant.account);
      const key = grant.key === "dashboard" ? undefined : this.row<{ expires: number | null }>("SELECT expires FROM keys WHERE id = ?", grant.key);
      const expires = Math.min(this.now() + seconds * 1000, key?.expires ?? Infinity);
      this.sql.exec("INSERT INTO links VALUES (?, ?, ?, ?, ?)", hash, grant.app, name, grant.key, expires);
      return { expires };
    });
  }

  /** A link works only while the key that made it does. */
  open(hash: string, address: string) {
    return this.step(() => {
      const link = this.row(
        `SELECT links.*, apps.account, keys.revoked, keys.expires AS key_expires FROM links JOIN apps ON apps.id = links.app JOIN accounts ON accounts.id = apps.account
         LEFT JOIN keys ON keys.id = links.key WHERE links.hash = ? AND links.expires > ? AND apps.delete_at IS NULL AND accounts.delete_at IS NULL AND accounts.suspended = 0`,
        hash, this.now(),
      );
      const stopped = link && link.key !== "dashboard" && (link.revoked !== null || (link.key_expires !== null && (link.key_expires as number) <= this.now()));
      if (!link || stopped) throw this.miss(address, new Refuse(404, "not_found", "This link has expired."));
      if (this.setting("paused")) throw new Refuse(503, "paused", "Stowbird is paused right now.");
      const item = this.current(link.app as string, "files", link.name as string);
      if (!item) throw new Refuse(404, "not_found", "This link has expired.");
      // Opening counts as API use even for a dashboard link, because anyone can do it.
      this.count(link.account as string, link.app as string, link.key === "dashboard" ? "links" : (link.key as string), 1);
      return item;
    });
  }

  // ---- People

  private person(hash: string) {
    const account = this.row("SELECT accounts.* FROM sessions JOIN accounts ON accounts.id = sessions.account WHERE sessions.hash = ? AND sessions.expires > ?", hash, this.now());
    if (!account) throw new Refuse(401, "sign_in", "Sign in again.");
    if (account.suspended) throw new Refuse(403, "suspended", "This account is suspended.");
    return { account, id: account.id as string };
  }
  /** One dashboard action. It counts toward the dashboard's own daily allowance. */
  private act<T>(hash: string, work: (id: string, account: Row) => T): Answer<T> {
    const entered = this.step(() => {
      const person = this.person(hash);
      this.count(person.id, "", "dashboard", 1);
      return person;
    });
    return entered.ok ? this.step(() => work(entered.value.id, entered.value.account)) : entered;
  }

  signIn(profile: Profile, inviteHash: string | null, ownerHash: string, session: string, newId: string, address: string) {
    return this.step(() => {
      const now = this.now();
      let account = this.row("SELECT * FROM accounts WHERE subject = ?", profile.subject);
      if (account?.suspended) throw new Refuse(403, "suspended", "This account is suspended.");
      if (!account) {
        if (!profile.verified || !profile.email) throw new Refuse(403, "unverified", "Google didn’t confirm an email address for you.");
        const owner = Boolean(ownerHash) && profile.emailHash === ownerHash && !this.row("SELECT id FROM accounts WHERE owner = 1");
        const invite = inviteHash ? this.row("SELECT * FROM invites WHERE hash = ? AND used IS NULL AND expires > ?", inviteHash, now) : undefined;
        if (!owner) {
          if (!inviteHash) throw new Refuse(403, "invite_only", "Stowbird is invite only for now.");
          if (!invite) throw this.miss(address, new Refuse(403, "invite_gone", "That invite was used, cancelled or expired."));
          if (invite.email !== profile.email) throw new Refuse(403, "invite_other", "That invite is for a different email address.");
        }
        if (this.row<{ n: number }>("SELECT COUNT(*) AS n FROM accounts")!.n >= this.limits().accounts) throw new Refuse(403, "no_places", "Every place is taken. Your invite still works if one opens up.");
        this.sql.exec("INSERT INTO accounts (id, subject, email, owner, created) VALUES (?, ?, ?, ?, ?)", newId, profile.subject, profile.email, owner ? 1 : 0, now);
        // The address now lives with the account, so the invite doesn't need it.
        if (invite && !owner) this.sql.exec("UPDATE invites SET used = ?, email = '' WHERE id = ?", now, invite.id!);
        account = { id: newId };
      } else if (profile.verified && profile.email && profile.email !== account.email) {
        this.sql.exec("UPDATE accounts SET email = ? WHERE id = ?", profile.email, account.id!);
      }
      this.sql.exec("INSERT INTO sessions VALUES (?, ?, ?)", session, account.id!, now + 3_600_000);
    });
  }

  signOut(hash: string) {
    this.sql.exec("DELETE FROM sessions WHERE hash = ?", hash);
  }

  me(hash: string) {
    return this.act(hash, (id, account) => {
      const limits = this.limits();
      const mine = this.totals(id);
      const day = this.day();
      const apps = this.rows("SELECT id, name, color, delete_at FROM apps WHERE account = ? ORDER BY created", id).map((app) => ({
        id: app.id as string, name: app.name as string, color: app.color as number, deleteAt: app.delete_at as number | null,
        ...this.row<{ items: number; bytes: number }>("SELECT COUNT(*) AS items, COALESCE(SUM(size), 0) AS bytes FROM items WHERE app = ?", app.id!)!,
        keys: this.row<{ n: number }>("SELECT COUNT(*) AS n FROM keys WHERE app = ? AND revoked IS NULL AND (expires IS NULL OR expires > ?)", app.id!, this.now())!.n,
        requests: this.row<{ n: number }>("SELECT COALESCE(SUM(requests), 0) AS n FROM usage WHERE day = ? AND account = ? AND app = ? AND key != 'dashboard'", day, id, app.id!)!.n,
      }));
      return {
        email: account.email as string, owner: Boolean(account.owner), deleteAt: account.delete_at as number | null, paused: Boolean(this.setting("paused")), apps,
        used: { live: account.live as number, trash: account.trash as number, items: account.items as number, requests: mine.requests, uploaded: mine.uploaded },
        limits: { space: limits.space * MB, items: limits.items, requests: limits.requests, uploads: limits.uploads * MB },
      };
    });
  }

  private mine(id: string, app: string, deleted = false) {
    const found = this.row(`SELECT * FROM apps WHERE id = ? AND account = ? AND delete_at IS ${deleted ? "NOT " : ""}NULL`, app, id);
    if (!found) throw nothing();
    return found;
  }

  private checkApp(id: string, account: Row, name: string, setup: boolean) {
    if (account.delete_at) throw new Refuse(409, "deleting", "Keep your account first.");
    const all = this.rows("SELECT name, color FROM apps WHERE account = ?", id);
    const taken = all.some((other) => (other.name as string).toLowerCase() === name.toLowerCase());
    // Setup retries should report the name conflict even if the first press took the last slot.
    if (all.length >= MAX_APPS && !(setup && taken)) throw new Refuse(409, "too_many", `You can have ${MAX_APPS} apps, counting deleted ones until they’re erased.`);
    if (taken) throw new Refuse(409, "name_taken", "You already have an app with that name." + (setup ? " Choose another name or open the existing app." : ""));
    return all;
  }

  previewApp(hash: string, name: string) {
    return this.act(hash, (id, account) => { this.checkApp(id, account, name, true); });
  }

  createApp(hash: string, app: string, name: string, firstKey?: NewKey) {
    return this.act(hash, (id, account) => {
      const all = this.checkApp(id, account, name, Boolean(firstKey));
      const color = [0, 1, 2, 3, 4].find((n) => !all.some((other) => other.color === n)) ?? 0;
      this.sql.exec("INSERT INTO apps VALUES (?, ?, ?, ?, ?, NULL)", app, id, name, color, this.now());
      // Both inserts must stay in this one synchronous transaction.
      if (firstKey) this.insertKey(app, firstKey);
      return { id: app };
    });
  }
  deleteApp(hash: string, app: string, name: string) {
    return this.act(hash, (id) => {
      if (this.mine(id, app).name !== name) throw new Refuse(400, "wrong_name", "Type the app’s exact name.");
      this.sql.exec("UPDATE apps SET delete_at = ? WHERE id = ?", this.now() + TRASH_DAYS * DAY, app);
    });
  }
  keepApp(hash: string, app: string) {
    return this.act(hash, (id) => {
      this.mine(id, app, true);
      this.sql.exec("UPDATE apps SET delete_at = NULL WHERE id = ?", app);
    });
  }
  deleteAccount(hash: string, email: string) {
    return this.act(hash, (id, account) => {
      if (account.owner) throw new Refuse(409, "owner", "The owner’s account can’t be deleted here.");
      if (account.email !== email.trim().toLowerCase()) throw new Refuse(400, "wrong_name", "Type your exact email address.");
      this.sql.exec("UPDATE accounts SET delete_at = ? WHERE id = ?", this.now() + TRASH_DAYS * DAY, id);
    });
  }
  keepAccount(hash: string) {
    return this.act(hash, (id) => void this.sql.exec("UPDATE accounts SET delete_at = NULL WHERE id = ?", id));
  }

  app(hash: string, app: string) {
    return this.act(hash, (id) => {
      const found = this.mine(id, app);
      const now = this.now();
      const names = this.rows<{ kind: Kind; name: string; size: number }>("SELECT kind, name, size FROM items WHERE app = ?", app);
      const folders = new Map<string, { name: string; files: number; bins: number; bytes: number }>();
      for (const { kind, name, size } of names) {
        const top = name.includes("/") ? name.split("/")[0]! : "";
        const folder = folders.get(top) ?? { name: top, files: 0, bins: 0, bytes: 0 };
        folder[kind]++;
        folder.bytes += size;
        folders.set(top, folder);
      }
      const keys = this.rows("SELECT * FROM keys WHERE app = ? AND (revoked IS NULL OR revoked > ?) ORDER BY created", app, now - 14 * DAY);
      const days = Array.from({ length: 14 }, (_, i) => new Date(now - (13 - i) * DAY).toISOString().slice(0, 10));
      const counted = this.rows<{ day: string; key: string; requests: number; uploaded: number }>(
        "SELECT day, key, requests, uploaded FROM usage WHERE day >= ? AND account = ? AND app = ?", days[0]!, id, app,
      );
      const series = [...keys.map((key) => [key.id as string, key.name as string]), ["links", "dashboard links"]]
        .map(([key, name]) => ({ key: key!, name: name!, days: days.map((day) => counted.find((row) => row.day === day && row.key === key)?.requests ?? 0) }))
        .filter((one) => one.days.some(Boolean));
      return {
        id: app, name: found.name as string, color: found.color as number, items: names.length,
        folders: [...folders.values()].sort((a, b) => a.name.localeCompare(b.name)),
        keys: keys.map((key) => ({
          id: key.id as string, name: key.name as string, can: words(key.can as string, ["read", "write", "delete"]) as Action[], what: words(key.what as string, ["bins", "files"]) as Kind[],
          folder: key.folder as string, origins: JSON.parse(key.origins as string) as string[], created: key.created as number, expires: key.expires as number | null,
          revoked: key.revoked as number | null, used: key.used as number | null, oldUntil: (key.old_until as number) > now ? (key.old_until as number) : null,
        })),
        trash: this.row<{ n: number }>("SELECT COUNT(*) AS n FROM trash WHERE app = ? AND deleted = 1", app)!.n,
        chart: { days, series },
      };
    });
  }

  browse(hash: string, app: string, folder: string | null, text: string, skip: number) {
    return this.act(hash, (id) => {
      this.mine(id, app);
      const where = folder === null ? "" : folder ? " AND name >= ?2 AND name < ?3" : " AND instr(name, '/') = 0 AND ?2 = ?3";
      const [from, to] = folder ? [`${folder}/`, `${folder}0`] : ["", ""];
      const found = this.rows<{ kind: Kind; name: string; size: number; type: string; by: string; saved: number; etag: string }>(
        `SELECT kind, name, size, type, by_key AS by, saved, etag FROM items WHERE app = ?1${where || " AND ?2 = ?3"} AND instr(lower(name), lower(?4)) > 0 ORDER BY saved DESC, name LIMIT 51 OFFSET ?5`,
        app, from!, to!, text, skip,
      );
      return { items: found.slice(0, 50), more: found.length > 50 };
    });
  }

  trash(hash: string, app: string) {
    return this.act(hash, (id) => {
      this.mine(id, app);
      return this.rows<{ kind: Kind; name: string; size: number; etag: string; removed: number }>("SELECT kind, name, size, etag, removed FROM trash WHERE app = ? AND deleted = 1 ORDER BY removed DESC LIMIT 200", app);
    });
  }

  /** Brings back an old version or a deleted item. Whatever has that name now goes to the trash. */
  restore(hash: string, app: string, kind: Kind, name: string, version: string) {
    return this.act(hash, (id) => {
      this.mine(id, app);
      const old = this.row<{ object: string; size: number; type: string }>("SELECT object, size, type FROM trash WHERE app = ? AND kind = ? AND name = ? AND etag = ?", app, kind, name, version);
      if (!old) throw nothing();
      const now = this.current(app, kind, name);
      this.fits(id, old.size - (now?.size ?? 0), now ? 0 : 1, 0);
      this.sql.exec("DELETE FROM trash WHERE app = ? AND kind = ? AND name = ? AND object = ?", app, kind, name, old.object);
      this.sql.exec("UPDATE accounts SET trash = trash - ? WHERE id = ?", old.size, id);
      this.put({ account: id, app }, kind, { name, object: old.object, etag: `v_${crypto.randomUUID().replaceAll("-", "").slice(0, 12)}`, size: old.size, type: old.type, by_key: "dashboard", saved: this.now() });
    });
  }

  createKey(hash: string, app: string, key: NewKey) {
    return this.act(hash, (id) => {
      this.mine(id, app);
      this.insertKey(app, key);
    });
  }

  private insertKey(app: string, key: NewKey) {
    const now = this.now();
    const names = this.rows<{ name: string }>("SELECT name FROM keys WHERE app = ? AND revoked IS NULL AND (expires IS NULL OR expires > ?)", app, now);
    if (names.length >= MAX_KEYS) throw new Refuse(409, "too_many", `An app can have ${MAX_KEYS} working keys. Revoke one first.`);
    if (names.some((other) => other.name.toLowerCase() === key.name.toLowerCase())) throw new Refuse(409, "name_taken", "Another key already has that name.");
    this.sql.exec(
      "INSERT INTO keys VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, ?, ?, NULL, NULL)",
      key.id, app, key.name, letters(key.can), letters(key.what), key.folder, JSON.stringify(key.origins), key.hash, now, key.days ? now + key.days * DAY : null,
    );
  }

  private key(id: string, app: string, key: string) {
    this.mine(id, app);
    const found = this.row("SELECT * FROM keys WHERE id = ? AND app = ? AND revoked IS NULL", key, app);
    if (!found) throw nothing();
    return found;
  }
  rotateKey(hash: string, app: string, key: string, secret: string) {
    return this.act(hash, (id) => {
      const found = this.key(id, app, key);
      const now = this.now();
      if (found.expires && (found.expires as number) <= now) throw new Refuse(409, "expired", "This key has expired. Make a new one.");
      if ((found.old_until as number) > now) throw new Refuse(409, "rotating", "The last old secret still works. Stop it first.");
      this.sql.exec("UPDATE keys SET hash = ?, old_hash = ?, old_until = ? WHERE id = ?", secret, found.hash!, now + DAY, key);
    });
  }
  stopOld(hash: string, app: string, key: string) {
    return this.act(hash, (id) => {
      this.key(id, app, key);
      this.sql.exec("UPDATE keys SET old_hash = NULL, old_until = NULL WHERE id = ?", key);
    });
  }
  revokeKey(hash: string, app: string, key: string) {
    return this.act(hash, (id) => {
      this.key(id, app, key);
      this.sql.exec("UPDATE keys SET revoked = ?, hash = '', old_hash = NULL, old_until = NULL WHERE id = ?", this.now(), key);
      this.sql.exec("DELETE FROM passes WHERE key = ?", key);
      this.sql.exec("DELETE FROM links WHERE key = ?", key);
    });
  }

  // ---- Failures

  /** Called when something broke. One database row, however many there are. */
  failed(part: Part, name: string) {
    const { days, recent } = this.failures();
    days[this.day()] = (days[this.day()] ?? 0) + 1;
    this.save("failures", JSON.stringify({ days, recent: [{ at: this.now(), part, name }, ...recent].slice(0, 10) }));
  }
  private failures(): Failures {
    const { days, recent } = JSON.parse(this.setting("failures") ?? '{"days":{},"recent":[]}') as Failures;
    const from = new Date(this.now() - (FAILURE_DAYS - 1) * DAY).toISOString().slice(0, 10);
    return { days: Object.fromEntries(Object.entries(days).filter(([day]) => day >= from)), recent: recent.filter((one) => new Date(one.at).toISOString().slice(0, 10) >= from) };
  }

  // ---- The owner

  private ownerAct<T>(hash: string, work: (id: string) => T): Answer<T> {
    return this.act(hash, (id, account) => {
      if (!account.owner) throw nothing();
      return work(id);
    });
  }

  /** Totals only. It never returns anyone's app, file or bin names. */
  overview(hash: string) {
    return this.ownerAct(hash, () => ({
      paused: Boolean(this.setting("paused")),
      limits: this.limits(),
      ceilings: CEILINGS,
      today: { requests: this.today.requests, uploaded: this.today.uploaded },
      check: JSON.parse(this.setting("check") ?? "null") as { at: number; missing: number; extra: number } | null,
      failures: this.failures(),
      invites: this.rows<{ id: string; email: string; expires: number }>("SELECT id, email, expires FROM invites WHERE used IS NULL AND expires > ? ORDER BY created DESC", this.now()),
      accounts: this.rows<{ id: string; email: string; owner: number; suspended: number; created: number; deleteAt: number | null; bytes: number; items: number }>(
        "SELECT id, email, owner, suspended, created, delete_at AS deleteAt, live + trash AS bytes, items FROM accounts ORDER BY created",
      ).map((account) => ({ ...account, requests: this.totals(account.id).requests })),
    }));
  }
  invite(hash: string, id: string, secret: string, email: string) {
    return this.ownerAct(hash, () => {
      const now = this.now();
      if (this.row("SELECT id FROM accounts WHERE email = ?", email)) throw new Refuse(409, "name_taken", "Someone with that address already has an account.");
      if (this.row<{ n: number }>("SELECT COUNT(*) AS n FROM invites WHERE used IS NULL AND expires > ?", now)!.n >= 25) throw new Refuse(409, "too_many", "Cancel an open invite first.");
      // A new invite replaces an older one for the same person.
      this.sql.exec("DELETE FROM invites WHERE email = ? AND used IS NULL", email);
      this.sql.exec("INSERT INTO invites VALUES (?, ?, ?, ?, ?, NULL)", id, secret, email, now, now + 7 * DAY);
    });
  }
  cancelInvite(hash: string, id: string) {
    return this.ownerAct(hash, () => void this.sql.exec("DELETE FROM invites WHERE id = ? AND used IS NULL", id));
  }
  suspend(hash: string, account: string, on: boolean) {
    return this.ownerAct(hash, (id) => {
      if (account === id) throw new Refuse(409, "owner", "You can’t suspend yourself.");
      if (!this.row("SELECT id FROM accounts WHERE id = ?", account)) throw nothing();
      this.sql.exec("UPDATE accounts SET suspended = ? WHERE id = ?", on ? 1 : 0, account);
      if (on) this.sql.exec("DELETE FROM sessions WHERE account = ?", account);
    });
  }
  pause(hash: string, on: boolean) {
    return this.ownerAct(hash, () => {
      if (on) this.save("paused", "1");
      else this.sql.exec("DELETE FROM settings WHERE name = 'paused'");
    });
  }
  setLimits(hash: string, limits: Limits) {
    return this.ownerAct(hash, () => {
      for (const name of Object.keys(DEFAULTS) as (keyof Limits)[]) {
        if (!Number.isInteger(limits[name]) || limits[name] < 1 || limits[name] > CEILINGS[name]) throw new Refuse(400, "bad_limit", `Each limit has to be a whole number up to its ceiling.`);
      }
      this.save("limits", JSON.stringify(Object.fromEntries(Object.keys(DEFAULTS).map((name) => [name, limits[name as keyof Limits]]))));
    });
  }

  // ---- Cleanup, every hour

  override async alarm() {
    // Set the next one first, so a failure here can't stop later cleanups.
    await this.ctx.storage.setAlarm(Date.now() + 3_600_000);
    await this.clean();
    if (Number(JSON.parse(this.setting("check") ?? "{}").at ?? 0) < this.now() - DAY) await this.compare();
  }

  protected async clean() {
    const now = this.now();
    this.ctx.storage.transactionSync(() => {
      for (const { id } of this.rows<{ id: string }>("SELECT id FROM accounts WHERE delete_at <= ?", now)) {
        for (const app of this.rows<{ id: string }>("SELECT id FROM apps WHERE account = ?", id)) this.eraseApp(id, app.id);
        this.sql.exec("DELETE FROM sessions WHERE account = ?", id);
        this.sql.exec("DELETE FROM usage WHERE account = ?", id);
        this.sql.exec("DELETE FROM accounts WHERE id = ?", id);
      }
      for (const app of this.rows<{ id: string; account: string }>("SELECT id, account FROM apps WHERE delete_at <= ?", now)) this.eraseApp(app.account, app.id);
      for (const row of this.rows<{ account: string; app: string; kind: Kind; name: string; object: string; size: number }>(
        "SELECT apps.account, trash.app, kind, trash.name, object, size FROM trash JOIN apps ON apps.id = trash.app WHERE removed <= ? AND apps.delete_at IS NULL", now - TRASH_DAYS * DAY,
      )) this.erase(row.account, row.app, row.kind, row.name, row);
      this.dropStale();
      this.sql.exec("DELETE FROM sessions WHERE expires <= ?", now);
      this.sql.exec("DELETE FROM passes WHERE expires <= ?", now);
      this.sql.exec("DELETE FROM links WHERE expires <= ?", now);
      this.sql.exec("DELETE FROM invites WHERE expires <= ?", now);
      this.sql.exec("DELETE FROM keys WHERE revoked <= ?", now - 90 * DAY);
      this.sql.exec("DELETE FROM usage WHERE day < ?", new Date(now - 90 * DAY).toISOString().slice(0, 10));
    });
    this.today.day = "";
    for (;;) {
      const objects = this.rows<{ object: string }>("SELECT object FROM erase LIMIT 500").map((row) => row.object);
      if (!objects.length) break;
      await this.env.FILES.delete(objects);
      this.ctx.storage.transactionSync(() => {
        for (const object of objects) this.sql.exec("DELETE FROM erase WHERE object = ?", object);
      });
    }
  }

  private eraseApp(account: string, app: string) {
    this.sql.exec("INSERT OR IGNORE INTO erase SELECT object FROM items WHERE app = ?", app);
    this.sql.exec("INSERT OR IGNORE INTO erase SELECT object FROM trash WHERE app = ?", app);
    const items = this.row<{ bytes: number; n: number }>("SELECT COALESCE(SUM(size), 0) AS bytes, COUNT(*) AS n FROM items WHERE app = ?", app)!;
    const trash = this.row<{ bytes: number }>("SELECT COALESCE(SUM(size), 0) AS bytes FROM trash WHERE app = ?", app)!;
    this.sql.exec("UPDATE accounts SET live = live - ?, trash = trash - ?, items = items - ? WHERE id = ?", items.bytes, trash.bytes, items.n, account);
    this.sql.exec("DELETE FROM passes WHERE key IN (SELECT id FROM keys WHERE app = ?)", app);
    for (const table of ["items", "trash", "keys", "links"]) this.sql.exec(`DELETE FROM ${table} WHERE app = ?`, app);
    this.sql.exec("DELETE FROM apps WHERE id = ?", app);
  }

  /** How many stored objects to hold in memory at once while comparing. */
  protected batch = 25_000;

  /**
   * Once a day, checks that the bucket and this database agree. It reports differences and changes nothing.
   * It goes through the bucket's names in order, a batch at a time, and reads the matching part of the database for each.
   * That reads every row once a batch. An index on the object names would avoid it, but every save would write more rows.
   */
  protected async compare() {
    const absent: string[] = [];
    let extra = 0;
    let from = "";
    for (let more = true; more; ) {
      const stored = new Set<string>();
      let last = from;
      while (more && stored.size < this.batch) {
        const page = await this.env.FILES.list({ startAfter: last || undefined, limit: Math.min(1000, this.batch - stored.size) });
        for (const { key } of page.objects) stored.add((last = key));
        more = page.truncated && page.objects.length > 0;
      }
      // After the last batch, everything left in the database counts as absent.
      const to = more ? last : "\u{10ffff}";
      const range = "WHERE object > ?1 AND object <= ?2";
      for (const { object, needed } of this.sql.exec<{ object: string; needed: number }>(
        `SELECT object, 1 AS needed FROM items ${range} UNION ALL SELECT object, 1 FROM trash ${range}
         UNION ALL SELECT object, 0 FROM uploads ${range} UNION ALL SELECT object, 0 FROM erase ${range}`, from, to,
      )) if (!stored.delete(object) && needed && absent.length < 200) absent.push(object);
      extra += stored.size;
      from = last;
    }
    // Something saved during the listing would look missing, so check those again.
    let missing = 0;
    for (const object of absent) if (!(await this.env.FILES.head(object))) missing++;
    const result = { at: this.now(), missing, extra };
    this.save("check", JSON.stringify(result));
    return result;
  }
}
