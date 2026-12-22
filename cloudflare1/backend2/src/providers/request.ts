import {Problem} from "../core.ts";
// Never send the user's bearer token, follow redirects, or surface upstream errors/bodies in logs.
export async function generate<T>(url: string, key: string, body: unknown, decode: (result: Uint8Array<ArrayBuffer>) => T) {
  const auth: Record<string,string> = url === interactions
    ? { "x-goog-api-key": key, "Api-Revision": "2026-05-20" } : { Authorization: `Bearer ${key}` };
  try {
    const res = await fetch(url, { method: "POST", redirect: "manual", signal: AbortSignal.timeout(120_000),
      headers: { ...auth, "Content-Type": "application/json" }, body: JSON.stringify(body) });
    if (!res.ok) {
      await res.body?.cancel();
      if ([401, 402, 403, 429, 503].includes(res.status)) throw new Problem(503,"provider_unavailable", "Provider unavailable. Check access and credits or try later");
      throw new Error();
    }
    const reader = res.body!.getReader(), chunks: Uint8Array[] = [];
    let size = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > 16 * 1024 * 1024) { await reader.cancel(); throw new Problem(502,"provider_error", "Provider response too large"); }
      chunks.push(value);
    }
    const data = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { data.set(chunk, offset); offset += chunk.length; }
    return decode(data);
  } catch (e) {
    if (e instanceof Problem) throw e;
    throw new Problem(502,"provider_error", "No usable result from the model. Check your input or try again later");
  }
}
export const router = "https://openrouter.ai/api/v1";
const interactions = "https://generativelanguage.googleapis.com/v1beta/interactions";
interface Block { type: string; text?: string; mime_type?: string; data?: string; annotations?: { language_code?: string }[] }
export function gemini<T>(key: string, body: object, decode: (blocks: Block[]) => T) {
  return generate(interactions, key, { ...body, store: false }, bytes => {
    const res: { status?: string; steps: { type: string; content: Block[] }[] } = JSON.parse(new TextDecoder().decode(bytes));
    if (res.status && res.status !== "completed") throw new Error();
    return decode(res.steps.filter(s => s.type === "model_output").flatMap(s => s.content));
  });
}
