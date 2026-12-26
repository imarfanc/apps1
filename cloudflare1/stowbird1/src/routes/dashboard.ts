// What the dashboard page calls, under /api/. It takes the sign-in cookie and ignores keys.
import { setup } from "./setup.ts";
import { report } from "../http/failure.ts";
import { body, get, reply } from "../http/http.ts";
import { hash, makeSecret, random } from "../auth/keys.ts";
import { DEFAULTS, type Limits } from "../storage/limits.ts";
import { checkFolder, checkName, nameFromPath } from "../storage/names.ts";
import type { Action, Caller, Kind } from "../storage/registry.ts";
import { Refuse } from "../http/refuse.ts";
import type { SignIn } from "../auth/shoo.ts";
import { conditions, registry, save, send } from "../storage/store.ts";

const address = (request: Request) => request.headers.get("CF-Connecting-IP") ?? "local";
/** Dashboard addresses other than /. Signing in from one of these comes back to it. */
const PAGES = ["ledger", "classic"];
const secure = (env: Env) => env.ORIGIN.startsWith("https:");
const cookieName = (env: Env, name: string) => `${secure(env) ? "__Host-" : ""}stowbird1_${name}`;
const setCookie = (env: Env, name: string, value: string, seconds: number) =>
  `${cookieName(env, name)}=${value}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${seconds}${secure(env) ? "; Secure" : ""}`;
function cookie(request: Request, env: Env, name: string) {
  const start = `${cookieName(env, name)}=`;
  return (request.headers.get("Cookie") ?? "").split("; ").find((one) => one.startsWith(start))?.slice(start.length) ?? "";
}

function text(value: unknown, field: string, most = 40): string {
  const found = typeof value === "string" ? value.trim() : "";
  if (!found || found.length > most || /[\u0000-\u001f\u007f]/.test(found)) throw new Refuse(400, "bad_request", `${field} needs 1 to ${most} characters.`);
  return found;
}
function some<T extends string>(value: unknown, all: readonly T[], field: string): T[] {
  const found = Array.isArray(value) ? all.filter((one) => value.includes(one)) : [];
  if (!found.length) throw new Refuse(400, "bad_request", `Choose at least one: ${field}.`);
  return found;
}
/** Exact web addresses only, such as https://recipes.example. Plain http is for this computer. */
function origins(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  if (value.length > 10) throw new Refuse(400, "bad_request", "List up to 10 web addresses.");
  return [...new Set(value.map((one) => {
    const url = URL.parse(String(one).trim());
    const local = url?.protocol === "http:" && ["localhost", "127.0.0.1"].includes(url.hostname);
    if (!url || (url.protocol !== "https:" && !local) || url.pathname !== "/" || url.search || url.hash || url.username) {
      throw new Refuse(400, "bad_request", "Web addresses look like https://recipes.example, with nothing after the name.");
    }
    return url.origin;
  }))];
}

