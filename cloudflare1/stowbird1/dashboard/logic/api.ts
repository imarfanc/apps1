import type { Registry } from "../../src/storage/registry.ts";

type Value<T> = T extends { ok: true; value: infer V } ? V : never;
type Reply<Name extends keyof Registry> = Registry[Name] extends (...args: never[]) => infer A ? Value<A> : never;
export type Me = Reply<"me">;
export type AppInfo = Reply<"app">;
export type Item = Reply<"browse">["items"][number];
export type Version = Reply<"versions">[number];
export type Trashed = Reply<"trash">[number];
export type Overview = Reply<"overview">;
export type KeyInfo = AppInfo["keys"][number];

export class Problem extends Error {
  readonly status: number;
  readonly code: string;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export async function call(path: string, init?: RequestInit): Promise<Response> {
  let response: Response;
  try {
    response = await fetch(`/api/${path}`, init);
  } catch {
    throw new Problem(0, "offline", "Couldn’t reach stowbird1. Check your connection.");
  }
  if (response.ok) return response;
  const { error } = (await response.json().catch(() => ({}))) as { error?: { code: string; message: string } };
  if (response.status === 401) dispatchEvent(new Event("signed-out"));
  throw new Problem(response.status, error?.code ?? "error", error?.message ?? "Something went wrong. Try again.");
}
export const load = async <T,>(path: string): Promise<T> => (await call(path)).json();
export const send = async <T = unknown,>(path: string, body: object = {}): Promise<T> => {
  const response = await call(path, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  const text = await response.text();
  return (text ? JSON.parse(text) : null) as T;
};

export const encode = (name: string) => name.split("/").map(encodeURIComponent).join("/");

export function size(bytes: number) {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  const mb = bytes / 1024 / 1024;
  return `${mb < 10 ? mb.toFixed(1) : Math.round(mb)} MB`;
}
const relative = new Intl.RelativeTimeFormat("en", { numeric: "auto" });
export function when(time: number) {
  const minutes = Math.round((time - Date.now()) / 60_000);
  if (Math.abs(minutes) < 1) return "just now";
  if (Math.abs(minutes) < 60) return relative.format(minutes, "minute");
  if (Math.abs(minutes) < 60 * 24) return relative.format(Math.round(minutes / 60), "hour");
  if (Math.abs(minutes) < 60 * 24 * 7) return relative.format(Math.round(minutes / 1440), "day");
  return new Date(time).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
}
export const plural = (n: number, word: string) => `${n.toLocaleString("en-US")} ${word}${n === 1 ? "" : "s"}`;
