import { handle } from "./routes/app.ts";
import { shoo } from "./auth/shoo.ts";

export { Registry } from "./storage/registry.ts";

export default {
  fetch: (request, env) => handle(request, env, shoo),
} satisfies ExportedHandler<Env>;
