// Names of files and bins. A name can have folders, as in "photos/soup.jpg".
import { Refuse } from "../http/refuse.ts";

const bad = (why: string) => new Refuse(400, "bad_name", why);

function checkPart(part: string) {
  if (!part) throw bad("Names can’t have empty parts.");
  if (part === "." || part === "..") throw bad("Names can’t contain . or .. as a part.");
  if (/[\u0000-\u001f\u007f\\/]/.test(part)) throw bad("Names can’t contain backslashes, encoded slashes or control characters.");
}

export function checkName(name: string): string {
  if (new TextEncoder().encode(name).length > 512) throw bad("That name is too long. The limit is 512 bytes.");
  for (const part of name.split("/")) checkPart(part);
  return name;
}

/** Reads a name from the still-encoded part of a web address. Each part is decoded once. */
export function nameFromPath(encoded: string): string {
  const parts = encoded.split("/").map((part) => {
    let text: string;
    try {
      text = decodeURIComponent(part);
    } catch {
      throw bad("The name isn’t encoded correctly.");
    }
    checkPart(text);
    return text;
  });
  return checkName(parts.join("/"));
}

/** "" means the whole app. */
export function checkFolder(folder: string): string {
  const name = folder.replace(/\/$/, "");
  return name ? checkName(name) : "";
}

/** Compares whole parts, so users/42 never contains users/420. */
export const inFolder = (name: string, folder: string) => !folder || name === folder || name.startsWith(`${folder}/`);
