// The launcher page of every app preview: links to the states it can show, one at a time in a frame.
// Each state is a URL relative to the app's preview folder, so the links also work on their own.
//
// `views` is a list of [label, target] pairs. A plain string in the list starts a group with that name
// ("Settings", "Panels"…); the states after it, up to the next string, show in one labelled row. A list
// with no strings shows as one row, as before.
import { clearStorage } from "./page.mjs";

export function launch({ views, storage }) {
  const frame = document.getElementById("frame"), nav = document.getElementById("views");
  const states = views.filter((entry) => Array.isArray(entry));
  const show = (target) => {
    frame.src = target || states[0][1];
    for (const link of nav.querySelectorAll("a")) link.setAttribute("aria-current", String(link.dataset.target === (target || states[0][1])));
  };

  // Split into groups: [name or null, [[label, target], …]].
  const groups = [];
  for (const entry of views) {
    if (typeof entry === "string") groups.push([entry, []]);
    else {
      if (!groups.length) groups.push([null, []]);
      groups.at(-1)[1].push(entry);
    }
  }
  nav.classList.toggle("grouped", groups.some(([name]) => name));
  for (const [name, entries] of groups) {
    if (!entries.length) continue;
    const row = document.createElement("div");
    row.className = "group";
    row.setAttribute("role", "group");
    if (name) {
      const label = document.createElement("span");
      label.className = "group-label";
      label.textContent = name;
      label.id = "group-" + name.toLowerCase().replace(/[^a-z0-9]+/g, "-");
      row.setAttribute("aria-labelledby", label.id);
      nav.append(label);
    }
    for (const [label, target] of entries) {
      const link = document.createElement("a");
      link.href = target; link.textContent = label; link.dataset.target = target;
      link.onclick = (event) => { if (event.metaKey || event.ctrlKey) return; event.preventDefault(); history.replaceState(null, "", "#" + target); show(target); };
      row.append(link);
    }
    nav.append(row);
  }
  document.getElementById("reset").onclick = () => { clearStorage(storage); show(decodeURIComponent(location.hash.slice(1))); };
  show(decodeURIComponent(location.hash.slice(1)));
}
