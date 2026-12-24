// Which action an App Switcher icon click runs. No DOM: switcher.js and
// tests/switcher-clicks.test.cjs both load it.
//
// An app listed under Click exceptions (matched by bundle id, ignoring case)
// uses its own action for that click. A click it leaves on "Use default"
// (absent or null), or an app with no exception, follows the global setting.

(function (root) {
  "use strict";

  /** The global defaults, as in AppSwitcherConfiguration. */
  const defaults = { singleClickAction: "activateOrCycle", doubleClickAction: "none", middleClickAction: "quit", rightClickAction: "menu" };

  function exceptionFor(config, bundleID) {
    const id = String(bundleID || "").toLowerCase();
    return (config?.clickExceptions || []).find((entry) => String(entry.bundleID).toLowerCase() === id) || null;
  }

  /** `click` is one of the four keys in `defaults`. */
  function clickAction(config, bundleID, click) {
    return exceptionFor(config, bundleID)?.[click] || config?.[click] || defaults[click];
  }

  const api = { defaults, exceptionFor, clickAction };
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.switcherClicks = api;
})(typeof window === "undefined" ? globalThis : window);
