// An HTML stand-in for a native context menu. Items are {label, run, enabled, checked} or "-" for a
// separator. `onDismiss` runs when the menu closes without a choice.
export function showMenu(x, y, items, onDismiss) {
  document.getElementById("preview-menu")?.remove();
  const menu = document.createElement("div");
  menu.id = "preview-menu"; menu.setAttribute("role", "menu");
  menu.style.cssText = "position:fixed;z-index:2147483647;min-width:190px;padding:5px;border-radius:8px;background:#2b2b30f2;color:#f2f2f2;font:13px/1.3 -apple-system,system-ui;box-shadow:0 10px 30px #0007;border:1px solid #ffffff22";
  for (const item of items) {
    if (item === "-") { const line = document.createElement("hr"); line.style.cssText = "border:0;border-top:1px solid #ffffff26;margin:4px 6px"; menu.append(line); continue; }
    const button = document.createElement("button");
    button.type = "button"; button.setAttribute("role", "menuitem"); button.textContent = (item.checked ? "✓ " : "") + item.label; button.disabled = item.enabled === false;
    button.style.cssText = "display:block;width:100%;padding:4px 10px;border:0;border-radius:4px;background:none;color:inherit;font:inherit;text-align:left;cursor:default";
    button.onmouseenter = () => { if (!button.disabled) button.style.background = "#3b82f6"; };
    button.onmouseleave = () => { button.style.background = "none"; };
    if (button.disabled) button.style.opacity = ".4";
    button.onclick = () => { menu.remove(); item.run?.(); };
    menu.append(button);
  }
  document.body.append(menu);
  const box = menu.getBoundingClientRect();
  menu.style.left = Math.max(4, Math.min(x, innerWidth - box.width - 4)) + "px";
  menu.style.top = Math.max(4, Math.min(y, innerHeight - box.height - 4)) + "px";
  const dismiss = () => { if (!menu.isConnected) return; menu.remove(); onDismiss?.(); };
  const close = (event) => { if (!menu.contains(event.target)) { dismiss(); removeEventListener("pointerdown", close, true); } };
  setTimeout(() => addEventListener("pointerdown", close, true));
  addEventListener("keydown", function escape(event) { if (event.key === "Escape") { dismiss(); removeEventListener("keydown", escape); } });
}
