// The layout format, the key catalog and the typing engine, ported from Sources/Keys.swift,
// Sources/Layout.swift, Sources/LayoutCatalog.swift, Sources/Typing.swift and Sources/Tooltip.swift.
// When those change, change this in the same turn.

// ─── Keys.swift ──────────────────────────────────────────────────────────────

export const MODIFIERS = ["shift", "control", "option", "command", "fn", "capsLock"];

/** name → { code, label, modifier }. A character key has no label: it comes from the input source. */
export const NAMED = (() => {
  const keys = {};
  const characters = [["a", 0], ["s", 1], ["d", 2], ["f", 3], ["h", 4], ["g", 5], ["z", 6], ["x", 7], ["c", 8], ["v", 9],
    ["§", 10], ["b", 11], ["q", 12], ["w", 13], ["e", 14], ["r", 15], ["y", 16], ["t", 17],
    ["1", 18], ["2", 19], ["3", 20], ["4", 21], ["6", 22], ["5", 23], ["=", 24], ["9", 25], ["7", 26],
    ["-", 27], ["8", 28], ["0", 29], ["]", 30], ["o", 31], ["u", 32], ["[", 33], ["i", 34], ["p", 35],
    ["l", 37], ["j", 38], ["'", 39], ["k", 40], [";", 41], ["\\", 42], [",", 43], ["/", 44], ["n", 45],
    ["m", 46], [".", 47], ["`", 50]];
  for (const [name, code] of characters) keys[name] = { code };
  const modifiers = [["shift", 56, "⇧", "shift"], ["rshift", 60, "⇧", "shift"], ["ctrl", 59, "⌃", "control"], ["rctrl", 62, "⌃", "control"],
    ["opt", 58, "⌥", "option"], ["ropt", 61, "⌥", "option"], ["cmd", 55, "⌘", "command"], ["rcmd", 54, "⌘", "command"],
    ["fn", 63, "fn", "fn"], ["caps", 57, "⇪", "capsLock"]];
  for (const [name, code, label, modifier] of modifiers) keys[name] = { code, label, modifier };
  const actions = [["esc", 53, "esc"], ["tab", 48, "⇥"], ["return", 36, "↩"], ["space", 49, ""],
    ["delete", 51, "⌫"], ["forwarddelete", 117, "⌦"],
    ["left", 123, "◀"], ["right", 124, "▶"], ["down", 125, "▼"], ["up", 126, "▲"],
    ["home", 115, "↖"], ["end", 119, "↘"], ["pageup", 116, "⇞"], ["pagedown", 121, "⇟"],
    ["f1", 122, "F1"], ["f2", 120, "F2"], ["f3", 99, "F3"], ["f4", 118, "F4"], ["f5", 96, "F5"],
    ["f6", 97, "F6"], ["f7", 98, "F7"], ["f8", 100, "F8"], ["f9", 101, "F9"], ["f10", 109, "F10"],
    ["f11", 103, "F11"], ["f12", 111, "F12"], ["f13", 105, "F13"], ["f14", 107, "F14"],
    ["f15", 113, "F15"], ["f16", 106, "F16"], ["f17", 64, "F17"], ["f18", 79, "F18"],
    ["f19", 80, "F19"], ["f20", 90, "F20"],
    ["kp0", 82, "0"], ["kp1", 83, "1"], ["kp2", 84, "2"], ["kp3", 85, "3"], ["kp4", 86, "4"],
    ["kp5", 87, "5"], ["kp6", 88, "6"], ["kp7", 89, "7"], ["kp8", 91, "8"], ["kp9", 92, "9"],
    ["kp.", 65, "."], ["kp*", 67, "*"], ["kp+", 69, "+"], ["kp/", 75, "/"], ["kp-", 78, "−"],
    ["kp=", 81, "="], ["kpenter", 76, "⌅"], ["kpclear", 71, "⌧"]];
  for (const [name, code, label] of actions) keys[name] = { code, label };
  return keys;
})();

const BY_CODE = new Map(Object.entries(NAMED).map(([name, key]) => [key.code, { name, key }]));
export const nameFor = (code) => BY_CODE.get(code)?.name;
export const keyFor = (code) => BY_CODE.get(code)?.key;

export const SHIFTED_US = { "`": "~", "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(",
  "0": ")", "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<", ".": ">", "/": "?", "§": "±" };

