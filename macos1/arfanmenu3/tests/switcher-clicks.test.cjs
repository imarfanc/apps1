// App Switcher's per-app click exceptions (Resources/Web/switcher-clicks.js).
// Runs from ./build.sh --selftest when node is installed; on its own: node tests/switcher-clicks.test.cjs
"use strict";
const path = require("path");
const assert = require("assert");
const { clickAction, exceptionFor } = require(path.join(__dirname, "../Resources/Web/switcher-clicks.js"));

const config = {
  singleClickAction: "showAllOrCycle", doubleClickAction: "none", middleClickAction: "quit", rightClickAction: "menu",
  clickExceptions: [
    { bundleID: "com.openai.sky.dive", name: "Skydive", singleClickAction: "newWindow", middleClickAction: null },
    { bundleID: "com.apple.finder", name: "Finder", rightClickAction: "reveal" },
  ],
};

assert.strictEqual(clickAction(config, "com.openai.sky.dive", "singleClickAction"), "newWindow", "an override wins");
assert.strictEqual(clickAction(config, "com.apple.finder", "rightClickAction"), "reveal", "another app's override wins");
assert.strictEqual(clickAction(config, "com.openai.sky.dive", "middleClickAction"), "quit", "Use default (null) falls back to the global setting");
assert.strictEqual(clickAction(config, "com.openai.sky.dive", "doubleClickAction"), "none", "Use default (absent) falls back to the global setting");
assert.strictEqual(clickAction(config, "com.apple.Safari", "singleClickAction"), "showAllOrCycle", "an app with no exception uses the global setting");
assert.strictEqual(clickAction(config, "COM.OpenAI.Sky.Dive", "singleClickAction"), "newWindow", "bundle ids match without regard to case");
assert.strictEqual(clickAction({ ...config, clickExceptions: [{ bundleID: "x", name: "Skydive", singleClickAction: "quit" }] }, "com.openai.sky.dive", "singleClickAction"),
  "showAllOrCycle", "a matching display name alone is not an exception");
assert.strictEqual(clickAction({}, "com.apple.Safari", "rightClickAction"), "menu", "no settings yet use the built-in defaults");
assert.strictEqual(clickAction({ singleClickAction: "activate" }, undefined, "singleClickAction"), "activate", "a tile without a bundle id uses the global setting");
assert.strictEqual(exceptionFor(config, "com.apple.Safari"), null, "an app with no exception has none");

console.log("Switcher click tests passed");
