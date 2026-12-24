// The App Launcher: type to find an app, move with the arrow keys, open with Return.
//
// Summoned by a hotkey from anywhere, so the keyboard comes first and the
// search field keeps focus throughout. The app list comes from
// `launcher.apps`, not the State Snapshot, which carries only the settings:
// layout, pins and hidden apps.

(function () {
  "use strict";

  const { request, on, el, report, contextMenu, sortable } = window.menu3;
  const { rank } = window.launcherSearch;

  let state = null;
  let apps = [];
  let usage = {};
  let scanned = false;
  let query = "";
  let selected = 0;
  /** The apps on screen, in keyboard order. */
  let order = [];
  /** One element per app, kept so moving between searches never reloads an icon. */
  const tiles = new Map();

  const root = document.getElementById("launcher");
  const searchField = document.getElementById("search");
  const resultsNode = document.getElementById("results");
  const pathNode = document.getElementById("path");

  window.menu3.symbol("magnifyingglass", 20).then((url) => {
    document.getElementById("search-icon").style.webkitMaskImage = "url(" + url + ")";
  }, () => {});

  // --- model -----------------------------------------------------------------

  function config() {
    return (state && state.launcher && state.launcher.configuration) || { layout: "grid", iconSize: 56 };
  }

  function pinIDs() {
    return ((state && state.launcher && state.launcher.pins) || []).map((pin) => pin.id);
  }

  function categories() {
    return (state && state.launcher && state.launcher.categories) || [];
  }

  function pinByID(id) {
    return ((state && state.launcher && state.launcher.pins) || []).find((pin) => pin.id === id);
  }

  /** Sections while nothing is typed; one ranked run of results while searching. */
  function sections() {
    const hidden = new Set(((state && state.launcher && state.launcher.hidden) || []).map((app) => app.id));
    const visible = apps.filter((app) => !hidden.has(app.id));
    const pins = pinIDs();
    if (query.trim()) {
      return [{ id: "results", title: null, apps: rank(visible, query, { usage, pins }).map((result) => result.app) }];
    }
    const byID = new Map(visible.map((app) => [app.id, app]));
    const inCategory = (categoryID) => state.launcher.pins.filter((pin) => (pin.categoryID ?? null) === categoryID).map((pin) => byID.get(pin.id)).filter(Boolean);
    const rest = visible.filter((app) => !pins.includes(app.id));
    return [
      ...categories().map((category) => ({ id: "category:" + category.id, title: category.name, apps: inCategory(category.id) })),
      { id: "pinned", title: "Pinned", apps: inCategory(null) },
      { id: "applications", title: "Applications", apps: rest.filter((app) => app.group !== "other") },
      { id: "other", title: "Other", apps: rest.filter((app) => app.group === "other") },
    ].filter((section) => section.apps.length);
  }

  function setApps(payload) {
    apps = (payload && payload.apps) || [];
    usage = (payload && payload.usage) || {};
    scanned = !!(payload && payload.scanned);
    const ids = new Set(apps.map((app) => app.id));
    for (const id of tiles.keys()) if (!ids.has(id)) tiles.delete(id);
    render(false);
  }

  function refreshApps() {
    request("launcher.apps").then(setApps, report);
  }

  // --- drawing ---------------------------------------------------------------

  /** One icon size for both layouts, so switching layout reuses the image. */
  function iconURL(app) {
    if (app.icon) return app.icon;
    const pixels = Math.round(Math.max(config().iconSize, 32) * Math.max(window.devicePixelRatio || 1, 2));
    return "menu3-icon://" + app.path.split("/").map(encodeURIComponent).join("/") + "?size=" + pixels;
  }

  function fallbackIcon(app) {
    return el("span", { class: "launcher-icon fallback", "aria-hidden": "true", text: (app.name[0] || "?").toUpperCase() });
  }

  function tile(app, pinned) {
    let node = tiles.get(app.id);
    if (!node) {
      const icon = el("img", { class: "launcher-icon", alt: "", draggable: "false" });
      icon.addEventListener("error", () => icon.replaceWith(fallbackIcon(app)));
      node = el("button", { class: "launcher-item", type: "button", role: "option", tabindex: "-1", "data-id": app.id }, [
        icon, el("span", { class: "launcher-name" }), el("span", { class: "launcher-badge" }),
      ]);
      node.addEventListener("click", () => openApp(node.dataset.id));
      node.addEventListener("contextmenu", (event) => itemMenu(event, node.dataset.id));
      tiles.set(app.id, node);
    }
    const icon = node.querySelector("img.launcher-icon");
    const src = iconURL(app);
    if (icon && icon.dataset.src !== src) { icon.dataset.src = src; icon.src = src; }
    node.querySelector(".launcher-name").textContent = app.name;
    node.querySelector(".launcher-badge").textContent = [pinned ? "Pinned" : null, app.running ? "Running" : null].filter(Boolean).join(" · ");
    node.title = app.name;
    node.classList.toggle("running", !!app.running);
    // Pins can be dragged into a new order while they show as Pinned.
    if (pinned && !query.trim()) node.dataset.pinned = "true"; else delete node.dataset.pinned;
    return node;
  }

  function emptyText() {
    if (!scanned && !apps.length) return "Finding apps…";
    return query.trim() ? "No apps match “" + query.trim() + "”" : "No apps";
  }

  /** `reveal` scrolls the selected tile into view; a snapshot or a rescan redraws in place instead. */
  function render(reveal = true) {
    if (!state) return;
    const current = config();
    root.dataset.layout = current.layout;
    root.style.setProperty("--launcher-icon", current.iconSize + "px");
    const list = sections();
    const pins = new Set(pinIDs());
    order = list.flatMap((section) => section.apps);
    selected = Math.min(selected, Math.max(0, order.length - 1));
    if (!order.length) {
      resultsNode.replaceChildren(el("div", { class: "launcher-empty" }, [el("p", { text: emptyText() })]));
    } else {
      resultsNode.replaceChildren(...list.map((section) => el("section", { class: "launcher-section", "aria-label": section.title || "Results" }, [
        section.title ? el("h2", { class: "launcher-section-title", text: section.title }) : null,
        el("div", { class: "launcher-items", role: "group" }, section.apps.map((app) => tile(app, pins.has(app.id)))),
      ])));
    }
    markSelection(reveal);
    reportLayout();
  }

  function markSelection(reveal = true) {
    order.forEach((app, index) => tiles.get(app.id).setAttribute("aria-selected", String(index === selected)));
    const app = order[selected];
    pathNode.textContent = app ? app.path : "";
    const node = app && tiles.get(app.id);
    if (reveal && node && node.scrollIntoView) node.scrollIntoView({ block: "nearest" });
  }

  // --- layout ----------------------------------------------------------------

  let lastLayout = "";

  /** Tells the panel its size and where the surfaces are, so it can put materials behind them. */
  function reportLayout() {
    const box = root.getBoundingClientRect();
    const surfaces = Array.from(root.querySelectorAll(".launcher-surface"))
      .filter((node) => node.offsetParent !== null)
      .map((node) => {
        const rect = node.getBoundingClientRect();
        const radius = parseFloat(getComputedStyle(node).borderTopLeftRadius) || 0;
        return {
          x: Math.round(rect.left - box.left), y: Math.round(rect.top - box.top),
          width: Math.round(rect.width), height: Math.round(rect.height),
          radius: Math.min(radius, rect.width / 2, rect.height / 2, 200),
        };
      });
    const layout = { width: Math.round(box.width), height: Math.round(box.height), surfaces };
    const text = JSON.stringify(layout);
    if (text === lastLayout) return;
    lastLayout = text;
    request("launcher.layout", layout).catch(report);
  }

  new ResizeObserver(reportLayout).observe(root);

  // --- actions ---------------------------------------------------------------

  function openApp(id) {
    if (id) request("launcher.launch", { id }).catch(report);
  }

  function selectedApp() {
    return order[selected];
  }

  function togglePin(id) {
    request("launcher.edit", { id, action: pinIDs().includes(id) ? "unpin" : "pin" }).catch(report);
  }

  /** The pins beside it in its own category, which is what earlier and later mean. */
  function categoryPins(id) {
    const categoryID = pinByID(id)?.categoryID ?? null;
    return state.launcher.pins.filter((pin) => (pin.categoryID ?? null) === categoryID).map((pin) => pin.id);
  }

  function movePin(id, by) {
    const siblings = categoryPins(id), neighbour = siblings[siblings.indexOf(id) + by];
    if (neighbour) request("launcher.movePin", { id, index: pinIDs().indexOf(neighbour) }).catch(report);
  }

  function setConfig(changes) {
    request("settings.set", { key: "launcher", value: Object.assign({}, config(), changes) }).catch(report);
  }

  function openSettings() {
    request("window.open", { name: "main", route: "launcher" }).catch(report);
    request("launcher.close").catch(report);
  }

  /** Escape clears the search first, and closes only an empty App Launcher. */
  function escape() {
    if (query) {
      query = searchField.value = "";
      selected = 0;
      render();
    } else {
      request("launcher.close").catch(report);
    }
  }

  // --- menus -----------------------------------------------------------------

  function viewItems() {
    const layout = config().layout;
    return [
      { id: "layout-grid", title: "Grid", checked: layout === "grid" },
      { id: "layout-list", title: "List", checked: layout === "list" },
      { separator: true },
      { id: "settings", title: "App Launcher Settings…" },
    ];
  }

  function runMenuChoice(choice, id) {
    switch (choice) {
      case "open": openApp(id); break;
      case "reveal": request("launcher.reveal", { id }).catch(report); break;
      case "pin": case "unpin": case "hide": request("launcher.edit", { id, action: choice }).catch(report); break;
      case "earlier": movePin(id, -1); break;
      case "later": movePin(id, 1); break;
      case "layout-grid": setConfig({ layout: "grid" }); break;
      case "layout-list": setConfig({ layout: "list" }); break;
      case "settings": openSettings(); break;
      default:
        if (choice?.startsWith("category:")) request("launcher.pinCategory", { id, categoryID: choice.slice(9) || null }).catch(report);
    }
  }

  function itemMenu(event, id) {
    event.stopPropagation();
    const index = order.findIndex((app) => app.id === id);
    if (index >= 0) { selected = index; markSelection(); }
    const pin = pinByID(id), siblings = pin ? categoryPins(id) : [], at = siblings.indexOf(id);
    contextMenu(event, [
      { id: "open", title: "Open" },
      { id: "reveal", title: "Show in Finder", symbol: "folder" },
      { separator: true },
      at < 0 ? { id: "pin", title: "Pin", symbol: "pin" } : { id: "unpin", title: "Unpin", symbol: "pin.slash" },
      ...(at >= 0 && siblings.length > 1 ? [
        { id: "earlier", title: "Move Earlier", disabled: at === 0 },
        { id: "later", title: "Move Later", disabled: at === siblings.length - 1 },
      ] : []),
      ...(pin ? categories().filter((category) => category.id !== pin.categoryID)
        .map((category) => ({ id: "category:" + category.id, title: "Move to " + category.name })) : []),
      ...(pin?.categoryID ? [{ id: "category:", title: "Remove from " + (categories().find((category) => category.id === pin.categoryID)?.name ?? "category") }] : []),
      { id: "hide", title: "Hide from App Launcher", symbol: "eye.slash" },
      { separator: true },
      ...viewItems(),
    ]).then((choice) => { runMenuChoice(choice, id); searchField.focus(); }, report);
  }

  resultsNode.addEventListener("contextmenu", (event) => {
    if (event.target.closest(".launcher-item")) return;
    contextMenu(event, viewItems()).then((choice) => runMenuChoice(choice, null), report);
  });

  // --- dragging pins ---------------------------------------------------------

  // The dragged app takes the place of the one it is dropped on, and joins its category.
  sortable(resultsNode, {
    items: () => Array.from(resultsNode.querySelectorAll(".launcher-item[data-pinned]")),
    onMove: (moved, target) => {
      const id = moved.dataset.id, index = pinIDs().indexOf(target.dataset.id);
      if (index < 0) return;
      const categoryID = pinByID(target.dataset.id).categoryID ?? null;
      const joined = (pinByID(id)?.categoryID ?? null) === categoryID ? Promise.resolve() : request("launcher.pinCategory", { id, categoryID });
      joined.then(() => request("launcher.movePin", { id, index })).catch(report);
    },
  });

  // --- keyboard --------------------------------------------------------------

  /** Left and right step through the order; up and down go to the nearest tile in the next row. */
  function move(direction) {
    if (!order.length) return;
    if (direction === "left" || direction === "right") {
      selected = Math.min(Math.max(0, selected + (direction === "left" ? -1 : 1)), order.length - 1);
      markSelection();
      return;
    }
    const boxes = order.map((app) => tiles.get(app.id).getBoundingClientRect());
    const current = boxes[selected];
    const centre = current.left + current.width / 2;
    const below = direction === "down";
    const rows = boxes.map((box, index) => ({ box, index }))
      .filter(({ box }) => below ? box.top > current.top + 1 : box.top < current.top - 1);
    if (!rows.length) return;
    const top = below ? Math.min(...rows.map(({ box }) => box.top)) : Math.max(...rows.map(({ box }) => box.top));
    const row = rows.filter(({ box }) => Math.abs(box.top - top) < 2);
    row.sort((a, b) => Math.abs(a.box.left + a.box.width / 2 - centre) - Math.abs(b.box.left + b.box.width / 2 - centre));
    selected = row[0].index;
    markSelection();
  }

  searchField.addEventListener("input", () => {
    query = searchField.value;
    selected = 0;
    render();
  });

  // The field never gives up focus, so every key is handled here.
  document.addEventListener("keydown", (event) => {
    if (event.isComposing) return;
    const app = selectedApp();
    const command = event.metaKey && !event.ctrlKey;
    const plain = !event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey;
    const key = event.key.length === 1 ? event.key.toLowerCase() : event.key;
    let handled = true;
    if (key === "Escape") escape();
    else if (key === "Enter") { if (app) command ? request("launcher.reveal", { id: app.id }).catch(report) : openApp(app.id); }
    else if (key === "ArrowUp" && plain) move("up");
    else if (key === "ArrowDown" && plain) move("down");
    else if ((key === "ArrowLeft" || key === "ArrowRight") && command && event.altKey) { if (app) movePin(app.id, key === "ArrowLeft" ? -1 : 1); }
    // In a list the field keeps left and right for its caret.
    else if ((key === "ArrowLeft" || key === "ArrowRight") && plain && config().layout === "grid") move(key === "ArrowLeft" ? "left" : "right");
    else if (key === "Tab" && !event.metaKey) move(event.shiftKey ? "left" : "right");
    else if (command && !event.shiftKey && key === "p") { if (app) togglePin(app.id); }
    else if (command && event.shiftKey && key === "h") { if (app) request("launcher.edit", { id: app.id, action: "hide" }).catch(report); }
    else if (command && !event.shiftKey && key === "l") setConfig({ layout: config().layout === "grid" ? "list" : "grid" });
    else if (command && key === ",") openSettings();
    else if (command && /^[1-9]$/.test(key)) { const target = order[Number(key) - 1]; if (target) openApp(target.id); }
    else if (command && key === "w") request("launcher.close").catch(report);
    // ArfanMenu3's own menu would quit, hide or minimize it rather than the app behind.
    else if (command && ["q", "h", "m"].includes(key)) {}
    else {
      handled = false;
      if (document.activeElement !== searchField) searchField.focus();
    }
    if (handled) event.preventDefault();
  });

  // A click on the transparent space between surfaces is a click outside.
  document.addEventListener("mousedown", (event) => {
    if (!event.target.closest(".launcher-surface")) request("launcher.close").catch(report);
  });
  resultsNode.addEventListener("click", () => searchField.focus());

  // --- events ----------------------------------------------------------------

  on("state", (snapshot) => {
    state = snapshot;
    render(false);
  });

  on("launcher.apps", setApps);
  on("launcher.escape", escape);

  // Each opening starts clean rather than resuming the last search.
  on("launcher.opened", () => {
    query = searchField.value = "";
    selected = 0;
    resultsNode.scrollTop = 0;
    searchField.focus();
    render();
    refreshApps();
  });

  request("state.get").then((snapshot) => {
    state = snapshot;
    render();
    searchField.focus();
  }, report);
  refreshApps();
  reportLayout();
})();
