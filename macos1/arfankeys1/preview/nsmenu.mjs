// An HTML look-alike of an NSMenu with section headers, check marks and submenus.
// Items: { title, run, checked, enabled, icon, submenu: [...] },
// { header: "Layout" } or "-" for a separator.

let open = null;

export function closeMenus() {
  if (!open) return;
  const { root, onClose } = open;
  open = null;
  root.remove();
  removeEventListener("pointerdown", outside, true);
  removeEventListener("keydown", escape, true);
  removeEventListener("blur", closeMenus);
  onClose?.();
}
function outside(event) { if (!open?.root.contains(event.target)) closeMenus(); }
function escape(event) { if (event.key === "Escape") { event.preventDefault(); closeMenus(); } }

export function showMenu(items, x, y, onClose) {
  closeMenus();
  const root = document.createElement("div");
  root.className = "nsmenu-layer";
  document.body.append(root);
  open = { root, onClose };
  const menu = build(items, root, 0);
  place(menu, x, y);
  setTimeout(() => {
    addEventListener("pointerdown", outside, true);
    addEventListener("keydown", escape, true);
    addEventListener("blur", closeMenus);
  });
}

function build(items, root, depth) {
  const menu = document.createElement("div");
  menu.className = "nsmenu"; menu.setAttribute("role", "menu"); menu.dataset.depth = depth;
  const hasChecks = items.some((item) => item?.checked !== undefined || item?.icon);
  let child = null, timer = 0;
  const closeChild = () => { child?.menu.remove(); child?.row.classList.remove("open"); child = null; };
  for (const item of items) {
    if (item === "-") { menu.append(Object.assign(document.createElement("div"), { className: "nsmenu-separator" })); continue; }
    if (item.header) { menu.append(Object.assign(document.createElement("div"), { className: "nsmenu-header", textContent: item.header })); continue; }
    const row = document.createElement("div");
    row.className = "nsmenu-item"; row.setAttribute("role", "menuitem"); row.tabIndex = -1;
    if (item.enabled === false) row.setAttribute("aria-disabled", "true");
    if (item.indent) row.style.paddingLeft = (hasChecks ? 22 : 10) + 10 * item.indent + "px";
    const mark = document.createElement("span");
    mark.className = "nsmenu-mark";
    if (item.icon) mark.innerHTML = item.icon; else if (item.checked) mark.textContent = "✓";
    if (hasChecks) row.append(mark);
    const title = Object.assign(document.createElement("span"), { className: "nsmenu-title", textContent: item.title });
    row.append(title);
    if (item.hint) row.append(Object.assign(document.createElement("span"), { className: "nsmenu-hint", textContent: item.hint }));
    if (item.submenu) {
      row.setAttribute("aria-haspopup", "menu");
      row.append(Object.assign(document.createElement("span"), { className: "nsmenu-arrow", textContent: "›" }));
    }
    row.addEventListener("pointerenter", () => {
      clearTimeout(timer);
      for (const other of menu.querySelectorAll(":scope > .nsmenu-item.hover")) other.classList.remove("hover");
      if (item.enabled !== false) row.classList.add("hover");
      if (child && child.row !== row) closeChild();
      if (item.submenu && !child) timer = setTimeout(() => {
        child = { row, menu: build(item.submenu, root, depth + 1) };
        row.classList.add("open");
        const box = row.getBoundingClientRect();
        place(child.menu, box.right - 2, box.top - 5, box.left + 2);
      }, 90);
    });
    row.addEventListener("pointerleave", () => { if (!child || child.row !== row) row.classList.remove("hover"); });
    row.addEventListener("click", (event) => {
      event.stopPropagation();
      if (item.enabled === false || item.submenu) return;
      closeMenus();
      // Like NSMenu: the action runs after the menu has closed.
      setTimeout(() => item.run?.());
    });
    menu.append(row);
  }
  root.append(menu);
  return menu;
}

/** Opens at (x, y); a submenu flips to the left of its parent (`leftEdge`) when it would run off the page. */
function place(menu, x, y, leftEdge) {
  const box = menu.getBoundingClientRect();
  let left = x;
  if (left + box.width > innerWidth - 4) left = leftEdge !== undefined ? leftEdge - box.width : innerWidth - box.width - 4;
  menu.style.left = Math.max(4, left) + "px";
  menu.style.top = Math.max(4, Math.min(y, innerHeight - box.height - 4)) + "px";
}