// The app asks the current input source what each key types. A browser cannot, so the preview
// uses the US layout's Option layer (dead keys shown as their accent, as the app does).
const OPTION_US = { a: "å", b: "∫", c: "ç", d: "∂", e: "´", f: "ƒ", g: "©", h: "˙", i: "ˆ", j: "∆", k: "˚", l: "¬", m: "µ", n: "˜",
  o: "ø", p: "π", q: "œ", r: "®", s: "ß", t: "†", u: "¨", v: "√", w: "∑", x: "≈", y: "¥", z: "Ω", "1": "¡", "2": "™", "3": "£",
  "4": "¢", "5": "∞", "6": "§", "7": "¶", "8": "•", "9": "ª", "0": "º", "-": "–", "=": "≠", "[": "“", "]": "‘", "\\": "«",
  ";": "…", "'": "æ", ",": "≤", ".": "≥", "/": "÷", "`": "`", "§": "§" };
const OPTION_SHIFT_US = { a: "Å", b: "ı", c: "Ç", d: "Î", e: "´", f: "Ï", g: "˝", h: "Ó", i: "ˆ", j: "Ô", k: "", l: "Ò", m: "Â",
  n: "˜", o: "Ø", p: "∏", q: "Œ", r: "‰", s: "Í", t: "ˇ", u: "¨", v: "◊", w: "„", x: "˛", y: "Á", z: "¸", "1": "⁄", "2": "€",
  "3": "‹", "4": "›", "5": "ﬁ", "6": "ﬂ", "7": "‡", "8": "°", "9": "·", "0": "‚", "-": "—", "=": "±", "[": "”", "]": "’",
  "\\": "»", ";": "Ú", "'": "Æ", ",": "¯", ".": "˘", "/": "¿", "`": "`", "§": "±" };

/** What a character key types on a US input source. */
export function translate(code, shift, option, caps) {
  const name = nameFor(code);
  if (name === undefined || keyFor(code).label !== undefined) return null;
  const letter = /^[a-z]$/.test(name);
  if (option) return (shift ? OPTION_SHIFT_US : OPTION_US)[name] ?? name;
  if (letter) return shift || caps ? name.toUpperCase() : name; // On a Mac, Shift does not undo Caps Lock.
  return shift ? SHIFTED_US[name] ?? name : name;
}

/** The modifiers of a chord in the order macOS writes them: ⌃⌥⇧⌘. */
export function symbols(flags) {
  return [["fn", "fn "], ["control", "⌃"], ["option", "⌥"], ["shift", "⇧"], ["command", "⌘"]]
    .filter(([flag]) => flags.has(flag)).map(([, text]) => text).join("");
}

/** What fn turns a key into, as on a Mac laptop keyboard. */
export const FN_REMAP = { 123: 115, 124: 119, 126: 116, 125: 121, 51: 117 };

// ─── Layout.swift ────────────────────────────────────────────────────────────

export class LayoutError extends Error {}

const isNumber = (value) => typeof value === "number";
function size(value, place) {
  if (!isNumber(value) || !(value > 0) || value > 40) throw new LayoutError(`${place} must be a number above 0`);
  return value;
}
function boolean(object, field, place) {
  if (!(field in object)) return undefined;
  if (typeof object[field] !== "boolean") throw new LayoutError(`${place}: "${field}" must be true or false`);
  return object[field];
}
function named(name, place) {
  const known = NAMED[name];
  if (!known) throw new LayoutError(`${place}: unknown key "${name}"`);
  return newKey({ code: known.code, label: known.label, modifier: known.modifier, isCharacter: known.label === undefined });
}
const newKey = (fields) => ({ iconOnly: false, iconScale: 1, tintIcon: false, times: 1, chord: new Set(), span: 1, isCharacter: false, ...fields });

