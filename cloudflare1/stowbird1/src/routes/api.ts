// The public API, under /v1/. It takes a key or a pass in the Authorization header and ignores cookies.
import { body, get, reply } from "../http/http.ts";
import { hash, makeSecret, random, readSecret } from "../auth/keys.ts";
import { MAX_FILE } from "../storage/limits.ts";
import { checkFolder, checkName, nameFromPath } from "../storage/names.ts";
import type { Action, Caller, Kind } from "../storage/registry.ts";
import { Refuse } from "../http/refuse.ts";
import { conditions, registry, save, send } from "../storage/store.ts";

const address = (request: Request) => request.headers.get("CF-Connecting-IP") ?? "local";

async function callerOf(request: Request): Promise<Caller> {
  const text = /^Bearer (\S+)$/i.exec(request.headers.get("Authorization") ?? "")?.[1] ?? "";
  const origin = request.headers.get("Origin");
  // Say this even for a wrong or old key. Whoever wrote the page needs to know.
  if (origin && text.startsWith("stowbird1_")) {
    throw new Refuse(403, "key_in_browser", "This key was sent from a web page, where anyone can read it. Revoke it, and use a pass instead.");
  }
  const secret = readSecret(text);
  if (!secret) throw new Refuse(401, "bad_key", "This key or pass doesn’t work.");
  const who = { id: secret.id, hash: await hash(text), address: address(request) };
  if (secret.prefix === "stowbird1") return { by: "key", ...who };
  if (!origin) throw new Refuse(403, "not_allowed", "A pass only works from its web page.");
  return { by: "pass", ...who, origin };
}

function choices<T extends string>(value: unknown, all: readonly T[], field: string): T[] {
  if (!Array.isArray(value) || !value.length || !value.every((one) => all.includes(one))) throw new Refuse(400, "bad_request", `“${field}” needs one or more of: ${all.join(", ")}.`);
  return all.filter((one) => value.includes(one));
}
function whole(value: unknown, most: number, other: number, field: string): number {
  if (value === undefined) return other;
  if (!Number.isInteger(value) || (value as number) < 1 || (value as number) > most) throw new Refuse(400, "bad_request", `“${field}” has to be a whole number from 1 to ${most}.`);
  return value as number;
}

export async function api(request: Request, env: Env, url: URL): Promise<Response> {
  const [, , place = "", ...rest] = url.pathname.split("/");
  const encoded = rest.join("/");
  const method = request.method === "HEAD" ? "GET" : request.method;
  const store = registry(env);

  if (place === "open" && method === "GET") {
    if (!/^[0-9A-Za-z]{43}$/.test(encoded)) throw new Refuse(404, "not_found", "This link has expired.");
    const item = await get(store.open(await hash(encoded), address(request)));
    const response = await send(env, item, item.name, { show: true, head: request.method === "HEAD" });
    // Pages on other sites may show it. That's what a link is for.
    response.headers.set("Cross-Origin-Resource-Policy", "cross-origin");
    return response;
  }

  const caller = await callerOf(request);

  if (place === "usage" && !encoded && method === "GET") return reply(await get(store.usage(caller)));

  if (place === "passes") {
    if (method === "DELETE" && /^pass_[0-9A-Za-z]{12}$/.test(encoded)) {
      await get(store.endPass(caller, encoded.slice(5)));
      return reply(undefined, 204);
    }
    if (method === "POST" && !encoded) {
      const sent = await body(request);
      const folder = checkFolder(String(sent.folder ?? ""));
      if (!folder) throw new Refuse(400, "bad_request", "A pass needs a “folder”.");
      const rules = (sent.rules ?? {}) as Record<string, unknown>;
      const types = rules.types ?? [];
      if (!Array.isArray(types) || types.length > 20 || !types.every((type) => typeof type === "string" && /^[\w.+-]+\/[\w.+-]+$/.test(type))) {
        throw new Refuse(400, "bad_request", "“types” has to be a list such as [\"image/png\"].");
      }
      const seconds = whole(sent.seconds, 3600, 600, "seconds");
      const secret = await makeSecret("stowp");
      const { expires } = await get(
        store.makePass(caller, {
          id: secret.id, hash: secret.hash, folder, seconds, origin: String(sent.origin ?? ""),
          can: choices(sent.can ?? ["write"], ["read", "write", "delete"] satisfies Action[], "can"),
          what: choices(sent.what ?? ["files"], ["bins", "files"] satisfies Kind[], "what"),
          rules: { maxFiles: whole(rules.maxFiles, 1000, 20, "maxFiles"), maxBytes: whole(rules.maxBytes, MAX_FILE, MAX_FILE, "maxBytes"), types: types.map((type: string) => type.toLowerCase()) },
        }),
      );
      return reply({ id: `pass_${secret.id}`, pass: secret.text, expires: new Date(expires).toISOString() }, 201);
    }
  }

  if (place === "links" && method === "POST" && !encoded) {
    const sent = await body(request);
    const name = checkName(String(sent.file ?? ""));
    const link = random(43);
    const { expires } = await get(store.makeLink(caller, name, await hash(link), whole(sent.seconds, 3600, 300, "seconds")));
    return reply({ url: `${env.ORIGIN}/v1/open/${link}`, expires: new Date(expires).toISOString() }, 201);
  }

  if (place === "bins" || place === "files") {
    if (!encoded) {
      const folder = url.searchParams.get("folder");
      if (method === "GET") {
        const after = url.searchParams.get("cursor") ? decodeCursor(url.searchParams.get("cursor")!) : "";
        const { items, next } = await get(store.list(caller, place, folder, after));
        return reply({
          items: items.map(({ etag, saved, ...item }) => ({ ...item, version: etag, saved: new Date(saved).toISOString() })),
          cursor: next === null ? null : encodeCursor(next),
        });
      }
      if (method === "POST" && place === "bins") {
        const root = checkFolder(folder ?? "");
        return save(env, request, caller, "bins", root ? `${root}/${random(16)}` : random(16));
      }
    } else {
      const name = nameFromPath(encoded);
      if (method === "GET" && place === "bins" && url.searchParams.has("versions")) {
        const versions = await get(store.versions(caller, place, name));
        return reply({ versions: versions.map((one) => ({ ...one, saved: new Date(one.saved).toISOString() })) });
      }
      if (method === "GET") {
        const item = await get(store.read(caller, place, name, url.searchParams.get("version") ?? undefined));
        return send(env, item, name, { head: request.method === "HEAD" });
      }
      if (method === "PUT") return save(env, request, caller, place, name);
      if (method === "DELETE") {
        await get(store.remove(caller, place, name, conditions(request)));
        return reply(undefined, 204);
      }
    }
  }
  throw new Refuse(404, "not_found", "There’s nothing at this address. See /docs.");
}

const encodeCursor = (name: string) => btoa(String.fromCharCode(...new TextEncoder().encode(name))).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
/** A cursor only says where to continue. The Registry still limits the list to the caller's own folder. */
function decodeCursor(text: string): string {
  try {
    const bytes = Uint8Array.from(atob(text.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0));
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    throw new Refuse(400, "bad_request", "That cursor isn’t valid.");
  }
}
