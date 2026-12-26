// Sends each request to the API or the dashboard. Pages and scripts are served before this runs.
import { api } from "./api.ts";
import { dashboard } from "./dashboard.ts";
import { report } from "../http/failure.ts";
import { refused } from "../http/http.ts";
import { Refuse } from "../http/refuse.ts";
import type { SignIn } from "../auth/shoo.ts";
import { registry } from "../storage/store.ts";

async function answer(env: Env, work: () => Promise<Response>): Promise<Response> {
  try {
    return await work();
  } catch (error) {
    if (error instanceof Refuse) return refused(error.refusal);
    await report(registry(env), error);
    // Say nothing about the cause: it could include a name or a key.
    return refused({ status: 500, code: "error", message: "Something went wrong. Try again." });
  }
}

export async function handle(request: Request, env: Env, signIn: SignIn): Promise<Response> {
  const url = new URL(request.url);
  const isApi = url.pathname.startsWith("/v1/");
  const origin = isApi ? request.headers.get("Origin") : null;

  // Keys and passes decide access, so any page may ask. No cookies are involved.
  if (isApi && request.method === "OPTIONS") {
    return new Response(null, {
      status: 204,
      headers: {
        "Access-Control-Allow-Origin": origin ?? "*", "Access-Control-Allow-Methods": "GET, PUT, POST, DELETE",
        "Access-Control-Allow-Headers": "Authorization, Content-Type, If-Match, If-None-Match", "Access-Control-Max-Age": "600", Vary: "Origin",
      },
    });
  }
  const response = await answer(env, async () => {
    const { success } = await env.PER_ADDRESS.limit({ key: request.headers.get("CF-Connecting-IP") ?? "local" });
    if (!success) throw new Refuse(429, "slow_down", "Too many requests from this address. Wait a minute.", 60);
    if (isApi) return api(request, env, url);
    if (url.pathname.startsWith("/api/") || url.pathname.startsWith("/shoo/")) return dashboard(request, env, url, signIn);
    return env.ASSETS.fetch(request);
  });
  if (isApi) {
    if (origin) {
      response.headers.set("Access-Control-Allow-Origin", origin);
      response.headers.set("Access-Control-Expose-Headers", "ETag, Retry-After");
    }
    response.headers.append("Vary", "Origin");
  } else if (url.pathname.startsWith("/api/")) response.headers.set("Cross-Origin-Resource-Policy", "same-origin");
  return response;
}