function cell(item, place, iconOnly = false) {
  if (typeof item === "string") return { width: 1, keys: [named(item, place)] };
  if (!item || typeof item !== "object" || Array.isArray(item)) throw new LayoutError(`${place}: expected a key name or a { } object`);
  const width = "w" in item ? size(item.w, `${place}: "w"`) : 1;
  if ("gap" in item) return { width: size(item.gap, `${place}: "gap"`), keys: [] };
  if ("stack" in item) {
    if (!Array.isArray(item.stack) || !item.stack.length) throw new LayoutError(`${place}: "stack" must be a list of keys`);
    return { width, keys: item.stack.map((inner, index) => {
      if (inner === null) return null;
      const result = cell(inner, `${place}, stack item ${index + 1}`, iconOnly);
      if (result.keys.length !== 1) throw new LayoutError(`${place}: a stack holds single keys or null`);
      return result.keys[0];
    }) };
  }
  if ("control" in item) {
    if (!["volume", "mute", "youtube-speed"].includes(item.control)) throw new LayoutError(`${place}: "control" must be one of "volume", "mute", "youtube-speed"`);
    const key = newKey({ control: item.control });
    if ("h" in item) key.span = size(item.h, `${place}: "h"`);
    return { width, keys: [key] };
  }
  let key;
  if (typeof item.key === "string") key = named(item.key, place);
  else if (Number.isInteger(item.code)) {
    if (item.code < 0 || item.code > 127) throw new LayoutError(`${place}: "code" must be 0 to 127`);
    const known = keyFor(item.code);
    key = newKey({ code: item.code, label: known?.label ?? (known ? undefined : String(item.code)), modifier: known?.modifier, isCharacter: known ? known.label === undefined : false });
  } else if (typeof item.text === "string" && item.text) key = newKey({ label: item.text, text: item.text });
  else if ("url" in item) {
    let url;
    try { url = new URL(item.url); } catch { url = null; }
    if (!url || !["http:", "https:"].includes(url.protocol) || !url.host) throw new LayoutError(`${place}: "url" must be an http or https address`);
    key = newKey({ app: item.open || undefined, url });
  } else if (typeof item.open === "string" && item.open) key = newKey({ app: item.open });
  else if (typeof item.layout === "string" && item.layout) key = newKey({ targetLayout: item.layout });
  else throw new LayoutError(`${place}: needs "key", "code", "text", "open", "url", "layout", "control", "gap" or "stack"`);
  if ("h" in item) key.span = size(item.h, `${place}: "h"`);
  if ("times" in item) {
    if (!Number.isInteger(item.times) || item.times < 1 || item.times > 60 || key.code === undefined || key.modifier) {
      throw new LayoutError(`${place}: "times" must be 1 to 60, on a key with "key" or "code"`);
    }
    key.times = item.times;
  }
  const label = typeof item.label === "string" ? item.label : undefined;
  if ("mods" in item) {
    if (!Array.isArray(item.mods)) throw new LayoutError(`${place}: "mods" must be a list like ["cmd", "shift"]`);
    for (const name of item.mods) {
      const modifier = NAMED[name]?.modifier;
      if (!modifier || modifier === "capsLock") throw new LayoutError(`${place}: unknown modifier "${name}"; use shift, ctrl, opt, cmd or fn`);
      key.chord.add(modifier);
    }
    if (key.code === undefined) throw new LayoutError(`${place}: "mods" needs "key" or "code"`);
    // A chord key is a button, not a letter. It is named by its chord, ⌘C, and a label of its own moves the chord to the small print.
    if (key.chord.size) {
      const name = nameFor(key.code) ?? String(key.code);
      const chord = symbols(key.chord) + (key.label || (name.length === 1 ? name.toUpperCase() : name[0].toUpperCase() + name.slice(1)));
      key.label = chord;
      key.hint = label === undefined ? undefined : chord;
      key.isCharacter = false;
    }
  }
  if (label !== undefined) { key.label = label; key.isCharacter = false; }
  for (const field of ["symbol", "svg"]) {
    if (field in item) {
      if (typeof item[field] !== "string" || !item[field].trim()) throw new LayoutError(`${place}: "${field}" must be a nonempty string`);
      key[field] = item[field];
    }
  }
  if (key.symbol && key.svg) throw new LayoutError(`${place}: choose either "symbol" or "svg"`);
  key.iconOnly = boolean(item, "iconOnly", place) ?? iconOnly;
  if ("iconScale" in item) {
    if (!isNumber(item.iconScale) || item.iconScale < 0.5 || item.iconScale > 3) throw new LayoutError(`${place}: "iconScale" must be a number from 0.5 to 3`);
    key.iconScale = item.iconScale;
  }
  key.tintIcon = boolean(item, "tintIcon", place) ?? false;
  if ("backgroundTint" in item) {
    if (typeof item.backgroundTint !== "string" || !/^#[0-9A-Fa-f]{6}$/.test(item.backgroundTint)) throw new LayoutError(`${place}: "backgroundTint" must be a #RRGGBB color`);
    key.backgroundTint = item.backgroundTint;
  }
  if ("tooltip" in item) {
    if (typeof item.tooltip !== "string") throw new LayoutError(`${place}: "tooltip" must be a string`);
    key.tooltip = item.tooltip;
  }
  if ("rightClick" in item) key.rightClick = clickAction(item.rightClick, `${place}, rightClick`, true);
  if ("middleClick" in item) key.middleClick = clickAction(item.middleClick, `${place}, middleClick`, false);
  return { width, keys: [key] };
}

function clickAction(value, place, allowsMenu) {
  if (value && typeof value === "object" && "menu" in value) {
    const entries = value.menu;
    if (!allowsMenu || Object.keys(value).length !== 1 || !Array.isArray(entries) || entries.length < 1 || entries.length > 32) {
      throw new LayoutError(`${place}: only rightClick supports { "menu": [1–32 actions] }`);
    }
    const keys = entries.map((entry, index) => {
      if (entry && typeof entry === "object" && Object.keys(entry).length === 1 && boolean(entry, "separator", place) === true) return null;
      return clickKey(entry, `${place}, menu item ${index + 1}`);
    });
    if (!keys.some(Boolean)) throw new LayoutError(`${place}: menu needs at least one action`);
    return { menu: keys };
  }
  return { key: clickKey(value, place) };
}

function clickKey(value, place) {
  if (typeof value === "string") return named(value, place);
  if (!value || typeof value !== "object") throw new LayoutError(`${place}: expected a key name or action object`);
  const allowed = ["key", "code", "text", "open", "url", "layout", "mods", "label", "symbol", "svg", "tintIcon", "times"];
  if (!Object.keys(value).every((name) => allowed.includes(name))) {
    throw new LayoutError(`${place}: action supports key/code/text/open/url/layout, mods, times, label and icons; no nested clicks or geometry`);
  }
  const actions = value.url === undefined ? ["key", "code", "text", "open", "layout"] : ["key", "code", "text", "url", "layout"];
  if (actions.filter((name) => value[name] !== undefined).length !== 1) throw new LayoutError(`${place}: choose exactly one of key, code, text, open, url or layout`);
  const key = cell(value, place).keys[0];
  if (!key) throw new LayoutError(`${place}: missing action`);
  return key;
}

/** Reads a layout file's JSON text. Keys get `frame` = {x, y, w, h} in key units. */
export function parseLayout(text, id) {
  let root;
  try { root = JSON.parse(text); } catch (error) { throw new LayoutError("not valid JSON: " + error.message); }
  if (!root || typeof root !== "object" || Array.isArray(root)) throw new LayoutError("the file must hold one { } object");
  if (!Array.isArray(root.rows) || !root.rows.length) throw new LayoutError("\"rows\" must be a list with at least one row");
  const name = typeof root.name === "string" && root.name ? root.name : id;
  let category;
  if ("category" in root) {
    if (typeof root.category !== "string" || !root.category.trim()) throw new LayoutError("the layout: \"category\" must be a nonempty string");
    category = root.category.trim();
  }
  const parsed = root.rows.map((row, index) => {
    const place = `row ${index + 1}`;
    let height = 1, iconOnly = false, items;
    if (Array.isArray(row)) items = row;
    else if (row && typeof row === "object") {
      if (!Array.isArray(row.keys)) throw new LayoutError(`${place}: a row object needs "keys"`);
      items = row.keys;
      if ("h" in row) height = size(row.h, `${place}: "h"`);
      iconOnly = boolean(row, "iconOnly", place) ?? false;
    } else throw new LayoutError(`${place}: a row is a list of keys, or { "h": …, "keys": [ … ] }`);
    if (!items.length) throw new LayoutError(`${place}: has no keys`);
    return { height, cells: items.map((item, keyIndex) => cell(item, `${place}, key ${keyIndex + 1}`, iconOnly)) };
  });
  const rowWidth = (row) => row.cells.reduce((sum, cell) => sum + cell.width, 0);
  const width = Math.max(...parsed.map(rowWidth));
  const heights = parsed.map((row) => row.height);
  const rowsHeight = (span, start) => {
    let left = span, total = 0, index = start;
    while (left > 0) { total += heights[Math.min(index, heights.length - 1)] * Math.min(left, 1); left -= 1; index += 1; }
    return total;
  };
  const keys = [];
  let y = 0;
  parsed.forEach((row, rowIndex) => {
    const scale = width / rowWidth(row);
    let x = 0;
    for (const cell of row.cells) {
      const cellWidth = cell.width * scale, slot = row.height / Math.max(cell.keys.length, 1);
      cell.keys.forEach((key, index) => {
        if (!key) return;
        const height = cell.keys.length === 1 ? rowsHeight(key.span, rowIndex) : slot * key.span;
        key.frame = { x, y: y + index * slot, w: cellWidth, h: height };
        keys.push(key);
      });
      x += cellWidth;
    }
    y += row.height;
  });
  if (!keys.length) throw new LayoutError("the layout has no keys");
  const height = Math.max(y, ...keys.map((key) => key.frame.y + key.frame.h));
  const suggestions = boolean(root, "suggestions", "the layout") ?? true;
  return { id, name, keys, size: { w: width, h: height }, showsSuggestions: suggestions, category, source: text };
}

/** The default layout leads; the rest follow by name (LayoutStore.reload). */
export const DEFAULT_LAYOUT = "mac-ansi";
const compare = (a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: "base" });
export function sortLayouts(layouts) {
  return layouts.sort((a, b) => (a.id === DEFAULT_LAYOUT) !== (b.id === DEFAULT_LAYOUT) ? (a.id === DEFAULT_LAYOUT ? -1 : 1) : compare(a.name, b.name));
}