export async function dashboard(request: Request, env: Env, url: URL, signIn: SignIn): Promise<Response> {
  const path = url.pathname;
  const method = request.method;
  const store = registry(env);

  if (path === "/shoo/callback" && method === "GET") return finish(request, env, url, signIn);
  // Every change has to come from this site's own pages.
  if (method !== "GET" && request.headers.get("Origin") !== env.ORIGIN) throw new Refuse(403, "wrong_origin", "That has to come from the dashboard.");
  if (method === "GET" && !["same-origin", null].includes(request.headers.get("Sec-Fetch-Site"))) throw new Refuse(403, "wrong_origin", "That has to come from the dashboard.");

  if (path === "/api/login" && method === "POST") {
    const { invite, page } = await body(request);
    const code = typeof invite === "string" && /^[0-9A-Za-z]{43}$/.test(invite) ? invite : "";
    const { url, state, verifier } = await signIn.start(env.ORIGIN);
    return reply({ url }, 200, { "Set-Cookie": setCookie(env, "login", [state, verifier, code, PAGES.includes(String(page)) ? String(page) : ""].map(encodeURIComponent).join("."), 600) });
  }

  const token = cookie(request, env, "session");
  if (path === "/api/logout" && method === "POST") {
    if (token) await store.signOut(await hash(token));
    return reply(undefined, 204, { "Set-Cookie": setCookie(env, "session", "", 0) });
  }
  // Signed-out visitors are answered here, without waking the database.
  if (!/^[0-9A-Za-z]{43}$/.test(token)) throw new Refuse(401, "sign_in", "Sign in to open the dashboard.");
  const me = await hash(token);

  if (path === "/api/me" && method === "GET") return reply(await get(store.me(me)));
  if (path === "/api/apps" && method === "POST") return reply(await get(store.createApp(me, random(12), text((await body(request)).name, "The name"))), 201);
  if ((path === "/api/setup/preview" || path === "/api/setup") && method === "POST") {
    const plan = setup(await body(request));
    if (path === "/api/setup/preview") {
      await get(store.previewApp(me, plan.app));
      return reply(plan);
    }
    const secret = await makeSecret("stowbird1");
    const { id } = await get(store.createApp(me, random(12), plan.app, { ...plan.key, id: secret.id, hash: secret.hash }));
    return reply({ id, secret: secret.text }, 201);
  }
  if (path === "/api/account/delete" && method === "POST") return reply(await get(store.deleteAccount(me, text((await body(request)).email, "Your email", 254))));
  if (path === "/api/account/keep" && method === "POST") return reply(await get(store.keepAccount(me)));

  if (path.startsWith("/api/owner")) {
    const [, , , what = "", id = "", action = ""] = path.split("/");
    if (!what && method === "GET") return reply(await get(store.overview(me)));
    if (method === "POST") {
      const sent = await body(request);
      if (what === "invites" && !id) {
        const email = text(sent.email, "The email address", 254).toLowerCase();
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw new Refuse(400, "bad_request", "That doesn’t look like an email address.");
        const code = random(43);
        await get(store.invite(me, random(12), await hash(code), email));
        // After the # so browsers never send it to a server or put it in a log.
        return reply({ url: `${env.ORIGIN}/#invite=${code}` }, 201);
      }
      if (what === "invites" && action === "cancel") return reply(await get(store.cancelInvite(me, id)));
      if (what === "accounts" && action === "suspend") return reply(await get(store.suspend(me, id, sent.on === true)));
      if (what === "pause") return reply(await get(store.pause(me, sent.on === true)));
      if (what === "limits") return reply(await get(store.setLimits(me, Object.fromEntries(Object.keys(DEFAULTS).map((name) => [name, Number(sent[name])])) as Limits)));
    }
  }

  const match = /^\/api\/apps\/([0-9A-Za-z]{12})(?:\/([a-z]+))?(?:\/(.+))?$/.exec(path);
  if (match) {
    const [, app = "", place = "", rest = ""] = match;
    const caller: Caller = { by: "session", hash: me, app };
    if (method === "GET") {
      if (!place) return reply(await get(store.app(me, app)));
      if (place === "items") {
        const skip = Math.max(0, Math.trunc(Number(url.searchParams.get("skip")) || 0));
        return reply(await get(store.browse(me, app, url.searchParams.get("folder"), url.searchParams.get("find")?.slice(0, 100) ?? "", skip)));
      }
      if (place === "trash") return reply(await get(store.trash(me, app)));
    }
    if (["bins", "files"].includes(place) && rest) {
      const kind = place as Kind;
      const name = nameFromPath(rest);
      if (method === "GET" && url.searchParams.has("versions")) return reply(await get(store.versions(caller, kind, name)));
      if (method === "GET") return send(env, await get(store.read(caller, kind, name, url.searchParams.get("version") ?? undefined)), name, { show: true });
      if (method === "PUT") return save(env, request, caller, kind, name);
      if (method === "DELETE") return reply(await get(store.remove(caller, kind, name, conditions(request))));
    }
    if (method === "POST") {
      const sent = await body(request);
      if (place === "delete") return reply(await get(store.deleteApp(me, app, String(sent.name ?? ""))));
      if (place === "keep") return reply(await get(store.keepApp(me, app)));
      if (place === "restore") return reply(await get(store.restore(me, app, some([sent.kind], ["bins", "files"] as const, "kind")[0]!, checkName(String(sent.name ?? "")), String(sent.version ?? ""))));
      if (place === "links") {
        const link = random(43);
        const { expires } = await get(store.makeLink(caller, checkName(String(sent.file ?? "")), await hash(link), 300));
        return reply({ url: `${env.ORIGIN}/v1/open/${link}`, expires }, 201);
      }
      if (place === "keys" && !rest) {
        const secret = await makeSecret("stowbird1");
        const days = sent.days === null ? null : Number(sent.days);
        if (days !== null && ![30, 90, 365].includes(days)) throw new Refuse(400, "bad_request", "Choose when the key expires.");
        await get(store.createKey(me, app, {
          id: secret.id, hash: secret.hash, name: text(sent.name, "The name"), days, folder: checkFolder(String(sent.folder ?? "")), origins: origins(sent.origins),
          can: some(sent.can, ["read", "write", "delete"] satisfies Action[], "read, write or delete"),
          what: some(sent.what, ["bins", "files"] satisfies Kind[], "files or bins"),
        }));
        return reply({ id: secret.id, secret: secret.text }, 201);
      }
      const [key = "", action = ""] = rest.split("/");
      if (place === "keys" && action === "rotate") {
        const secret = await makeSecret("stowbird1", key);
        await get(store.rotateKey(me, app, key, secret.hash));
        return reply({ id: key, secret: secret.text });
      }
      if (place === "keys" && action === "stop") return reply(await get(store.stopOld(me, app, key)));
      if (place === "keys" && action === "revoke") return reply(await get(store.revokeKey(me, app, key)));
    }
  }
  throw new Refuse(404, "not_found", "There’s nothing at this address.");
}

