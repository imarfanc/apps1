// Secrets aren't in wrangler.jsonc, so `wrangler types` can't know about them.
interface Env {
  OWNER_EMAIL_HASH?: string;
}
