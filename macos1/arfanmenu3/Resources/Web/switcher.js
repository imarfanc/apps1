(function () {
  "use strict";
  const { request, on, el, sortable } = window.menu3;
  const grid = document.getElementById("switcher-apps");
  const status = document.getElementById("switcher-status");
  let signature = "";
  let pending = false;
  let currentItems = [];
  /** Saved pin order, which can hold apps the switcher does not show (excluded, missing). */
  let pinIDs = [];
  let hoveredID = null;
  let pointer = null;
  let clickConfig = {};
  let clickTimer;
  let clickTarget;
  let doubleClickInterval = 500;
  let dropTarget = null;
  let fileDragActive = false;
  let dropReportPending = false;
  function paintDropTarget() {
    for (const tile of grid.querySelectorAll('.switcher-tile')) {
      tile.classList.toggle('file-drop-target', tile.dataset.bundleId === dropTarget);
    }
  }
  function reportDropTargets() {
    if (dropReportPending) return;
    dropReportPending = true;
    queueMicrotask(() => {
      dropReportPending = false;
      const clip = grid.getBoundingClientRect();
      const targets = [...grid.querySelectorAll('.switcher-tile')].flatMap(tile => {
        if (!currentItems.some(item => item.bundleID === tile.dataset.bundleId && item.installed)) return [];
        const r = tile.getBoundingClientRect();
        const x = Math.max(0, clip.left, r.left), y = Math.max(0, clip.top, r.top);
        const right = Math.min(innerWidth, clip.right, r.right), bottom = Math.min(innerHeight, clip.bottom, r.bottom);
        return right > x && bottom > y ? [{bundleID: tile.dataset.bundleId, rect: {x, y, width: right - x, height: bottom - y}}] : [];
      });
      request('appSwitcher.dropTargets', {targets}).catch(fail);
    });
  }
  function dispatchClick(event, item, action) {
    if (action === "none") return;
    if (action === "menu") context(event, item).catch(fail);
    else act(item, action, event.altKey);
  }
  /** This app's own action for a click, or the global one (switcher-clicks.js). */
  function clickAction(item, click) { return window.switcherClicks.clickAction(clickConfig, item.bundleID, click); }
  function primary(event, item) {
    const single = event.shiftKey ? "activate" : clickAction(item, "singleClickAction");
    const double = clickAction(item, "doubleClickAction");
    if (event.detail === 0 || double === "none") {
      // Another app's single click may still be waiting for its double click.
      clearTimeout(clickTimer); clickTimer = null;
      dispatchClick(event, item, single); return;
    }
    if (clickTimer && clickTarget === item.bundleID) {
      clearTimeout(clickTimer); clickTimer = null;
      dispatchClick(event, item, double);
      return;
    }
    clearTimeout(clickTimer);
    clickTarget = item.bundleID;
    clickTimer = setTimeout(() => {
      clickTimer = null; dispatchClick(event, item, single);
    }, doubleClickInterval);
  }
  function secondary(event, item, button) {
    event.preventDefault();
    clearTimeout(clickTimer); clickTimer = null;
    const action = clickAction(item, button === "middle" ? "middleClickAction" : "rightClickAction");
    if (action === "none") return Promise.resolve();
    return action === "menu" ? context(event, item) : act(item, action);
  }
  let menuPending = false;
  let focusOnRender = false;

  function fail(error) { status.textContent = error.message || String(error); }
  function hideLabel() {
    if (hoveredID === null) return;
    hoveredID = null; request("appSwitcher.hover", {}).catch(fail);
  }
  function showLabel(tile, item) {
    hoveredID = item.bundleID;
    const rect = tile.getBoundingClientRect();
    request("appSwitcher.hover", { bundleID: item.bundleID, rect: { x: rect.x, y: rect.y, width: rect.width, height: rect.height } }).catch(fail);
  }
  /** The switcher is rarely the key window, where WebKit fires no hover events; the native side reports the pointer. */
  function updateHover(force) {
    if (fileDragActive || document.documentElement.classList.contains("sorting")) return;
    const tile = pointer ? document.elementFromPoint(pointer.x, pointer.y)?.closest(".switcher-tile") : null;
    const item = tile ? currentItems.find((entry) => entry.bundleID === tile.dataset.bundleId) : null;
    if (!force && (item?.bundleID ?? null) === hoveredID) return;
    if (item) showLabel(tile, item); else hideLabel();
  }
  async function backgroundMenu(event) {
    event.preventDefault();
    clearTimeout(clickTimer); clickTimer = null;
    if (menuPending) return;
    hideLabel(); menuPending = true;
    try { await request("appSwitcher.settingsMenu"); }
    finally { menuPending = false; }
  }
  async function act(item, action, hidePrevious = false) {
    if (pending) return;
    pending = true;
    status.textContent = "";
    try {
      await request("appSwitcher.action", { bundleID: item.bundleID, pid: item.pid ?? null, action, hidePrevious });
    } catch (error) { fail(error); }
    finally { pending = false; }
  }
  async function context(event, item) {
    if (menuPending) return;
    menuPending = true;
    hideLabel();
    const running = !!item.pid;
    try {
    const windows = running ? await request("appSwitcher.windows", { bundleID: item.bundleID, pid: item.pid }) : [];
    const action = await window.menu3.contextMenu(event, [
      ...windows.slice(0, 240).map((entry) => ({ id: "window:" + entry.id, title: entry.title })),
      ...(windows.length > 240 ? [{ id: "window-overflow", title: "More windows available via Show all windows", disabled: true }] : []),
      ...(windows.length ? [{ separator: true }] : []),
      { id: "showAll", title: running ? "Show all windows" : "Launch", disabled: !item.installed },
      { id: "newWindow", title: "New window", disabled: !item.installed },
      { id: "activate", title: "Activate", disabled: !running },
      { id: "toggleFullScreen", title: windows.some((entry) => entry.focused === "true" && entry.fullScreen === "true") ? "Exit Full Screen" : "Enter Full Screen", disabled: !windows.length },
      { id: "hide", title: "Hide", disabled: !running },
      { id: "quit", title: "Quit", symbol: "power", disabled: !running || item.guarded },
      { id: "forceQuit", title: "Force Quit…", symbol: "xmark.octagon", disabled: !running || item.guarded },
      { separator: true },
      { id: "reveal", title: "Reveal in Finder", disabled: !item.installed },
      { id: item.pinned ? "unpin" : "pin", title: item.pinned ? "Unpin" : "Pin" },
      { id: "exclude", title: "Exclude" },
    ]);
    if (action?.startsWith("window:")) {
      await request("appSwitcher.windows", { bundleID: item.bundleID, pid: item.pid, token: action.slice(7) });
    } else if (action) await act(item, action);
    } finally { menuPending = false; }
  }
  function render(snapshot) {
    const switcher = snapshot.appSwitcher;
    const next = JSON.stringify(switcher);
    if (next === signature) return;
    signature = next;
    const config = switcher.configuration;
    currentItems = switcher.items;
    pinIDs = (switcher.pins || []).map((app) => app.bundleID);
    clickConfig = config;
    doubleClickInterval = (switcher.doubleClickInterval || 0.5) * 1000;
    document.documentElement.dataset.appearance = config.appearance || "system";
    grid.classList.toggle("hide-active-indicator", config.showActiveIndicator === false);
    grid.classList.toggle("vertical", config.edge === "left" || config.edge === "right");
    grid.setAttribute("aria-orientation", grid.classList.contains("vertical") ? "vertical" : "horizontal");
    grid.style.setProperty("--switcher-icon", config.iconSize + "px");
    grid.style.setProperty("--switcher-spacing", config.spacing + "px");
    grid.style.setProperty("--switcher-padding", (config.padding ?? 8) + "px");
    const focusedID = document.activeElement?.dataset?.bundleId;
    const scroll = [grid.scrollLeft, grid.scrollTop];
    grid.replaceChildren(...switcher.items.map((item) => {
      const name = item.name + (!item.installed ? " — missing; reinstall or unpin in Settings" : item.pid ? "" : " — launch");
      return el("button", {
        class: "switcher-tile" + (item.hidden ? " hidden-app" : "") + (!item.installed ? " missing" : ""),
        "data-bundle-id": item.bundleID, "data-pinned": item.pinned ? "true" : null, "aria-label": name,
        "aria-pressed": String(item.active),
        onclick: (event) => primary(event, item),
        oncontextmenu: (event) => secondary(event, item, "right").catch(fail),
        onauxclick: (event) => { if (event.button === 1) secondary(event, item, "middle").catch(fail); },
        onfocus: (event) => showLabel(event.currentTarget, item),
        onblur: hideLabel,
      }, [
        item.icon ? el("img", { src: item.icon, alt: "", draggable: "false" })
          : el("span", { class: "switcher-fallback", text: item.installed ? item.name.slice(0, 1) : "!" }),
        item.pid && config.showRunningIndicator !== false ? el("span", { class: "switcher-running", "aria-hidden": "true" }) : null,
      ]);
    }));
    const boundary = switcher.items.findIndex((item, index) => index > 0 && !item.pinned && switcher.items[index - 1].pinned);
    if (config.showPinnedSeparator !== false && boundary > 0) {
      grid.insertBefore(el("span", { class: "switcher-separator", role: "separator",
        "aria-orientation": grid.classList.contains("vertical") ? "horizontal" : "vertical" }), grid.children[boundary]);
    }
    if (config.showAppCount === true) {
      grid.append(el("span", { class: "switcher-count", text: String(switcher.items.length),
        title: switcher.items.length + " apps", "aria-label": switcher.items.length + " apps" }));
    }
    if (!switcher.items.length) {
      grid.append(el("button", { class: "switcher-tile", text: "+", title: "App Switcher settings", "aria-label": "No apps. Open App Switcher settings",
        onclick: () => request("window.open", { name: "main", route: "appSwitcher" }).catch(fail) }));
    }
    grid.scrollLeft = scroll[0]; grid.scrollTop = scroll[1];
    if (focusOnRender) { grid.querySelector("button")?.focus(); focusOnRender = false; }
    else if (focusedID) Array.from(grid.children).find((node) => node.dataset.bundleId === focusedID)?.focus({ preventScroll: true });
    // The tile under a resting pointer may have moved or changed.
    if (pointer) updateHover(true);
    paintDropTarget();
    reportDropTargets();
  }
  // Pinned tiles can be dragged into a new order; the dropped tile takes the place of the one under it.
  sortable(grid, {
    items: () => Array.from(grid.querySelectorAll(".switcher-tile[data-pinned]")),
    onStart: () => { clearTimeout(clickTimer); clickTimer = null; hideLabel(); },
    onMove: (moved, target) => {
      const index = pinIDs.indexOf(target.dataset.bundleId);
      if (index >= 0) request("appSwitcher.movePin", { bundleID: moved.dataset.bundleId, index }).catch(fail);
    },
  });
  document.addEventListener("contextmenu", event => {
    if (!event.target.closest(".switcher-tile")) backgroundMenu(event).catch(fail);
  });
  grid.addEventListener("scroll", hideLabel, { passive: true });
  grid.addEventListener("scroll", reportDropTargets, { passive: true });
  new ResizeObserver(reportDropTargets).observe(grid);
  window.addEventListener("resize", reportDropTargets);
  window.addEventListener("blur", hideLabel);
  grid.addEventListener("keydown", (event) => {
    if (!["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End"].includes(event.key)) return;
    event.preventDefault();
    const nodes = Array.from(grid.querySelectorAll("button"));
    const current = nodes.indexOf(document.activeElement);
    const direction = event.key === "ArrowLeft" || event.key === "ArrowUp" ? -1 : 1;
    const index = event.key === "Home" ? 0 : event.key === "End" ? nodes.length - 1 : Math.max(0, Math.min(nodes.length - 1, current + direction));
    nodes[index]?.focus();
  });
  grid.addEventListener("wheel", (event) => {
    if (!grid.classList.contains("vertical") && grid.scrollWidth > grid.clientWidth && Math.abs(event.deltaY) > Math.abs(event.deltaX)) {
      event.preventDefault(); grid.scrollLeft += event.deltaY;
    }
  }, { passive: false });
  on("appSwitcher.contextMenu", ({ x, y, button = "right" }) => {
    const tile = document.elementFromPoint(x, y)?.closest(".switcher-tile");
    const item = currentItems.find((entry) => entry.bundleID === tile?.dataset.bundleId);
    if (item) secondary({ preventDefault() {} }, item, button).catch(fail);
    else if (button === "right") backgroundMenu({ preventDefault() {} }).catch(fail);
  });
  on("appSwitcher.pointer", ({ x, y, entered }) => {
    pointer = typeof x === "number" ? { x, y } : null;
    updateHover(entered === true);
  });
  on("appSwitcher.fileDrag", ({active, bundleID}) => {
    clearTimeout(clickTimer); clickTimer = null;
    fileDragActive = active;
    dropTarget = bundleID || null;
    hideLabel(); paintDropTarget();
  });
  on("state", render);
  on("appSwitcher.opened", () => {
    status.textContent = "";
    const first = grid.querySelector("button");
    if (first) first.focus(); else focusOnRender = true;
  });
  request("state.get").then(render, fail);
})();
