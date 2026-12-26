// Records problems that weren't the caller's fault, for the owner to see. There are no request logs, because those would hold file names.
import type { Registry } from "../storage/registry.ts";

export type Part = "database" | "bucket" | "sign-in" | "other";

/** Says which part broke. The original error stays here and is never shown or saved. */
export class Failure extends Error {
  readonly part: Part;
  constructor(part: Part, cause: unknown) {
    super(part, { cause });
    this.part = part;
  }
}

/** Saves the part, the time and the kind of error, such as TypeError. It never saves the message, which could include a name. */
export async function report(store: Pick<DurableObjectStub<Registry>, "failed">, error: unknown, part: Part = "other") {
  if (error instanceof Failure) ({ part, cause: error } = error);
  const name = error instanceof Error && /^[A-Za-z]{1,40}$/.test(error.name) ? error.name : "Error";
  try {
    await store.failed(part, name);
  } catch {
    // The database may be what broke. There's nowhere else to write this.
  }
}
