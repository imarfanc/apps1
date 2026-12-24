// The App Launcher's search ranking (Resources/Web/launcher-search.js).
// Runs from ./build.sh --selftest when node is installed; on its own: node tests/launcher-search.test.cjs
"use strict";
const path = require("path");
const assert = require("assert");
const { matchScore, rank, usageScore } = require(path.join(__dirname, "../Resources/Web/launcher-search.js"));

const app = (name, extra = {}) => ({ id: "test." + name.replace(/\W/g, ""), name, path: "/Applications/" + name + ".app", aliases: [], ...extra });
const apps = [
  app("Terminal"), app("Visual Studio Code"), app("System Settings"), app("System Information"), app("Safari"),
  app("Activity Monitor"), app("Notes"), app("Notion"), app("TextEdit"), app("Photo Booth"), app("Photos"),
  app("Systemeinstellungen", { aliases: ["System Preferences"] }), app("Café"),
];
const names = (query, options) => rank(apps, query, options).map((result) => result.app.name);

// Kinds of match, best first.
assert.ok(matchScore("Notes", "notes") > matchScore("Notes", "not"), "the whole name beats its start");
assert.ok(matchScore("Notes", "not") > matchScore("Photo Booth", "boo"), "the start beats a later word");
assert.ok(matchScore("Photo Booth", "boo") > matchScore("Visual Studio Code", "vsc"), "a word beats initials");
assert.ok(matchScore("Visual Studio Code", "vsc") > matchScore("Terminal", "rmi"), "initials beat a substring");
assert.ok(matchScore("Terminal", "rmi") > matchScore("Terminal", "tmnl"), "a substring beats letters in order");
assert.ok(matchScore("Terminal", "tmnl") > 0, "letters in order still match");
assert.strictEqual(matchScore("Terminal", "xyz"), 0, "no match is zero");
assert.strictEqual(matchScore("Terminal", "   "), 0, "a blank query matches nothing");
assert.ok(matchScore("TextEdit", "edit") >= 80, "a camel-case word counts as a word");
assert.ok(matchScore("Café", "cafe") === 100, "accents are ignored");

// Ranking.
assert.deepStrictEqual(names("term").slice(0, 1), ["Terminal"]);
assert.deepStrictEqual(names("vsc").slice(0, 1), ["Visual Studio Code"]);
assert.deepStrictEqual(names("photo").slice(0, 2), ["Photos", "Photo Booth"], "the shorter name of two starts comes first");
assert.ok(names("prefer").includes("Systemeinstellungen"), "another name of an app matches too");
assert.deepStrictEqual(names("no").slice(0, 2), ["Notes", "Notion"], "ties fall back to the name");
assert.deepStrictEqual(names("zzz"), []);

// Use moves an app up within the same kind of match, never above a better kind.
const now = Date.UTC(2026, 9, 27);
const usage = { "test.Notion": [40, now / 1000 - 3600] };
assert.deepStrictEqual(names("no", { usage, now }).slice(0, 2), ["Notion", "Notes"], "the app you open more comes first");
assert.deepStrictEqual(names("notes", { usage, now }).slice(0, 1), ["Notes"], "an exact name still wins over use");
assert.ok(usageScore([5, now / 1000], now) > usageScore([5, now / 1000 - 60 * 86400], now), "recent use counts for more");
assert.strictEqual(usageScore(undefined, now), 0);

// Pinned and running apps break otherwise close calls.
assert.deepStrictEqual(names("no", { pins: ["test.Notion"] }).slice(0, 1), ["Notion"]);

console.log("App Launcher search tests passed");
