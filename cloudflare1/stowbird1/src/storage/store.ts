// Moves bytes between requests and the private bucket. The Registry decides everything else.
import { Failure, report } from "../http/failure.ts";
import { get, reply } from "../http/http.ts";
import { random } from "../auth/keys.ts";
import { MAX_BIN, MAX_FILE, MB } from "./limits.ts";
import type { Caller, Conditions, Kind } from "./registry.ts";
import { Refuse } from "../http/refuse.ts";

export const registry = (env: Env) => env.REGISTRY.get(env.REGISTRY.idFromName("main"));

/** The only types a browser may show. Everything else downloads. */
const PICTURES = new Set(["image/jpeg", "image/png", "image/gif", "image/webp"]);

const STARTS: Record<string, (b: Uint8Array) => boolean> = {
  "image/jpeg": (b) => b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff,
  "image/png": (b) => [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a].every((x, i) => b[i] === x),
  "image/gif": (b) => /^GIF8[79]a/.test(text(b, 0, 6)),
  "image/webp": (b) => text(b, 0, 4) === "RIFF" && text(b, 8, 12) === "WEBP",
  "application/pdf": (b) => text(b, 0, 5) === "%PDF-",
};
const text = (bytes: Uint8Array, from: number, to: number) => String.fromCharCode(...bytes.subarray(from, to));

function typeOf(request: Request): string {
  const type = (request.headers.get("Content-Type") ?? "").trim().toLowerCase();
  return /^[\w.+-]+\/[\w.+-]+(\s*;\s*charset=[\w-]+)?$/.test(type) && type.length <= 100 ? type : "application/octet-stream";
}

export function conditions(request: Request): Conditions {
  const ifMatch = request.headers.get("If-Match");
  const ifNoneMatch = request.headers.get("If-None-Match");
  if (ifNoneMatch !== null && ifNoneMatch !== "*") throw new Refuse(400, "bad_condition", "If-None-Match only accepts *.");
  return { ...(ifMatch === null ? {} : { ifMatch: ifMatch.trim() }), ...(ifNoneMatch ? { ifNoneMatch: true } : {}) };
}

/** Reads a whole bin, stopping as soon as it's too large. */
async function readBin(request: Request): Promise<Uint8Array> {
  const parts: Uint8Array[] = [];
  let size = 0;
  if (request.body) {
    for await (const part of request.body as unknown as AsyncIterable<Uint8Array>) {
      if ((size += part.length) > MAX_BIN) throw new Refuse(413, "too_large", `The limit is ${MAX_BIN / MB} MB.`);
      parts.push(part);
    }
  }
  const bytes = new Uint8Array(size);
  let at = 0;
  for (const part of parts) {
    bytes.set(part, at);
    at += part.length;
  }
  return bytes;
}

function checkJson(bytes: Uint8Array) {
  try {
    JSON.parse(new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes));
  } catch {
    throw new Refuse(400, "bad_json", "That isn’t valid JSON.");
  }
}

/** Checks the first bytes of an upload against its type, then passes everything on unchanged. */
async function checked(body: ReadableStream<Uint8Array>, size: number, type: string) {
  const reader = body.getReader();
  const first: Uint8Array[] = [];
  let have = 0;
  while (have < Math.min(16, size)) {
    const { done, value } = await reader.read();
    if (done) break;
    first.push(value);
    have += value.length;
  }
  const start = new Uint8Array(have);
  first.reduce((at, part) => (start.set(part, at), at + part.length), 0);
  if (!STARTS[type]!(start)) {
    await reader.cancel();
    throw new Refuse(415, "wrong_type", "The file’s contents don’t match its type.");
  }
  const { readable, writable } = new FixedLengthStream(size);
  const sending = (async () => {
    const writer = writable.getWriter();
    try {
      await writer.write(start);
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        await writer.write(value);
      }
      await writer.close();
      return true;
    } catch (error) {
      await writer.abort(error);
      return false;
    }
  })();
  return { readable, sending };
}

