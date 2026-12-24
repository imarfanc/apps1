// Loads one of an app's real pages (Resources/Web/…) in the browser, after the app's preview has
// installed a stand-in for its native bridge. Nothing in Resources/Web knows about the preview.

// Every preview is served from one origin, so each app's page gets its own part of localStorage.
// The pages only call getItem, setItem and removeItem.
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

// Replaces this document with the page at `url` and runs its scripts in order, inline ones included.
// `html` is used instead of fetching when given; `base` is where the page's relative links point.
// `images` swaps image sources, for files the build copies into the bundle, also when a script sets them later.
export async function loadPage(url, { html, base = url, images = {} } = {}) {
  if (html === undefined) {
    const response = await fetch(url);
    if (!response.ok) throw new Error(`${new URL(url, location.href).pathname} could not load (${response.status})`);
    html = await response.text();
  }
  const doc = new DOMParser().parseFromString(html, "text/html");
  const scripts = [...doc.querySelectorAll("script")].map((node) => {
    node.remove();
    return { attributes: [...node.attributes].map(({ name, value }) => [name, value]), text: node.textContent };
  });
  const baseElement = doc.createElement("base"); baseElement.href = new URL(base, location.href).href; doc.head.prepend(baseElement);
  for (const [from, to] of Object.entries(images)) for (const image of doc.querySelectorAll(`img[src="${from}"]`)) image.setAttribute("src", new URL(to, location.href).href);
  document.documentElement.replaceWith(document.importNode(doc.documentElement, true));
  if (Object.keys(images).length) {
    const swap = (image) => { const to = images[image.getAttribute("src")]; if (to) image.setAttribute("src", new URL(to, location.href).href); };
    new MutationObserver((changes) => {
      for (const change of changes) for (const node of change.type === "attributes" ? [change.target] : change.addedNodes) {
        if (node.nodeType !== 1) continue;
        if (node.tagName === "IMG") swap(node); else node.querySelectorAll?.("img").forEach(swap);
      }
    }).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ["src"] });
  }
  for (const { attributes, text } of scripts) {
    const script = document.createElement("script");
    for (const [name, value] of attributes) script.setAttribute(name, value);
    if (!script.hasAttribute("src")) { script.textContent = text; document.body.append(script); continue; }
    script.src = new URL(script.getAttribute("src"), baseElement.href).href;
    await new Promise((resolve, reject) => {
      script.onload = resolve; script.onerror = () => reject(new Error("Could not load " + script.getAttribute("src")));
      document.body.append(script);
    });
  }
  // The real document finished loading before the page's scripts ran, so they hear these now.
  document.dispatchEvent(new Event("DOMContentLoaded", { bubbles: true }));
  window.dispatchEvent(new Event("load"));
}

export const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
export async function until(check, timeout = 5000) {
  const end = Date.now() + timeout;
  while (!check()) { if (Date.now() > end) throw new Error("the page did not finish starting"); await wait(20); }
}
export const ready = () => { document.documentElement.dataset.preview = "ready"; };
