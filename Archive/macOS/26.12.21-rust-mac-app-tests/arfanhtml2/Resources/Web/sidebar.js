// The sidebar's list. The app (Sources/Sidebar.swift) sends
//   { type: "state", folder, apps: [{ id, name, about, color, group }], open, problem }
// to window.receive, with the apps already in order. This page sends, through the `app` message handler:
//   { type: "backgroundPress" }  a press on unused sidebar space can move the window
//   { type: "ready" }            the page has loaded
//   { type: "open", id, page? }         an app was clicked
//   { type: "openFolder" }       open the current folder in Finder
//   { type: "switchLibrary", id } selects a known library
//   startServer, openLibrary, openBrowser, copyURL request native actions without accepting commands or URLs.
"use strict";

const $ = (id) => document.getElementById(id);
const tell = (message) => window.webkit.messageHandlers.app.postMessage(message);

/** The hues for the colour words an _app.yaml can use. */
const HUES = {
  primary: 225,
  secondary: 285,
  accent: 172,
  info: 203,
  success: 145,
  warning: 32,
  error: 355,
};
/** A hue for an app that names no colour: the same one every time for the same name. */
const hueOf = (name) => [...name].reduce((sum, c) => (sum * 31 + c.codePointAt(0)) % 360, 7);

function row(app, open, link) {
  const button = document.createElement("button");
  button.type = "button";
  button.className = "app";
  button.title = link?.path || app.about || app.id;
  button.dataset.page = link?.path || "";
  if (link) button.classList.add("shortcut");
  button.dataset.id = app.id;
  if (app.id === open) button.setAttribute("aria-current", "page");
  const tile = document.createElement("span");
  tile.className = "tile";
  tile.setAttribute("aria-hidden", "true");
  tile.style.setProperty("--hue", Object.hasOwn(HUES, app.color) ? HUES[app.color] : hueOf(app.id));
  tile.textContent = [...app.name][0].toUpperCase();
  const name = document.createElement("span");
  name.className = "name";
  if (link) tile.textContent = "↳";
  else if (app.icon) {
    const image = new Image(22, 22);
    image.alt = "";
    image.src = "data:image/svg+xml;base64," + app.icon;
    tile.replaceChildren(image);
  }
  name.textContent = link?.label || app.name;
  button.append(tile, name);
  // Opens as the mouse goes down, like the Mac's own sidebars. A click from the keyboard has no mouse (detail 0).
  button.onmousedown = (event) => {
    if (event.button === 0 && !event.ctrlKey) {
      if (expanded) showDrawer(false);
      tell({ type: "open", id: app.id, page: link?.path || "" });
    }
  };
  button.onclick = (event) => {
    if (event.detail === 0) {
      if (expanded) showDrawer(false, true);
      tell({ type: "open", id: app.id, page: link?.path || "" });
    }
  };
  return button;
}

