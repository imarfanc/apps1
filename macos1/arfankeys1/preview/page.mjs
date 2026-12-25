export function scopeStorage(prefix) {
  const real = window.localStorage, key = (name) => prefix + ":" + name;
  const scoped = {
    getItem: (name) => real.getItem(key(name)),
    setItem: (name, value) => real.setItem(key(name), String(value)),
    removeItem: (name) => real.removeItem(key(name)),
    clear: () => clearStorage(prefix),
    key: (index) => Object.keys(real).filter((name) => name.startsWith(prefix + ":"))[index]?.slice(prefix.length + 1) ?? null,
    get length() { return Object.keys(real).filter((name) => name.startsWith(prefix + ":")).length; },
  };
  Object.defineProperty(window, "localStorage", { configurable: true, get: () => scoped });
}
export function clearStorage(prefix) {
  for (const name of Object.keys(window.localStorage)) if (name.startsWith(prefix + ":")) window.localStorage.removeItem(name);
}

// A short message at the bottom of the page, for actions only the native app can do.
export function notify(message) {
  let notice = document.getElementById("preview-notice");
  if (!notice) {
    notice = document.createElement("div");
    notice.id = "preview-notice"; notice.setAttribute("role", "status");
    notice.style.cssText = "position:fixed;right:12px;bottom:34px;z-index:2147483647;max-width:min(520px,calc(100vw - 24px));padding:9px 12px;border-radius:7px;background:#292632;color:#fff;font:12px/1.4 system-ui;box-shadow:0 8px 20px #0005;pointer-events:none";
    document.body.append(notice);
  }
  notice.textContent = message; clearTimeout(notify.timer);
  notify.timer = setTimeout(() => notice.remove(), 4000);
}

// Module scripts and fetch need a server; from disk, say how to start one.
export function needServer() {
  if (location.protocol === "file:") throw new Error("open it through a local server: run `./preview/preview.sh` from the app directory.");
}

export function showError(error) {
  const text = document.createElement("p");
  text.style.cssText = "margin:24px;font:14px/1.5 system-ui";
  text.textContent = "Could not load the preview: " + (error?.message || error);
  document.body.replaceChildren(text);
}

export const ready = () => { document.documentElement.dataset.preview = "ready"; };
