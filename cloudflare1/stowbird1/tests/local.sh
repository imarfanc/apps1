#!/bin/zsh
# Runs every test in live.test.ts on this computer, with a made-up database, bucket and people. Nothing goes to Cloudflare.
# DEMO=1 fills it with sample data and leaves it running instead, so you can look at both dashboards.
set -eu
cd "${0:h}/.."
port=${DEMO:+8076}
port=${port:-${PORT:-8075}}
export STOW_TEST_URL=http://127.0.0.1:$port
tmp=$(mktemp -d)
server=
trap '[[ -n "$server" ]] && kill $server 2>/dev/null; wait 2>/dev/null; rm -rf "$tmp"' EXIT
(umask 077; node --input-type=module -e '
import { exportJWK, generateKeyPair } from "jose";
import { createHash, randomBytes } from "node:crypto";
import { writeFileSync } from "node:fs";
const [tmp, url, demo] = process.argv.slice(1);
const { publicKey, privateKey } = await generateKeyPair("ES256", { extractable: true });
const key = randomBytes(24).toString("hex");
const env = (values, start = "") => Object.entries(values).map(([name, value]) => `${start}${name}=\x27${value}\x27\n`).join("");
writeFileSync(`${tmp}/keys`, env({ STOW_TEST_URL: url, STOW_TEST_KEY: key, STOW_TEST_JWK: JSON.stringify(await exportJWK(privateKey)) }, "export "));
writeFileSync(`${tmp}/vars`, env({ ORIGIN: url, TEST_KEY: key, TEST_JWK: JSON.stringify(await exportJWK(publicKey)), OWNER_EMAIL_HASH: createHash("sha256").update("owner@stowbird.test").digest("hex"), DEMO: demo ?? "" }));
' "$tmp" "$STOW_TEST_URL" "${DEMO:-}")
. "$tmp/keys"
CLOUDFLARE_ENV=test node_modules/.bin/vp build --outDir "$tmp/dist" >"$tmp/build.log" 2>&1 || { tail -30 "$tmp/build.log"; exit 1; }
node_modules/.bin/wrangler dev -c "$tmp"/dist/*/wrangler.json --env-file "$tmp/vars" --ip 127.0.0.1 --port $port --persist-to "$tmp/state" --show-interactive-dev-session=false >"$tmp/server.log" 2>&1 &
server=$!
ready() { [[ $(curl -s -o /dev/null -w '%{http_code}' -H "X-Test-Key: $STOW_TEST_KEY" $STOW_TEST_URL/api/test/rows) == 200 ]]; }
for i in {1..60}; do ready && break; sleep 0.5; done
ready || { tail -30 "$tmp/server.log"; echo "The local copy didn't start."; exit 1; }
if [[ -n "${DEMO:-}" ]]; then
  node tests/sample.mjs
  echo "Open $STOW_TEST_URL for the ledger or $STOW_TEST_URL/classic, and press sign in. Control-C stops it and erases everything."
  wait $server
else
  node_modules/.bin/vp test run tests/live.test.ts "$@"
fi
