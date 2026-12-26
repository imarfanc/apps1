// A stand-in for ArfanMenu3's native side (Sources/Bridge/WebBridge.swift): the `menu3` request handler,
// which replies to each {type, payload}, and the `chrome` handler. Changes update a sample StateSnapshot
// (sample.mjs) and are sent back as a `state` event, the way WindowManager.broadcastState does.
import { showMenu } from "./menu.mjs";
import { apps, colorHexes, gestureDefaults, launcherApps, paletteActions, paletteMenus, snapshot, superKeyStatus } from "./sample.mjs";

// SF Symbols only exist on the Mac, so a symbol is drawn with a bundled Lucide icon of the same idea.
const LUCIDE = [
  [/folder/, "folder"], [/terminal|applescript|curlybraces|chevron.left.forwardslash/, "terminal"], [/gear|slider/, "settings"], [/globe|safari|network|wifi|link/, "globe"],
  [/star/, "star"], [/heart/, "heart"], [/trash/, "trash-2"], [/doc|note/, "file-text"], [/magnifyingglass/, "search"], [/bolt/, "zap"], [/hammer|wrench/, "hammer"],
  [/play/, "play"], [/eye/, "eye"], [/sparkles|wand/, "sparkles"], [/grid|app|macwindow|rectangle|dock|menubar/, "app-window"], [/clock|timer/, "history"],
  [/chart/, "database"], [/ladybug/, "bug"], [/info|hand.wave/, "book-open"], [/drive|cpu/, "cpu"], [/cloud/, "cloud"], [/arrow|chevron/, "chevron-right"],
  [/plus/, "plus"], [/minus/, "minus"], [/xmark/, "x"], [/checkmark/, "check"], [/copy|clipboard|on.doc/, "copy"], [/pencil|square.and.pencil/, "pencil"],
];
// The pages forbid fetch (connect-src 'none'), so every icon is read before the page loads.
const icons = new Map();
const preloadSymbols = () => Promise.all([...new Set(LUCIDE.map(([, name]) => name))].map(async (name) => {
  icons.set(name, await fetch(new URL(`./icons/${name}.svg`, import.meta.url)).then((response) => response.ok ? response.text() : "").catch(() => ""));
}));
function symbolImage(name) {
  const svg = icons.get(LUCIDE.find(([pattern]) => pattern.test(name))?.[1]) || '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="7" fill="none" stroke="#000" stroke-width="2"/></svg>';
  return "data:image/svg+xml," + encodeURIComponent(svg.replace(/currentColor/g, "#000"));
}
// The screenshot sounds, built the way ScreenshotSound.swift builds them (same notes, lengths, fades and
// volumes), played through Web Audio.
const SOUNDS = {
  shot: { notes: [[880, 0], [1318.51, 0.07]], length: 0.6, fade: 0.16, volume: 0.4 },
  copy: { notes: [[1567.98, 0]], length: 0.16, fade: 0.035, volume: 0.22 },
  save: { notes: [[659.25, 0], [987.77, 0.06]], length: 0.32, fade: 0.08, volume: 0.28 },
  discard: { notes: [[587.33, 0], [392.0, 0.06]], length: 0.32, fade: 0.08, volume: 0.26 },
};
let chimeContext = null;
function playChime(kind = "shot") {
  const AudioContextType = globalThis.AudioContext || globalThis.webkitAudioContext;
  const sound = SOUNDS[kind] || SOUNDS.shot;
  if (!AudioContextType) return;
  chimeContext ??= new AudioContextType();
  const rate = chimeContext.sampleRate, count = Math.round(sound.length * rate), fade = sound.fade, tail = Math.round(0.03 * rate);
  const buffer = chimeContext.createBuffer(1, count, rate), samples = buffer.getChannelData(0);
  for (const [hertz, start] of sound.notes) {
    for (let index = Math.round(start * rate); index < count; index++) {
      const time = index / rate - start, rise = Math.min(1, time / 0.004), turn = 2 * Math.PI * hertz * time;
      samples[index] += rise * (Math.sin(turn) * Math.exp(-time / fade) + 0.3 * Math.sin(2 * turn) * Math.exp(-time / (fade / 2))
        + 0.08 * Math.sin(3 * turn) * Math.exp(-time / (fade / 3)));
    }
  }
  for (let index = count - tail; index < count; index++) samples[index] *= (count - index) / tail;
  const peak = samples.reduce((most, value) => Math.max(most, Math.abs(value)), 0);
  for (let index = 0; index < count; index++) samples[index] = samples[index] / peak * 0.8 * sound.volume;
  const source = chimeContext.createBufferSource();
  source.buffer = buffer;
  source.connect(chimeContext.destination);
  source.start();
}

