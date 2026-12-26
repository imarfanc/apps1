// Fills the demo with made-up apps, keys and files, through the same addresses the dashboard and apps use.
import { deflateSync } from "node:zlib";

const site = process.env.STOW_TEST_URL;
const start = await fetch(`${site}/api/login`, { method: "POST", headers: { Origin: site }, body: "{}" });
const login = start.headers.getSetCookie()[0].split(";")[0];
const back = await fetch((await start.json()).url, { headers: { Cookie: login }, redirect: "manual" });
const session = back.headers.getSetCookie().find((one) => /session=\w/.test(one)).split(";")[0];

async function ask(path, init) {
  const response = await fetch(`${site}/${path}`, init);
  if (!response.ok) throw new Error(`${path}: ${response.status} ${await response.text()}`);
  const text = await response.text();
  return text ? JSON.parse(text) : null;
}
const post = (path, body) => ask(`api/${path}`, { method: "POST", headers: { Cookie: session, Origin: site }, body: JSON.stringify(body) });
const put = (key, path, body, type) => ask(`v1/${path}`, { method: "PUT", body, headers: { Authorization: `Bearer ${key}`, "Content-Type": type } });
const key = async (app, name, can, what, folder = "", origins = []) => (await post(`apps/${app}/keys`, { name, can, what, folder, origins, days: 90 })).secret;

/** A plain picture: a circle on a background. */
function picture(inside, outside) {
  const [w, h] = [480, 270];
  const raw = Buffer.alloc(h * (w * 3 + 1));
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) raw.set(Math.hypot(x - 240, y - 135) < 90 ? inside : outside, y * (w * 3 + 1) + 1 + x * 3);
  const crc = (bytes) => {
    let sum = ~0;
    for (const byte of bytes) for (let k = 0, c = (sum ^ byte) & 255; k < 9; k++) k < 8 ? (c = c & 1 ? (c >>> 1) ^ 0xedb88320 : c >>> 1) : (sum = (sum >>> 8) ^ c);
    return ~sum >>> 0;
  };
  const number = (n) => { const four = Buffer.alloc(4); four.writeUInt32BE(n); return four; };
  const chunk = (name, data) => { const all = Buffer.concat([Buffer.from(name), data]); return Buffer.concat([number(data.length), all, number(crc(all))]); };
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", Buffer.concat([number(w), number(h), Buffer.from([8, 2, 0, 0, 0])])), chunk("IDAT", deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}

const recipes = (await post("apps", { name: "recipes" })).id;
const band = (await post("apps", { name: "band site" })).id;
await post("apps", { name: "field notes" });
const server = await key(recipes, "website server", ["read", "write", "delete"], ["bins", "files"], "", ["https://recipes.example"]);
const phone = await key(recipes, "phone import", ["write"], ["files"], "photos");
await key(recipes, "backup script", ["read"], ["bins", "files"]);
const music = await key(band, "band server", ["read", "write"], ["bins", "files"]);

for (const theme of ["light", "sepia", "dark"]) await put(server, "bins/users/mira", JSON.stringify({ theme, units: "metric", favorites: ["lentil soup", "plum cake"] }), "application/json");
await put(server, "bins/users/jonas", '{"theme":"light","units":"us"}', "application/json");
await put(server, "bins/settings", '{"season":"winter"}', "application/json");
await put(phone, "files/photos/lentil soup.png".replace(" ", "%20"), picture([190, 90, 35], [246, 222, 170]), "image/png");
await put(phone, "files/photos/plum-cake.png", picture([98, 45, 110], [225, 238, 230]), "image/png");
await put(server, "files/exports/january.csv", "recipe,cooked\nlentil soup,4\nplum cake,1\n", "text/csv");
for (const month of ["february", "march", "april"]) await put(server, `files/exports/${month}.csv`, "recipe,cooked\nlentil soup,2\n", "text/csv");
await put(music, "bins/shows", '[{"city":"Tulsa","date":"2027-02-12"}]', "application/json");
await post("owner/invites", { email: "mira@example.com" });