/** LayoutCatalog.groups: by category ("Other" without one), both sorted by name. */
export function layoutGroups(layouts) {
  const groups = new Map();
  for (const layout of layouts) {
    const name = layout.category ?? "Other";
    if (!groups.has(name)) groups.set(name, []);
    groups.get(name).push(layout);
  }
  return [...groups].map(([name, list]) => ({ name, layouts: list.sort((a, b) => compare(a.name, b.name) || (a.id < b.id ? -1 : 1)) }))
    .sort((a, b) => compare(a.name, b.name));
}

// ─── Typing.swift: KeyboardEngine ────────────────────────────────────────────

export const SPACED_PUNCTUATION = new Set([".", ",", ";", ":", "!", "?"]);

function intrinsicFlags(code) {
  if (code >= 123 && code <= 126) return ["fn"];
  const fKeys = new Set(Object.entries(NAMED).filter(([name]) => /^f\d+$/.test(name)).map(([, key]) => key.code));
  if (fKeys.has(code) || [115, 116, 117, 119, 121, 123, 124, 125, 126].includes(code)) return ["fn"];
  return [];
}

/**
 * Sticky modifiers, fn, Caps Lock and labels. `output` stands in for macOS: post({code, down, flags, repeating}),
 * type(text), open(app), openURL(url, app), capsLock, heldFlags (a Set).
 */