/** Shoo sends people back here. Any problem becomes a short code that the page explains. */
async function finish(request: Request, env: Env, url: URL, signIn: SignIn) {
  const [state, verifier, invite, page = ""] = cookie(request, env, "login").split(".").map((part) => (/%(?![0-9A-F]{2})|%[89A-F]/i.test(part) ? "" : decodeURIComponent(part)));
  const go = (place: string, ...cookies: string[]) => {
    const headers = new Headers({ Location: `${env.ORIGIN}/${PAGES.includes(page) ? page : ""}${place}`, "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" });
    for (const one of [setCookie(env, "login", "", 0), ...cookies]) headers.append("Set-Cookie", one);
    return new Response(null, { status: 303, headers });
  };
  const code = url.searchParams.get("code");
  if (!state || !verifier || url.searchParams.get("state") !== state) return go("#problem=old_link");
  if (!code) return go("");
  let identity: Awaited<ReturnType<SignIn["finish"]>>;
  try {
    identity = await signIn.finish(env.ORIGIN, code, verifier);
  } catch (error) {
    if (!(error instanceof Refuse)) await report(registry(env), error, "sign-in");
    return go("#problem=sign_in_failed");
  }
  const { email, email_verified } = identity.claims;
  const verified = email_verified === true && typeof email === "string";
  const mail = verified ? email.trim().toLowerCase() : "";
  const token = random(43);
  const answer = await registry(env).signIn(
    { subject: identity.userId, email: mail, verified, emailHash: await hash(mail) }, invite ? await hash(invite) : null, env.OWNER_EMAIL_HASH ?? "", await hash(token), random(12), address(request),
  );
  return answer.ok ? go("", setCookie(env, "session", token, 3600)) : go(`#problem=${answer.refusal.code}`);
}
