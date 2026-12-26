import { cloudflare } from "@cloudflare/vite-plugin";
import { defineConfig } from "vite-plus";

// Cloudflare's local debug page answers before the Worker does, so keep it off.
process.env.X_LOCAL_EXPLORER = "false";

export default defineConfig({
  plugins: process.env.VITEST ? [] : [cloudflare()],
  build: { emptyOutDir: true },
  // Ledger is at / and /ledger. Classic is at /classic.
  environments: { client: { build: { rollupOptions: { input: ["index.html", "ledger.html", "classic.html"] } } } },
  preview: { host: "127.0.0.1", port: 8073, strictPort: true },
  test: { include: ["tests/*.test.ts"], testTimeout: 120_000, hookTimeout: 120_000 },
});
