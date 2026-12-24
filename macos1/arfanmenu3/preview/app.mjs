// Loads one of ArfanMenu3's real pages with the stand-in bridge installed first. Query parameters pick the
// page and state to show; see README.md.
import { clearStorage, loadPage, needServer, notify, ready, scopeStorage, showError, until, wait } from "./page.mjs";
import { install } from "./mock.mjs";

// The popover, Quick Panel and App Switcher are small native panels over the desktop; the preview gives
// each its native size on a plain backdrop. The material behind them is the system's, so it is imitated.
const PANELS = {
  popover: "width:360px;min-height:520px;margin:24px auto",
  quick: "width:760px;max-width:calc(100vw - 32px);height:520px;margin:24px auto",
  switcher: "width:max-content;margin:24px 12px 24px auto",
  // The standalone Permissions window, at WindowManager.showPermissions' size.
  permissions: "width:640px;max-width:calc(100vw - 32px);height:760px;max-height:calc(100vh - 48px);margin:24px auto",
};
// Clipboard History's panel, at the size ClipboardPanel gives each layout (medium cards): along the bottom of
// the screen, a column at either side, or a window in the middle. `layout=` picks one.
const CLIPBOARD = {
  bottom: "position:fixed;left:10px;right:10px;bottom:10px;height:340px;margin:0",
  left: "position:fixed;left:10px;top:10px;bottom:10px;width:360px;height:auto;margin:0",
  right: "position:fixed;right:10px;top:10px;bottom:10px;width:360px;height:auto;margin:0",
  window: "width:780px;max-width:calc(100vw - 32px);height:540px;margin:40px auto",
};
// The App Launcher's page is transparent around its surfaces, each of which the app backs with a material.
const SURFACES = "html{min-height:100%;background:linear-gradient(135deg,#46597d,#232b3d 60%,#3b2d4a)}.launcher{margin:48px auto}"
  + ".launcher-surface{background:color-mix(in srgb,Canvas 62%,transparent);backdrop-filter:blur(30px) saturate(1.6);box-shadow:0 18px 50px #0008}";

const params = new URLSearchParams(location.search);
try {
  needServer();
  if (params.has("reset")) clearStorage("arfanmenu3");
  scopeStorage("arfanmenu3");
  const page = params.get("page") || "main";
  const layout = CLIPBOARD[params.get("layout")] ? params.get("layout") : "bottom";
  if (page === "clipboard") PANELS.clipboard = CLIPBOARD[layout];
  const bridge = await install({ notify, surface: page, theme: params.get("theme"), layout, access: params.get("access"), macos: params.get("macos") });
  // The build copies Resources/AppIcon.png into Web/ as app-icon.png.
  await loadPage(`../Resources/Web/${page}.html`, { images: { "app-icon.png": "../Resources/AppIcon.png" } });
  if (PANELS[page]) {
    document.documentElement.style.cssText += ";min-height:100%;background:linear-gradient(135deg,#46597d,#232b3d 60%,#3b2d4a)";
    document.body.style.cssText += `;${PANELS[page]};border-radius:12px;overflow:auto;background:color-mix(in srgb,Canvas 72%,transparent);backdrop-filter:blur(30px) saturate(1.6);box-shadow:0 18px 50px #0008`;
  }
  if (page === "launcher") document.head.append(Object.assign(document.createElement("style"), { textContent: SURFACES }));
  // The popover page hides its own overflow, because AppKit sizes the popover to it (popover.height).
  // Here the browser frame is the limit, so let the page scroll to the popover's bottom edge.
  if (page === "popover") document.head.append(Object.assign(document.createElement("style"), { textContent: "html{overflow:auto!important}body{margin-bottom:24px!important}" }));
  await wait(50);
  if (params.has("route")) bridge.navigate(params.get("route"));
  if (page === "quick") bridge.open("quickPanel.opened");
  if (page === "switcher") bridge.open("appSwitcher.opened");
  if (page === "launcher") bridge.open("launcher.opened");
  if (page === "clipboard") bridge.open("clipboard.opened", { layout });
  await until(() => document.body.children.length);
  ready();
} catch (error) { showError(error); }
