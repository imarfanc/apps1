// Ranking for the App Launcher's search. No DOM: the page and tests/launcher-search.test.cjs both load it.
//
// A query is matched against an app's name and its other names, best first:
// the whole name, its start, the start of any word, its initials ("vsc" is
// Visual Studio Code), anywhere inside it, and finally its letters in order
// ("tmnl" is Terminal). Within a kind of match, the apps you open often and
// recently come first, then pinned and running apps.

(function (root) {
  "use strict";

  function normalize(text) {
    return String(text || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
  }

  /** Where each word starts: after a space or punctuation, or at a lower-to-upper case change. */
  function wordStarts(original) {
    const starts = [];
    for (let index = 0; index < original.length; index++) {
      const char = original[index], previous = original[index - 1];
      if (/[\s\-_.()&+:]/.test(char)) continue;
      if (index === 0 || /[\s\-_.()&+:]/.test(previous)
          || (/[a-z]/.test(previous) && /[A-Z]/.test(char)) || (/[A-Za-z]/.test(previous) && /\d/.test(char) && !/\d/.test(previous))) {
        starts.push(index);
      }
    }
    return starts;
  }

  /** 0 for no match; otherwise higher is better, up to 100 for the whole name. */
  function matchScore(text, query) {
    const name = normalize(text), needle = normalize(query).trim();
    if (!needle) return 0;
    if (name === needle) return 100;
    const fit = needle.length / name.length;
    if (name.startsWith(needle)) return 90 + fit * 5;
    // Normalizing can change the length of some scripts; read word starts off the same text.
    const starts = name.length === String(text).length ? wordStarts(String(text)) : wordStarts(name);
    for (let word = 1; word < starts.length; word++) {
      if (name.startsWith(needle, starts[word])) return 80 + fit * 5 - word * 0.5;
    }
    if (needle.length >= 2 && starts.length >= 2) {
      const initials = starts.map((start) => name[start]).join("");
      if (initials.startsWith(needle)) return 75 + needle.length / initials.length;
    }
    const at = name.indexOf(needle);
    if (at >= 0) return 60 - Math.min(at, 20) * 0.25;
    return needle.length >= 2 ? fuzzyScore(name, needle, new Set(starts)) : 0;
  }

  /** The letters in order, rewarding runs and word starts, between 20 and 55. */
  function fuzzyScore(name, needle, starts) {
    let score = 30, at = -1, run = 0;
    for (const char of needle) {
      if (char === " ") continue;
      const found = name.indexOf(char, at + 1);
      if (found < 0) return 0;
      if (starts.has(found)) score += 3;
      if (found === at + 1) { run += 1; score += 2 * run; } else { run = 0; score -= Math.min(found - at - 1, 10) * 0.4; }
      at = found;
    }
    return Math.max(20, Math.min(55, score));
  }

  /** How much an app has been used, from 0 to 1: how often, and how lately. */
  function usageScore(entry, now) {
    if (!entry || !entry[0]) return 0;
    const [count, last] = entry;
    const frequency = Math.min(1, Math.log2(1 + count) / Math.log2(51));
    const days = Math.max(0, (now - last * 1000) / 86400000);
    return 0.6 * frequency + 0.4 * Math.pow(0.5, days / 14);
  }

  /**
   * The apps that match, best first, as {app, score}. `options.usage` is the
   * native `{id: [count, seconds]}`, `options.pins` the pinned ids.
   */
  function rank(apps, query, options) {
    const usage = (options && options.usage) || {};
    const pins = new Set((options && options.pins) || []);
    const now = (options && options.now) || Date.now();
    const results = [];
    for (const app of apps) {
      let best = matchScore(app.name, query);
      for (const alias of app.aliases || []) best = Math.max(best, matchScore(alias, query) - 4);
      if (!best) continue;
      const score = best + 12 * usageScore(usage[app.id], now) + (pins.has(app.id) ? 4 : 0) + (app.running ? 1 : 0);
      results.push({ app, score });
    }
    return results.sort((a, b) => b.score - a.score || a.app.name.localeCompare(b.app.name));
  }

  const api = { normalize, matchScore, usageScore, rank };
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.launcherSearch = api;
})(typeof window === "undefined" ? globalThis : window);
