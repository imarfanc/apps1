// Every request type the native bridge decodes has its own handler in the preview's mock, as AGENTS.md
// asks, so a control never falls through to the "done by the app" notice by accident.
// Runs from ./build.sh --selftest when node is installed; on its own: node tests/preview-mock.test.cjs
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const root = path.join(__dirname, "..");
const swift = fs.readFileSync(path.join(root, "Sources/Bridge/BridgeMessages.swift"), "utf8");
const mock = fs.readFileSync(path.join(root, "preview/mock.mjs"), "utf8");

const decode = swift.slice(swift.indexOf("static func decode(type:"), swift.indexOf("static func decoder()"));
const types = [...decode.matchAll(/case "([a-zA-Z]+(?:\.[a-zA-Z]+)+)"/g)].map((match) => match[1]);
assert.ok(types.length > 40, "found the bridge's request types in BridgeMessages.swift");

const handled = new Set([...mock.matchAll(/case "([a-zA-Z]+(?:\.[a-zA-Z]+)+)":/g)].map((match) => match[1]));
const missing = types.filter((type) => !handled.has(type));
assert.deepStrictEqual(missing, [], "preview/mock.mjs handles every bridge request type");

const stale = [...handled].filter((type) => !types.includes(type));
assert.deepStrictEqual(stale, [], "preview/mock.mjs handles no request type the bridge has dropped");

console.log(`Preview mock tests passed (${types.length} request types)`);

// The preview carries the same optional diagnostic fields as the native snapshot.
(async () => {
  const { snapshot, superKeyStatus } = await import("../preview/sample.mjs");
  const state = snapshot();
  const { diagnostics } = state;
  assert.equal(diagnostics.superKeyReadiness, superKeyStatus(state).superKeyReadiness);
  state.settings.superKeyEnabled = true;
  assert.deepStrictEqual(superKeyStatus(state), { superKeyReadiness: "ready", superKeyMessage: "Caps Lock is ready" });
  state.settings.superKeyTrigger = "fn";
  assert.equal(superKeyStatus(state).superKeyMessage, "Fn is ready");
  state.permissions.accessibilityGranted = false;
  assert.equal(superKeyStatus(state).superKeyReadiness, "failed");
  assert.strictEqual(diagnostics.secureInput, null, "Secure Input warning starts clear in the preview");
  assert.strictEqual(diagnostics.centerSwitcher, null, "Center switcher warning starts clear in the preview");
  console.log("Preview diagnostic snapshot tests passed");
})().catch((error) => { console.error(error); process.exitCode = 1; });
