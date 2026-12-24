// There is one list of built-in actions: BuiltInAction in Swift, which pages read from the State Snapshot.
// A page that wrote its own would miss the next action added.
// Runs from ./build.sh --selftest when node is installed; on its own: node tests/actions.test.cjs
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const root = path.join(__dirname, "..");
const read = (file) => fs.readFileSync(path.join(root, file), "utf8");

const swift = read("Sources/Shared/BuiltInAction.swift");
const cases = swift.match(/enum BuiltInAction[^]*?case ([^\n]+)\n/)[1].split(",").map((name) => name.trim());
assert.ok(cases.length >= 3, "found the built-in actions in BuiltInAction.swift");

const sample = read("preview/sample.mjs");
const listed = [...sample.match(/builtInActions: \[(.*)\]/)[1].matchAll(/id: "([a-zA-Z]+)"/g)].map((match) => match[1]);
assert.deepStrictEqual(listed, cases, "preview/sample.mjs lists BuiltInAction's cases in order");

for (const file of ["Resources/Web/settings.js", "Resources/Web/menubar-items.js"]) {
  const source = read(file);
  for (const name of cases) {
    assert.ok(!source.includes(`["${name}"`) && !source.includes(`value: "${name}"`), `${file} does not list "${name}" itself`);
  }
}

// The tabbed Pages all go through the one helper, and it is the only tablist in the Settings pages.
const settings = read("Resources/Web/settings.js");
assert.strictEqual(settings.split('role: "tablist"').length - 1, 1, "settings.js builds one tablist");
for (const name of ["switcher", "launcher", "keyboard", "trackpad"]) assert.ok(settings.includes(`pageTabs("${name}"`), `${name} uses pageTabs`);
assert.ok(read("Resources/Web/menubar-items.js").includes('pageTabs("menuBarItems"'), "Menu Bar Items uses pageTabs");

// A Feature's own switch turns an action off, so no picker offers a "None".
assert.ok(!/allowNone|value: "none", text: "None"/.test(settings + read("Resources/Web/menubar-items.js")), "the action picker has no None");

console.log(`Action tests passed (${cases.length} built-in actions)`);