// An app icon: a rounded square in a colour picked from the name, with its first letter.
function appIcon(bundleID, knownName) {
  const name = knownName ?? apps.find(([id]) => id === bundleID)?.[1] ?? bundleID.split(".").pop();
  const colors = Object.values(colorHexes), color = colors[[...bundleID].reduce((sum, char) => sum + char.charCodeAt(0), 0) % colors.length];
  return "data:image/svg+xml," + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect x="4" y="4" width="56" height="56" rx="13" fill="${color}"/><text x="32" y="43" font-family="-apple-system,system-ui" font-size="30" font-weight="600" text-anchor="middle" fill="#fff">${name[0].toUpperCase()}</text></svg>`);
}

const KEY_NAMES = { 0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 12: "Q", 13: "W", 14: "E", 15: "R", 17: "T", 31: "O", 35: "P", 40: "K", 43: ",", 45: "N", 49: "Space" };
/** KeyShortcut.displayName, for the keys the preview records or ships. */
function chordName({ keyCode, modifiers }) {
  return [[262144, "⌃"], [524288, "⌥"], [131072, "⇧"], [1048576, "⌘"]].filter(([flag]) => modifiers & flag).map(([, sign]) => sign).join("")
    + (KEY_NAMES[keyCode] ?? "Key " + keyCode);
}
// Clipboard History's sample items: one of each kind, from different apps and times, one pinned.
// The picture is drawn here, since the app sends a small JPEG thumbnail as a data URL.
function drawThumb(width, height, paint) {
  const canvas = document.createElement("canvas");
  Object.assign(canvas, { width, height });
  paint(canvas.getContext("2d"), width, height);
  return canvas.toDataURL("image/jpeg", 0.85);
}
function clipboardSamples() {
  const now = Date.now(), minute = 60e3;
  const calendar = drawThumb(320, 208, (g, w, h) => {
    const sky = g.createLinearGradient(0, 0, w, h); sky.addColorStop(0, "#e85d3a"); sky.addColorStop(1, "#b13a1f");
    g.fillStyle = sky; g.fillRect(0, 0, w, h);
    g.fillStyle = "#fff"; g.font = "600 30px -apple-system, system-ui, sans-serif"; g.fillText("2027", 18, 44);
    g.fillStyle = "rgba(255,255,255,.85)";
    for (let row = 0; row < 4; row++) for (let col = 0; col < 7; col++) g.fillRect(18 + col * 42, 70 + row * 32, 34, 24);
  });
  const shot = drawThumb(320, 200, (g, w, h) => {
    g.fillStyle = "#1f2a44"; g.fillRect(0, 0, w, h);
    g.fillStyle = "#3b4f7a"; g.fillRect(0, 0, w, 22);
    for (const [x, color] of [[12, "#ff5f57"], [28, "#febc2e"], [44, "#28c840"]]) { g.fillStyle = color; g.beginPath(); g.arc(x, 11, 5, 0, 7); g.fill(); }
    g.fillStyle = "#e7ecf7"; for (let line = 0; line < 6; line++) g.fillRect(20, 40 + line * 24, 120 + ((line * 53) % 140), 10);
  });
  const item = (fields) => ({ title: null, name: null, trashed: false, trashedAt: null, files: null, app: null, bundleID: null, pinned: false, thumb: null, width: null, height: null, bytes: null, characters: null, ...fields });
  return [
    item({ id: "c-mail", kind: "text", app: "Mail", bundleID: "com.apple.mail", copiedAt: now - 3 * minute,
      text: "Hi Sam, the invoice for November is attached. Let me know if the totals look right and I'll send the next one on the 1st.", characters: 122 }),
    item({ id: "c-term", kind: "code", app: "Terminal", bundleID: "com.apple.Terminal", copiedAt: now - 25 * minute, name: "Self-test steps",
      text: "git status --short\ncd macos1/arfanmenu3\n./build.sh --selftest", characters: 76 }),
    item({ id: "c-color", kind: "color", app: "Safari", bundleID: "com.apple.Safari", copiedAt: now - 2 * 60 * minute, text: "#FF6B35" }),
    item({ id: "c-link", kind: "link", app: "Google Chrome", bundleID: "com.google.Chrome", copiedAt: now - 8 * 60 * minute,
      text: "https://www.apple.com/macos/whats-new/", title: "macOS: What's new", characters: 38 }),
    item({ id: "c-image", kind: "image", app: "Preview", bundleID: "com.apple.Preview", copiedAt: now - 17 * 60 * minute,
      text: "Image", thumb: calendar, width: 1840, height: 1200, bytes: 612000 }),
    item({ id: "c-file", kind: "file", app: "Finder", bundleID: "com.apple.finder", copiedAt: now - 18 * 60 * minute,
      text: "/Users/you/Desktop/Screenshot 26.11.25 at 09.14.02.png", files: ["/Users/you/Desktop/Screenshot 26.11.25 at 09.14.02.png"], thumb: shot, bytes: 1480000 }),
    item({ id: "c-yt1", kind: "link", app: "Google Chrome", bundleID: "com.google.Chrome", copiedAt: now - 4 * minute, text: "https://www.youtube.com/shorts/C2TFetmLij8", characters: 42 }),
    item({ id: "c-yt2", kind: "link", app: "Google Chrome", bundleID: "com.google.Chrome", copiedAt: now - 6 * minute, text: "https://www.youtube.com/watch?v=kHzAJZmV10o", characters: 43 }),
    item({ id: "c-mjimg", kind: "link", app: "Google Chrome", bundleID: "com.google.Chrome", copiedAt: now - 8 * minute, text: "https://cdn.midjourney.com/462d9e00-5fe4-4621-93dd-a08e19f9e597/0_2.png", characters: 72 }),
    item({ id: "c-mjvid", kind: "link", app: "Google Chrome", bundleID: "com.google.Chrome", copiedAt: now - 9 * minute, text: "https://cdn.midjourney.com/video/6bf9cfe3-f950-42a7-a755-30646577b4a3/0.mp4", characters: 75 }),
    item({ id: "c-link2", kind: "link", app: "Slack", bundleID: "com.tinyspeck.slackmacgap", copiedAt: now - 26 * 60 * minute, text: "https://github.com/apple/swift", characters: 29 }),
    item({ id: "c-files", kind: "file", app: "Finder", bundleID: "com.apple.finder", copiedAt: now - 2 * 24 * 60 * minute,
      text: "/Users/you/Documents/Invoices/November.pdf", files: ["/Users/you/Documents/Invoices/November.pdf", "/Users/you/Documents/Invoices/October.pdf"], bytes: 284000 }),
    item({ id: "c-safari", kind: "text", app: "Safari", bundleID: "com.apple.Safari", copiedAt: now - 3 * 24 * 60 * minute,
      text: "Val Town shuts down on Jan 1, 2027. Move everything to cf4 by Dec 20.", characters: 69 }),
    item({ id: "c-notes", kind: "text", app: "Notes", bundleID: "com.apple.Notes", copiedAt: now - 5 * 24 * 60 * minute, pinned: true,
      text: "Gas: regular 2.89, plus 3.19, diesel 3.49", characters: 41 }),
    // In the Trash: deleted an hour ago, and a pinned one deleted yesterday.
    item({ id: "c-old", kind: "text", app: "Messages", bundleID: "com.apple.MobileSMS", copiedAt: now - 6 * 60 * minute,
      text: "Running 10 minutes late, start without me.", characters: 42, trashed: true, trashedAt: now - 60 * minute }),
    item({ id: "c-oldpin", kind: "link", app: "Safari", bundleID: "com.apple.Safari", copiedAt: now - 9 * 24 * 60 * minute, pinned: true,
      text: "https://developer.apple.com/news/", title: "Apple Developer News", characters: 33, trashed: true, trashedAt: now - 24 * 60 * minute }),
  ];
}

const presetActions = (bundleID) => ({ "com.apple.finder": paletteActions.finder, "com.google.Chrome": paletteActions.chrome })[bundleID] ?? paletteActions.default;

// What `access=` sets up on the Permissions screens (PermissionCenter's answers), and `macos=27.3` the new names.
const ACCESS = {
  none: { accessibilityGranted: false, screenRecordingGranted: false, waitingForRelaunch: [] },
  ready: { accessibilityGranted: true, screenRecordingGranted: false, waitingForRelaunch: [] },
  waiting: { accessibilityGranted: true, screenRecordingGranted: false, waitingForRelaunch: ["screenRecording"] },
  all: { accessibilityGranted: true, screenRecordingGranted: true, waitingForRelaunch: [] },
};

export async function install({ notify, surface, theme, layout, access, macos }) {
  await preloadSymbols();
  const stored = (() => { try { return JSON.parse(localStorage.getItem("snapshot")); } catch { return null; } })();
  const state = stored?.app ? { ...snapshot(), ...stored } : snapshot();
  // A snapshot kept from before categories, or from when they were capitalized and pins started in the first.
  if (!state.launcher.categories || state.launcher.categories[0]?.name === "First") {
    state.launcher.categories = snapshot().launcher.categories;
    for (const pin of state.launcher.pins) pin.categoryID = null;
  }
  // A snapshot kept from before App Switcher's rename has App Palette's old shape and no backup format.
  if (!state.appSwitcher || !state.appPalette?.settings) Object.assign(state, { appSwitcher: snapshot().appSwitcher, appPalette: snapshot().appPalette });
  state.settings.backupFormat ??= "json";
  state.screenshots ??= snapshot().screenshots;
  state.clipboard ??= snapshot().clipboard;
  // Saved before the Screenshots Page had its file and card options.
  state.screenshots.options ??= snapshot().screenshots.options;
  state.screenshots.options.playSound ??= true;
  state.screenshots.defaultFileName ??= snapshot().screenshots.defaultFileName;
  state.builtInActions = snapshot().builtInActions;
  // Permissions are the Mac's, not a setting: never kept, set for this load by access= and macos=.
  state.permissions = { ...snapshot().permissions, ...structuredClone(ACCESS[access] || {}), splitAccessibility: macos === "27.3" };
  // theme=classic|liquid shows that theme for this load only.
  if (["classic", "liquid"].includes(theme)) state.settings.theme = theme;
  // App Switcher tiles show the icon each item carries; the app fills it from the running app.
  for (const item of state.appSwitcher.items) item.icon = appIcon(item.bundleID);
  let browsers = [["com.apple.Safari", "Safari", true], ["com.google.Chrome", "Google Chrome", false], ["org.mozilla.firefox", "Firefox", false]].map(([bundleID, name, isDefault]) => ({ bundleID, name, isDefault }));
  let pointer = { x: 40, y: 40 };
  addEventListener("pointerdown", (event) => { pointer = { x: event.clientX, y: event.clientY }; }, true);
  addEventListener("contextmenu", (event) => { pointer = { x: event.clientX, y: event.clientY }; }, true);

  const event = (name, payload) => setTimeout(() => window.menu3?.dispatch({ event: name, payload }));
  function currentState() {
    const result = structuredClone(state);
    Object.assign(result.diagnostics, superKeyStatus(result));
    return result;
  }
  // Every change is kept, like the app's UserDefaults, and every open surface hears the new snapshot.
  const changed = () => { localStorage.setItem("snapshot", JSON.stringify(state)); event("state", currentState()); };
  const find = (id) => state.shortcuts.items.find((item) => item.id === id);

  // Clipboard History keeps its items here, not in the snapshot: the app sends them by `clipboard.items`.
  const clipboard = {
    items: clipboardSamples(),
    // ClipboardOptions.payload, read from the Settings Page's saved options; layout= overrides the layout for this load.
    get options() {
      const saved = state.clipboard.options;
      return { layout: ["bottom", "left", "right", "window"].includes(layout) ? layout : saved.layout, pasteOnReturn: saved.pasteOnReturn, pinnedInMain: saved.pinnedInMain === true, boardResetMinutes: saved.boardResetMinutes ?? 3, tintBoards: saved.tintBoards !== false, look: saved.look };
    },
  };
  const clipboardReply = () => structuredClone({ items: clipboard.items, options: clipboard.options });
  const clipboardChanged = () => event("clipboard.items", clipboardReply());
  const clipboardItem = (id) => {
    const item = clipboard.items.find((entry) => entry.id === id);
    if (!item) throw new Error("That item is no longer in the history.");
    return item;
  };
  /** Copying or pasting puts it on the pasteboard again, so it comes back to the front as the newest copy. */
  const clipboardToFront = (item) => {
    clipboard.items = [{ ...item, copiedAt: Date.now(), trashed: false, trashedAt: null }, ...clipboard.items.filter((entry) => entry !== item)];
    clipboardChanged();
  };

  for (const app of state.appPalette.settings.apps) for (const item of app.actions) item.kind ??= "shortcut";

  /** AppModel.addAppPaletteApps: on with its preset's actions, or back on if it was already there. */
  function addPaletteApp(bundleID, name) {
    const apps = state.appPalette.settings.apps, existing = apps.find((app) => app.bundleID === bundleID);
    if (existing) existing.enabled = true;
    else apps.push({ bundleID, name, enabled: true, actions: structuredClone(presetActions(bundleID)) });
    state.appPalette.presets.forEach((preset) => { if (preset.bundleID === bundleID) preset.added = true; });
    changed(); return null;
  }

  /** Apps opened in this preview, which then have menus to pick from. */
  const launched = new Set();

  async function answer(type, payload = {}) {
    switch (type) {
      case "state.get": return currentState();
      case "settings.set": {
        const { key, value } = payload;
        if (key === "menuBarItems") state.menuBarItems = value;
        else if (key === "appSwitcher") state.appSwitcher.configuration = { alignmentMargin: value.margin, ...value };
        else if (key === "appSwitcherHotkey") { state.appSwitcher.hotkey = value; state.appSwitcher.hotkeyDisplayName = value ? "⌥⌘P" : null; }
        else if (key === "launcher") state.launcher.configuration = value;
        else if (key === "appPalette") {
          // The app re-encodes each shortcut with its displayName; recorded ones arrive without.
          for (const app of value.apps) {
            if (app.actions.length > 24 || new Set(app.actions.map((item) => item.id)).size !== app.actions.length) return "Invalid layout";
            for (const item of app.actions) {
              item.kind ??= "shortcut";
              if (item.kind === "divider" || item.kind === "spacer") {
                if (Object.keys(item).some((key) => !["kind", "id"].includes(key))) return "Invalid decoration";
                continue;
              }
              if (item.kind === "menuItem" ? item.shortcut || !Array.isArray(item.menuPath) || item.menuPath.length < 2 || !item.menuPath.every((title) => title?.trim?.())
                : item.kind !== "shortcut" || !item.shortcut) return "Invalid action";
              for (const key of ["shortcut", "rightClick", "middleClick"]) {
                if (item[key]) item[key].displayName ??= chordName(item[key]);
              }
            }
          }
          state.appPalette.settings = value;
          state.appPalette.presets.forEach((preset) => { preset.added = value.apps.some((app) => app.bundleID === preset.bundleID); });
        }
        else if (key === "screenshotHotkey") { state.screenshots.hotkey = value; state.screenshots.hotkeyDisplayName = value ? "⌃⇧4" : null; }
        else if (key === "screenshotOptions") state.screenshots.options = value;
        else if (key === "clipboardOptions") { state.clipboard.options = value; clipboardChanged(); }
        else if (key === "clipboardHotkey") { state.clipboard.hotkey = value; state.clipboard.hotkeyDisplayName = value ? "⌃⌥V" : null; }
        else if (key === "launcherHotkey") { state.launcher.hotkey = value; state.launcher.hotkeyDisplayName = value ? "⌃⌥⌘K" : null; }
        else if (key === "shortcutPanelHotkey") { state.shortcuts.panelHotkey = value; state.shortcuts.panelHotkeyDisplayName = value ? "⌥Space" : null; }
        else if (key in state.settings) state.settings[key] = value;
        else throw new Error("Unknown setting " + key);
        if (key === "keepAwakeEnabled") state.keepAwake = { isRunning: value, elapsedSeconds: 0, diagnostic: null };
        changed(); return null;
      }
      case "gestures.set":
        state.gestures = payload.definitions.map((item) => {
          const current = state.gestures.find((g) => g.id === `${item.fingerCount}-${item.direction}`);
          const shortcutDisplayName = item.shortcut ? current.shortcutDisplayName ?? "⌃⌥⌘K" : null;
          return { ...current, ...item, id: `${item.fingerCount}-${item.direction}`, shortcutDisplayName };
        });
        // StateSnapshot.gestureConflict: three- and four-finger swipes compare within their count.
        const paired = (g) => g.fingerCount === 3 || g.fingerCount === 4;
        for (const gesture of state.gestures) {
          const sends = (g) => (g.builtInAction || g.scriptShortcutID || !g.shortcut ? null : `${g.shortcut.keyCode}-${g.shortcut.modifiers}`);
          const others = sends(gesture) ? state.gestures.filter((g) => g.id !== gesture.id && g.enabled && sends(g) === sends(gesture)
            && (g.fingerCount === gesture.fingerCount || !paired(g) || !paired(gesture))) : [];
          const name = (g) => `${g.fingerCount}-finger ${g.title[0].toLowerCase()}${g.title.slice(1)}`;
          gesture.conflict = others.length ? `${gesture.shortcutDisplayName} is also sent by ${others.map(name).join(" and ")}.` : null;
        }
        changed(); return null;
      case "gestures.restore": state.gestures = gestureDefaults(); changed(); return null;
      case "hotCorners.set":
        state.hotCorners = state.hotCorners.map((corner) => {
          const next = payload.definitions.find((item) => item.position === corner.position);
          return next ? { ...corner, ...next, keyboardDisplayName: next.keyboardShortcut ? corner.keyboardDisplayName ?? "⌃⌥⌘K" : null } : corner;
        });
        changed(); return null;
      // AppModel.setFunctionKeys: a saved hotkey on the bare key would hold it; the sample has none.
      case "functionKeys.set":
        state.functionKeys.keys = state.functionKeys.keys.map((key) => {
          const next = payload.definitions.find((item) => item.number === key.number);
          return next ? { ...key, ...next, keyboardDisplayName: next.keyboardShortcut ? next.keyboardShortcut.displayName ?? key.keyboardDisplayName ?? "⌃⌥⌘K" : null } : key;
        });
        changed(); return null;
      case "shortcuts.upsert": {
        const item = { ...payload.shortcut, colorHex: colorHexes[payload.shortcut.color], validSymbol: payload.shortcut.symbolName, isRunning: false, lastResult: find(payload.shortcut.id)?.lastResult ?? null, updatedAt: new Date().toISOString() };
        const at = state.shortcuts.items.findIndex((other) => other.id === item.id);
        if (at < 0) state.shortcuts.items.push(item); else state.shortcuts.items[at] = item;
        changed(); return null;
      }
      case "shortcuts.delete": state.shortcuts.items = state.shortcuts.items.filter((item) => item.id !== payload.id); changed(); return null;
      case "shortcuts.duplicate": {
        const copy = { ...structuredClone(find(payload.id)), id: crypto.randomUUID(), order: state.shortcuts.items.length + 1 };
        copy.name += " copy"; copy.hotkey = null; copy.hotkeyDisplayName = null;
        state.shortcuts.items.push(copy); changed(); return { id: copy.id };
      }
      case "shortcuts.togglePin": find(payload.id).isPinned = !find(payload.id).isPinned; changed(); return null;
      case "shortcuts.run": {
        const item = find(payload.id); item.isRunning = true; changed(); event("run.started", { id: item.id });
        setTimeout(() => {
          item.isRunning = false;
          item.lastResult = { stdout: `Preview: “${item.name}” would run with ${item.language} here.\n`, stderr: "", exitCode: 0, wasCancelled: false, succeeded: true, endedAt: new Date().toISOString() };
          changed(); event("run.finished", { id: item.id });
        }, 700);
        return null;
      }
      case "shortcuts.stop": return null;
      case "presets.browsers": return { browsers };
      case "presets.setBrowser":
        browsers = browsers.map((browser) => ({ ...browser, isDefault: browser.bundleID === payload.bundleID }));
        event("presets.browsers", { browsers }); return null;
      case "presets.apps": return apps.map(([bundleID, name], index) => ({ pid: 400 + index, name, bundleID, guarded: bundleID === "com.apple.finder" }));
      case "presets.windows": return { rows: apps.slice(1, 6).map(([, name], index) => [name, `${name} window`, String(80 + index * 40), String(60 + index * 30), "1200", "800"]) };
      case "presets.appIcon": return { dataURL: appIcon(payload.bundleID) };
      case "symbol.image": return { dataURL: symbolImage(payload.name), name: payload.name };
      case "hotkey.record":
        notify("Preview: the app waits for you to press a shortcut; the preview picks ⌃⌥⌘K.");
        return { keyCode: 40, modifiers: 1048576 | 524288 | 262144, displayName: "⌃⌥⌘K" };
      case "hotkey.conflict": return null;
      case "appSwitcher.windows": return [];
      case "contextMenu.show":
        return new Promise((resolve) => showMenu(pointer.x, pointer.y, payload.items.map((item) => item.separator ? "-" : { label: item.title, enabled: !item.disabled, run: () => resolve(item.id) }), () => resolve(null)));
      // DebugReport (Sources/Bridge/DebugReport.swift)
      case "debug.report": return { accessibilityGranted: true, middleClickEnabled: state.settings.middleClickEnabled, middleClickRunning: state.settings.middleClickEnabled, tapEnabled: true, tapDisableCount: 0,
        systemThreeFingerDrag: false, trackpadDevices: 1, contactFrames: 0, secondsSinceLastFrame: null, streamRestarts: 0, trackpadDiagnostic: null, uptime: performance.now() / 1000, entries: [] };
      case "popover.height": case "testpad.watch": case "debug.clear": case "appSwitcher.hover": case "appSwitcher.dropTargets": return null;
      case "popover.close": case "quickPanel.close": case "appSwitcher.dismiss": return null;
      case "systemControls.set": state.systemControls[payload.kind] = payload.value; changed(); return null;
      // App volume (AppModel.setAppVolume): a new app must be one holding audio; a saved one changes in place.
      case "volume.set": {
        const saved = state.volume.adjusted.find((app) => app.bundleID === payload.bundleID);
        const live = state.volume.apps.find((app) => app.bundleID === payload.bundleID);
        if (saved) Object.assign(saved, { volume: payload.volume, muted: payload.muted });
        else if (live) state.volume.adjusted.push({ bundleID: live.bundleID, name: live.name, volume: payload.volume, muted: payload.muted, running: true, playing: live.playing });
        else throw new Error("That app is not using sound any more.");
        if (live) live.adjusted = true;
        changed(); return null;
      }
      case "volume.remove":
        state.volume.adjusted = state.volume.adjusted.filter((app) => app.bundleID !== payload.bundleID);
        for (const app of state.volume.apps) if (app.bundleID === payload.bundleID) app.adjusted = false;
        changed(); return null;
      case "volume.openPrivacy": notify("Preview: the app opens System Settings › Privacy & Security › Screen & System Audio Recording."); return null;
      case "superKey.reset": Object.assign(state.settings, { superKeyEnabled: false, superKeyTrigger: "capsLock" }); changed(); return null;
      case "actions.chooseFile": notify("Preview: the app shows a file picker; the preview picks ~/Documents."); return "/Users/you/Documents";
      // App Switcher lists (WebBridge.appSwitcherChoose / appSwitcherList / switcherAction)
      case "appSwitcher.choose": {
        const list = payload.excluding ? state.appSwitcher.exclusions : state.appSwitcher.pins;
        const next = apps.find(([bundleID]) => !list.some((app) => app.bundleID === bundleID));
        if (next) list.push({ bundleID: next[0], name: next[1] });
        notify("Preview: the app shows an app picker; the preview adds " + (next ? next[1] : "nothing") + "."); changed(); return null;
      }
      case "appSwitcher.addClickException": {
        const list = state.appSwitcher.configuration.clickExceptions ||= [];
        const listed = (id) => list.some((entry) => entry.bundleID.toLowerCase() === id.toLowerCase());
        const next = payload.bundleID ? [payload.bundleID, payload.name] : apps.find(([bundleID]) => !listed(bundleID));
        if (next && !listed(next[0])) list.push({ bundleID: next[0], name: next[1] });
        if (!payload.bundleID) notify("Preview: the app shows an app picker; the preview adds " + (next ? next[1] : "nothing") + ".");
        changed(); return null;
      }
      case "appSwitcher.list": {
        const key = payload.action === "unexclude" ? "exclusions" : "pins", list = state.appSwitcher[key];
        const at = list.findIndex((app) => app.bundleID.toLowerCase() === payload.bundleID.toLowerCase());
        if (at < 0) throw new Error("That saved app is no longer in the list.");
        if (payload.action === "unpin" || payload.action === "unexclude") list.splice(at, 1);
        else if (payload.action === "up" && at > 0) [list[at - 1], list[at]] = [list[at], list[at - 1]];
        else if (payload.action === "down" && at + 1 < list.length) [list[at + 1], list[at]] = [list[at], list[at + 1]];
        changed(); return null;
      }
      case "appSwitcher.sortPins": case "launcher.sortPins": {
        const list = type === "launcher.sortPins" ? state.launcher.pins : state.appSwitcher.pins;
        list.sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true }));
        if (type === "appSwitcher.sortPins") {
          const order = list.map((app) => app.bundleID);
          state.appSwitcher.items.sort((a, b) => (order.includes(a.bundleID) ? order.indexOf(a.bundleID) : 1e9) - (order.includes(b.bundleID) ? order.indexOf(b.bundleID) : 1e9));
        }
        changed(); return null;
      }
      case "appSwitcher.movePin": {
        const pins = state.appSwitcher.pins, from = pins.findIndex((app) => app.bundleID.toLowerCase() === payload.bundleID.toLowerCase());
        if (from < 0) throw new Error("That saved app is no longer in the list.");
        pins.splice(Math.min(payload.index, pins.length - 1), 0, ...pins.splice(from, 1));
        // AppSwitcherEngine lists pinned items first, in pin order.
        const order = pins.map((app) => app.bundleID);
        state.appSwitcher.items.sort((a, b) => (order.includes(a.bundleID) ? order.indexOf(a.bundleID) : 1e9) - (order.includes(b.bundleID) ? order.indexOf(b.bundleID) : 1e9));
        changed(); return null;
      }
      case "appSwitcher.action": {
        const item = state.appSwitcher.items.find((app) => app.bundleID === payload.bundleID), saved = item && { bundleID: item.bundleID, name: item.name };
        if (payload.action === "pin" && saved && !state.appSwitcher.pins.some((app) => app.bundleID === saved.bundleID)) state.appSwitcher.pins.push(saved);
        else if (payload.action === "unpin") state.appSwitcher.pins = state.appSwitcher.pins.filter((app) => app.bundleID !== payload.bundleID);
        else if (payload.action === "exclude" && saved) state.appSwitcher.exclusions.push(saved);
        else { notify(`Preview: the app would ${payload.action === "forceQuit" ? "ask, then force quit" : payload.action} ${item ? item.name : "that app"}.`); return null; }
        changed(); return null;
      }
      case "appSwitcher.toggle": notify("Preview: the app shows or hides App Switcher at the screen edge."); return null;
      case "appSwitcher.settingsMenu": notify("Preview: the app shows App Switcher's native settings menu."); return null;
      case "appSwitcher.backgroundFile": case "appSwitcher.backgroundURL":
        notify("Preview: the app saves the chosen image locally and uses it as the background."); return null;
      case "appSwitcher.backgroundRemove":
        state.appSwitcher.background = { available: false, source: "", loading: false }; state.appSwitcher.configuration.backgroundMode = "material";
        changed(); return null;
      // Launch Groups (WebBridge.launch / chooseApps)
      case "presets.groups.set": state.launchGroups = payload.groups; changed(); return null;
      case "presets.chooseApps": {
        const group = state.launchGroups.find((entry) => entry.id === payload.groupID);
        const next = group && apps.find(([bundleID]) => !group.apps.some((app) => app.bundleID === bundleID));
        if (next) { group.apps.push({ bundleID: next[0], name: next[1] }); changed(); }
        return { added: next ? 1 : 0 };
      }
      case "presets.launch": launched.add(payload.bundleID); notify("Preview: the app opens that app."); return null;
      case "presets.launchGroup": notify("Preview: the app opens those apps."); return null;
      case "presets.quit": notify("Preview: the app asks that app to quit."); return null;
      case "settings.export": {
        const format = payload?.format ?? state.settings.backupFormat, parts = payload?.parts ?? state.backup.parts.map((part) => part.id);
        notify(`Preview: the app saves ${parts.length === state.backup.parts.length ? "every setting" : parts.join(", ")} as one ${format.toUpperCase()} file.`);
        return { path: `/Users/you/Desktop/ArfanMenu3-${parts.length === 1 ? parts[0] : "settings"}-26.11.02.${format}` };
      }
      case "settings.import": notify("Preview: the app reads a JSON or YAML file, checks all of it, asks first, replaces the parts it holds and restarts."); return null;
      // App Palette (WebBridge.appPaletteAddApps / addPreset / resetActions)
      case "appPalette.addApps": notify("Preview: the app shows the Applications folder; the preview adds Notes."); return addPaletteApp("com.apple.Notes", "Notes");
      case "appPalette.addPreset": {
        const preset = state.appPalette.presets.find((entry) => entry.bundleID === payload.bundleID);
        return addPaletteApp(payload.bundleID, preset?.name ?? payload.bundleID);
      }
      case "appPalette.menuItems": {
        // Finder and Chrome are running; any other app is not until the picker's Open button is used.
        if (!state.appPalette.settings.apps.some((app) => app.bundleID === payload.bundleID)) throw new Error("That app is no longer in App Palette.");
        const items = paletteMenus[payload.bundleID] ?? (launched.has(payload.bundleID) ? paletteMenus["com.apple.finder"] : null);
        return items ? { status: "ready", menu: { items: structuredClone(items), complete: true } } : { status: "notRunning" };
      }
      case "appPalette.resetActions": {
        const app = state.appPalette.settings.apps.find((entry) => entry.bundleID === payload.bundleID);
        if (!app) return "That app is no longer in App Palette.";
        app.actions = structuredClone(presetActions(app.bundleID)); changed(); return null;
      }
      case "shortcuts.export": notify("Preview: the app saves the Shortcut Library as JSON."); return { path: "/Users/you/Desktop/ArfanMenu3-shortcuts-26.10.29.json" };
      case "shortcuts.import": notify("Preview: the app replaces the Shortcut Library from a JSON file, after asking."); return null;
      case "debug.copy": notify("Preview: the app copies the Debug log."); return null;
      case "permissions.request":
        // macOS 27.3 has no prompt, so the app opens the list; before it, macOS's own prompt appears.
        notify(state.permissions.splitAccessibility
          ? "Preview: the app opens System Settings › Privacy & Security › System & App Protection Override. Pretending you turned it on…"
          : "Preview: macOS asks whether ArfanMenu3 may control this Mac. Pretending you allowed it…");
        setTimeout(() => { state.permissions.accessibilityGranted = true; event("state", currentState()); }, 1500);
        return null;
      case "permissions.openAccessibility": case "permissions.openTrackpad": case "permissions.openKeyboard":
        notify("Preview: the app opens System Settings › Privacy & Security."); return null;
      case "permissions.openPrivacy": {
        const names = { accessibility: "Accessibility.", automation: "Automation.", screenRecording: "Screen & System Audio Recording." };
        notify("Preview: the app opens System Settings › Privacy & Security › " + (names[payload?.pane] || "Screen & System Audio Recording.")); return null;
      }
      case "permissions.screenRecording":
        // Screen recording only works after a restart, which the app finds with its probe and offers.
        notify("Preview: the app opens System Settings › Privacy & Security › Screen & System Audio Recording. Pretending you turned it on…");
        setTimeout(() => {
          if (!state.permissions.waitingForRelaunch.includes("screenRecording")) state.permissions.waitingForRelaunch.push("screenRecording");
          event("state", currentState());
        }, 1500);
        return null;
      case "permissions.watch": return null;
      case "permissions.relaunch":
        notify("Preview: the app quits and opens again, back on this screen.");
        setTimeout(() => {
          if (state.permissions.waitingForRelaunch.includes("screenRecording")) state.permissions.screenRecordingGranted = true;
          state.permissions.waitingForRelaunch = [];
          event("state", currentState());
        }, 800);
        return null;
      case "permissions.show": notify("Preview: the app opens its standalone Permissions window."); return null;
      case "permissions.close": notify("Preview: the app closes the Permissions window."); return null;
      case "app.dragIcon": return null;
      case "feedback.open": notify("Preview: the app opens its Feedback window."); return null;
      case "app.restart": notify("Preview: the app quits and opens again."); return null;
      case "app.quit": notify("Preview: the app quits."); return null;
      case "window.open":
        // There is one window; its sections are routes the page itself can show.
        if (surface === "main") { event("navigate", { route: payload.route ?? payload.name }); return null; }
        location.href = "app.html?page=main&route=" + encodeURIComponent(payload.route ?? payload.name); return null;
      case "quickPanel.open": location.href = "app.html?page=quick"; return null;
      // The App Launcher (WebBridge launcher cases, AppModel.editLauncher / moveLauncherPin). The app sends no
      // icon and the page loads menu3-icon: URLs; the preview hands each app a drawn icon instead.
      case "launcher.open": location.href = "app.html?page=launcher"; return null;
      case "launcher.close": notify("Preview: the app closes the App Launcher."); return null;
      case "launcher.layout": return null;
      case "launcher.apps": return { apps: launcherApps.map((app) => ({ ...app, icon: appIcon(app.bundleID, app.name) })), usage: { "com.apple.Terminal": [30, Date.now() / 1000 - 600] }, scanned: true };
      case "launcher.launch": notify(`Preview: the app opens ${launcherApps.find((app) => app.id === payload.id)?.name ?? "that app"} and closes the App Launcher.`); return null;
      case "launcher.reveal": notify("Preview: the app shows that app in Finder."); return null;
      case "launcher.edit": {
        const app = launcherApps.find((entry) => entry.id === payload.id), list = ["pin", "unpin"].includes(payload.action) ? "pins" : "hidden";
        if (["pin", "hide"].includes(payload.action) && app && !state.launcher[list].some((entry) => entry.id === app.id)) state.launcher[list].push({ id: app.id, name: app.name, bundleID: app.bundleID, installed: true, categoryID: null });
        if (["unpin", "unhide"].includes(payload.action)) state.launcher[list] = state.launcher[list].filter((entry) => entry.id !== payload.id);
        changed(); return null;
      }
      case "launcher.movePin": {
        const pins = state.launcher.pins, from = pins.findIndex((entry) => entry.id === payload.id);
        if (from >= 0) pins.splice(Math.min(payload.index, pins.length - 1), 0, ...pins.splice(from, 1));
        changed(); return null;
      }
      // AppModel.setLauncherCategories: a removed category's pins become unassigned.
      case "launcher.categories":
        state.launcher.categories = payload.categories;
        for (const pin of state.launcher.pins) if (!payload.categories.some((category) => category.id === pin.categoryID)) pin.categoryID = null;
        changed(); return null;
      case "screenshots.take":
        state.screenshots.lastFile = "ArfanMenu3-Screenshot-26.11.08 at 14.03.22.png";
        if (state.screenshots.options.playSound) playChime();
        notify("Preview: the app opens the screenshot picker; the preview pretends a shot was saved."); changed(); return null;
      case "screenshots.playSound": playChime(payload?.sound); return null;
      case "screenshots.chooseFolder":
        Object.assign(state.screenshots, { folder: "~/Pictures/Screenshots", folderIsDefault: false });
        notify("Preview: the app shows a folder picker; the preview picks ~/Pictures/Screenshots."); changed(); return null;
      case "screenshots.resetFolder":
        Object.assign(state.screenshots, { folder: "~/Desktop", folderIsDefault: true }); changed(); return null;
      case "screenshots.reveal": notify("Preview: the app shows the last shot in Finder."); return null;
      case "screenshots.openPrivacy": notify("Preview: the app opens Privacy & Security › Screen Recording."); return null;
      case "launcher.pinCategory": {
        const pin = state.launcher.pins.find((entry) => entry.id === payload.id);
        if (pin) pin.categoryID = payload.categoryID;
        changed(); return null;
      }
      case "launcher.choosePins": {
        const next = launcherApps.find((app) => !state.launcher.pins.some((entry) => entry.id === app.id));
        if (next) state.launcher.pins.push({ id: next.id, name: next.name, bundleID: next.bundleID, installed: true, categoryID: null });
        notify("Preview: the app shows an app picker; the preview pins " + (next ? next.name : "nothing") + "."); changed(); return null;
      }
      case "clipboard.items": return clipboardReply();
      case "clipboard.paste": {
        const item = clipboardItem(payload.id);
        notify(clipboard.options.pasteOnReturn
          ? `Preview: the app closes Clipboard History and pastes the ${item.kind} into the app you were in.`
          : `Preview: the app copies the ${item.kind} and closes Clipboard History.`);
        clipboardToFront(item); return null;
      }
      case "clipboard.copy": {
        const item = clipboardItem(payload.id);
        notify(`Preview: the app puts the ${item.kind} on the clipboard; the panel stays open.`);
        clipboardToFront(item); return null;
      }
      case "clipboard.delete":
        clipboardItem(payload.id);
        clipboard.items = clipboard.items.filter((entry) => entry.id !== payload.id); clipboardChanged(); return null;
      // ClipboardHistory.trash / restore / emptyTrash / rename.
      case "clipboard.trash":
        Object.assign(clipboardItem(payload.id), { trashed: true, trashedAt: Date.now() }); clipboardChanged(); return null;
      case "clipboard.restore":
        Object.assign(clipboardItem(payload.id), { trashed: false, trashedAt: null }); clipboardChanged(); return null;
      case "clipboard.emptyTrash":
        clipboard.items = clipboard.items.filter((entry) => !entry.trashed); clipboardChanged(); return null;
      case "clipboard.rename": {
        const name = typeof payload.name === "string" ? payload.name.trim().slice(0, 120) : "";
        clipboardItem(payload.id).name = name || null; clipboardChanged(); return null;
      }
      case "clipboard.pin":
        clipboardItem(payload.id).pinned = !!payload.pinned; clipboardChanged(); return null;
      case "clipboard.close": notify("Preview: the app closes Clipboard History."); return null;
      case "clipboard.open": location.href = "app.html?page=clipboard"; return null;
      case "clipboard.clear":
        // Clearing keeps pinned items and empties the Trash, the way the app does.
        clipboard.items = clipboard.items.filter((entry) => entry.pinned && !entry.trashed); clipboardChanged();
        state.clipboard.count = clipboard.items.length; changed(); return null;
      default:
        notify(`Preview: “${type}” is done by the app.`);
        return null;
    }
  }
  window.webkit = {
    messageHandlers: {
      menu3: { postMessage: async ({ type, payload }) => { try { return { ok: true, result: await answer(type, payload ?? {}) }; } catch (error) { return { ok: false, error: error.message }; } } },
      // Where the page put controls under the native Drag Strip; nothing to do without one.
      chrome: { postMessage: async () => ({ ok: true, result: null }) },
    },
  };
  return { navigate: (route) => event("navigate", { route }), open: (name, payload = {}) => event(name, payload) };
}
