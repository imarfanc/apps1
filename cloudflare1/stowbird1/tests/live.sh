#!/bin/zsh
# Makes a throwaway copy with its own bucket and random keys, tests it, and always deletes it.
# KEEP=1 leaves it running and writes its keys to the file named in KEEP_FILE.
set -eu
cd "${0:h}/.."
w=node_modules/.bin/wrangler
export CLOUDFLARE_ENV=test
export STOW_TEST_URL=https://stowbird1-test.arfanc.workers.dev
eval "$(node --input-type=module -e '
import { exportJWK, generateKeyPair } from "jose";
import { createHash, randomBytes } from "node:crypto";
const { publicKey, privateKey } = await generateKeyPair("ES256", { extractable: true });
const q = (v) => "\x27" + v + "\x27";
console.log("export STOW_TEST_KEY=" + randomBytes(24).toString("hex"));
console.log("export STOW_TEST_JWK=" + q(JSON.stringify(await exportJWK(privateKey))));
console.log("PUBLIC=" + q(JSON.stringify(await exportJWK(publicKey))));
console.log("OWNER=" + createHash("sha256").update("owner@stowbird.test").digest("hex"));
')"
clean() {
  [[ -n "${KEEP:-}" ]] && return
  curl -s -o /dev/null -H "X-Test-Key: $STOW_TEST_KEY" $STOW_TEST_URL/api/test/wipe || true
  $w delete --name stowbird1-test --force >/dev/null 2>&1 || echo "Delete the Worker stowbird1-test by hand."
  $w r2 bucket delete stowbird1-test-files >/dev/null 2>&1 || echo "Delete the bucket stowbird1-test-files by hand."
}
trap clean EXIT
for i in 1 2 3; do
  $w r2 bucket info stowbird1-test-files >/dev/null 2>&1 && break
  $w r2 bucket create stowbird1-test-files >/dev/null 2>&1 && break
  [[ $i == 3 ]] && { echo "Couldn't make the test bucket."; exit 1; }
  sleep 3
done
node_modules/.bin/tsc --noEmit
node_modules/.bin/vp build >/dev/null 2>&1
out=$($w deploy 2>&1) || { print -r -- "$out"; exit 1; }
print -r -- "{\"TEST_KEY\":\"$STOW_TEST_KEY\",\"TEST_JWK\":$(print -r -- "$PUBLIC" | node -e 'process.stdout.write(JSON.stringify(require("fs").readFileSync(0,"utf8").trim()))'),\"OWNER_EMAIL_HASH\":\"$OWNER\"}" | $w secret bulk --name stowbird1-test 2>&1 | tail -1
if [[ -n "${KEEP_FILE:-}" ]]; then (umask 077; print -r -- "export STOW_TEST_URL=$STOW_TEST_URL STOW_TEST_KEY=$STOW_TEST_KEY STOW_TEST_JWK='$STOW_TEST_JWK'" > "$KEEP_FILE"); fi
for i in {1..40}; do [[ $(curl -s -o /dev/null -w '%{http_code}' -H "X-Test-Key: $STOW_TEST_KEY" $STOW_TEST_URL/api/test/rows) == 200 ]] && break; sleep 2; done
[[ $(curl -s -o /dev/null -w '%{http_code}' -H "X-Test-Key: $STOW_TEST_KEY" $STOW_TEST_URL/api/test/rows) == 200 ]] || { echo "The test copy didn't start."; exit 1; }
node_modules/.bin/vp test run tests/live.test.ts
