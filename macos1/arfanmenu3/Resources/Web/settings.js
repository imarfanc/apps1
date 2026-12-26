// The Settings Pages and their part of the shared Sidebar.
//
// Everything is drawn from the State Snapshot. No control keeps its own value:
// a click sends a request, the native side stores it, and the snapshot that
// comes back is what the page renders.

(function () {
  "use strict";

  const menu3 = window.menu3;
  const { request, on, symbolElement, reportChrome, recordHotkey, el, toggle, report, appIcon } = menu3;

  // `group` is the Sidebar heading a Page sits under. App is ArfanMenu3
  // itself; Input & system changes how the mouse, keyboard, trackpad and
  // macOS behave; Tools are the things you open: a palette, panels, the
  // screenshot picker and, last, your own menu bar dropdowns.
  const PAGES = [
    { id: "home", group: "App", title: "Home", symbol: "hand.wave", brief: "Features and startup",
      lede: "Features and startup." },
    { id: "permissions", group: "App", title: "Permissions", symbol: "lock.shield", brief: "What macOS lets it do",
      lede: "ArfanMenu3 needs one permission to work and one more for screenshots. Set them up here. Anything that needs a restart says so." },
    { id: "mouse", group: "Input & system", title: "Mouse", symbol: "computermouse", brief: "MiddleClick",
      lede: "Turn a three-finger press into a middle click." },
    { id: "keyboard", group: "Input & system", title: "Keyboard", symbol: "keyboard", brief: "SuperKey, window cycling, F1–F12",
      lede: "Hold one key for all four modifiers, cycle windows, and put actions on F1 through F12." },
    { id: "trackpad", group: "Input & system", title: "Trackpad", symbol: "hand.draw", brief: "Swipe, pinch and edge gestures",
      lede: "Swipe with three or four fingers, pinch with five, or swipe in from an edge with two, to run an action." },
    { id: "corners", group: "Input & system", title: "Corners", symbol: "viewfinder", brief: "Hot Corners",
      lede: "Run an action from a screen corner." },
    { id: "dock", group: "Input & system", title: "Dock", symbol: "dock.rectangle", brief: "DockClick",
      lede: "Cycle windows from the Dock." },
    { id: "finder", group: "Input & system", title: "Finder", symbol: "folder", brief: "Fit column widths",
      lede: "Keep filenames readable in column view." },
    { id: "extras", group: "Input & system", title: "Extras", symbol: "slider.horizontal.3", brief: "Sleep, screen and appearance",
      lede: "Keep awake, screen tints, and appearance." },
    { id: "appPalette", group: "Tools", title: "App Palette", symbol: "rectangle.on.rectangle", brief: "Action buttons beside windows",
      lede: "Buttons beside the windows of the apps you choose, each sending that app a shortcut or running one of its menu items." },
    { id: "appSwitcher", group: "Tools", title: "App Switcher", symbol: "square.grid.2x2", brief: "Switch and launch apps",
      lede: "Your running apps and pinned launchers, along a screen edge." },
    { id: "launcher", group: "Tools", title: "App Launcher", symbol: "magnifyingglass", brief: "Find and open apps",
      lede: "A Spotlight-style search for your apps, with pins." },
    { id: "quickPanel", group: "Tools", title: "Quick Panel", symbol: "square.grid.2x2.fill", brief: "Find and run shortcuts",
      lede: "Launch your shortcuts from a searchable grid." },
    { id: "screenshots", group: "Tools", title: "Screenshots", symbol: "camera.viewfinder", brief: "Pick an area or a window",
      lede: "Shoot an area or a window, then mark it up with a pen, arrows, boxes, text and a crop." },
    { id: "clipboard", group: "Tools", title: "Clipboard", symbol: "list.clipboard", brief: "Everything you copied",
      lede: "Everything you copy, kept on this Mac, to find and paste again. No folders and no cloud." },
    { id: "menuBarItems", group: "Tools", title: "Menu Bar Items", symbol: "menubar.rectangle", brief: "Your custom dropdowns",
      lede: "Create menu bar items with the actions you use together." },
    { id: "statistics", group: "App", title: "Statistics", symbol: "chart.bar", brief: "Local usage totals",
      lede: "Cumulative feature usage, saved on this Mac." },
    { id: "transfer", group: "App", title: "Import & Export", symbol: "arrow.up.arrow.down.square", brief: "Settings files",
      lede: "Save settings to a JSON or YAML file, or read them back." },
    { id: "about", group: "App", title: "About", symbol: "info.circle", brief: "Version and privacy",
      lede: "Version and privacy." },
    // Only listed while the `debug` defaults key is on; see visiblePages().
    { id: "debug", group: "App", title: "Debug", symbol: "ladybug", brief: "Input log",
      lede: "What the input engines have been seeing." },
  ];

  const GROUPS = ["App", "Input & system", "Tools"];

  /** The Debug Page is hidden unless the `debug` defaults key turns it on. */
  /// Sample desks for the Window cycling pictures, on a screen 152 by 96
  /// (a tenth of a 1520 by 960 point display). Windows are listed back to
  /// front; `recent` is a made-up history for Recently used, most recent first.
  const cycleDesks = [
    { id: "piles", title: "Two piles", windows: [
      [14, 31, 56, 34], [40, 31, 56, 34], [66, 31, 56, 34], [92, 31, 56, 34],   // a row, tops level
      [6, 4, 56, 34], [28, 22, 56, 34], [50, 40, 56, 34], [72, 58, 56, 34],     // a cascade in front
    ], recent: [6, 1, 4, 3, 5, 0, 7, 2] },
    { id: "grid", title: "Grid", windows: [
      [4, 4, 46, 42], [53, 4, 46, 42], [102, 4, 46, 42],
      [4, 50, 46, 42], [53, 50, 46, 42], [102, 50, 46, 42],
    ], recent: [4, 0, 2, 5, 1, 3] },
    { id: "halves", title: "Halves", windows: [
      [4, 4, 70, 42], [4, 50, 70, 42], [78, 4, 70, 88], [50, 30, 50, 32],    // left top and bottom, right, one floating
    ], recent: [3, 2, 0, 1] },
    { id: "scattered", title: "Scattered", windows: [
      [96, 4, 52, 34], [100, 28, 48, 30], [60, 58, 56, 34],                     // loose windows
      [8, 8, 58, 36], [26, 20, 58, 36], [44, 32, 58, 36],                       // a small cascade in front
    ], recent: [5, 0, 2, 3, 1, 4] },
  ];
  let cycleDesk = "piles";

  const cycleOrders = [
    ["stacks", "Stacks", "Finishes one pile or row of windows, then the next."],
    ["layout", "Left to right", "By left edge, then top: column by column."],
    ["columns", "Top to bottom", "By top edge, then left: row by row."],
    ["appOrder", "Recently used", "1 is the window you used last, as macOS does."],
  ];

  // The same rules as WindowOrderManager.geometricOrder, at the desks' scale:
  // edges within 24 points are level, and a cascade steps at most 220 points.
  const CYCLE_TOLERANCE = 2.4, CYCLE_STEP = 22;

  /** Indexes sorted by `primary` in bands of level edges, each band read by `secondary`. */
  function cycleBanded(points, primary, secondary) {
    const less = (value, then) => (a, b) =>
      value(points[a]) - value(points[b]) || then(points[a]) - then(points[b]) || a - b;
    const result = [];
    let band = [];
    for (const index of points.map((_, i) => i).sort(less(primary, secondary))) {
      if (band.length && primary(points[index]) - primary(points[band[0]]) > CYCLE_TOLERANCE) {
        result.push(...band.sort(less(secondary, primary))); band = [];
      }
      band.push(index);
    }
    return result.concat(band.sort(less(secondary, primary)));
  }

  /** WindowOrderManager.stacks: rows, then columns, then cascades, top first. */
  function cycleStacks(points) {
    const left = new Set(points.map((_, i) => i));
    const groups = [];
    const level = (value, along) => {
      const sorted = [...left].sort((a, b) => value(a) - value(b) || a - b);
      let run = [];
      const flush = () => {
        const spread = Math.max(...run.map(along)) - Math.min(...run.map(along));
        if (run.length >= 2 && spread > CYCLE_TOLERANCE) {
          groups.push([...run].sort((a, b) => along(a) - along(b) || a - b));
          run.forEach((index) => left.delete(index));
        }
        run = [];
      };
      for (const index of sorted) {
        if (run.length && value(index) - value(run[run.length - 1]) > CYCLE_TOLERANCE) flush();
        run.push(index);
      }
      flush();
    };
    level((i) => points[i].y, (i) => points[i].x);
    level((i) => points[i].x, (i) => points[i].y);
    const cascades = [];
    for (const index of [...left].sort((a, b) => points[a].y - points[b].y || a - b)) {
      const target = cascades.find((cascade) => {
        const last = points[cascade[cascade.length - 1]];
        const dx = points[index].x - last.x, dy = points[index].y - last.y;
        return dy > 0 && dy <= CYCLE_STEP && Math.abs(dx) <= CYCLE_STEP;
      });
      if (target) target.push(index); else cascades.push([index]);
    }
    return groups.concat(cascades).sort((a, b) => {
      const p = points[a[0]], q = points[b[0]];
      return Math.abs(p.y - q.y) > CYCLE_TOLERANCE ? p.y - q.y : p.x - q.x;
    });
  }

  function cycleOrderFor(sort, desk, points) {
    if (sort === "appOrder") return desk.recent;
    if (sort === "stacks") return cycleStacks(points).flat();
    if (sort === "columns") return cycleBanded(points, (p) => p.y, (p) => p.x);
    return cycleBanded(points, (p) => p.x, (p) => p.y);
  }

  /// One picture: the desk's windows, see-through, numbered in the order ⌘`
  /// visits them. Each pile or row Stacks finds has its own colour, a window
  /// on its own is grey, and the numbers are drawn last so none is hidden.
  function cycleOrderSVG(sort, desk) {
    const points = desk.windows.map(([x, y]) => ({ x, y }));
    const order = cycleOrderFor(sort, desk, points);
    const rank = new Map(order.map((index, position) => [index, position + 1]));
    const pile = new Map();
    cycleStacks(points).filter((group) => group.length > 1)
      .forEach((group, number) => group.forEach((index) => pile.set(index, number % 3)));
    const windows = desk.windows.map(([x, y, w, h], index) =>
      `<rect class="pile-${pile.get(index) ?? "loose"}" x="${x}" y="${y}" width="${w}" height="${h}" rx="4"/>`).join("");
    const badges = desk.windows.map(([x, y], index) =>
      `<g class="pile-${pile.get(index) ?? "loose"}"><circle cx="${x + 9}" cy="${y + 9}" r="6.5"/><text x="${x + 9}" y="${y + 12}">${rank.get(index)}</text></g>`).join("");
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 152 96");
    svg.setAttribute("aria-hidden", "true");
    svg.innerHTML = `<rect class="cw-screen" x="0.5" y="0.5" width="151" height="95" rx="5"/><g class="cw">${windows}</g><g class="cw-badges">${badges}</g>`;
    return svg;
  }

  function cycleOrderPicker(current) {
    const desk = cycleDesks.find((entry) => entry.id === cycleDesk) || cycleDesks[0];
    const desks = el("div", { class: "segmented compact", role: "group", "aria-label": "Example desk" },
      cycleDesks.map((entry) => el("button", {
        text: entry.title, "aria-pressed": String(entry === desk),
        onclick: () => { cycleDesk = entry.id; render(); },
      })));
    return el("div", { class: "cycle-orders-block" }, [
      el("div", { class: "cycle-desk-bar" }, [
        el("span", { text: "The pictures show an example desk. Try another:" }),
        desks,
      ]),
      el("div", { class: "cycle-orders", role: "radiogroup", "aria-label": "Cycle order" },
        cycleOrders.map(([value, title, detail]) =>
          el("button", {
            class: "cycle-order", role: "radio", "aria-checked": String(current === value),
            onclick: () => set("windowCycleSort", value),
          }, [cycleOrderSVG(value, desk), el("div", { class: "cycle-order-text" }, [el("strong", { text: title }), el("span", { text: detail })])]))),
    ]);
  }

  /** DockClick's and App Switcher's own Sort windows (WindowSort.ownOrders). */
  const OWN_WINDOW_ORDERS = [["stacks", "Stacks"], ["layout", "Left to right"], ["columns", "Top to bottom"], ["appOrder", "App order"], ["name", "Name"]];

  /** While Window cycling shares its order, a Sort windows row says so and links there instead of offering its own. */
  function sharedWindowOrderRow(what) {
    const title = (cycleOrders.find(([value]) => value === state.settings.windowCycleSort) || cycleOrders[1])[1];
    return row("Sort windows", what + " in the ⌘` order, " + title + ", from Keyboard › Window cycling. Turn off “Use this order for the Dock and App Switcher” there to give it its own.", [
      button("Change…", () => { selectedTabs.keyboard = "windows"; show("keyboard"); }),
    ]);
  }

  function visiblePages() {
    const debug = state && state.app && state.app.debug;
    return PAGES.filter((page) => page.id !== "debug" || debug);
  }

  let state = null;
  let route = "home";
  let testPadRows = [];
  let testPadMessage = "Press any key — no click needed";
  let middleClickMessage = "Three-finger press inside this Test Pad";
  let rowTimer = null;
  let switcherError = null;
  // The tab each tabbed Page is on, kept across State Snapshots and Page changes.
  const selectedTabs = {};
  let functionKeyNotice = null;
  // Import & Export: the parts ticked for export (null is all of them) and the last result.
  let exportParts = null;
  let transferNote = null;
  let panelConflict = null;
  let launcherConflict = null;
  let screenshotConflict = null;
  let clipboardConflict = null;
  let debugReport = null;
  let debugTimer = null;
  let selectedCorner = "topLeft";
  // The corner the pointer is sitting in right now, reported by the engine.
  let liveCorner = null;

  // --- plumbing ------------------------------------------------------------

  function set(key, value) {
    request("settings.set", { key, value }).catch(report);
  }

  /**
   * A screenshot's file name for the Screenshots Page's example, by the rules
   * of `ScreenshotFiles.baseName`: {date} is 26.11.08, {time} 03.01.04, {app}
   * the app the shot shows (Safari here), with no `/`, `:` or leading dot.
   */
  function screenshotFileName(pattern, fallback, date) {
    const two = (number) => String(number).padStart(2, "0");
    const day = two(date.getFullYear() % 100) + "." + two(date.getMonth() + 1) + "." + two(date.getDate());
    const time = two(date.getHours()) + "." + two(date.getMinutes()) + "." + two(date.getSeconds());
    const safe = (text) => text.replace(/[\u0000-\u001f\u007f]/g, "").replace(/[/:]/g, "-").trim().replace(/^[.\s]+/, "");
    const fill = (text) => safe(text.split("{date}").join(day).split("{time}").join(time).split("{app}").join("Safari"));
    return (fill(pattern) || fill(fallback) || "Screenshot").slice(0, 200);
  }

  /** A labelled row inside a card. */
  function row(title, detail, actions, options) {
    return el("div", { class: "row" + (options && options.disabled ? " disabled" : "") }, [
      el("div", { class: "row-body" }, [el("strong", { text: title }), detail ? el("span", { text: detail }) : null]),
      el("div", { class: "row-actions" }, actions),
    ]);
  }

  /** An app row with its icon; `id` makes it draggable in a `sortableCard`. */
  function appListRow(app, detail, actions, id) {
    const entry = row(app.name, detail, actions);
    entry.classList.add("app-list-row");
    if (id) entry.dataset.id = id;
    const icon = appIcon(app.bundleID, 32);
    icon.addEventListener("error", () => icon.removeAttribute("src"));
    entry.prepend(el("div", { class: "app-list-icon", "aria-hidden": "true" }, [symbolElement("app", 28), icon]));
    return entry;
  }

  /**
   * A card whose app rows can be dragged into a new order. Each row carries
   * `data-id`; `move(id, index)` gets the moved row's id and the place, in the
   * full list, of the row it was dropped on.
   */
  function sortableCard(node, ids, move) {
    menu3.sortable(node, {
      items: () => Array.from(node.querySelectorAll(".app-list-row[data-id]")),
      onMove: (moved, target) => move(moved.dataset.id, ids.indexOf(target.dataset.id)),
    });
    return node;
  }

  function card(heading, rows, footnote) {
    return el("section", { class: "card" }, [
      heading ? el("h2", { text: heading }) : null,
      ...rows.filter(Boolean),
      footnote ? el("p", { class: "footnote", text: footnote }) : null,
    ]);
  }

  /** A Page's title and lede; `extra` sits under the lede, such as a link to another Page. */
  function header(page, extra) {
    return el("div", { class: "page-header" }, [
      el("h1", { text: page.title }),
      el("p", { text: page.lede }),
      extra || null,
    ]);
  }

  /** Opens Import & Export with only `parts` ticked for export. */
  function openTransfer(parts) {
    exportParts = parts;
    transferNote = null;
    show("transfer");
  }

  /** A link to Import & Export with only `parts` ticked, for a Page's header. */
  function transferLink(text, parts) {
    return el("button", { class: "page-link", text, onclick: () => openTransfer(parts) });
  }

  /** The three answers to "when is ArfanMenu3 in the Dock?", as cards. */
  const dockIconModes = [
    { value: "always", title: "Always", detail: "In the Dock and ⌘Tab, like a regular app.", symbol: "dock.rectangle" },
    { value: "whileWindowOpen", title: "While a window is open", detail: "Appears with the window and leaves when it closes.", symbol: "macwindow" },
    { value: "never", title: "Never", detail: "The menu bar is the only way in.", symbol: "eye.slash" },
  ];

  function dockIconChoices() {
    const current = state.settings.dockIconMode;
    return el("div", { class: "choices", role: "radiogroup" }, dockIconModes.map((mode) =>
      el("button", {
        class: "choice",
        role: "radio",
        "aria-pressed": String(mode.value === current),
        "aria-checked": String(mode.value === current),
        onclick: () => set("dockIconMode", mode.value),
      }, [
        symbolElement(mode.symbol, 18),
        el("div", {}, [el("strong", { text: mode.title }), el("span", { text: mode.detail })]),
      ])));
  }

  function button(label, onclick, className) {
    return el("button", { class: "btn" + (className ? " " + className : ""), text: label, onclick });
  }

  /**
   * The Quick Panel's own hotkey. It belongs to the app rather than to any one
   * shortcut, so it lives here rather than in the Custom Shortcuts window.
   * A clash with a script's hotkey comes back as text and the stored value is
   * left alone, so the note has to be shown rather than assumed away.
   */
  function switcherRequest(type, payload) {
    return request(type, payload).then((conflict) => {
      switcherError = typeof conflict === "string" ? conflict : null;
      if (route === "appSwitcher" && switcherError) render();
    }).catch((error) => { switcherError = error.message || String(error); render(); });
  }
  function switcherChoice(label, key, choices) {
    const config = state.appSwitcher.configuration;
    return el("select", { "aria-label": label, onchange: (event) => {
      switcherRequest("settings.set", { key: "appSwitcher", value: { ...state.appSwitcher.configuration, [key]: event.target.value } });
    } }, choices.map(([value, title]) => el("option", { value, text: title, selected: value === config[key] })));
  }
  /** One list, like the switcher's own Background menu: the materials, then the saved image. */
  function switcherBackgroundChoice() {
    const config = state.appSwitcher.configuration;
    const available = !!state.appSwitcher.background?.available;
    const current = config.backgroundMode === "image" && available ? "image" : config.material;
    return el("select", { "aria-label": "Switcher background", onchange: (event) => {
      const value = event.target.value;
      switcherRequest("settings.set", { key: "appSwitcher", value: { ...state.appSwitcher.configuration,
        ...(value === "image" ? { backgroundMode: "image" } : { backgroundMode: "material", material: value }) } });
    } }, [["hud", "HUD"], ["sidebar", "Sidebar"], ["popover", "Popover"], ["image", "Custom image"]].map(([value, title]) =>
      el("option", { value, text: title, selected: value === current, disabled: value === "image" && !available })));
  }
  let switcherBackgroundDraft = "";
  function switcherBackgroundRow() {
    const background = state.appSwitcher.background || {};
    const saved = background.available && !background.loading;
    const detail = background.loading ? "Downloading…"
      : saved ? "Saved: " + background.source
      : "Choose a file or paste an HTTPS image URL. Saved on this Mac.";
    return el("div", { class: "row stacked switcher-background" }, [
      el("div", { class: "switcher-background-head" }, [
        el("div", { class: "row-body" }, [
          el("strong", { text: "Custom image" }),
          el("span", { class: saved ? "switcher-background-source" : null, text: detail, title: saved ? background.source : null }),
        ]),
        el("div", { class: "row-actions" }, [
          el("button", { class: "btn", text: "Choose image…", disabled: background.loading, onclick: () => switcherRequest("appSwitcher.backgroundFile") }),
          background.available ? el("button", { class: "btn", text: "Remove", disabled: background.loading, onclick: () => switcherRequest("appSwitcher.backgroundRemove") }) : null,
        ]),
      ]),
      el("form", { class: "switcher-background-form", onsubmit: event => {
        event.preventDefault();
        if (background.loading) return;
        request("appSwitcher.backgroundURL", { url: switcherBackgroundDraft }).then(() => {
          switcherBackgroundDraft = ""; switcherError = null; render();
        }).catch(error => { switcherError = error.message || String(error); render(); });
      } }, [
        el("input", { type: "text", inputmode: "url", spellcheck: "false", autocapitalize: "off", placeholder: "https://example.com/image.png",
          "aria-label": "Background image URL", value: switcherBackgroundDraft, required: true, disabled: background.loading,
          oninput: event => { switcherBackgroundDraft = event.target.value; } }),
        el("button", { type: "submit", class: "btn", text: background.loading ? "Downloading…" : "Use URL", disabled: background.loading }),
      ]),
    ]);
  }
  function switcherNumber(label, key, min, max) {
    const saved = state.appSwitcher.configuration[key];
    const commit = () => {
      const value = input.valueAsNumber;
      if (input.value.trim() === "" || !Number.isInteger(value) || value < min || value > max) {
        input.value = String(state.appSwitcher.configuration[key]);
        return;
      }
      if (value !== state.appSwitcher.configuration[key]) {
        switcherRequest("settings.set", { key: "appSwitcher", value: { ...state.appSwitcher.configuration, [key]: value } });
      }
    };
    const input = el("input", { type: "number", min, max, step: 1, value: saved, "aria-label": label,
      onchange: commit, onkeydown: (event) => {
        if (event.key === "Enter") { event.preventDefault(); input.blur(); }
        if (event.key === "Escape") { input.value = String(state.appSwitcher.configuration[key]); input.blur(); }
      } });
    const step = (amount) => {
      const value = Number.isFinite(input.valueAsNumber) ? input.valueAsNumber : state.appSwitcher.configuration[key];
      input.value = String(Math.max(min, Math.min(max, Math.round(value) + amount)));
      commit();
    };
    return el("div", { class: "number-stepper" }, [input, el("div", { class: "number-stepper-buttons" }, [
      el("button", { type: "button", text: "+", "aria-label": "Increase " + label.toLowerCase(),
        onpointerdown: (event) => event.preventDefault(), onclick: () => step(1) }),
      el("button", { type: "button", text: "−", "aria-label": "Decrease " + label.toLowerCase(),
        onpointerdown: (event) => event.preventDefault(), onclick: () => step(-1) }),
    ])]);
  }
  function switcherToggle(key) {
    return toggle(state.appSwitcher.configuration[key], (value) => switcherRequest("settings.set", {
      key: "appSwitcher", value: { ...state.appSwitcher.configuration, [key]: value },
    }));
  }
  function switcherHotkeyControls() {
    const switcher = state.appSwitcher;
    const pill = button(switcher.hotkeyDisplayName || "Record hotkey", async () => {
      try {
        const value = await recordHotkey(pill);
        if (value) await switcherRequest("settings.set", { key: "appSwitcherHotkey", value: { keyCode: value.keyCode, modifiers: value.modifiers } });
      } catch (error) { switcherError = error.message || String(error); render(); }
    });
    return [pill, switcher.hotkey ? button("Clear", () => switcherRequest("settings.set", { key: "appSwitcherHotkey", value: null })) : null];
  }

  function panelHotkeyControls() {
    const hotkey = state.shortcuts.panelHotkey;
    const pill = el("button", {
      class: "pill" + (hotkey ? "" : " empty"),
      text: hotkey ? state.shortcuts.panelHotkeyDisplayName : "Record Hotkey",
      onclick: async () => {
        try {
          const recorded = await recordHotkey(pill);
          if (!recorded) return;
          panelConflict = await request("settings.set", {
            key: "shortcutPanelHotkey",
            value: { keyCode: recorded.keyCode, modifiers: recorded.modifiers },
          });
          render();
        } catch (error) {
          report(error);
        }
      },
    });
    if (!hotkey) return [pill];
    return [pill, button("Clear", () => {
      panelConflict = null;
      request("settings.set", { key: "shortcutPanelHotkey", value: null }).catch(report);
    })];
  }

  /** Shown at the top of a feature Page while Accessibility access is missing. */
  function permissionGate() {
    if (state.permissions.accessibilityGranted) return null;
    return el("div", { class: "banner" }, [
      symbolElement("exclamationmark.triangle.fill", 14),
      el("div", { class: "row-body" }, [
        el("strong", { text: controlPermissionName() + " is off" }),
        el("span", { text: "This feature stays inactive until macOS allows it." }),
      ]),
      button("Set Up…", () => show("permissions")),
    ]);
  }

  function controlPermissionName() { return menu3.permissions.controlName(state); }

  function touchDiagnostic() {
    if (!state.diagnostics.touch) return null;
    return el("div", { class: "row" }, [
      el("p", { class: "note warn" }, [symbolElement("exclamationmark.triangle.fill", 13), state.diagnostics.touch]),
    ]);
  }

  /**
   * The hotkey pill: click to record, and (when clearing is allowed) a Clear
   * link beside it. `apply` receives the recorded KeyShortcut or null.
   */
  function hotkeyPill(shortcut, displayName, apply, options) {
    const settings = options || {};
    const pill = el("button", {
      class: "pill" + (shortcut ? "" : " empty"),
      text: shortcut ? displayName : "Record Hotkey",
      onclick: async () => {
        try {
          const recorded = await recordHotkey(pill);
          if (recorded) apply(recorded);
        } catch (error) {
          report(error);
        }
      },
    });
    if (!shortcut || !settings.clearable) return [pill];
    return [pill, button("Clear", () => apply(null))];
  }

  /**
   * The one action picker, for everything assignable: a keyboard chord, a
   * built-in action, a website, a file or folder, or a saved script shortcut.
   * There is no "None": a Feature's own switch turns its action off, and an
   * unrecorded chord runs nothing. `apply` gets every action field, so a caller
   * stores them under its own saved names. `state.builtInActions` is the list
   * of built-in actions, so a new one needs nothing here.
   */
  function actionPicker(current, apply, options) {
    const settings = options || {};
    const choose = (fields) => apply({ builtInAction: null, keyboardShortcut: null, scriptShortcutID: null, openTarget: null, ...fields });
    const selected = current.builtInAction ? "builtIn:" + current.builtInAction
      : current.scriptShortcutID ? "script:" + current.scriptShortcutID
      : current.openTarget ? current.openTarget.kind : "keyboard";
    const parts = selected !== "keyboard" ? [] : hotkeyPill(current.keyboardShortcut,
      current.keyboardDisplayName || current.keyboardShortcut?.displayName,
      (hotkey) => choose({ keyboardShortcut: hotkey }), { clearable: settings.clearable });
    const scripts = state.shortcuts.items.map((item) => ["script:" + item.id, item.name]);
    const missing = current.scriptShortcutID && !scripts.some(([value]) => value === selected);
    const select = el("select", {
      "aria-label": settings.label || "Action",
      onchange: (event) => {
        const value = event.target.value;
        if (value === "keyboard") choose({ keyboardShortcut: current.keyboardShortcut || null });
        else if (value === "website" || value === "file") choose({ openTarget: { kind: value, destination: "" } });
        else if (value.startsWith("builtIn:")) choose({ builtInAction: value.slice(8) });
        else choose({ scriptShortcutID: value.slice(7) });
      },
    }, [
      el("option", { value: "keyboard", text: "Keyboard Shortcut" }),
      ...state.builtInActions.map((action) => el("option", { value: "builtIn:" + action.id, text: action.title })),
      el("option", { value: "website", text: "Open website" }),
      el("option", { value: "file", text: "Open file or folder" }),
      scripts.length || missing ? el("hr") : null,
      ...scripts.map(([value, text]) => el("option", { value, text })),
      missing ? el("option", { value: selected, text: "Unavailable shortcut" }) : null,
    ]);
    select.value = selected;
    parts.push(select);
    return parts;
  }

  /**
   * The address or path under a picker set to open something, or null. `live`
   * stores each keystroke without a redraw, for a page's own draft; otherwise
   * it stores on leaving the field. `data-keep-draft` holds off a State
   * Snapshot's redraw while it has the focus.
   */
  function actionDestination(current, apply, options) {
    const target = current.openTarget;
    if (!target) return null;
    const settings = options || {};
    const website = target.kind === "website";
    const send = (destination) => apply({ builtInAction: null, keyboardShortcut: null, scriptShortcutID: null, openTarget: { kind: target.kind, destination } });
    const input = el("input", {
      type: "text", spellcheck: "false", autocapitalize: "off", maxlength: 4096, "data-keep-draft": "true",
      "aria-label": (settings.label || "Action") + " destination",
      placeholder: website ? "https://example.com" : "/Users/you/Documents",
      value: target.destination,
      [settings.live ? "oninput" : "onchange"]: (event) => send(event.target.value.trim()),
    });
    return el("div", { class: "action-destination" }, [
      input,
      website ? null : button("Browse…", () => request("actions.chooseFile").then((path) => {
        if (!path) return;
        send(path);
        if (settings.live) render();
      }).catch(settings.onError || report)),
    ]);
  }

  /**
   * A tab strip and its panels. `tabs` is a list of [id, label, children]; the
   * chosen tab outlives a redraw. `notice` sits between the strip and the panels.
   */
  /** Switches a tabbed Page to one of its tabs, from a control on another tab. */
  function selectPageTab(name, id) {
    selectedTabs[name] = id;
    render();
    document.getElementById("content").scrollTop = 0;
  }

  function pageTabs(name, label, tabs, notice) {
    const selected = tabs.some(([id]) => id === selectedTabs[name]) ? selectedTabs[name] : tabs[0][0];
    function selectTab(id, focus = false) {
      selectedTabs[name] = id;
      render();
      if (focus) document.getElementById(name + "-tab-" + id)?.focus();
    }
    return [
      el("div", { class: "segmented page-tabs", role: "tablist", "aria-label": label }, tabs.map(([id, title], index) =>
        el("button", { id: name + "-tab-" + id, text: title, role: "tab", tabindex: selected === id ? 0 : -1,
          "aria-selected": String(selected === id), "aria-pressed": String(selected === id), "aria-controls": name + "-panel-" + id,
          onclick: () => selectTab(id, true),
          onkeydown: (event) => {
            let next;
            if (event.key === "ArrowRight") next = (index + 1) % tabs.length;
            else if (event.key === "ArrowLeft") next = (index + tabs.length - 1) % tabs.length;
            else if (event.key === "Home") next = 0;
            else if (event.key === "End") next = tabs.length - 1;
            else return;
            event.preventDefault(); selectTab(tabs[next][0], true);
          } }))),
      notice || null,
      ...tabs.map(([id, , children]) => el("div", { id: name + "-panel-" + id, role: "tabpanel", "aria-labelledby": name + "-tab-" + id,
        hidden: selected !== id }, children)),
    ].filter(Boolean);
  }

  // --- hot corners ---------------------------------------------------------

  /** What a corner is set to run, in words. */
  function actionSummary(current) {
    if (current.builtInAction) return state.builtInActions.find((action) => action.id === current.builtInAction)?.title || current.builtInAction;
    if (current.scriptShortcutID) {
      const script = state.shortcuts.items.find((item) => item.id === current.scriptShortcutID);
      return script ? script.name : "A shortcut that no longer exists";
    }
    if (current.openTarget) return current.openTarget.destination || (current.openTarget.kind === "website" ? "A website, once it has an address" : "A file or folder, once it is chosen");
    if (current.keyboardShortcut) return current.keyboardDisplayName;
    return "Nothing yet";
  }

  /**
   * A drawing of one screen with a target in each corner. The corners sit where
   * they sit on a display, so picking one is a matter of pointing at it rather
   * than reading down a list of four identical rows.
   */
  function cornerMap() {
    const classes = {
      topLeft: "top-left", topRight: "top-right",
      bottomLeft: "bottom-left", bottomRight: "bottom-right",
    };
    return el("div", { class: "corner-map" }, [
      el("div", { class: "map-menubar", "aria-hidden": "true" }, [
        symbolElement("apple.logo", 9), el("span", { text: "ArfanMenu3" }),
        el("span", { class: "map-status", text: "•••  ▰" }),
      ]),
      el("div", { class: "map-dock " + (state.dockPosition || "bottom"), "aria-hidden": "true" },
        Array.from({ length: 6 }, () => el("span", { class: "map-dock-icon" }))),
      ...state.hotCorners.map((corner) => {
        const className = ["corner-target", classes[corner.position]];
        if (corner.enabled) className.push("set"); else className.push("empty");
        if (liveCorner === corner.position) className.push("hot");
        const enabledSwitch = toggle(corner.enabled, (enabled) => updateCorner(corner.id, { enabled }));
        enabledSwitch.setAttribute("aria-label", "Enable " + corner.title.toLowerCase() + " hot corner");
        return el("div", {
          class: className.join(" "),
          "aria-pressed": String(corner.id === selectedCorner),
        }, [
          el("button", {
            class: "corner-select",
            "aria-pressed": String(corner.id === selectedCorner),
            onclick: () => { selectedCorner = corner.id; render(); },
          }, [
            el("span", { class: "corner-name" }, [symbolElement(corner.symbol, 11), corner.title]),
            el("span", { class: "corner-action", text: actionSummary(corner) }),
          ]),
          enabledSwitch,
        ]);
      }),
    ]);
  }

  // --- function keys -------------------------------------------------------

  function functionKeyRows() {
    return state.functionKeys.keys.flatMap((key) => {
      const apply = (change) => updateFunctionKey(key.id, change);
      const warning = key.conflict || key.systemConflict;
      const enabledSwitch = toggle(key.enabled, (enabled) => apply({ enabled }));
      enabledSwitch.setAttribute("aria-label", "Enable " + key.title);
      return [el("div", { class: "row" + (key.enabled ? "" : " disabled") }, [
        el("div", { class: "row-body" }, [
          el("strong", { text: key.title }),
          key.conflict ? el("span", { text: key.conflict }) : null,
          key.systemConflict ? el("span", { text: key.systemConflict }) : null,
          key.chords ? el("span", { text: key.chords }) : null,
        ]),
        el("div", { class: "row-actions" }, [
          warning ? symbolElement("exclamationmark.triangle.fill", 13) : null,
          ...actionPicker(key, apply, { label: key.title + " action" }),
          enabledSwitch,
        ]),
      ]), actionDestination(key, apply, { label: key.title })];
    });
  }

  function functionKeysTab() {
    const standard = state.functionKeys.standard;
    const fnIsSuperKey = state.settings.superKeyEnabled && state.settings.superKeyTrigger === "fn";
    return [
      functionKeyNotice ? el("p", { class: "note warn", role: "alert", text: functionKeyNotice }) : null,
      card("Function keys", functionKeyRows(),
        "A key that is off keeps its normal behavior. An action runs for the key alone, so ⌘F5 and other chords stay free, and the front app does not see the key. macOS hides keys from every app in password fields, so actions do not run there."),
      card("How macOS sends these keys", [
        row("Standard function keys", standard
          ? "On. Press a key alone to run its action. Hold Fn for brightness, sound and the rest of the top row."
          : "Off. The top row does brightness and sound, so hold Fn with a key to run its action. To run it without Fn, turn on “Use F1, F2, etc. keys as standard function keys” under Keyboard Shortcuts › Function Keys.", [
          button("Open Keyboard Settings", () => request("permissions.openKeyboard").catch(report)),
        ]),
        !standard && fnIsSuperKey ? el("p", { class: "note warn", text: "Fn is your SuperKey, so Fn with a function key is a Hyper chord and runs no action. Use Caps Lock as the activation key, or turn on standard function keys." }) : null,
        standard ? null : row("Use the brightness and sound keys too", "Runs the action on F1, F2 and F7–F12 from the key in that place, without Fn, instead of what the key normally does. A key that is off is left alone. Dedicated sound or media keys on another keyboard count too.", [
          toggle(state.settings.functionKeysCaptureTopRow, (value) => set("functionKeysCaptureTopRow", value)),
        ]),
      ], standard ? null : "F3 to F6 need Fn: macOS does not report what those keys do in a form ArfanMenu3 can match."),
    ];
  }

  // --- pages ---------------------------------------------------------------

  const pages = {
    home(page) {
      const permissions = state.permissions;
      const granted = permissions.accessibilityGranted;
      const waiting = (permissions.waitingForRelaunch || []).length > 0;
      const summary = waiting
        ? ["Restart to finish", "A permission you allowed starts working after a restart."]
        : !granted
          ? [controlPermissionName() + " is off", "Most features stay off until macOS allows ArfanMenu3 to control your Mac."]
          : !permissions.screenRecordingGranted
            ? ["Ready", "Screen recording, for Screenshots and window previews, is still off."]
            : ["All set", "macOS allows everything ArfanMenu3 uses."];
      return [
        header(page),
        card("Permissions", [
          row(summary[0], summary[1], [
            granted && !waiting ? el("p", { class: "note good" }, [symbolElement("checkmark.circle.fill", 13), "Allowed"]) : null,
            button(granted && !waiting ? "Review" : "Set Up…", () => show("permissions"), granted && !waiting ? "" : "primary"),
          ]),
          state.diagnostics.secureInput
            ? el("p", { class: "note warn", role: "alert", text: state.diagnostics.secureInput }) : null,
        ], "ArfanMenu3 runs entirely on your Mac. Nothing is sent anywhere."),
        card("Features", [
          row("MiddleClick", "A stationary three-finger press acts as a middle click.", [
            toggle(state.settings.middleClickEnabled, (value) => set("middleClickEnabled", value)),
          ]),
          row("SuperKey", "Hold Caps Lock for ⌃⌥⇧⌘.", [
            toggle(state.settings.superKeyEnabled, (value) => set("superKeyEnabled", value)),
          ]),
          row("DockClick", "Click the active app’s Dock icon to cycle its windows.", [
            toggle(state.settings.dockClickEnabled, (value) => set("dockClickEnabled", value)),
          ]),
        ]),
        card("Startup", [
          row("Open Window at startup", "Show the app Window when ArfanMenu3 starts. Turn off to start in the menu bar.", [
            toggle(state.settings.openWindowAtStartup, (value) => set("openWindowAtStartup", value)),
          ]),
          row("Open ArfanMenu3 at login", "ArfanMenu3 starts automatically when you log in.", [
            toggle(state.settings.launchAtLogin, (value) => set("launchAtLogin", value)),
          ]),
          el("div", { class: "row stacked" }, [
            el("div", { class: "row-body" }, [
              el("strong", { text: "Dock icon" }),
              el("span", { text: "When ArfanMenu3 shows in the Dock and ⌘Tab." }),
            ]),
            dockIconChoices(),
          ]),
        ]),
      ];
    },

    menuBarItems(page) {
      return [header(page), ...window.renderMenuBarItems(state, { card, row, button, render, actionPicker, actionDestination, pageTabs })];
    },

    appPalette(page) {
      return window.renderAppPalette(state, { currentPalette: () => state.appPalette.settings, card, row, button, render, pageTabs, appListRow, header, page, selectTab: selectPageTab, transferLink,
        chooseTab: (name, id) => { selectedTabs[name] = id; } });
    },

    appSwitcher(page) {
      const switcher = state.appSwitcher;
      const { edge, alignment } = switcher.configuration;
      const [startEdge, endEdge] = edge === "left" || edge === "right" ? ["top", "bottom"] : ["left", "right"];
      const distanceRow = (side, key) => {
        const label = `Distance from ${side} edge`;
        return row(label, `Space between the switcher and the ${side} edge (0–64 points).`, [switcherNumber(label, key, 0, 64)]);
      };
      const displays = [["main", "Main display"], ...switcher.displays.map((d) => [d.id, d.name])];
      if (!displays.some(([id]) => id === switcher.configuration.displayID)) displays.push([switcher.configuration.displayID, "Disconnected display (using main)"]);
      const clickActions = [["menu", "Open menu"], ["newWindow", "New window"], ["hide", "Hide app"], ["quit", "Quit app"], ["activate", "Activate one window"], ["activateOrCycle", "Activate one window, then cycle"], ["showAllOrCycle", "Show all windows, then cycle"], ["showAll", "Show all windows"], ["reveal", "Reveal in Finder"], ["none", "Do nothing"]];
      const listAction = (app, action) => switcherRequest("appSwitcher.list", { bundleID: app.bundleID, action });
      const clickTypes = [["singleClickAction", "Single-click"], ["doubleClickAction", "Double-click"], ["middleClickAction", "Middle-click"], ["rightClickAction", "Right-click"]];
      const exceptions = switcher.configuration.clickExceptions || [];
      /** Read at event time: the page is not redrawn for every change to the running apps or a quick second edit. */
      const currentExceptions = () => state.appSwitcher.configuration.clickExceptions || [];
      const saveExceptions = (list) => switcherRequest("settings.set", { key: "appSwitcher", value: { ...state.appSwitcher.configuration, clickExceptions: list } });
      /** The same notes as the global rows, for an exception that picks an action needing Accessibility. */
      const exceptionNote = (action) => action === "newWindow" ? "New window uses the app’s standard shortcut and needs Accessibility for running apps."
        : action === "activateOrCycle" || action === "showAllOrCycle" ? "Cycling when already active needs Accessibility." : "";
      /** "Use default" leaves the click out of the exception, so it follows the global setting. */
      const exceptionChoice = (exception, key, label) => el("select", { "aria-label": label + " action for " + exception.name, onchange: (event) => {
        const value = event.target.value;
        saveExceptions(currentExceptions().map((entry) => {
          if (entry.bundleID !== exception.bundleID) return entry;
          const { [key]: _, ...rest } = entry;
          return value === "default" ? rest : { ...rest, [key]: value };
        }));
      } }, [["default", "Use default (" + (clickActions.find(([id]) => id === switcher.configuration[key])?.[1] || "Do nothing") + ")"], ...clickActions]
        .map(([value, title]) => el("option", { value, text: title, selected: value === (exception[key] || "default") })));
      const exceptionCard = (exception) => card(null, [
        appListRow(exception, exception.bundleID + " · " + ((changed) => changed ? changed + (changed === 1 ? " click" : " clicks") + " changed" : "All clicks use default")(clickTypes.filter(([key]) => exception[key]).length), [
          button("Remove", () => saveExceptions(currentExceptions().filter((entry) => entry.bundleID !== exception.bundleID)))]),
        ...clickTypes.map(([key, label]) => row(label, exception[key] ? exceptionNote(exception[key]) || "Used instead of the global " + label.toLowerCase() + "." : "Follows the global " + label.toLowerCase() + ".",
          [exceptionChoice(exception, key, label)])),
      ]);
      // Keys while the center switcher is open. Key codes are the Mac's (US layout names);
      // CenterKeyAction.allowedKeys in AppSwitcherModels.swift is the same list.
      const centerKeys = [[0, "A"], [11, "B"], [8, "C"], [2, "D"], [14, "E"], [3, "F"], [5, "G"], [4, "H"], [34, "I"], [38, "J"], [40, "K"], [37, "L"], [46, "M"],
        [45, "N"], [31, "O"], [35, "P"], [12, "Q"], [15, "R"], [1, "S"], [17, "T"], [32, "U"], [9, "V"], [13, "W"], [7, "X"], [16, "Y"], [6, "Z"],
        [29, "0"], [18, "1"], [19, "2"], [20, "3"], [21, "4"], [23, "5"], [22, "6"], [26, "7"], [28, "8"], [25, "9"],
        [27, "-"], [24, "="], [33, "["], [30, "]"], [42, "\\"], [41, ";"], [39, "'"], [43, ","], [47, "."], [44, "/"], [49, "Space"], [51, "Delete"]];
      const centerKeyActions = [["quit", "Quit app"], ["forceQuit", "Force quit app"], ["hide", "Hide app"], ["closeWindow", "Close window"], ["minimizeWindow", "Minimize window"]];
      const currentKeyActions = () => state.appSwitcher.configuration.centerKeyActions || [];
      const saveKeyActions = (list) => switcherRequest("settings.set", { key: "appSwitcher", value: { ...state.appSwitcher.configuration, centerKeyActions: list } });
      const keyName = (code) => centerKeys.find(([key]) => key === code)?.[1] || "Key " + code;
      const holdKey = { option: "⌥", control: "⌃", command: "⌘" }[switcher.configuration.centerModifier] || "⌥";
      const keyActionRow = (entry, index) => row(holdKey + " " + keyName(entry.keyCode), entry.action === "closeWindow" || entry.action === "minimizeWindow"
          ? "Acts on the highlighted window, or the app’s front window when none is highlighted. Needs Accessibility." : "Acts on the highlighted app.", [
        el("select", { "aria-label": "Key " + (index + 1), onchange: (event) => saveKeyActions(currentKeyActions().map((item, i) => i === index ? { ...item, keyCode: Number(event.target.value) } : item)) },
          centerKeys.map(([code, name]) => el("option", { value: code, text: name, selected: code === entry.keyCode,
            disabled: code !== entry.keyCode && currentKeyActions().some((item) => item.keyCode === code) }))),
        el("select", { "aria-label": "Action for " + keyName(entry.keyCode), onchange: (event) => saveKeyActions(currentKeyActions().map((item, i) => i === index ? { ...item, action: event.target.value } : item)) },
          centerKeyActions.map(([value, title]) => el("option", { value, text: title, selected: value === entry.action }))),
        button("Remove", () => saveKeyActions(currentKeyActions().filter((_, i) => i !== index))),
      ]);
      function addKeyAction() {
        const used = new Set(currentKeyActions().map((item) => item.keyCode));
        const free = centerKeys.find(([code]) => !used.has(code));
        if (free) saveKeyActions([...currentKeyActions(), { keyCode: free[0], action: "hide" }]);
      }
      /** Running apps first, then any app chosen from a file panel. */
      async function addException(event) {
        const listed = new Set(currentExceptions().map((entry) => entry.bundleID.toLowerCase()));
        const running = state.appSwitcher.items.filter((app) => app.pid && !listed.has(app.bundleID.toLowerCase()))
          .sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true }));
        const chosen = await window.menu3.contextMenu(event, [
          ...running.map((app) => ({ id: "app:" + app.bundleID, title: app.name })),
          ...(running.length ? [{ separator: true }] : []),
          { id: "choose", title: "Choose from Applications…" },
        ]).catch(report);
        if (chosen === "choose") switcherRequest("appSwitcher.addClickException", {});
        else if (chosen?.startsWith("app:")) {
          const app = running.find((entry) => "app:" + entry.bundleID === chosen);
          if (app) switcherRequest("appSwitcher.addClickException", { bundleID: app.bundleID, name: app.name });
        }
      }
      const groups = { general: [
        card("App Switcher", [
          row("Enable App Switcher", "Show running apps and pinned launchers.", [toggle(state.settings.appSwitcherEnabled, (on) => set("appSwitcherEnabled", on))]),
          row("Visibility", "Persistent stays open. Auto-hide appears at the screen edge. On-demand opens when summoned.", [
            switcherChoice("Visibility", "mode", [["persistent", "Persistent"], ["autoHide", "Auto-hide"], ["onDemand", "On-demand"]])]),
          row("Auto-show delay", "Wait before showing at the screen edge (0–5000 ms). Zero shows immediately.", [switcherNumber("Auto-show delay in milliseconds", "autoShowDelay", 0, 5000)]),
          row("Auto-hide delay", "Wait before hiding after the pointer leaves (0–5000 ms). Zero hides immediately.", [switcherNumber("Auto-hide delay in milliseconds", "autoHideDelay", 0, 5000)]),
          row("Hotkey", "Shows or hides the switcher without changing its visibility mode.", switcherHotkeyControls()),
          !state.permissions.accessibilityGranted && switcher.hotkey ? el("p", { class: "note warn", text: "The global hotkey needs Accessibility permission. Mouse switching and the Menu Panel still work." }) : null,
          row("Show or hide", "Enable App Switcher first, then use this button or the Menu Panel.", [
            el("button", { class: "btn", text: "Show/Hide App Switcher", disabled: !state.settings.appSwitcherEnabled,
              onclick: () => switcherRequest("appSwitcher.toggle") })]),
        ]),
      ], clicks: [
        card("Icon clicks", [
          row("Single-click", "Activate one or all windows; cycling when already active needs Accessibility.", [switcherChoice("Single-click action", "singleClickAction", clickActions)]),
          row("Double-click", "Defaults to Do nothing. Choose New window to use the app’s standard shortcut.", [switcherChoice("Double-click action", "doubleClickAction", clickActions)]),
          row("Middle-click", "New window uses the app’s standard shortcut and needs Accessibility for running apps.", [switcherChoice("Middle-click action", "middleClickAction", clickActions)]),
          row("Right-click", "Choose what happens when you right-click an app icon.", [switcherChoice("Right-click action", "rightClickAction", clickActions)]),
        ]),
        card("Exceptions", [
          row("Add app", "Give an app its own clicks. Each click starts on Use default, which follows the settings above.", [
            el("button", { class: "btn", text: "Add app…", disabled: exceptions.length >= 100, onclick: addException })]),
        ], exceptions.length ? "Apps are matched by their bundle identifier, so a renamed app keeps its clicks." : "No exceptions. Every app uses the clicks above."),
        ...exceptions.map(exceptionCard),
        card("Window order", [
          state.settings.windowCycleOrderShared
            ? sharedWindowOrderRow("Windows at the top of an app’s menu, and clicking an icon to step through them, go")
            : row("Sort windows", "Order of windows at the top of an app’s menu, and of clicking an icon to step through them. Kept until a window moves; new windows go last.", [switcherChoice("Sort windows", "windowSort", OWN_WINDOW_ORDERS)]),
          row("Window names", "How much of each window’s title the menu shows. File or page name drops the app, profile and folder, such as “ - Google Chrome - Arfan” or “ — cf4”. Folder, project or profile keeps the folder an editor like Cursor shows after the file, or a browser's profile, such as “Arfan”; without one it shows the file or page name.", [switcherChoice("Window names", "windowNames", [["full", "Full title"], ["file", "File or page name"], ["folder", "Folder, project or profile"]])]),
          row("Full-screen windows", "Cycling also goes to the app’s full-screen windows, switching to their Space. From a full-screen window it goes on to the app’s other windows.", [switcherToggle("cycleFullScreen")]),
        ], "Cycling starts in this order and keeps a stable sequence while switching windows. Window access needs Accessibility."),
      ], appearance: [
        card("Placement", [
          row("Display", "One switcher on the selected display.", [switcherChoice("Display", "displayID", displays)]),
          row("Edge", "Left and right are vertical; top and bottom are horizontal.", [switcherChoice("Edge", "edge", [["left", "Left"], ["right", "Right"], ["top", "Top"], ["bottom", "Bottom"]])]),
          row("Alignment", "Start means top on the left and right edges, and left on the top and bottom.", [switcherChoice("Alignment", "alignment", [["start", "Start"], ["center", "Center"], ["end", "End"]])]),
          distanceRow(edge, "margin"),
          alignment === "center"
            ? row(`Minimum ${startEdge} and ${endEdge} gaps`, "Keep this much space at both ends when the centered switcher fills up (0–64 points).",
                [switcherNumber(`Minimum ${startEdge} and ${endEdge} gaps`, "alignmentMargin", 0, 64)])
            : distanceRow(alignment === "end" ? endEdge : startEdge, "alignmentMargin"),
        ]),
        card("Appearance", [
          row("Appearance", "Independent of the Window’s theme. System follows macOS.", [switcherChoice("Switcher appearance", "appearance", [["system", "System"], ["light", "Light"], ["dark", "Dark"]])]),
          row("Background", "A native translucent material, or your saved image.", [switcherBackgroundChoice()]),
          switcherBackgroundRow(),
          row("Running indicator", "Show a dot below running apps.", [switcherToggle("showRunningIndicator")]),
          row("Pinned separator", "Separate pinned apps from other running apps.", [switcherToggle("showPinnedSeparator")]),
          row("App count", "Show the total number of apps in the switcher.", [switcherToggle("showAppCount")]),
          row("Active app indicator", "Highlight the app currently in front.", [switcherToggle("showActiveIndicator")]),
          row("Icon size", "Choose a preset or enter a custom size (24–96 points).", [
            ...[[32, "Small"], [48, "Medium"], [64, "Large"]].map(([size, label]) =>
              el("button", { class: "btn", text: label, "aria-pressed": String(switcher.configuration.iconSize === size),
                onclick: () => switcherRequest("settings.set", { key: "appSwitcher", value: { ...state.appSwitcher.configuration, iconSize: size } }) })),
            switcherNumber("Custom icon size", "iconSize", 24, 96)]),
          row("Icon gap", "Space between neighboring icons (0–24 points).", [switcherNumber("Icon gap", "spacing", 0, 24)]),
          row("Inner padding", "Space between icons and the switcher’s border on all sides (0–64 points).", [switcherNumber("Inner padding", "padding", 0, 64)]),
        ], "A long App Switcher scrolls. Appearance and background apply only to App Switcher."),
        card("Hover usage", [
          row("RAM", "Current memory footprint.", [switcherToggle("hoverRAM")]),
          row("CPU", "100% means one CPU core; multi-core use can exceed 100%.", [switcherToggle("hoverCPU")]),
          row("Disk activity", "Read and write bytes per second, not storage space.", [switcherToggle("hoverDisk")]),
          row("Network activity", "TCP and UDP bytes received and sent per second.", [switcherToggle("hoverNetwork")]),
        ], "Off by default. Updates about every two seconds while a hover label is visible. Includes the app and its child processes; detached helpers may be excluded. Unavailable counters are labelled."),
      ], apps: [
        card("App order", [
          row("Sort apps", "Pinned apps keep their saved order at the beginning.", [switcherChoice("Sort apps", "sort", [["name", "Name"], ["recent", "Recently used"], ["launch", "Launch order"]])]),
          row("Reverse order", "Reverses the unpinned apps only.", [switcherToggle("reverseSort")]),
        ], "Recently used is tracked while App Switcher is enabled. Launch order starts with the oldest running app."),
        sortableCard(card("Pinned apps", [
          row("Add apps", "Pins stay visible when apps are closed. Pinned apps appear first. Drag pins here or in the switcher to reorder them.", [
            el("button", { class: "btn", text: "Sort by name", disabled: switcher.pins.length < 2, onclick: () => switcherRequest("appSwitcher.sortPins") }),
            button("Pin apps…", () => switcherRequest("appSwitcher.choose", { excluding: false }))]),
          ...switcher.pins.map((app, index) => appListRow(app, app.bundleID + (switcher.exclusions.some((x) => x.bundleID.toLowerCase() === app.bundleID.toLowerCase()) ? " · excluded" : ""), [
            el("button", { class: "btn", text: "↑", "aria-label": "Move " + app.name + " up", disabled: index === 0, onclick: () => listAction(app, "up") }),
            el("button", { class: "btn", text: "↓", "aria-label": "Move " + app.name + " down", disabled: index === switcher.pins.length - 1, onclick: () => listAction(app, "down") }),
            button("Unpin", () => listAction(app, "unpin")),
          ], app.bundleID)),
        ]), switcher.pins.map((app) => app.bundleID), (bundleID, index) => switcherRequest("appSwitcher.movePin", { bundleID, index })),
        card("Excluded apps", [
          row("Exclude apps", "Excluded apps stay hidden even if pinned. Restoring an app keeps its saved pin.", [button("Exclude apps…", () => switcherRequest("appSwitcher.choose", { excluding: true }))]),
          ...switcher.exclusions.map((app) => row(app.name, app.bundleID, [button("Restore", () => listAction(app, "unexclude"))])),
        ]),
      ], center: [
        card("Center switcher", [
          row("Center switcher", "Hold a key and press Tab to see your open apps, large, in the middle of the screen, like ⌘Tab. Works even when Enable App Switcher is off.", [switcherToggle("centerEnabled")]),
          row("Hold key", "The key you hold down while pressing Tab. Command takes over macOS’s own ⌘Tab switcher while this is on, and gives it back when you turn this off or quit ArfanMenu3.",
            [switcherChoice("Hold key", "centerModifier", [["option", "Option (⌥Tab)"], ["control", "Control (⌃Tab)"], ["command", "Command (⌘Tab)"]])]),
          row("App icon size", "How big each app icon is (48–160 points). Icons shrink to fit when many apps are open.", [switcherNumber("Center switcher icon size", "centerIconSize", 48, 160)]),
          row("Show windows", "Show the highlighted app’s windows under the icons, and use the ` key (above Tab) to move through them. Window pictures need Screen Recording permission; without it you see window names only. With Command as the hold key, this also takes over ⌘` from Window cycling.", [switcherToggle("centerShowWindows")]),
          row("Show windows as", "Previews show a picture of each window with its name. Text list shows names only, in compact rows.",
            [switcherChoice("Show windows as", "centerWindowStyle", [["previews", "Previews"], ["list", "Text list"]])]),
          row("Windows shown", "Just the highlighted app’s windows, or every app’s. With Every app, a text list goes in a column under each app’s icon (when the columns would be too narrow for the screen, it shows the highlighted app’s list instead), and previews go in one row grouped by app.",
            [switcherChoice("Windows shown", "centerWindowScope", [["selected", "Highlighted app only"], ["all", "Every app"]])]),
          row("` goes through every app’s windows", "Holding the key, ` goes on from the last window of one app to the first window of the next, so you can reach any window. Off, it stays within the highlighted app. Only applies when Windows shown is Every app.", [switcherToggle("centerCycleAllWindows")]),
          row("Stop at the end while holding Tab", "Holding Tab down moves through the apps and stops at the last one, instead of starting over from the first. Shift-Tab, ← and → stop at their end the same way. Let go of Tab and press it again to go round to the start.", [switcherToggle("centerStopAtEnd")]),
          row("Window size", "How wide each window preview is (120–320 points). Has no effect with Text list.", [switcherNumber("Center switcher window size", "centerWindowSize", 120, 320)]),
          state.diagnostics.secureInput
            ? el("p", { class: "note warn", role: "alert", text: state.diagnostics.secureInput }) : null,
          switcher.configuration.centerEnabled && state.diagnostics.centerSwitcher
            ? el("p", { class: "note warn", role: "alert", text: state.diagnostics.centerSwitcher })
            : switcher.configuration.centerEnabled && !state.permissions.accessibilityGranted
              ? el("p", { class: "note warn", text: "The center switcher needs Accessibility permission to see the Tab key. Grant it on the Home Page." }) : null,
        ], "Keep holding the key: Tab or → moves to the next app, Shift-Tab or ← to the one before. ` (the key above Tab) moves through the highlighted app’s windows, in the order set under Clicks & windows › Window order › Sort windows, Shift-` goes back, and ↓ and ↑ move between the apps and the windows. Let go, or press Return, to switch to the highlighted window or app. Esc closes without switching. You can also click an app or a window. Hold key and ` with nothing open starts on the front app’s next window, like ⌘`. It shows the same apps, in the same order, as App Switcher (pins, exclusions and sorting included), on the screen with the pointer, in this Page’s appearance and background. It opens on the app in front, with its active window highlighted."),
        card("Keys while it’s open", [
          ...currentKeyActions().map(keyActionRow),
          currentKeyActions().length ? null : el("p", { class: "note", text: "No keys yet. Add one to quit, hide or close from the switcher." }),
          row("Add key", "A key to press while you hold " + holdKey + ", as ⌘Tab’s Q and H. The switcher stays open on the changed row.", [
            el("button", { class: "btn", text: "Add key", disabled: currentKeyActions().length >= 20, onclick: addKeyAction })]),
          !state.permissions.accessibilityGranted && currentKeyActions().some((item) => item.action === "closeWindow" || item.action === "minimizeWindow")
            ? el("p", { class: "note warn", text: "Close window and Minimize window need Accessibility permission. Grant it on the Home Page." }) : null,
        ], "Hold " + holdKey + ", press Tab to highlight an app, then press a key below. Tab, `, the arrows, Return and Escape keep their jobs, so they are not offered."),
      ] };
      return [header(page),
        ...pageTabs("switcher", "App Switcher settings", [["general", "General", groups.general], ["clicks", "Clicks & windows", groups.clicks],
          ["appearance", "Appearance", groups.appearance], ["apps", "Apps", groups.apps], ["center", "Center switcher", groups.center]],
          switcherError ? el("p", { class: "note warn", role: "alert", text: switcherError }) : null),
      ];
    },
    extras(page) {
      return [
        header(page),
        card("Sleep", [
          row("Keep awake", "Prevent automatic Mac and display sleep until turned off. Stays on across launches.", [
            toggle(state.settings.keepAwakeEnabled, value => set("keepAwakeEnabled", value)),
          ]),
          row("Session", null, [menu3.keepAwakeStatus()]),
          row("Menu Bar Icon color", "Shown while Keep awake is running.", [
            el("select", { "aria-label": "Keep awake icon color", onchange: event => set("keepAwakeColor", event.target.value) },
              [["amber", "Amber"], ["orange", "Orange"], ["green", "Green"], ["blue", "Blue"], ["purple", "Purple"]]
                .map(([value, title]) => el("option", { value, text: title, selected: state.settings.keepAwakeColor === value }))),
          ]),
        ], "Does not override closing the lid, choosing Sleep, or low-battery protections. Uses more power while on."),
        card("Appearance", [
          row("Theme", "Applies to the Window, Popover, and Quick Panel.", [
            el("div", { class: "segmented", role: "radiogroup", "aria-label": "Theme" },
              [["liquid", "Liquid"], ["classic", "Classic"]].map(([value, label]) =>
                el("button", { text: label, role: "radio",
                  "aria-checked": String(state.settings.theme === value),
                  "aria-pressed": String(state.settings.theme === value),
                  onclick: () => set("theme", value) }))),
          ]),
        ]),
        card("Extra Dim", [
          row("Dim screen", "A black overlay for OLED TVs and monitors, including below minimum brightness. 0% is the darkest safe setting; 100% removes dimming.", [
            menu3.displayControl(state.settings, "oledDimmer"),
          ]),
        ]),
        card("Warm Screen", [
          row("Warm colors", "A simple manual night filter. Turn off for original colors. Other color utilities may override it.", [
            menu3.displayControl(state.settings, "warmScreen"),
          ]),
          row("Warm HDR displays", "Off leaves a display running in HDR at its original colors. On warms it too. On an HDR TV that kept crashing the Mac, off is the safer choice.", [
            toggle(state.settings.warmScreenIncludesHDR, value => set("warmScreenIncludesHDR", value)),
          ]),
          state.diagnostics.warmScreen ? el("p", { class: "note warn", text: state.diagnostics.warmScreen }) : null,
        ]),
      ];
    },

    launcher(page) {
      const launcher = state.launcher;
      const configuration = launcher.configuration;
      const setConfig = (changes) => request("settings.set", { key: "launcher", value: { ...configuration, ...changes } }).catch(report);
      const edit = (app, action) => request("launcher.edit", { id: app.id, action }).catch(report);
      const savedRow = (app, detail, actions, id) => appListRow({ name: app.name, bundleID: app.bundleID }, app.installed ? detail : "Not installed", actions, id);
      const segmented = (label, key, choices) => el("div", { class: "segmented", role: "radiogroup", "aria-label": label }, choices.map(([value, title]) =>
        el("button", { text: title, role: "radio", "aria-checked": String(configuration[key] === value), "aria-pressed": String(configuration[key] === value),
          onclick: () => setConfig({ [key]: value }) })));
      const hotkeyPill = el("button", {
        class: "pill" + (launcher.hotkey ? "" : " empty"),
        text: launcher.hotkey ? launcher.hotkeyDisplayName : "Record Hotkey",
        onclick: async () => {
          try {
            const recorded = await recordHotkey(hotkeyPill);
            if (!recorded) return;
            launcherConflict = await request("settings.set", { key: "launcherHotkey", value: { keyCode: recorded.keyCode, modifiers: recorded.modifiers } });
            render();
          } catch (error) { report(error); }
        },
      });
      const general = [
        card("App Launcher", [
          row("Hotkey", "Opens the App Launcher from anywhere. Press it again, or Escape, to close.", [
            hotkeyPill,
            launcher.hotkey ? button("Clear", () => { launcherConflict = null; request("settings.set", { key: "launcherHotkey", value: null }).catch(report); }) : null,
          ]),
          launcherConflict ? el("div", { class: "row" }, [el("p", { class: "note warn" }, [symbolElement("exclamationmark.triangle.fill", 13), launcherConflict])]) : null,
          !state.permissions.accessibilityGranted && launcher.hotkey
            ? el("p", { class: "note warn", text: "The global hotkey needs Accessibility permission. The Menu Panel's Open App Launcher… still works." }) : null,
          row("Open it now", "The same panel the hotkey opens.", [button("Open App Launcher…", () => request("launcher.open").catch(report))]),
        ], "To open it with ⌘Space instead of Spotlight, turn off Spotlight's shortcut in System Settings › Keyboard › Keyboard Shortcuts › Spotlight, then record ⌘Space here."),
      ];
      const appearance = [
        card("Appearance", [
          row("Layout", "A grid of icons, or a list with names first. ⌘L switches while the App Launcher is open.", [
            segmented("Layout", "layout", [["grid", "Grid"], ["list", "List"]])]),
          row("Icon size", "Grid icons, in points.", [
            segmented("Icon size", "iconSize", [[44, "Small"], [56, "Medium"], [72, "Large"]])]),
          row("Background", "Glass is Liquid Glass on macOS 26 or later, and the popover material before.", [
            el("select", { "aria-label": "App Launcher background", onchange: (event) => setConfig({ material: event.target.value }) },
              [["glass", "Glass"], ["hud", "HUD"], ["popover", "Popover"], ["sidebar", "Sidebar"], ["menu", "Menu"]].map(([value, title]) =>
                el("option", { value, text: title, selected: configuration.material === value }))),
          ]),
          row("Appearance", "Independent of the Window's theme. System follows macOS.", [
            segmented("App Launcher appearance", "appearance", [["system", "System"], ["light", "Light"], ["dark", "Dark"]])]),
        ]),
      ];
      const pinIDs = launcher.pins.map((app) => app.id);
      const setCategories = (categories) => request("launcher.categories", { categories }).catch(report);
      const moveCategory = (index, by) => {
        const next = [...launcher.categories];
        [next[index], next[index + by]] = [next[index + by], next[index]];
        setCategories(next);
      };
      const categoryRow = (category, index) => {
        const field = el("input", { type: "text", value: category.name, maxlength: 40, "data-keep-draft": "true", "aria-label": "Category " + (index + 1) + " name",
          onchange: (event) => {
            const name = event.target.value.trim();
            if (!name) { event.target.value = category.name; return; }
            setCategories(launcher.categories.map((other) => other.id === category.id ? { ...other, name } : other));
          } });
        const count = launcher.pins.filter((app) => app.categoryID === category.id).length;
        return el("div", { class: "row" }, [
          el("div", { class: "row-body launcher-category-name" }, [field]),
          el("div", { class: "row-actions" }, [
            el("span", { class: "launcher-category-count", text: count === 1 ? "1 app" : count + " apps" }),
            el("button", { class: "btn", text: "↑", "aria-label": "Move " + category.name + " up", disabled: index === 0, onclick: () => moveCategory(index, -1) }),
            el("button", { class: "btn", text: "↓", "aria-label": "Move " + category.name + " down", disabled: index === launcher.categories.length - 1, onclick: () => moveCategory(index, 1) }),
            el("button", { class: "btn", text: "Remove", "aria-label": "Remove " + category.name,
              onclick: () => setCategories(launcher.categories.filter((other) => other.id !== category.id)) }),
          ]),
        ]);
      };
      /** ↑ and ↓ step past the pin beside it in its own category. */
      const pinRow = (app, siblings) => {
        const at = siblings.indexOf(app);
        const step = (by) => request("launcher.movePin", { id: app.id, index: pinIDs.indexOf(siblings[at + by].id) }).catch(report);
        return savedRow(app, app.bundleID || app.id, [
          el("select", { "aria-label": app.name + " category", onchange: (event) => request("launcher.pinCategory", { id: app.id, categoryID: event.target.value || null }).catch(report) },
            [{ id: "", name: "Unassigned" }, ...launcher.categories].map((category) => el("option", { value: category.id, text: category.name, selected: category.id === (app.categoryID ?? "") }))),
          el("button", { class: "btn", text: "↑", "aria-label": "Move " + app.name + " up", disabled: at === 0, onclick: () => step(-1) }),
          el("button", { class: "btn", text: "↓", "aria-label": "Move " + app.name + " down", disabled: at === siblings.length - 1, onclick: () => step(1) }),
          button("Unpin", () => edit(app, "unpin")),
        ], app.id);
      };
      const apps = [
        card("Categories", [
          ...launcher.categories.map(categoryRow),
          row("Add category", "Removing a category makes its apps unassigned.", [
            el("button", { class: "btn", text: "Add category", disabled: launcher.categories.length >= 20,
              onclick: () => setCategories([...launcher.categories, { id: crypto.randomUUID(), name: "New category" }]) }),
          ]),
        ], "Assign a pinned app to a category to show it under that heading in the App Launcher. A category with no apps stays out of sight."),
        card("Pinned apps", [
          row("Add apps", "New pins start unassigned. Right-click an app in the App Launcher, or press ⌘P, to pin it there. Drag pins here or in the App Launcher to reorder them.", [
            el("button", { class: "btn", text: "Sort by name", disabled: launcher.pins.length < 2, onclick: () => request("launcher.sortPins").catch(report) }),
            button("Pin apps…", () => request("launcher.choosePins").catch(report))]),
        ]),
        // Unassigned comes last, as in the App Launcher, and only while it holds a pin.
        ...[...launcher.categories, { id: null, name: "Unassigned" }].map((category) => {
          const siblings = launcher.pins.filter((app) => (app.categoryID ?? null) === category.id);
          if (!category.id && !siblings.length) return null;
          return sortableCard(card(category.name, siblings.length ? siblings.map((app) => pinRow(app, siblings)) : [row("No apps yet", "Pick this category on a pinned app, here or from its right-click menu in the App Launcher.", [])]),
            pinIDs, (id, index) => request("launcher.movePin", { id, index }).catch(report));
        }),
        card("Hidden apps", launcher.hidden.length
          ? launcher.hidden.map((app) => savedRow(app, app.bundleID || app.id, [button("Show", () => edit(app, "unhide"))]))
          : [row("No hidden apps", "Right-click an app in the App Launcher, or press ⌘⇧H, to hide it from browsing and search.", [])]),
      ];
      return [header(page),
        ...pageTabs("launcher", "App Launcher settings", [["general", "General", general], ["appearance", "Appearance", appearance], ["apps", "Apps", apps]]),
      ];
    },

    quickPanel(page) {
      return [header(page),
        card("Quick Panel", [
          row("Hotkey", "Summons the searchable grid of shortcuts from anywhere.",
              panelHotkeyControls()),
          row("Open it now", "The same panel the hotkey opens.", [
            button("Open Quick Panel…", () => request("quickPanel.open").catch(report)),
          ]),
          panelConflict
            ? el("div", { class: "row" }, [
                el("p", { class: "note warn" }, [
                  symbolElement("exclamationmark.triangle.fill", 13), panelConflict,
                ]),
              ])
            : null,
        ]),
      ];
    },

    mouse(page) {
      const pad = el("div", { class: "testpad", id: "middleclick-pad" }, [el("p", { text: middleClickMessage })]);
      // A real middle click arrives here as a plain mouse event, so the pad
      // needs nothing from the native side.
      pad.addEventListener("mousedown", (event) => {
        middleClickMessage = event.button === 1
          ? "✓ Middle click detected"
          : "Use a three-finger physical press here";
        render();
      });
      return [
        header(page),
        permissionGate(),
        card("Trackpad click", [
          row("MiddleClick", "Turn a stationary three-finger press into a real middle mouse click.", [
            toggle(state.settings.middleClickEnabled, (value) => set("middleClickEnabled", value)),
          ]),
          touchDiagnostic(),
        ], "Middle click opens links in a new tab and closes tabs in most browsers."),
        card("Test pad", [el("div", { class: "row" }, [pad])]),
      ];
    },

    keyboard(page) {
      const trigger = state.settings.superKeyTrigger;
      const triggerTitle = trigger === "fn" ? "Fn" : "Caps Lock";
      const readiness = state.diagnostics.superKeyReadiness;
      const readinessClass = readiness === "ready" ? "good" : readiness === "off" ? "" : "warn";

      const segmented = el("div", { class: "segmented" }, [
        el("button", { text: "Caps Lock", "aria-pressed": String(trigger === "capsLock"), onclick: () => set("superKeyTrigger", "capsLock") }),
        el("button", { text: "Fn", "aria-pressed": String(trigger === "fn"), onclick: () => set("superKeyTrigger", "fn") }),
      ]);

      const rows = el("div", { class: "rows" }, testPadRows.map((tokens) =>
        el("div", {}, tokens.map((token) =>
          el("span", { class: token.isModifier ? "mod" : "", text: token.token + "  " })))));

      const windows = [
        card("Window cycling", [
          row("Cycle windows", "⌘` moves forward; ⇧⌘` moves backward through the front app’s accessible windows, including minimized windows.", [
            toggle(state.settings.windowCycleEnabled, (value) => set("windowCycleEnabled", value)),
          ]),
          el("div", { class: "row cycle-orders-row" }, [cycleOrderPicker(state.settings.windowCycleSort || "layout")]),
          row("Use this order for the Dock and App Switcher", state.settings.windowCycleOrderShared
            ? "Clicking an app’s Dock or App Switcher icon to step through its windows, and App Switcher’s window lists, go in this order too."
            : "The Dock and App Switcher use their own Sort windows, on their pages.", [
            toggle(state.settings.windowCycleOrderShared, (value) => set("windowCycleOrderShared", value)),
          ]),
          state.diagnostics.windowCycleOverride
            ? el("div", { class: "row" }, [el("p", { class: "note warn", text: state.diagnostics.windowCycleOverride })])
            : null,
        ], "The order is read from where windows sit and kept until one of them moves; new windows go last. App Switcher’s menu has the same choices. Overrides macOS window cycling while enabled; when an app has no window it can cycle, the key goes to the app as usual. Saved custom hotkeys take priority."),
      ];
      const superKey = [
        card("Activation", [
          row("SuperKey", "Hold " + triggerTitle + " for ⌃⌥⇧⌘.", [
            toggle(state.settings.superKeyEnabled, (value) => set("superKeyEnabled", value)),
          ]),
          row("Activation key", null, [segmented]),
          el("div", { class: "row" }, [
            el("p", { class: "note " + readinessClass }, [
              el("span", { class: "dot" }),
              state.diagnostics.superKeyMessage || "",
            ]),
          ]),
          row("Reset SuperKey", "Turn SuperKey off, release its modifiers, restore Caps Lock, and select Caps Lock as the activation key.", [
            button("Reset", () => request("superKey.reset").catch(report)),
          ]),
        ], trigger === "capsLock"
          ? "Tap Caps Lock alone to toggle capitals normally. Hold it with another key to fire a shortcut with all four modifiers."
          : "Fn acts as SuperKey while held. Tap it alone to keep its normal behavior."),
        card("Feedback", [
          row("Show SuperKey notification", null, [
            toggle(state.settings.superKeyNotificationsEnabled, (value) => set("superKeyNotificationsEnabled", value)),
          ]),
        ], "Briefly shows the Hyper shortcut when SuperKey is used with a key or mouse button."),
        card("Test pad", [
          row("Recent key events", null, [button("Clear", () => { testPadRows = []; testPadMessage = "Press any key — no click needed"; render(); })]),
          el("div", { class: "row" }, [
            el("div", { class: "testpad" }, [el("p", { text: testPadMessage }), rows]),
          ]),
        ]),
      ];
      return [
        header(page),
        permissionGate(),
        ...pageTabs("keyboard", "Keyboard settings", [["superKey", "SuperKey", superKey], ["windows", "Window cycling", windows], ["functionKeys", "Function keys", functionKeysTab()]]),
      ];
    },

    trackpad(page) {
      function gestureRows(fingerCount) {
        return state.gestures
          .filter((gesture) => gesture.fingerCount === fingerCount)
          .flatMap((gesture) => {
            const current = { keyboardShortcut: gesture.shortcut, keyboardDisplayName: gesture.shortcutDisplayName, scriptShortcutID: gesture.scriptShortcutID, builtInAction: gesture.builtInAction, openTarget: gesture.openTarget };
            const apply = (change) => updateGesture(gesture.id, change);
            return [el("div", { class: "row" + (gesture.enabled ? "" : " disabled") }, [
              el("div", { class: "row-body" }, [
                el("strong", {}, [symbolElement(gesture.symbol, 13), " " + gesture.title]),
                gesture.conflict ? el("span", { text: gesture.conflict }) : null,
                gesture.systemConflict ? el("span", { text: gesture.systemConflict }) : null,
                gesture.systemShortcut ? el("span", { text: gesture.systemShortcut }) : null,
              ]),
              el("div", { class: "row-actions" }, [
                gesture.conflict || gesture.systemConflict ? symbolElement("exclamationmark.triangle.fill", 13) : null,
                ...actionPicker(current, apply),
                toggle(gesture.enabled, (value) => updateGesture(gesture.id, { enabled: value })),
              ]),
            ]), actionDestination(current, apply)];
          });
      }

      const swipes = [
        card("3-finger swipes", gestureRows(3), "Fast navigation shortcuts"),
        card("4-finger swipes", gestureRows(4), "App and document shortcuts"),
      ];
      const pinch = [card("5-finger pinch", gestureRows(5), "Pinch or spread with your thumb and four fingers.")];
      const edges = [card("2-finger edge swipes", gestureRows(2), "Start with both fingers at the edge of the trackpad. A scroll that starts anywhere else never counts.")];
      const options = [
        card("Feedback", [
          row("Show gesture notification", null, [
            toggle(state.settings.gestureNotificationsEnabled, (value) => set("gestureNotificationsEnabled", value)),
          ]),
        ], "Briefly shows the gesture and its action on screen."),
        card(null, [
          row("Shortcuts", "Click a shortcut to record a replacement.", [
            button("Open Trackpad Settings", () => request("permissions.openTrackpad").catch(report)),
            button("Restore Defaults", () => request("gestures.restore").catch(report)),
          ]),
        ]),
      ];
      return [
        header(page),
        permissionGate(),
        ...pageTabs("trackpad", "Trackpad settings", [["swipes", "Swipes", swipes], ["pinch", "Pinch", pinch], ["edges", "Edge swipes", edges], ["options", "Options", options]],
          // Every gesture depends on it, so it shows whichever tab is open.
          state.diagnostics.touch ? card(null, [touchDiagnostic()]) : null),
      ];
    },

    corners(page) {
      const selected = state.hotCorners.find((corner) => corner.id === selectedCorner) || state.hotCorners[0];
      return [
        header(page),
        permissionGate(),
        cornerMap(),
        selected
          ? card(selected.title + " corner", [
              el("div", { class: "row" }, [
                el("div", { class: "row-body" }, [
                  el("strong", {}, [symbolElement(selected.symbol, 13), " Runs"]),
                  el("span", { text: actionSummary(selected) }),
                ]),
                el("div", { class: "row-actions" },
                  actionPicker(selected, (change) => updateCorner(selected.id, change), { clearable: true })),
              ]),
              actionDestination(selected, (change) => updateCorner(selected.id, change)),
            ], "Move the pointer fully into the corner to run it. Leave the corner before triggering it again.")
          : null,
      ];
    },

    dock(page) {
      return [
        header(page),
        permissionGate(),
        card("Dock icons", [
          row("Cycle windows", "Click the active app’s Dock icon repeatedly to move through each of its windows.", [
            toggle(state.settings.dockClickEnabled, (value) => set("dockClickEnabled", value)),
          ]),
          state.settings.windowCycleOrderShared
            ? sharedWindowOrderRow("Clicking the Dock icon steps through windows")
            : row("Sort windows", "Kept until a window moves; new windows go last.", [
                el("select", { "aria-label": "Sort windows", onchange: (event) => set("dockWindowSort", event.target.value) },
                  OWN_WINDOW_ORDERS.map(([value, title]) =>
                    el("option", { value, text: title, selected: value === state.settings.dockWindowSort }))),
              ]),
          row("Middle-click opens a new window", "Launches a closed app, or activates a running app and sends it ⌘N.", [
            toggle(state.settings.dockMiddleClickNewWindowEnabled, (value) => set("dockMiddleClickNewWindowEnabled", value)),
          ]),
        ], "Clicking a different app’s icon still switches to it as usual."),
      ];
    },

    finder(page) {
      return [
        header(page),
        card("Column view", [
          row("Auto-adjust column widths", "Use Finder’s native automatic sizing to fit column widths to filenames.", [
            toggle(state.settings.finderAutoFitColumnsEnabled, (value) => set("finderAutoFitColumnsEnabled", value)),
          ]),
          state.diagnostics.finderColumns ? el("p", { class: "note warn", text: state.diagnostics.finderColumns }) : null,
        ], "Requires macOS 26.1 or later. Use Finder’s column view with ⌘3. This controls Finder’s “Resize columns to fit filenames” option for all Finder windows; Finder handles resizing as you navigate. Narrow windows can still limit how well filenames fit."),
      ];
    },

    clipboard(page) {
      const clip = state.clipboard;
      const options = clip.options;
      const look = options.look;
      const setOptions = (changes) => request("settings.set", { key: "clipboardOptions", value: { ...state.clipboard.options, ...changes } }).catch(report);
      const setLook = (changes) => setOptions({ look: { ...state.clipboard.options.look, ...changes } });
      const segmented = (label, value, choices, apply) => el("div", { class: "segmented", role: "radiogroup", "aria-label": label }, choices.map(([choice, title]) =>
        el("button", { text: title, role: "radio", "aria-checked": String(value === choice), "aria-pressed": String(value === choice), onclick: () => apply(choice) })));
      const popup = (label, value, choices, apply) => {
        const select = el("select", { "aria-label": label, onchange: (event) => apply(Number(event.target.value)) },
          choices.map(([choice, title]) => el("option", { value: String(choice), text: title })));
        select.value = String(value);
        return select;
      };
      const slider = (label, value, min, max, apply) => el("input", { type: "range", min, max, step: 1, value, "aria-label": label,
        onchange: (event) => apply(Number(event.target.value)) });
      const hotkeyPill = el("button", {
        class: "pill" + (clip.hotkey ? "" : " empty"),
        text: clip.hotkey ? clip.hotkeyDisplayName : "Record Hotkey",
        onclick: async () => {
          try {
            const recorded = await recordHotkey(hotkeyPill);
            if (!recorded) return;
            clipboardConflict = await request("settings.set", { key: "clipboardHotkey", value: { keyCode: recorded.keyCode, modifiers: recorded.modifiers } });
            render();
          } catch (error) { report(error); }
        },
      });

      // The live preview: sample cards drawn by the same code as the panel's (clipboard-card.js).
      const now = Date.now();
      const samples = [
        { id: "sample-link", kind: "link", text: "https://pasteapp.io", title: "Paste: the clipboard manager", app: "Safari", bundleID: "com.apple.Safari",
          copiedAt: now - 8 * 60 * 1000, pinned: false, thumb: null, characters: 19 },
        { id: "sample-text", kind: "text", text: "Hi Sam, the invoice for November is attached. Let me know if the totals look right and I'll send the next one on the 1st.",
          title: null, app: "Mail", bundleID: "com.apple.mail", copiedAt: now - 3 * 60 * 1000, pinned: true, thumb: null, characters: 118 },
        { id: "sample-color", kind: "color", text: "#FF6B35", title: null, app: "Notes", bundleID: "com.apple.Notes",
          copiedAt: now - 2 * 3600 * 1000, pinned: false, thumb: null, characters: null },
      ];
      const preview = el("div", { class: "clipboard-look-preview", "aria-label": "Preview of how copied items look" },
        typeof window.clipboardCard === "function"
          ? samples.map((item, index) => window.clipboardCard(item, look, index))
          : [el("p", { class: "note", text: "The preview needs clipboard-card.js." })]);

      const keepChoices = [[50, "50 items"], [100, "100 items"], [200, "200 items"], [500, "500 items"], [1000, "1,000 items"]];
      if (!keepChoices.some(([value]) => value === options.keepCount)) keepChoices.push([options.keepCount, options.keepCount + " items"]);
      const dayChoices = [[0, "Never"], [1, "After a day"], [7, "After a week"], [30, "After 30 days"], [90, "After 90 days"]];
      if (!dayChoices.some(([value]) => value === options.keepDays)) dayChoices.push([options.keepDays, "After " + options.keepDays + " days"]);
      const addIgnored = clip.apps.length ? el("select", { "aria-label": "Ignore an app", onchange: (event) => {
        if (event.target.value) setOptions({ ignoredApps: [...options.ignoredApps, event.target.value] });
      } }, [el("option", { value: "", text: "Ignore an app…" }), ...clip.apps.map((app) => el("option", { value: app.bundleID, text: app.name }))]) : null;
      let clearArmed = false;
      const clearButton = el("button", { class: "btn", text: "Clear History…", disabled: clip.count - clip.pinnedCount === 0, onclick: () => {
        if (!clearArmed) {
          clearArmed = true;
          clearButton.textContent = "Click again to clear";
          setTimeout(() => { clearArmed = false; clearButton.textContent = "Clear History…"; }, 3000);
          return;
        }
        request("clipboard.clear").catch(report);
      } });

      return [
        header(page),
        card("Clipboard History", [
          row("Keep what I copy", options.enabled
            ? (clip.count ? clip.count + (clip.count === 1 ? " item" : " items") + (clip.pinnedCount ? ", " + clip.pinnedCount + " pinned" : "") + "." : "Nothing copied yet.")
            : "Off: nothing is watched or kept, and the hotkey does nothing.", [
            toggle(options.enabled, (value) => setOptions({ enabled: value })),
          ]),
          row("Hotkey", "Opens the history from anywhere. Press it again, or Escape, to close it.", [
            hotkeyPill,
            clip.hotkey ? button("Clear", () => { clipboardConflict = null; request("settings.set", { key: "clipboardHotkey", value: null }).catch(report); }) : null,
          ]),
          clipboardConflict ? el("div", { class: "row" }, [el("p", { class: "note warn", text: clipboardConflict })]) : null,
          clip.hotkey && clip.hotkey.keyCode === 9 && clip.hotkey.modifiers === 1179648
            ? el("div", { class: "row" }, [el("p", { class: "note", text: "⇧⌘V is also Paste and Match Style in many apps. While it opens the history, those apps don't get it; record another hotkey to give it back." })]) : null,
          row("Open it now", "Arrows pick, Return pastes, ⌘1–⌘9 paste one of the first nine, Space shows it larger, ⌘P pins, ⌘R names a card, ⌫ moves it to the Trash (⌘⌫ for a pinned one), ⌘↑↓ switch between Main, Pinned and Trash, typing searches.", [
            el("button", { class: "btn", text: "Open Clipboard History", disabled: !options.enabled, onclick: () => request("clipboard.open").catch(report) }),
          ]),
          row("Where it appears", { bottom: "A shelf along the bottom of the screen.", left: "A column down the left side.", right: "A column down the right side.",
            window: "A window in the middle, like the App Launcher." }[options.layout], [
            segmented("Layout", options.layout, [["bottom", "Bottom"], ["left", "Left"], ["right", "Right"], ["window", "Window"]], (value) => setOptions({ layout: value })),
          ]),
          row("Return pastes", options.pasteOnReturn ? "Return puts the item in the app you were in, as if you pressed ⌘V there."
            : "Return only puts the item on the clipboard; press ⌘V yourself.", [
            toggle(options.pasteOnReturn, (value) => setOptions({ pasteOnReturn: value })),
          ]),
          row("Back to Main after", options.boardResetMinutes === 0 ? "It always opens on Main."
            : options.boardResetMinutes < 0 ? "It always opens on the board you left (Pinned, Trash)."
            : "It opens on the board you left, unless you haven't used it for this long; then it opens on Main.", [
            popup("Back to Main after", options.boardResetMinutes ?? 3, [[0, "Right away"], [1, "1 minute"], [3, "3 minutes"], [5, "5 minutes"], [10, "10 minutes"], [30, "30 minutes"], [60, "1 hour"], [-1, "Never"]],
              (value) => setOptions({ boardResetMinutes: Number(value) })),
          ]),
          row("Tint the panel for Pinned", options.tintBoards !== false ? "On Pinned, the whole panel takes a yellow tint."
            : "Only the Pinned tab is yellow; the panel keeps its usual colour.", [
            toggle(options.tintBoards !== false, (value) => setOptions({ tintBoards: value })),
          ]),
          row("Close after copying", options.closeOnCopy !== false ? "⌘C copies the card and closes the panel."
            : "⌘C copies the card and the panel stays open.", [
            toggle(options.closeOnCopy !== false, (value) => setOptions({ closeOnCopy: value })),
          ]),
          row("Pinned items in Main", options.pinnedInMain ? "Pinned items show first in Main, as well as under Pinned."
            : "Pinned items show only under Pinned, so Main holds just what you copied lately.", [
            toggle(options.pinnedInMain === true, (value) => setOptions({ pinnedInMain: value })),
          ]),
        ], "Built-in action “Clipboard History” is also in the Action Picker, for Hot Corners, gestures, Menu Bar Items and F-keys."),
        card("How each item looks", [
          preview,
          row("Card size", null, [segmented("Card size", look.size, [["s", "Small"], ["m", "Medium"], ["l", "Large"]], (value) => setLook({ size: value }))]),
          row("Header colour", "The band at the top: each app's own colour, a colour per kind (text, link, picture…), or none.", [
            segmented("Header colour", look.header, [["app", "App"], ["kind", "Kind"], ["plain", "None"]], (value) => setLook({ header: value })),
          ]),
          row("Corners", look.radius + " points", [slider("Corner roundness", look.radius, 4, 20, (value) => setLook({ radius: value }))]),
          row("Text lines", "How much of a copied text shows: " + look.lines + " lines.", [slider("Text lines", look.lines, 2, 9, (value) => setLook({ lines: value }))]),
          row("App icon", !look.showIcon ? null : {
            corner: "Fills the card's top corner, still square.",
            larger: "Reaches the band's top, right and bottom, with a faded copy to its left.",
          }[look.iconStyle] || null, [
            segmented("App icon", !look.showIcon ? "off" : ["corner", "larger"].includes(look.iconStyle) ? look.iconStyle : "inset",
              [["off", "Off"], ["inset", "Inset"], ["corner", "Large"], ["larger", "Larger"]],
              (value) => setLook(value === "off" ? { showIcon: false } : { showIcon: true, iconStyle: value })),
          ]),
          row("When it was copied", null, [toggle(look.showTime, (value) => setLook({ showTime: value }))]),
          row("Details line", "A link's title, a file's path, a picture's size, a text's length.", [toggle(look.showDetails, (value) => setLook({ showDetails: value }))]),
          row("⌘1–9 numbers", null, [toggle(look.showNumbers, (value) => setLook({ showNumbers: value }))]),
        ]),
        card("What is kept", [
          row("Keep", "The newest items, up to this many. Pinned items don't count and are never dropped.", [
            popup("How many to keep", options.keepCount, keepChoices, (value) => setOptions({ keepCount: value })),
          ]),
          row("Forget items", "Unpinned items older than this go, whatever the count.", [
            popup("Forget items after", options.keepDays, dayChoices, (value) => setOptions({ keepDays: value })),
          ]),
          row("Ignored apps", options.ignoredApps.length ? "Nothing copied in these apps is kept." : "None.", [addIgnored]),
          ...clip.ignored.map((app) => appListRow(app, app.bundleID, [
            button("Remove", () => setOptions({ ignoredApps: options.ignoredApps.filter((id) => id !== app.bundleID) })),
          ])),
          row("Clear History", "Removes every item but the pinned ones. It can't be undone.", [clearButton]),
        ], "Kept on this Mac only, in ArfanMenu3's Application Support folder; never sent anywhere, and Import & Export carries these settings but not the history. Password managers mark what they copy as private, and that is never kept."),
      ];
    },

    screenshots(page) {
      const shots = state.screenshots;
      const hotkeyPill = el("button", {
        class: "pill" + (shots.hotkey ? "" : " empty"),
        text: shots.hotkey ? shots.hotkeyDisplayName : "Record Hotkey",
        onclick: async () => {
          try {
            const recorded = await recordHotkey(hotkeyPill);
            if (!recorded) return;
            screenshotConflict = await request("settings.set", { key: "screenshotHotkey", value: { keyCode: recorded.keyCode, modifiers: recorded.modifiers } });
            render();
          } catch (error) { report(error); }
        },
      });
      const warn = (text, actions) => el("div", { class: "row" }, [
        el("p", { class: "note warn" }, [symbolElement("exclamationmark.triangle.fill", 13), text]), ...(actions || [])]);
      const options = shots.options;
      const setOptions = (changes) => request("settings.set", { key: "screenshotOptions", value: { ...state.screenshots.options, ...changes } }).catch(report);
      const segmented = (label, key, choices) => el("div", { class: "segmented", role: "radiogroup", "aria-label": label }, choices.map(([value, title]) =>
        el("button", { text: title, role: "radio", "aria-checked": String(options[key] === value), "aria-pressed": String(options[key] === value),
          onclick: () => setOptions({ [key]: value }) })));
      const popup = (label, key, choices) => {
        const select = el("select", { "aria-label": label, onchange: (event) => {
          const value = event.target.value;
          setOptions({ [key]: typeof options[key] === "number" ? Number(value) : value });
        } }, choices.map(([value, title]) => el("option", { value: String(value), text: title })));
        select.value = String(options[key]);
        return select;
      };
      const timerChoices = [[3, "3 seconds"], [5, "5 seconds"], [10, "10 seconds"], [15, "15 seconds"], [30, "30 seconds"]];
      if (!timerChoices.some(([value]) => value === options.timerSeconds)) timerChoices.push([options.timerSeconds, options.timerSeconds + " seconds"]);
      const stays = [[3, "3 seconds"], [6, "6 seconds"], [10, "10 seconds"], [30, "30 seconds"], [60, "1 minute"], [0, "Until I close it"]];
      if (!stays.some(([value]) => value === options.cardSeconds)) stays.splice(-1, 0, [options.cardSeconds, options.cardSeconds + " seconds"]);
      const extension = { png: "png", jpeg: "jpg", heic: "heic", tiff: "tiff" }[options.format] || "png";
      const example = (pattern) => "Next shot: " + screenshotFileName(pattern, shots.defaultFileName, new Date()) + "." + extension;
      const nameExample = el("span", { text: example(options.fileName) });
      const nameField = el("input", {
        type: "text", class: "screenshot-name", spellcheck: "false", autocapitalize: "off", maxlength: 200, "data-keep-draft": "true",
        "aria-label": "File name", placeholder: shots.defaultFileName, value: options.fileName,
        oninput: (event) => { nameExample.textContent = example(event.target.value); },
        onchange: (event) => setOptions({ fileName: event.target.value.trim() ? event.target.value : shots.defaultFileName }),
      });
      return [
        header(page),
        !shots.permissionGranted ? card("Permission", [
          row("Screen Recording", "macOS asks before an app can see the screen. Turn ArfanMenu3 on under Screen Recording, then restart it: macOS only tells an app at launch.", [
            button("Open System Settings…", () => request("screenshots.openPrivacy").catch(report)),
            button("Restart", () => request("app.restart").catch(report)),
          ]),
        ]) : null,
        card("Take a screenshot", [
          row("Hotkey", "Opens the picker from anywhere. Press it again, or Escape, to close it.", [
            hotkeyPill,
            shots.hotkey ? button("Clear", () => { screenshotConflict = null; request("settings.set", { key: "screenshotHotkey", value: null }).catch(report); }) : null,
          ]),
          screenshotConflict ? warn(screenshotConflict) : null,
          !state.permissions.accessibilityGranted && shots.hotkey
            ? el("p", { class: "note warn", text: "The global hotkey needs Accessibility permission. Take Screenshot below and the Action Picker's Take Screenshot still work." }) : null,
          row("Take one now", "Drag to pick an area, or click for the whole display. In the picker, Space picks a window; S a scrolling capture (drag over what scrolls, scroll it, then Return or Done); L brings back your last areas; P lets you adjust an area before shooting it; T shoots after the timer. Escape cancels.", [
            button("Take Screenshot", () => request("screenshots.take").catch(report)),
          ]),
          row("Last areas", "How many of the areas you shot L goes through, newest first. Kept on this Mac only.", [
            popup("Last areas", "recentAreas", [[0, "Off"], ...Array.from({ length: 10 }, (_, index) => [index + 1, String(index + 1)])]),
          ]),
          row("Timer", "How long T waits before shooting. A countdown shows where the shot will be; Escape stops it.", [
            popup("Timer", "timerSeconds", timerChoices),
          ]),
          shots.notice ? warn(shots.notice) : null,
          row("macOS's screenshot keys", "macOS keeps ⌘⇧3, ⌘⇧4 and ⌘⇧5 and sees them before any app. To use one here, turn it off under Keyboard Shortcuts › Screenshots.", [
            button("Open Keyboard Settings…", () => request("permissions.openKeyboard").catch(report)),
          ]),
        ], "Take Screenshot is also in the Action Picker, for Hot Corners, gestures, Menu Bar Items and F-keys."),
        card("Sounds", [
          ...[
            ["shot", "playSound", "Shot", "A soft two-note chime as each shot is taken."],
            ["copy", "playCopySound", "Copy", "A short, quiet tick when you click Copy on the card or in the editor."],
            ["save", "playSaveSound", "Save", "Two notes going up when you click Save on the card or in the editor."],
            ["discard", "playDiscardSound", "Discard", "Two notes going down when a shot is thrown away: Trash in the editor, or ✕ set to throw it away."],
          ].map(([sound, key, title, detail]) => row(title, detail, [
            button("Play", () => request("screenshots.playSound", { sound }).catch(report)),
            toggle(options[key] !== false, (value) => setOptions({ [key]: value })),
          ])),
        ], "Play lets you hear each one, even with its switch off. They follow the Mac's sound volume."),
        card("Where shots go", [
          row("Save to", shots.folder + (shots.folderIsDefault ? " (the default)" : ""), [
            button("Choose…", () => request("screenshots.chooseFolder").catch(report)),
            shots.folderIsDefault ? null : button("Use Desktop", () => request("screenshots.resetFolder").catch(report)),
          ]),
          el("div", { class: "row" }, [
            el("div", { class: "row-body" }, [el("strong", { text: "File name" }), nameExample]),
            el("div", { class: "row-actions" }, [
              nameField,
              options.fileName === shots.defaultFileName ? null : button("Reset", () => setOptions({ fileName: shots.defaultFileName })),
            ]),
          ]),
          row("Save each shot", options.saveWhen === "atOnce" ? "Every shot becomes a file the moment it is taken."
            : "A shot becomes a file when you click Save (on the card or in the editor), or when the card goes away on its own or with ✕. Throw it away with the editor's Trash, or ✕ set to Don't save.", [
            popup("When a shot is saved", "saveWhen", [["later", "When I save it or the card goes"], ["atOnce", "Right away"]]),
          ]),
          options.saveWhen === "atOnce" ? null : row("Copy also saves", options.saveAfterCopy ? "Copy on the card or in the editor saves the shot too."
            : "Copy on the card or in the editor puts the shot on the clipboard only; no file is made.", [
            toggle(options.saveAfterCopy, (value) => setOptions({ saveAfterCopy: value })),
          ]),
          row("Copy each shot", "Puts every shot on the clipboard as it is taken, so you can paste it straight away.", [
            toggle(options.copyEachShot, (value) => setOptions({ copyEachShot: value })),
          ]),
          row("Format", "PNG and TIFF keep every pixel. JPEG and HEIC make smaller files, with a window's see-through corners on white.", [
            segmented("Format", "format", [["png", "PNG"], ["jpeg", "JPEG"], ["heic", "HEIC"], ["tiff", "TIFF"]]),
          ]),
          row("Show in Finder", shots.lastFile ? "The last shot: " + shots.lastFile : "The folder, until the first shot.", [
            button("Reveal", () => request("screenshots.reveal").catch(report)),
          ]),
        ], "In the file name, {date} is the day as year.month.day, {time} the time as hour.minute.second, and {app} the app the shot shows. A name already taken gets (2), (3) and so on. Once a shot is saved, the editor's Save never changes that file: it writes the edits to a new one beside it, in the format above."),
        card("The card in the corner", [
          row("Size", "The card keeps the shot's shape, up to this size.", [
            segmented("Card size", "cardSize", [["small", "Small"], ["medium", "Medium"], ["large", "Large"]]),
          ]),
          row("Position", "The bottom corner of the display the pointer is on.", [
            segmented("Card position", "cardSide", [["left", "Left"], ["right", "Right"]]),
          ]),
          row("Stays for", "It stays while the pointer is on it, and goes this long after.", [
            popup("How long the card stays", "cardSeconds", stays),
          ]),
          row("When you click ✕", options.closeAction === "trash" ? "The shot is thrown away: a saved file goes to the Trash (Finder's Put Back restores it). The clipboard keeps the picture."
            : options.closeAction === "ask" ? "✕ opens a menu: Save (or Keep File) or Don't Save (or Move to Trash)." : "The card closes and the shot is kept: saved, if it wasn't yet.", [
            popup("What ✕ does", "closeAction", [["keep", "Keep the shot"], ["trash", "Throw it away"], ["ask", "Ask each time"]]),
          ]),
        ], "Copy and Save sit along the bottom of the card. Click the card to mark the shot up. Drag it to drop the file somewhere; that saves it if it wasn't yet."),
      ];
    },

    statistics(page) {
      const statistics = state.statistics;
      const countGroups = [
        ["Input", [
          ["middleClicks", "Middle clicks"],
          ["superKeyUses", "SuperKey uses"],
          ["gestures", "Gestures"],
          ["hotCorners", "Hot Corner activations"],
          ["functionKeys", "Function key actions"],
        ]],
        ["Windows", [
          ["windowCycles", "Window cycles"],
          ["dockClicks", "Dock clicks"],
        ]],
        ["App Launcher", [
          ["appLauncherOpens", "Opens"],
          ["appLauncherLaunches", "Apps opened"],
        ]],
        ["App Switcher", [
          ["appSwitcherOpens", "Opens"],
          ["appSwitcherLaunches", "Apps opened"],
        ]],
        ["App Palette", [
          ["appPaletteActions", "Actions"],
        ]],
        ["Shortcuts and menus", [
          ["shortcuts", "Shortcuts"],
          ["quickPanelOpens", "Quick Panel opens"],
          ["menuBarActions", "Menu Bar Item actions"],
          ["launchGroups", "Launch Group opens"],
        ]],
      ];
      const valueRow = (title, value) => row(title, null, [el("span", { text: value })]);
      const statGroup = (title, rows) => el("div", { class: "stat-group" }, [el("h3", { text: title }), ...rows]);
      const seconds = statistics && statistics.keepAwakeSeconds;
      let remaining = Number.isFinite(seconds) ? Math.max(0, Math.floor(seconds)) : 0;
      const duration = [[86400, "day"], [3600, "hour"], [60, "minute"], [1, "second"]]
        .map(([size, unit]) => {
          const amount = Math.floor(remaining / size);
          remaining %= size;
          return amount ? amount.toLocaleString() + " " + unit + (amount === 1 ? "" : "s") : null;
        }).filter(Boolean).join(", ") || "0 seconds";
      const since = statistics && Number.isFinite(statistics.since) ? new Date(statistics.since * 1000) : null;
      return [
        header(page),
        card("Tracking period", [
          row("Since", since && Number.isFinite(since.getTime()) ? since.toLocaleString() : "Not available yet", [
            button("Refresh", async (event) => {
              const control = event.currentTarget;
              control.disabled = true;
              control.textContent = "Refreshing…";
              try {
                state = await request("state.get");
                render();
              } catch (error) {
                report(error);
              } finally {
                control.disabled = false;
                control.textContent = "Refresh";
              }
            }),
          ]),
          row("What is counted", "Feature actions, not raw input: SuperKey counts an activated modifier session; shortcuts count run requests (including failures); window cycles count keyboard cycle requests without an error; App Switcher opens count showing it by hotkey or action, not by pointing at a screen edge; apps opened from App Switcher include switching to a running app; App Palette actions count shortcuts sent from a palette button; Dock clicks count DockClick cycling windows or opening one.", []),
          row("Starts with this feature", "Totals start when you first run this version of the app. Earlier usage is not reconstructed.", []),
        ]),
        card("Usage totals", [
          ...countGroups.map(([title, rows]) => statGroup(title, rows.map(([key, name]) => {
            const value = statistics && statistics.counts ? (statistics.counts[key] ?? 0) : null;
            return valueRow(name, Number.isFinite(value) ? value.toLocaleString() : "—");
          }))),
          statGroup("Extras", [row("Keep awake", Number.isFinite(seconds) ? duration + " total" : "Not available yet", [])]),
        ]),
        card("Privacy and performance", [
          row("Local statistics only", "These usage totals are saved only on your Mac and are never sent anywhere; Import & Export puts them in a file only when you include Usage statistics. Statistics stores no keystrokes, scripts, or history.", []),
          row("Designed for minimal overhead", "Statistics uses existing callbacks and batched local saves, with no extra input monitors. This page does not poll; use Refresh for the latest totals.", []),
        ]),
      ];
    },

    transfer(page) {
      const backup = state.backup;
      const chosen = new Set(exportParts ?? backup.parts.map((part) => part.id));
      const choose = (id, on) => {
        on ? chosen.add(id) : chosen.delete(id);
        exportParts = backup.parts.map((part) => part.id).filter((part) => chosen.has(part));
        transferNote = null;
        render();
      };
      const finish = (result, verb) => {
        transferNote = result && result.path ? { text: verb + " " + result.path + "." } : null;
        render();
      };
      const failed = (error) => { transferNote = { warn: true, text: error.message || String(error) }; render(); };
      const format = state.settings.backupFormat;
      const label = { json: "JSON", yaml: "YAML" };
      return [
        header(page),
        card("Format", [
          row("File format", "JSON suits other tools; YAML is easier to read and edit by hand. Import reads either.", [
            el("div", { class: "segmented", role: "radiogroup", "aria-label": "File format" }, backup.formats.map((value) =>
              el("button", { text: label[value] || value, role: "radio", "aria-checked": String(format === value), "aria-pressed": String(format === value),
                onclick: () => set("backupFormat", value) }))),
          ]),
        ]),
        card("Export", [
          ...backup.parts.map((part) => row(part.title, part.detail, [toggle(chosen.has(part.id), (on) => choose(part.id, on))])),
          row("Export settings", chosen.size === backup.parts.length ? "Everything above, in one " + label[format] + " file."
            : chosen.size ? chosen.size + " of " + backup.parts.length + " parts, in one " + label[format] + " file." : "Choose at least one part.", [
            el("button", { class: "btn", text: "Export…", disabled: chosen.size === 0,
              onclick: () => request("settings.export", { format, parts: backup.parts.map((part) => part.id).filter((id) => chosen.has(id)) })
                .then((result) => finish(result, "Saved to"), failed) }),
          ]),
        ]),
        card("Import", [
          row("Import settings", "Reads a JSON or YAML file from Export, checks all of it, then replaces only the parts it holds and restarts ArfanMenu3. A file with a problem changes nothing.", [
            button("Import…", () => request("settings.import").then(() => { transferNote = null; render(); }, failed)),
          ]),
          transferNote ? el("p", { class: "note" + (transferNote.warn ? " warn" : ""), role: transferNote.warn ? "alert" : "status", text: transferNote.text }) : null,
        ], "Window positions, the App Switcher background image, Finder's own column setting and what the App Launcher has opened stay on this Mac."),
      ];
    },

    permissions(page) {
      return [header(page), ...menu3.permissions.render(state, { done: () => show("home") })];
    },

    about(page) {
      // Pressing the icon arms a native drag of the app itself (`app.dragIcon`):
      // an HTML drag cannot carry the app's file, which System Settings needs.
      const icon = menu3.permissions.dragIcon("about-app-icon", 84);
      return [
        header(page),
        card(null, [
          el("div", { class: "row" }, [
            icon,
            el("div", { class: "row-body" }, [
              el("strong", { text: state.app.name }),
              el("span", { text: "Version " + state.app.version + (state.app.channel ? " " + state.app.channel : "") }),
              el("span", { text: "Simple, private Mac utilities in one menu bar app." }),
              el("span", { class: "about-drag-hint", text: "Drag the icon into a list in System Settings to allow a permission." }),
            ]),
          ]),
        ]),
        card("Permissions", [
          row("Permissions", "What macOS lets ArfanMenu3 do, step by step, with a restart when one is needed.", [
            button("Open", () => show("permissions")),
          ]),
        ]),
        card("Settings backup", [
          row("Import & Export", "Export and import settings, as JSON or YAML, on their own page.", [
            button("Open", () => show("transfer")),
          ]),
        ]),
        card("Feedback", [
          row("Send feedback", "Say what works, what's broken, or what you'd like added. Feedback is public: anyone can read it.", [
            button("Feedback…", () => request("feedback.open")),
          ]),
        ]),
        card("Privacy", [
          row("Feedback", "Sent only when you press Send in the Feedback window, and shown on a public page.", [el("span", { text: "cf4" })]),
          row("License", null, [el("span", { text: "MIT" })]),
        ]),
      ];
    },

    debug(page) {
      if (!debugReport) {
        refreshDebug();
        return [header(page), card(null, [row("Loading…", "Reading the input engines.", [])])];
      }
      const info = debugReport;
      const seconds = (value) => (value === null || value === undefined ? "never" : value.toFixed(1) + "s ago");
      const yesNo = (value, good) => el("span", { class: "note " + (value === good ? "good" : "warn"), text: value ? "Yes" : "No" });
      return [
        header(page),
        card("MiddleClick", [
          row("Feature", "Turned on in Settings.", [yesNo(info.middleClickEnabled, true)]),
          row("Engine running", "Started, with Accessibility granted.", [yesNo(info.middleClickRunning, true)]),
          row("Event tap live", "macOS disables a tap it considers slow; a watchdog re-enables it.", [yesNo(info.tapEnabled, true)]),
          row("Times macOS disabled the tap", "Each one is a gap where clicks went through unconverted.", [
            el("span", { text: String(info.tapDisableCount) }),
          ]),
          row("System three-finger drag", "While on, macOS owns three-finger presses and MiddleClick stands down.", [
            yesNo(info.systemThreeFingerDrag, false),
          ]),
        ]),
        card("Trackpad stream", [
          row("Devices listening", null, [el("span", { text: String(info.trackpadDevices) })]),
          row("Contact frames received", "Frames only arrive while fingers are on the trackpad.", [
            el("span", { text: String(info.contactFrames) }),
          ]),
          row("Last frame", "Touch the trackpad: this should drop to under a second.", [
            el("span", { text: seconds(info.secondsSinceLastFrame) }),
          ]),
          row("Stream restarts", "A click with no recent frame re-registers the devices.", [
            el("span", { text: String(info.streamRestarts) }),
          ]),
          info.trackpadDiagnostic ? el("p", { class: "note warn", text: info.trackpadDiagnostic }) : null,
        ]),
        card("Log", [
          el("div", { class: "row" }, [
            el("div", { class: "row-body" }, [
              el("strong", { text: "Newest first" }),
              el("span", { text: "Refreshes every second while this page is open. " + info.entries.length + " entries." }),
            ]),
            el("div", { class: "row-actions" }, [
              button("Copy", () => request("debug.copy").catch(report)),
              button("Clear", () => request("debug.clear").then(refreshDebug).catch(report)),
            ]),
          ]),
          el("div", { class: "debug-log" }, info.entries.length
            ? info.entries.map((entry) => el("div", { class: "debug-line" }, [
                el("span", { class: "debug-time", text: entry.time }),
                el("span", { class: "debug-category", text: entry.category }),
                el("span", { class: "debug-message", text: entry.message }),
              ]))
            : [el("p", { class: "footnote", text: "Nothing logged yet. Three-finger click somewhere and come back." })]),
        ], "Kept in memory only, capped at 400 lines, and never written to disk."),
      ];
    },
  };

  // --- edits ---------------------------------------------------------------

  function updateGesture(id, change) {
    const definitions = state.gestures.map((gesture) => {
      const value = {
        fingerCount: gesture.fingerCount,
        direction: gesture.direction,
        shortcut: gesture.shortcut,
        enabled: gesture.enabled,
        scriptShortcutID: gesture.scriptShortcutID,
        builtInAction: gesture.builtInAction,
        openTarget: gesture.openTarget,
      };
      if (gesture.id !== id) return value;
      if ("enabled" in change) value.enabled = change.enabled;
      if ("scriptShortcutID" in change) {
        value.scriptShortcutID = change.scriptShortcutID;
        value.builtInAction = change.builtInAction;
        value.openTarget = change.openTarget;
      }
      // A gesture always keeps a chord, even while a script is selected.
      if (change.keyboardShortcut) value.shortcut = change.keyboardShortcut;
      return value;
    });
    request("gestures.set", { definitions }).catch(report);
  }

  function updateCorner(id, change) {
    const definitions = state.hotCorners.map((corner) => {
      const value = {
        position: corner.position,
        enabled: corner.enabled,
        builtInAction: corner.builtInAction,
        keyboardShortcut: corner.keyboardShortcut,
        scriptShortcutID: corner.scriptShortcutID,
        openTarget: corner.openTarget,
      };
      if (corner.id !== id) return value;
      if (Object.prototype.hasOwnProperty.call(change, "enabled")) {
        value.enabled = change.enabled;
        return value;
      }
      return { ...value, ...change };
    });
    request("hotCorners.set", { definitions }).catch(report);
  }

  /** A clash with a saved hotkey comes back as text, and nothing is stored. */
  function updateFunctionKey(id, change) {
    const definitions = state.functionKeys.keys.map((key) => {
      const value = {
        number: key.number,
        builtInAction: key.builtInAction,
        keyboardShortcut: key.keyboardShortcut,
        scriptShortcutID: key.scriptShortcutID,
        openTarget: key.openTarget,
        enabled: key.enabled,
      };
      return key.id === id ? { ...value, ...change } : value;
    });
    request("functionKeys.set", { definitions }).then((conflict) => {
      functionKeyNotice = conflict || null;
      render();
    }).catch(report);
  }

  // --- rendering -----------------------------------------------------------

  function renderSidebar() {
    document.getElementById("sidebar-settings").replaceChildren(
      ...GROUPS.map((name) =>
        menu3.group(name, visiblePages().filter((page) => page.group === name).map((page) =>
          el("li", {}, [
            el("button", {
              "aria-current": String(page.id === route && menu3.section === "settings"),
              onclick: () => {
                menu3.activate("settings");
                show(page.id);
              },
            }, [
              symbolElement(page.symbol, 14),
              el("span", { class: "name" }, [
                el("strong", { text: page.title }),
                el("span", { text: page.brief }),
              ]),
            ]),
          ]))))
        .filter(Boolean)
    );
    document.getElementById("tools").replaceChildren(...menu3.sectionButtons({ inWindow: true }));
  }

  function render() {
    if (!state) return;
    renderSidebar();
    // The Debug log redraws every second; it keeps its place. A newly shown page starts at the top.
    const shown = document.getElementById("page-" + route);
    const log = shown && !shown.hidden && shown.querySelector(".debug-log");
    const logTop = log ? log.scrollTop : 0;
    for (const page of visiblePages()) {
      const section = document.getElementById("page-" + page.id);
      section.hidden = page.id !== route;
      if (page.id === route) section.replaceChildren(...pages[page.id](page).filter(Boolean));
    }
    const freshLog = shown && shown.querySelector(".debug-log");
    if (freshLog) freshLog.scrollTop = logTop;
    reportChrome();
  }

  /** Pulls a fresh Debug Report; the page is the only thing that asks. */
  function refreshDebug() {
    return request("debug.report").then((next) => {
      debugReport = next;
      if (route === "debug") render();
    }).catch(report);
  }

  function watchDebug(on) {
    clearInterval(debugTimer);
    debugTimer = null;
    if (!on) { debugReport = null; return; }
    refreshDebug();
    debugTimer = setInterval(refreshDebug, 1000);
  }

  function show(next) {
    if (!visiblePages().some((page) => page.id === next)) return;
    route = next;
    // The Test Pad monitor only runs while the Keyboard Page is on screen.
    request("testpad.watch", { name: "superkey", on: next === "keyboard" }).catch(report);
    // A fresh process checks for permissions allowed since launch while this Page is up.
    request("permissions.watch", { on: next === "permissions" }).catch(report);
    watchDebug(next === "debug");
    document.getElementById("content").scrollTop = 0;
    render();
  }

  // --- events --------------------------------------------------------------

  function switcherSettingsSignature(snapshot) {
    if (!snapshot) return "";
    const { items, ...settings } = snapshot.appSwitcher;
    return JSON.stringify([settings, snapshot.settings.appSwitcherEnabled, snapshot.permissions.accessibilityGranted,
      snapshot.diagnostics.secureInput, snapshot.diagnostics.centerSwitcher]);
  }
  on("state", (snapshot) => {
    // App activation updates the strip frequently; do not replace a settings
    // control being edited when only the running-app list changed.
    const unchanged = (route === "appSwitcher" && switcherSettingsSignature(state) === switcherSettingsSignature(snapshot))
      || (route === "menuBarItems" && document.activeElement?.closest("#page-menuBarItems"))
      || document.activeElement?.hasAttribute?.("data-keep-draft");
    state = snapshot;
    if (!unchanged) render();
  });

  // A route this group does not own belongs to another group, which is
  // listening for the same event.
  on("navigate", (payload) => {
    // The Section's own name brings it forward on the Page it was left on.
    if (payload.route === "settings") { menu3.activate("settings"); return; }
    if (!visiblePages().some((page) => page.id === payload.route)) return;
    menu3.activate("settings");
    show(payload.route);
  });

  // Another group taking the pane changes which Sidebar row is current here.
  menu3.onSection(render);

  on("hotcorner.active", (payload) => {
    const next = payload.position || null;
    if (next === liveCorner) return;
    liveCorner = next;
    if (route === "corners") render();
  });

  on("testpad.superkey", (event) => {
    if (route !== "keyboard") return;
    if (!testPadRows.length) testPadRows.unshift([]);
    testPadRows[0].push(event);
    if (testPadRows[0].length > 12) testPadRows[0].splice(0, testPadRows[0].length - 12);
    if (event.message) testPadMessage = event.message;
    clearTimeout(rowTimer);
    rowTimer = setTimeout(() => {
      if (!testPadRows.length || !testPadRows[0].length) return;
      testPadRows.unshift([]);
      if (testPadRows.length > 4) testPadRows.length = 4;
      render();
    }, 1500);
    render();
  });

  request("state.get").then((snapshot) => {
    state = snapshot;
    render();
  }, report);
})();