export class KeyboardEngine {
  constructor(output) {
    this.output = output;
    this.latches = {};
    this.held = null;
    this.heldInput = null;
    this.sentSpace = false;
    this.smartPunctuation = true;
    this.textBeforeCursor = () => null;
    this.onChange = () => {};
    this.onInput = () => {};
    this.onSwitchLayout = () => {};
  }

  latch(modifier) {
    return modifier === "capsLock" ? (this.output.capsLock ? "locked" : "off") : this.latches[modifier] ?? "off";
  }

  get activeFlags() {
    const flags = new Set(this.output.heldFlags);
    for (const [modifier, state] of Object.entries(this.latches)) if (state !== "off") flags.add(modifier);
    if (this.output.capsLock) flags.add("capsLock");
    return flags;
  }

  noteExternalInput() { this.sentSpace = false; }

  press(key) {
    this.release();
    if (key.modifier) {
      if (key.modifier === "capsLock") this.output.capsLock = !this.output.capsLock;
      else this.latches[key.modifier] = { off: "once", once: "locked", locked: "off" }[this.latches[key.modifier] ?? "off"];
      this.onChange();
      return;
    }
    const afterSpace = this.sentSpace;
    if (!key.targetLayout) this.sentSpace = false;
    if (key.text) { this.output.type(key.text); this.onInput({ text: key.text }); this.clearOnce(); return; }
    if (key.url) { this.output.openURL(key.url, key.app); this.onInput({ other: true }); this.clearOnce(); return; }
    if (key.app) { this.output.open(key.app); this.onInput({ other: true }); this.clearOnce(); return; }
    if (key.targetLayout) { this.onSwitchLayout(key.targetLayout); this.clearOnce(); return; }
    if (key.code === undefined) return;
    const flags = new Set([...this.activeFlags, ...key.chord]);
    let sent = key.code;
    if (flags.has("fn") && FN_REMAP[sent] !== undefined) { sent = FN_REMAP[sent]; flags.delete("fn"); }
    for (const flag of intrinsicFlags(sent)) flags.add(flag);
    const input = this.input(key, sent, flags);
    if (this.smartPunctuation && afterSpace && key.times === 1 && input.text && SPACED_PUNCTUATION.has(input.text) && this.spaceBeforeCursor()) {
      for (const code of [51, sent, 49]) {
        const tapFlags = code === sent ? flags : new Set();
        this.output.post({ code, down: true, flags: tapFlags });
        this.output.post({ code, down: false, flags: tapFlags });
      }
      [{ deleteBackward: true }, { text: input.text }, { text: " " }].forEach((each) => this.onInput(each));
      this.sentSpace = true;
      this.clearOnce();
      return;
    }
    for (let extra = 1; extra < Math.max(key.times, 1); extra++) {
      this.output.post({ code: sent, down: true, flags });
      this.output.post({ code: sent, down: false, flags });
      this.onInput(input);
    }
    this.held = { code: sent, down: true, flags };
    this.output.post(this.held);
    this.heldInput = input;
    this.sentSpace = input.text === " ";
    this.onInput(input);
  }

