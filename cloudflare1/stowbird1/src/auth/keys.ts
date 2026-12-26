// Makes and reads secrets: keys (stowbird1_), browser passes (stowp_), links, invites and sessions.
const LETTERS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

export function random(length: number): string {
  let text = "";
  while (text.length < length) {
    for (const byte of crypto.getRandomValues(new Uint8Array(length))) {
      // 248 is the largest multiple of 62 in a byte. Skipping the rest keeps every letter equally likely.
      if (byte < 248 && text.length < length) text += LETTERS[byte % 62];
    }
  }
  return text;
}

export async function hash(text: string): Promise<string> {
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** Catches typing mistakes before any database work. It isn't a security check. */
function typoCheck(text: string): string {
  let crc = 0xffff;
  for (const byte of new TextEncoder().encode(text)) {
    crc ^= byte << 8;
    for (let i = 0; i < 8; i++) crc = (crc & 0x8000 ? (crc << 1) ^ 0x1021 : crc << 1) & 0xffff;
  }
  return crc.toString(16).padStart(4, "0");
}

export type Secret = { id: string; text: string; hash: string };

/** 43 letters from 62 hold 256 bits. */
export async function makeSecret(prefix: "stowbird1" | "stowp", id = random(12)): Promise<Secret> {
  const body = `${prefix}_${id}_${random(43)}`;
  const text = `${body}_${typoCheck(body)}`;
  return { id, text, hash: await hash(text) };
}

export function readSecret(text: string): { prefix: "stowbird1" | "stowp"; id: string } | null {
  const match = /^((stowbird1|stowp)_([0-9A-Za-z]{12})_[0-9A-Za-z]{43})_([0-9a-f]{4})$/.exec(text);
  if (!match || typoCheck(match[1]!) !== match[4]) return null;
  return { prefix: match[2] as "stowbird1" | "stowp", id: match[3]! };
}