export async function save(env: Env, request: Request, caller: Caller, kind: Kind, name: string) {
  const length = request.headers.get("Content-Length");
  // A bin is small enough to read first, so it doesn't need a length. A file goes straight to the bucket, which does.
  const early = kind === "bins" && length === null ? await readBin(request) : undefined;
  if (!early && !/^\d+$/.test(length ?? "")) throw new Refuse(411, "length_required", "Send a Content-Length header.");
  const size = early?.length ?? Number(length);
  // Refuse a huge upload before reading it. The Registry checks the exact limits.
  if (size > (kind === "bins" ? MAX_BIN : MAX_FILE)) throw new Refuse(413, "too_large", `The limit is ${(kind === "bins" ? MAX_BIN : MAX_FILE) / MB} MB.`);
  const type = kind === "bins" ? "application/json" : typeOf(request);
  const when = conditions(request);
  const object = random(32);

  const { sniff } = await get(registry(env).begin(caller, kind, name, size, type, when, object));
  // Whether everything arrived. If it did, a failure after that is the bucket's.
  let arrived = false;
  try {
    let stored: R2Object | null;
    const essence = type.split(";")[0]!;
    if (kind === "bins") {
      const bytes = early ?? (await readBin(request));
      if (bytes.length !== size) throw new Refuse(400, "cut_off", "The upload was cut off.");
      checkJson(bytes);
      arrived = true;
      stored = await env.FILES.put(object, bytes);
    } else if (!request.body) {
      if (size) throw new Refuse(400, "cut_off", "The upload was cut off.");
      if (sniff && STARTS[essence]) throw new Refuse(415, "wrong_type", "The file’s contents don’t match its type.");
      arrived = true;
      stored = await env.FILES.put(object, new Uint8Array());
    } else if (sniff && STARTS[essence]) {
      const { readable, sending } = await checked(request.body as ReadableStream<Uint8Array>, size, essence);
      [stored] = await Promise.all([env.FILES.put(object, readable), sending.then((all) => void (arrived = all))]);
    } else {
      const { readable, writable } = new FixedLengthStream(size);
      const piping = request.body.pipeTo(writable).then(() => void (arrived = true));
      [stored] = await Promise.all([env.FILES.put(object, readable), piping]);
    }
    if (!stored || stored.size !== size) throw new Refuse(400, "cut_off", "The upload was cut off.");
  } catch (error) {
    await registry(env).abort(object);
    if (error instanceof Refuse) throw error;
    if (arrived) await report(registry(env), error, "bucket");
    throw new Refuse(400, "cut_off", "The upload was cut off.");
  }
  const { etag, created, ...rest } = await get(registry(env).commit(caller, object));
  return reply({ ...rest, saved: new Date(rest.saved).toISOString(), version: etag }, created ? 201 : 200, { ETag: `"${etag}"` });
}

type Item = { object: string; etag: string; size: number; type: string; saved: number };

/** `show` lets a browser display a picture. It's only for links and the dashboard. */
export async function send(env: Env, item: Item, name: string, { show = false, head = false } = {}) {
  const picture = show && PICTURES.has(item.type);
  const file = encodeURIComponent(name.split("/").at(-1)!).replace(/['()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
  const headers = {
    "Content-Type": item.type,
    "Content-Length": String(item.size),
    "Content-Disposition": `${picture ? "inline" : "attachment"}; filename*=UTF-8''${file}`,
    "Last-Modified": new Date(item.saved).toUTCString(),
    ETag: `"${item.etag}"`,
    "Cache-Control": "private, no-store",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    // If a browser opened this anyway, it couldn't run anything.
    "Content-Security-Policy": "default-src 'none'; sandbox; frame-ancestors 'none'",
  };
  if (head) return new Response(null, { headers });
  const stored = await env.FILES.get(item.object).catch((error: unknown) => {
    throw new Failure("bucket", error);
  });
  if (!stored) throw new Refuse(503, "unavailable", "That couldn’t be read. Try again.", 5);
  return new Response(stored.body, { headers });
}