  spaceBeforeCursor() {
    const before = this.textBeforeCursor();
    if (before == null) return true;
    return before.endsWith(" ") && before.length > 1 && !/\s/.test(before[before.length - 2]);
  }

  input(key, sent, flags) {
    if (flags.has("command") || flags.has("control")) return { other: true };
    if (sent === 51) return { deleteBackward: true };
    if (sent === 49) return { text: " " };
    if (!key.isCharacter) return { other: true };
    const typed = translate(sent, flags.has("shift"), flags.has("option"), flags.has("capsLock"));
    return typed ? { text: typed } : { other: true };
  }

  /** Replaces the end of what was typed: backspaces, then text. Used by word suggestions. */
  insert(text, deleting) {
    this.release();
    for (let index = 0; index < deleting; index++) for (const down of [true, false]) this.output.post({ code: 51, down, flags: new Set() });
    this.output.type(text);
    this.sentSpace = text.endsWith(" ");
  }

  repeatHeld() {
    if (!this.held) return;
    this.sentSpace = false;
    this.output.post({ ...this.held, repeating: true });
    if (this.heldInput) this.onInput(this.heldInput);
  }

  release() {
    if (!this.held) return;
    const stroke = { ...this.held, down: false };
    this.held = null; this.heldInput = null;
    this.output.post(stroke);
    this.clearOnce();
  }

  reset() {
    this.release();
    if (!Object.values(this.latches).some((state) => state !== "off")) return;
    this.latches = {};
    this.onChange();
  }

  clearOnce() {
    const before = JSON.stringify(this.latches);
    this.latches = Object.fromEntries(Object.entries(this.latches).filter(([, state]) => state === "locked"));
    if (before !== JSON.stringify(this.latches)) this.onChange();
  }

  legend(key) {
    const flags = this.activeFlags;
    if (key.code !== undefined && flags.has("fn") && !key.chord.size && !key.text && FN_REMAP[key.code] !== undefined) {
      return { primary: keyFor(FN_REMAP[key.code]).label };
    }
    if (key.url) return { primary: key.label ?? key.url.host };
    if (key.app) return { primary: key.label ?? appName(key.app) };
    if (key.targetLayout) return { primary: key.label ?? key.targetLayout };
    if (!key.isCharacter || key.code === undefined) return { primary: key.label ?? "", secondary: key.hint };
    const shift = flags.has("shift"), option = flags.has("option"), caps = flags.has("capsLock");
    const name = nameFor(key.code) ?? "";
    const plain = translate(key.code, false, option, caps) ?? name;
    const shifted = translate(key.code, true, option, caps) ?? SHIFTED_US[name] ?? name.toUpperCase();
    if (shifted === plain || shifted.toLowerCase() === plain.toLowerCase()) return { primary: shift ? shifted : plain };
    return shift ? { primary: shifted, secondary: plain } : { primary: plain, secondary: shifted };
  }
}

