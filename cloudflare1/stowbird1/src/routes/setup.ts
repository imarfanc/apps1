import { Refuse } from "../http/refuse.ts";
import { checkName } from "../storage/names.ts";
import type { Action, Kind, NewKey } from "../storage/registry.ts";

export type Setup = { app: string; key: Omit<NewKey, "id" | "hash"> };

function invalid(message: string): never {
  throw new Refuse(400, "bad_setup", message);
}

function fields(value: unknown, where: string, allowed: string[]) {
  if (!value || typeof value !== "object" || Array.isArray(value)) invalid(`Use an object for ${where}.`);
  if (Object.keys(value).some((field) => !allowed.includes(field))) {
    invalid(`Remove unknown fields from ${where}. Only these are allowed: ${allowed.join(", ")}.`);
  }
  return value as Record<string, unknown>;
}

function label(value: unknown, field: string, limit: number) {
  if (typeof value !== "string" || !value || value !== value.trim() || value.length > limit ||
      /[\p{Cc}\p{Cs}\p{Bidi_Control}\u2028\u2029]/u.test(value)) {
    invalid(`Use 1 to ${limit} characters for ${field}, without outer spaces or control characters.`);
  }
  return value;
}

function choices<T extends string>(value: unknown, field: string, allowed: T[]): T[] {
  if (!Array.isArray(value) || !value.length || value.length > allowed.length ||
      new Set(value).size !== value.length || !value.every((one) => allowed.includes(one))) {
    invalid(`For key.${field}, list one or more of these without repeats: ${allowed.join(", ")}.`);
  }
  return value;
}

function addresses(value: unknown): string[] {
  if (!Array.isArray(value) || value.length > 10 || new Set(value).size !== value.length) {
    invalid("Use an array of up to 10 different web addresses for key.origins.");
  }
  for (const one of value) {
    const url = typeof one === "string" && URL.parse(one);
    const local = url && url.protocol === "http:" && ["localhost", "127.0.0.1"].includes(url.hostname);
    if (!url || (url.protocol !== "https:" && !local) || one !== url.origin) {
      invalid("Use exact origins like https://recipes.example in key.origins. Leave off paths and trailing slashes.");
    }
  }
  return value;
}

/** Preview and creation use exactly the same rules. Never spread input into a key. */
export function setup(input: unknown): Setup {
  const plan = fields(input, "the setup", ["format", "version", "app", "key"]);
  if (plan.format !== "stowbird1" || plan.version !== 1) invalid('Use "format": "stowbird1" and "version": 1.');
  const app = label(plan.app, "app", 40);
  const key = fields(plan.key, "key", ["name", "can", "what", "folder", "days", "origins"]);
  const name = label(key.name, "key.name", 40);
  const { can = ["read"], what = ["bins"], days = 30, origins = [] } = key;
  if (days !== null && days !== 30 && days !== 90 && days !== 365) invalid("Use 30, 90, 365 or null for key.days.");
  if (typeof key.folder !== "string") invalid('Set key.folder to a folder name, or "" for the whole app.');
  const folder = key.folder === "" ? "" : checkName(label(key.folder, "key.folder", 512));
  return { app, key: {
    name, folder, days, origins: addresses(origins),
    can: choices<Action>(can, "can", ["read", "write", "delete"]),
    what: choices<Kind>(what, "what", ["bins", "files"]),
  } };
}
