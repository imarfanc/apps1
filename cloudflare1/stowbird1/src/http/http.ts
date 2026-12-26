import type { Answer } from "../storage/registry.ts";
import { Failure } from "./failure.ts";
import { type Refusal, Refuse } from "./refuse.ts";

export const JSON_TYPE = "application/json; charset=utf-8";

export function reply(body: unknown, status = 200, headers: Record<string, string> = {}) {
  return new Response(body === undefined ? null : JSON.stringify(body), {
    status,
    headers: { ...(body === undefined ? {} : { "Content-Type": JSON_TYPE }), "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff", ...headers },
  });
}

export function refused({ status, code, message, retryAfter }: Refusal) {
  return reply({ error: { code, message } }, status, retryAfter ? { "Retry-After": String(retryAfter) } : {});
}

/** Unwraps the Registry's answer, or stops the request with its refusal. */
export async function get<T>(answer: Promise<Answer<T>> | PromiseLike<Answer<T>>): Promise<T> {
  let result: Answer<T>;
  try {
    result = await answer;
  } catch (error) {
    throw new Failure("database", error);
  }
  if (result.ok) return result.value;
  const { status, code, message, retryAfter } = result.refusal;
  throw new Refuse(status, code, message, retryAfter);
}

export async function body(request: Request): Promise<Record<string, unknown>> {
  if (Number(request.headers.get("Content-Length") ?? 0) > 20_000) throw new Refuse(413, "too_large", "That request is too large.");
  try {
    const value: unknown = await request.json();
    if (value && typeof value === "object" && !Array.isArray(value)) return value as Record<string, unknown>;
  } catch {
    // Answered below.
  }
  throw new Refuse(400, "bad_json", "Send a JSON object.");
}