/** AppLocator.name: what a key calls an app when it has no icon to show. */
export const appName = (app) => app.split("/").pop().replace(/\.app$/, "");

/** KeySoundKind.kind(for:). */
export function soundKind(key) {
  if (key.modifier) return "modifier";
  if ([49, 36, 76].includes(key.code)) return "space";
  if ([51, 117].includes(key.code)) return "delete";
  return "key";
}

// ─── Tooltip.swift: TooltipContent ───────────────────────────────────────────

const capitalized = (text) => text.slice(0, 1).toUpperCase() + text.slice(1);

/** A short line that names keys, like ⇧⌘V, K, ← or "⇧,  (<)". Words are not shortcuts. */
export function shortcut(text) {
  let main = text, note;
  const open = text.lastIndexOf("(");
  if (text.endsWith(")") && open > 0) { note = text.slice(open + 1, -1); main = text.slice(0, open).trim(); }
  const namedKeys = ["esc", "tab", "space", "return", "delete", "home", "end"];
  if (!main || main.includes(" ") || !([...main].length <= 2 || /[⌃⌥⇧⌘]/.test(main) || namedKeys.includes(main.toLowerCase()))) return null;
  return [[...main].length === 1 ? main.toUpperCase() : main, note];
}

function tooltipRow(trigger, value) {
  trigger = capitalized(trigger);
  const space = value.lastIndexOf(" ");
  if (space >= 0) {
    const keys = shortcut(value.slice(space + 1));
    if (keys) return { trigger, action: capitalized(value.slice(0, space).trim()), shortcut: keys[0], note: keys[1] };
  }
  const keys = shortcut(value);
  if (keys) return { trigger, shortcut: keys[0], note: keys[1] };
  return { trigger, action: capitalized(value) };
}

export function tooltipContent(text, key, describe) {
  const lines = text.split("\n").map((line) => line.trim()).filter(Boolean);
  const content = { title: lines[0] ?? "", details: [], rows: [] };
  for (const line of lines.slice(1)) {
    const colon = line.indexOf(":");
    if (colon >= 0 && line.slice(0, colon).toLowerCase().endsWith("click")) {
      content.rows.push(tooltipRow(line.slice(0, colon), line.slice(colon + 1).trim()));
    } else if (!content.rows.some((row) => row.trigger === "Click") && shortcut(line)) {
      const [keys, note] = shortcut(line);
      content.rows.push({ trigger: "Click", shortcut: keys, note });
    } else content.details.push(line);
  }
  if (!content.rows.some((row) => row.trigger === "Click") && key.hint) content.rows.push({ trigger: "Click", shortcut: key.hint });
  for (const [trigger, action] of [["Right-click", key.rightClick], ["Middle-click", key.middleClick]]) {
    if (!action) continue;
    const derived = action.key ? { trigger, action: capitalized(action.key.label ?? describe(action.key)), shortcut: action.key.hint } : { trigger, action: "Menu" };
    const existing = content.rows.find((row) => row.trigger.toLowerCase() === trigger.toLowerCase());
    if (existing) {
      if (!existing.shortcut && (existing.action ?? "").toLowerCase() === (derived.action ?? "").toLowerCase()) existing.shortcut = derived.shortcut;
    } else content.rows.push(derived);
  }
  const order = ["click", "right-click", "middle-click"];
  const rank = (row) => { const index = order.indexOf(row.trigger.toLowerCase()); return index < 0 ? order.length : index; };
  content.rows = content.rows.map((row, index) => [row, index]).sort((a, b) => rank(a[0]) - rank(b[0]) || a[1] - b[1]).map(([row]) => row);
  const only = content.rows.length === 1 && content.rows[0].trigger === "Click" && !content.rows[0].action ? content.rows[0] : null;
  content.inline = only;
  return content;
}
