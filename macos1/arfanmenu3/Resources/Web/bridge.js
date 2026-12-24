// Request/reply and event plumbing shared by every web surface.
//
// Classic script, not a module: over file:// a WKWebView refuses module imports
// on origin grounds. Everything hangs off one global instead.

(function () {
  "use strict";

  const channel = window.webkit && window.webkit.messageHandlers.menu3;
  const chromeChannel = window.webkit && window.webkit.messageHandlers.chrome;
  const listeners = new Map();
  const symbolCache = new Map();

  /** Sends one request and resolves with its result, or rejects with the error text. */
  async function request(type, payload) {
    if (!channel) throw new Error("The bridge is not available.");
    const reply = await channel.postMessage({ type, payload: payload ?? null });
    if (!reply || reply.ok !== true) throw new Error((reply && reply.error) || "Request failed.");
    if (type === "state.get") applySnapshot(reply.result);
    return reply.result;
  }

  let keepAwake = null;
  let keepAwakeReceivedAt = 0;
  let keepAwakeTimer = null;

  function applySnapshot(snapshot) {
    const theme = document.getElementById("liquid-theme");
    if (theme) theme.disabled = snapshot?.settings?.theme === "classic";
    keepAwake = snapshot.keepAwake;
    keepAwakeReceivedAt = performance.now();
    if (keepAwake?.isRunning && keepAwakeTimer === null) {
      // Update only the text, never replace a focused or pressed control.
      keepAwakeTimer = setInterval(updateKeepAwakeStatus, 1000);
    } else if (!keepAwake?.isRunning && keepAwakeTimer !== null) {
      clearInterval(keepAwakeTimer);
      keepAwakeTimer = null;
    }
    updateKeepAwakeStatus();
  }

  function keepAwakeText() {
    if (keepAwake?.diagnostic) return keepAwake.diagnostic;
    if (!keepAwake?.isRunning) return "Automatic sleep allowed";
    const seconds = Math.floor(Math.max(0, keepAwake.elapsedSeconds + (performance.now() - keepAwakeReceivedAt) / 1000));
    const time = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
      .map(value => String(value).padStart(2, "0")).join(":");
    return "Awake for " + time;
  }

  function updateKeepAwakeStatus() {
    for (const node of document.querySelectorAll(".keep-awake-status")) node.textContent = keepAwakeText();
  }

  function keepAwakeStatus() {
    return el("span", { class: "keep-awake-status", role: "timer", "aria-label": "Keep awake status",
      style: "font-variant-numeric: tabular-nums", text: keepAwakeText() });
  }

  function on(event, handler) {
    if (!listeners.has(event)) listeners.set(event, []);
    listeners.get(event).push(handler);
  }

  /** Called by the native side with a decoded {event, payload} object. */
  function dispatch(message) {
    if (!message || typeof message.event !== "string") return;
    if (message.event === "state") applySnapshot(message.payload);
    for (const handler of listeners.get(message.event) || []) {
      try {
        handler(message.payload);
      } catch (error) {
        console.error(message.event, error);
      }
    }
  }

  // --- symbols -------------------------------------------------------------

  /** Resolves to a PNG data URL for an SF Symbol, cached for the page's life. */
  async function symbol(name, pointSize) {
    const size = pointSize || 15;
    const key = name + "@" + size;
    if (!symbolCache.has(key)) {
      symbolCache.set(
        key,
        request("symbol.image", { name, pointSize: size }).then(
          (value) => value.dataURL,
          (error) => {
            // Do not keep a failure for the page's life; the next ask retries.
            symbolCache.delete(key);
            throw error;
          }
        )
      );
    }
    return symbolCache.get(key);
  }

  /** Builds a <span class="sym"> that paints an SF Symbol in the current color. */
  function symbolElement(name, pointSize, className) {
    const span = document.createElement("span");
    span.className = "sym" + (className ? " " + className : "");
    symbol(name, pointSize).then(
      (url) => {
        span.style.webkitMaskImage = "url(" + url + ")";
      },
      () => {}
    );
    return span;
  }

  // --- app icons -----------------------------------------------------------

  const iconCache = new Map();

  /**
   * An app icon. The image arrives as a data URL from the native side — a web
   * view cannot read an icon off disk — so the element is returned empty and
   * fills itself in. Cached for the page's life, the way SF Symbols are.
   */
  function appIcon(bundleID, size) {
    const img = el("img", { alt: "", width: size, height: size });
    if (!bundleID) return img;
    const key = bundleID + "@" + size;
    if (!iconCache.has(key)) {
      iconCache.set(key, request("presets.appIcon", { bundleID, pointSize: size })
        .then((value) => value.dataURL, () => null));
    }
    iconCache.get(key).then((url) => { if (url) img.src = url; });
    return img;
  }

  // --- chrome regions ------------------------------------------------------

  let chromeElements = [];

  /** Tells the app where the page put controls under the native Drag Strip. */
  function reportChrome(elements) {
    if (elements) chromeElements = Array.from(elements);
    if (!chromeChannel) return;
    const rects = chromeElements
      .filter((element) => element && element.offsetParent !== null)
      .map((element) => {
        const box = element.getBoundingClientRect();
        return { x: box.left - 3, y: box.top - 3, width: box.width + 6, height: box.height + 6 };
      });
    chromeChannel.postMessage({ rects });
  }

  window.addEventListener("resize", () => reportChrome());

  // --- hotkey recording ----------------------------------------------------

  /**
   * Recording happens natively: a browser KeyboardEvent carries no CGKeyCode.
   * Resolves with {keyCode, modifiers, displayName} or null when cancelled.
   */
  async function recordHotkey(button) {
    const previous = button.textContent;
    button.classList.add("recording");
    button.textContent = "Type shortcut…";
    try {
      return await request("hotkey.record");
    } finally {
      button.classList.remove("recording");
      button.textContent = previous;
    }
  }

  // --- helpers -------------------------------------------------------------

  /** Builds an element from a tag, attributes, and children. */
  /**
   * Asks for a native context menu at the pointer. `items` is a list of
   * {id, title, symbol?, checked?, disabled?} or {separator: true}; resolves
   * with the chosen id, or null when the menu was dismissed. Wire it from a
   * `contextmenu` listener: WebKit's own menu is already suppressed natively.
   */
  function contextMenu(event, items) {
    event.preventDefault();
    return request("contextMenu.show", { items });
  }

  function el(tag, attributes, children) {
    const node = document.createElement(tag);
    for (const [key, value] of Object.entries(attributes || {})) {
      if (value === null || value === undefined || value === false) continue;
      if (key === "class") node.className = value;
      else if (key === "text") node.textContent = value;
      else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
      else node.setAttribute(key, value === true ? "" : String(value));
    }
    for (const child of [].concat(children || [])) {
      if (child === null || child === undefined || child === false) continue;
      node.append(child);
    }
    return node;
  }

  /**
   * Lets the pointer drag items to reorder them. Pointer events rather than
   * HTML drag and drop: App Switcher's web view takes native drags for files,
   * and pointer events also work in panels that are not the key window.
   * `options.items()` lists the elements that can move, in order; once one is
   * released over another, `options.onMove(moved, target)` gets both, and the
   * moved item should take the target's place. Controls inside a row keep
   * their clicks, and the click that ends a drag never reaches the item.
   */
  function sortable(container, options) {
    let drag = null;
    const finish = () => {
      if (!drag) return;
      drag.node.classList.remove("sort-dragging");
      drag.node.style.removeProperty("transform");
      if (drag.target) drag.target.classList.remove("sort-target");
      document.documentElement.classList.remove("sorting");
      drag = null;
    };
    // WebKit's own drag of an icon or of selected text would take the pointer
    // away until it ends, so the item would only start following afterwards.
    container.classList.add("sortable");
    container.addEventListener("dragstart", (event) => {
      if (options.items().some((item) => item.contains(event.target))) event.preventDefault();
    });
    container.addEventListener("pointerdown", (event) => {
      if (event.button !== 0 || !event.isPrimary) return;
      const list = options.items();
      const node = list.find((item) => item.contains(event.target));
      const control = event.target.closest("button, input, select, textarea, a");
      if (!node || (control && control !== node)) return;
      drag = { node, list, id: event.pointerId, x: event.clientX, y: event.clientY, active: false, target: null };
    });
    container.addEventListener("pointermove", (event) => {
      if (!drag || event.pointerId !== drag.id) return;
      const dx = event.clientX - drag.x, dy = event.clientY - drag.y;
      if (!drag.active) {
        if (Math.hypot(dx, dy) < 5) return;
        drag.active = true;
        // Keeps the moves coming once the pointer leaves the item; a synthetic pointer cannot be captured.
        try { container.setPointerCapture(event.pointerId); } catch (error) {}
        drag.node.classList.add("sort-dragging");
        document.documentElement.classList.add("sorting");
        if (options.onStart) options.onStart();
      }
      drag.node.style.transform = "translate(" + dx + "px, " + dy + "px)";
      const target = drag.list.find((item) => {
        if (item === drag.node) return false;
        const box = item.getBoundingClientRect();
        return event.clientX >= box.left && event.clientX <= box.right && event.clientY >= box.top && event.clientY <= box.bottom;
      }) || null;
      if (target !== drag.target) {
        if (drag.target) drag.target.classList.remove("sort-target");
        if (target) target.classList.add("sort-target");
        drag.target = target;
      }
    });
    container.addEventListener("pointerup", (event) => {
      if (!drag || event.pointerId !== drag.id) return;
      const { active, node, target } = drag;
      finish();
      if (!active) return;
      const swallow = (click) => { click.stopPropagation(); click.preventDefault(); };
      window.addEventListener("click", swallow, { capture: true, once: true });
      setTimeout(() => window.removeEventListener("click", swallow, { capture: true }), 0);
      if (target) options.onMove(node, target);
    });
    container.addEventListener("pointercancel", finish);
    container.addEventListener("lostpointercapture", finish);
  }

  /** A drawn switch that reports its new value. */
  function toggle(checked, onChange) {
    let drag = null;
    let suppressClick = false;
    const reset = () => {
      drag = null;
      button.classList.remove("dragging");
      button.style.removeProperty("--switch-position");
    };
    const button = el("button", {
      class: "switch", type: "button", role: "switch",
      "aria-checked": String(!!checked),
      onclick: event => {
        if (suppressClick && event.detail !== 0) { suppressClick = false; return; }
        onChange(!checked);
      },
      onpointerdown: event => {
        if (event.button !== 0 || !event.isPrimary) return;
        suppressClick = false;
        drag = { id: event.pointerId, start: event.clientX, position: checked ? 20 : 0, moved: false };
        button.setPointerCapture(event.pointerId);
        button.classList.add("dragging");
      },
      onpointermove: event => {
        if (!drag || drag.id !== event.pointerId) return;
        const distance = event.clientX - drag.start;
        if (Math.abs(distance) > 3) drag.moved = true;
        drag.position = Math.max(0, Math.min(20, (checked ? 20 : 0) + distance));
        button.style.setProperty("--switch-position", drag.position + "px");
      },
      onpointerup: event => {
        if (!drag || drag.id !== event.pointerId) return;
        const next = drag.position >= 10;
        const moved = drag.moved;
        suppressClick = moved;
        reset();
        if (button.hasPointerCapture(event.pointerId)) button.releasePointerCapture(event.pointerId);
        if (moved && next !== checked) onChange(next);
      },
      onpointercancel: reset,
      onlostpointercapture: reset,
    });
    return button;
  }

  function displayControl(settings, kind) {
    const hardware = kind === "brightness" || kind === "volume";
    const dim = kind === "oledDimmer";
    const label = { brightness: "Brightness", volume: "Volume", oledDimmer: "Extra Dim", warmScreen: "Warmth" }[kind];
    const symbol = { brightness: "sun.max.fill", volume: "speaker.wave.2.fill", oledDimmer: "moon.fill", warmScreen: "thermometer.sun.fill" }[kind];
    const enabledKey = kind + "Enabled", strengthKey = kind + "Strength";
    const stored = hardware ? settings[kind] : settings[strengthKey];
    const value = dim ? Math.round((90 - stored) / 90 * 10) * 10 : stored;
    const available = stored !== null && stored !== undefined;
    const output = el("output", { text: available ? value + "%" : "—" });
    const icon = el("span", { title: available ? label : label + " unavailable on this device", "aria-label": label }, [symbolElement(symbol, 16)]);
    const control = el("div", { class: "display-control" }, [
      icon,
      el("input", { type: "range", min: 0, max: 100, step: 10,
        value: available ? value : 0, disabled: !available, "aria-label": label,
        style: "--level: " + (available ? value : 0) + "%",
        oninput: event => {
          output.textContent = event.target.value + "%";
          event.target.style.setProperty("--level", Number(event.target.value) + "%");
        },
        onchange: event => {
          const level = Number(event.target.value);
          const action = hardware
            ? request("systemControls.set", { kind, value: level })
            : request("settings.set", { key: strengthKey, value: dim ? Math.round(90 * (100 - level) / 100) : level });
          action.catch(report);
        } }),
      output,
    ]);
    if (!hardware) {
      const button = toggle(settings[enabledKey], value => request("settings.set", { key: enabledKey, value }).catch(report));
      button.setAttribute("aria-label", label);
      control.append(button);
    } else control.append(el("span", { class: "display-switch-space", "aria-hidden": "true" }));
    return control;
  }

  /** A titled run of Sidebar rows. Empty groups are left out entirely. */
  function group(label, rows) {
    const items = rows.filter(Boolean);
    if (!items.length) return null;
    return el("section", { class: "group" }, [
      el("h2", { class: "group-label", text: label }),
      el("ul", {}, items),
    ]);
  }

  function report(error) {
    console.error(error);
  }

  // --- sections ------------------------------------------------------------

  /**
   * The window's three sections, in one order everywhere. Each owns a Sidebar
   * and the pane beside it, and both are swapped together. The Quick Panel
   * rides along in the same row because it is the fourth place a shortcut can
   * be reached from, even though it is a panel rather than a section.
   */
  const SECTIONS = [
    { id: "settings", side: "side-settings", pane: "content", symbol: "gearshape", title: "Settings" },
    { id: "presets", side: "side-presets", pane: "content-presets", symbol: "rectangle.3.group", title: "Preset Shortcuts" },
    { id: "shortcuts", side: "side-shortcuts", pane: "pane-shortcuts", symbol: "command", title: "Custom Shortcuts" },
  ];

  /**
   * The Preset Pages, in Sidebar order. Listed here rather than in presets.js
   * because the Popover's Presets tab links to the same pages.
   */
  const PRESET_PAGES = [
    {
      id: "launch",
      group: "Apps",
      title: "Launch apps",
      symbol: "arrow.up.forward.app",
      brief: "Groups of apps to open",
      lede: "Groups of apps to open, one at a time or all at once.",
    },
    {
      id: "quit",
      group: "Apps",
      title: "Quit apps",
      symbol: "power",
      brief: "Everything running",
      lede: "Everything running, with a two-press quit.",
    },
    {
      id: "windows",
      group: "Windows",
      title: "Window sizes",
      symbol: "macwindow.on.rectangle",
      brief: "Positions and dimensions",
      lede: "Every window with its origin and dimensions in points.",
    },
    {
      id: "browser",
      group: "Web",
      title: "Default browser",
      symbol: "safari",
      brief: "Which app opens links",
      lede: "The app that opens web links. macOS confirms each change with its own alert.",
    },
  ];

  let section = "settings";
  const sectionListeners = [];

  /** Brings one section's Sidebar and pane forward. A no-op where there are none. */
  function activate(id) {
    if (!SECTIONS.some((entry) => entry.id === id)) return;
    section = id;
    const title = document.getElementById("chrome-title");
    for (const entry of SECTIONS) {
      for (const key of ["side", "pane"]) {
        const node = document.getElementById(entry[key]);
        if (node) node.hidden = entry.id !== id;
      }
      if (title && entry.id === id) title.textContent = entry.title;
    }
    for (const handler of sectionListeners) {
      try {
        handler(id);
      } catch (error) {
        console.error("section", error);
      }
    }
    reportChrome();
  }

  function onSection(handler) {
    sectionListeners.push(handler);
  }

  /**
   * Icon-only buttons for the three sections, the Quick Panel, the App Launcher,
   * Screenshot and the Clipboard History. In the window the section buttons swap the Sidebar and its
   * pane; anywhere else — the Popover — they open the window at that section.
   * The button for the section you are already in is disabled rather than left
   * out, so the row never changes shape. Screenshot opens the screenshot picker;
   * from the Popover it closes the Popover first, so it isn't in the shot.
   */
  function sectionButtons(options) {
    const settings = options || {};
    const entries = SECTIONS.concat([
      { id: "quick", symbol: "square.grid.2x2", title: "Quick Panel" },
      { id: "launcher", symbol: "magnifyingglass", title: "App Launcher" },
      { id: "screenshot", symbol: "camera.viewfinder", title: "Screenshot" },
      { id: "clipboard", symbol: "list.clipboard", title: "Clipboard History" },
    ]);
    return entries.map((entry) => {
      const here = settings.inWindow && entry.id === section;
      return el("button", {
        class: "btn icon" + (entry.id === "quick" ? " section-quick" : ""),
        title: here ? entry.title + " (showing)" : entry.title + "…",
        "aria-label": entry.title,
        "aria-current": String(here),
        disabled: here,
        onclick: () => {
          if (entry.id === "quick") {
            request("quickPanel.open").catch(report);
          } else if (entry.id === "launcher") {
            request("launcher.open").catch(report);
          } else if (entry.id === "clipboard") {
            request("clipboard.open").catch(report);
          } else if (entry.id === "screenshot") {
            if (settings.closePopover) {
              request("popover.close")
                .then(() => request("screenshots.take"))
                .catch(report);
              return;
            }
            request("screenshots.take").catch(report);
          } else if (settings.inWindow) {
            activate(entry.id);
            return;
          } else {
            request("window.open", { name: entry.id }).catch(report);
          }
          if (settings.closePopover) request("popover.close").catch(report);
        },
      }, [symbolElement(entry.symbol, 13)]);
    });
  }

  window.menu3 = {
    request, on, dispatch, symbol, symbolElement, reportChrome, recordHotkey, contextMenu, el, toggle, sortable, displayControl, group, report,
    sectionButtons, activate, onSection, keepAwakeStatus, appIcon,
    presetPages: PRESET_PAGES,
    get section() { return section; },
  };
})();
