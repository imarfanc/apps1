// Google sign-in through Shoo. It only proves who someone is. The Registry decides whether they have an account.
import { createPkceBundle, createSignInUrl, deriveClientIdFromRedirectUri } from "@shoojs/auth";
import { createShooVerifier } from "@shoojs/auth/server";
import { Refuse } from "../http/refuse.ts";

const SHOO = "https://shoo.dev";
export type Identity = { userId: string; claims: Record<string, unknown> };
export type SignIn = {
  start(origin: string): Promise<{ url: string; state: string; verifier: string }>;
  finish(origin: string, code: string, verifier: string): Promise<Identity>;
};

const client = (origin: string) => {
  const redirectUri = `${origin}/shoo/callback`;
  return { shooBaseUrl: SHOO, redirectUri, clientId: deriveClientIdFromRedirectUri(redirectUri) };
};
let verify: ReturnType<typeof createShooVerifier> | undefined;

export const shoo: SignIn = {
  async start(origin) {
    const { state, verifier, challenge } = await createPkceBundle();
    // The email is only included when profile details are requested.
    return { url: createSignInUrl({ ...client(origin), state, codeChallenge: challenge, requestPii: true }), state, verifier };
  },
  /** The same as exchangeCode() from @shoojs/auth 0.3.0, except for redirect: "error", which Cloudflare refuses. */
  async finish(origin, code, verifier) {
    const { clientId, redirectUri } = client(origin);
    const response = await fetch(new URL("/token", SHOO), {
      method: "POST",
      redirect: "manual",
      signal: AbortSignal.timeout(10_000),
      body: new URLSearchParams({ grant_type: "authorization_code", client_id: clientId, redirect_uri: redirectUri, code, code_verifier: verifier }),
    });
    // An old or made-up code. Anyone can send one, so it isn't recorded as a failure.
    if (response.status >= 400 && response.status < 500) throw new Refuse(400, "sign_in_failed", "Google sign-in didn’t finish.");
    if (!response.ok) throw new Error("Token exchange failed");
    const { id_token } = (await response.json()) as { id_token: string };
    verify ??= createShooVerifier({ appOrigin: origin, allowLocalhost: !origin.startsWith("https:") });
    return verify(id_token);
  },
};