let current, shownList, expanded = false;
function showDrawer(open, focus = false) {
  expanded = !!current.rail && open;
  $("drawer").hidden = !!current.rail && !expanded;
  $("browse").setAttribute("aria-expanded", String(expanded));
  document.body.classList.toggle("expanded", expanded);
  if (current.rail && !current.preview) tell({ type: "drawer", open: expanded });
  if (focus) (expanded ? $("search") : $("browse")).focus();
}
$("browse").onclick = () => showDrawer(!expanded, true);
$("closeDrawer").onclick = () => showDrawer(false, true);
window.toggleDrawer = () => showDrawer(!expanded, true);
document.addEventListener("keydown", event => {
  if (!current?.rail || $("preferences").open) return;
  if (event.key === "Escape" && expanded) {
    event.preventDefault();
    showDrawer(false, true);
  }
});
$("icons").onkeydown = event => {
  const items = [...$("icons").querySelectorAll("button")];
  const index = items.indexOf(event.target);
  if (event.key === "ArrowRight") {
    showDrawer(true, true);
    return;
  }
  const next = { ArrowDown: index + 1, ArrowUp: index - 1, Home: 0, End: items.length - 1 }[event.key];
  if (next !== undefined) {
    event.preventDefault();
    items[(next + items.length) % items.length].focus();
  }
};
function render(state) {
  const mode = $("mode").value;
  const query = $("search").value.trim().toLowerCase();
  const list = JSON.stringify([state.apps, mode, query, state.library]);
  if (list !== shownList) {
    shownList = list;
    const groups = new Map();
    for (const app of state.apps) {
      const links = app.links || [];
      if (
        ![
          app.id,
          app.name,
          app.about,
          app.space,
          app.group,
          ...(app.tags || []),
          ...links.flatMap((link) => [link.label, link.path]),
        ]
          .join(" ")
          .toLowerCase()
          .includes(query)
      )
        continue;
      let keys = [app.group || (state.library ? "Root" : "")];
      if (app.section) keys = [app.section];
      else if (mode === "space") keys = [app.space || "No space"];
      else if (mode === "tag") keys = app.tags?.length ? app.tags : ["Untagged"];
      else if (mode === "none") keys = [""];
      for (const key of new Set(keys)) {
        if (!groups.has(key)) groups.set(key, []);
        groups.get(key).push(app);
      }
    }
    const rows = [];
    const rank = (key) => ({ Root: -1, "Needs attention": 1, "Standalone HTML": 2 })[key] || 0;
    for (const [key, apps] of [...groups].sort(
      ([a], [b]) => rank(a) - rank(b) || a.localeCompare(b),
    )) {
      if (key) {
        const title = document.createElement("h2");
        title.textContent = key + "  ·  " + apps.length;
        rows.push(title);
      }
      for (const app of apps) {
        rows.push(row(app, state.open));
        for (const link of app.links || []) rows.push(row(app, state.open, link));
      }
    }
    $("list").replaceChildren(...rows);
    const seen = new Set();
    const icons = [];
    for (const item of rows) {
      if (!item.dataset.id || item.dataset.page || seen.has(item.dataset.id)) continue;
      seen.add(item.dataset.id);
      const icon = item.cloneNode(true);
      icon.title = item.querySelector(".name").textContent;
      icon.setAttribute("aria-label", icon.title);
      icon.querySelector(".name").remove();
      icon.onclick = () => {
        if (expanded) showDrawer(false);
        tell({ type: "open", id: icon.dataset.id, page: "" });
      };
      icons.push(icon);
    }
    $("icons").replaceChildren(...icons);
  }
  for (const icon of $("icons").querySelectorAll("button")) {
    if (icon.dataset.id === state.open) icon.setAttribute("aria-current", "page");
    else icon.removeAttribute("aria-current");
  }
  const active = state.apps.find((app) => app.id === state.open);
  const page = active?.links?.find((link) => link.path === state.page)?.path || "";
  let first;
  for (const button of $("list").querySelectorAll(".app")) {
    if (button.dataset.id !== state.open || button.dataset.page !== page)
      button.removeAttribute("aria-current");
    else {
      button.setAttribute("aria-current", "page");
      first ||= button;
    }
  }
  if (!query) first?.scrollIntoView({ block: "nearest" });
  const none = !$("list").childElementCount;
  $("list").hidden = none;
  $("empty").hidden = !none;
  $("empty").textContent =
    state.problem || (query ? "No matches." : "The selected catalog is empty. Press ⌘R to refresh.");
  $("folder-name").textContent = state.library || state.folder.split("/").pop() || state.folder;
  $("folder").title = state.folder + " (open in Finder, ⌘O)";
  $("count").textContent = state.apps.filter((app) => !app.section).length || "";
  $("server").hidden = !state.server;
  const start = $("startServer");
  start.textContent = state.running
    ? "Server running"
    : state.busy || state.checking
      ? "Checking server…"
      : "Start server in Rex…";
  start.classList.toggle("running", !!state.running);
  start.disabled = !!(state.busy || state.checking || state.running);
  $("openLibrary").disabled = !!state.busy;
  $("openBrowser").disabled = state.busy || !active;
}
let feedback = 0;
function resetCopy() {
  feedback++;
  $("copyURL").textContent = "Copy URL";
  $("copyStatus").textContent = "";
}
window.copyResult = (ok) => {
  const token = ++feedback;
  $("copyURL").textContent = ok ? "Copied" : "Failed";
  $("copyStatus").textContent = ok ? "URL copied" : "Could not copy URL";
  setTimeout(() => {
    if (token === feedback) resetCopy();
  }, 1500);
};
window.receive = (state) => {
  if (state.type !== "state") return;
  if (current?.address !== state.address) resetCopy();
  $("copyURL").disabled = !state.address;
  if (current?.folder !== state.folder || current?.mode !== state.mode) {
    $("mode").value = state.mode || "folder";
    $("search").value = "";
  }
  if (typeof state.panelVisible === "boolean") $("panel").hidden = !state.panelVisible;
  else $("panel-toggle").hidden = false;
  const library = $("library");
  if (!library.options.length) {
    for (const id of state.libraries) {
      const option = document.createElement("option");
      option.value = option.textContent = id;
      library.append(option);
    }
  }
  library.value = state.library;
  library.title = state.folder;
  library.disabled = !!state.busy;
  $("tools").hidden = !state.library;
  const rail = state.rail === true;
  if (current?.rail && !rail && state.preview) $("panel").hidden = false;
  if (rail !== current?.rail) expanded = false;
  $("settings").hidden = !state.preview;
  document.body.classList.toggle("rail", rail);
  $("rail").hidden = !rail;
  $("panel-toggle").hidden = rail || !state.preview;
  $("closeDrawer").hidden = !rail;
  if (rail) $("panel").hidden = false;
  current = state;
  showDrawer(expanded);
  render(state);
};
$("panel-toggle").onclick = () => {
  $("panel").hidden = !$("panel").hidden;
  $("panel-toggle").setAttribute("aria-expanded", String(!$("panel").hidden));
};
$("settings").onclick = () => {
  $("styleChoice").value = current.rail ? "rail" : "list";
  $("preferences").showModal();
};
$("done").onclick = () => {
  $("preferences").close();
  tell({ type: "setRail", rail: $("styleChoice").value === "rail" });
};
$("library").onchange = () => tell({ type: "switchLibrary", id: $("library").value });
$("search").oninput = $("mode").onchange = () => render(current);
for (const type of ["startServer", "openLibrary", "openBrowser", "copyURL"])
  $(type).onclick = () => tell({ type });
$("finder").onclick = () => tell({ type: "openFolder" });
$("folder").onclick = () => tell({ type: "openFolder" });
// Let WebKit identify blank space even after the list has scrolled or been filtered.
document.addEventListener("mousedown", (event) => {
  if (event.button !== 0 || !event.target.matches("body, #rail, #icons, #drawer, #list, #panel, #tools, #server, footer")) return;
  const bounds = event.target.getBoundingClientRect();
  if (event.clientX - bounds.left >= event.target.clientWidth) return;
  tell({ type: "backgroundPress" });
});
tell({ type: "ready" });
