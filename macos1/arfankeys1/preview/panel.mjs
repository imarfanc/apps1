// The floating keyboard panel drawn in HTML: header strip, suggestion strip, keys, layout controls and
// icon tooltips. Measurements and colours come from Sources/KeyboardPanel.swift, KeyboardView.swift,
// Suggestions.swift (SuggestionBar), Tooltip.swift, SystemVolume.swift and YouTubeSpeed.swift.
// When the native drawing changes, change this in the same turn.
import { tooltipContent } from "./keys.mjs";
import { SOUND_OFF, SOUND_ON, SPEED, SYMBOLS, svgURL } from "./symbols.mjs";

export const HEADER_HEIGHT = 28;      // KeyboardPanelController.headerHeight
export const DEFAULT_UNIT = 54;       // KeyboardPanelController.defaultUnit
export const BAR_HEIGHT = 38;         // SuggestionBar.height
export const PADDING = { top: 2, left: 8, bottom: 8, right: 8 }; // KeyboardView.padding
export const SPEEDS = [0.7, 0.9, 1, 1.35, 1.7, 2]; // YouTubeSpeedControl.speeds
const REPEAT_DELAY = 375, REPEAT_INTERVAL = 90; // macOS's default key-repeat rates; the app reads yours

const FONT = `-apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif`;
const measure = document.createElement("canvas").getContext("2d");
export function textWidth(text, size, weight = 400) {
  measure.font = `${weight} ${size}px ${FONT}`;
  return measure.measureText(text).width;
}
const graphemes = (text) => [...new Intl.Segmenter().segment(text)].length;
const el = (tag, className, style) => { const node = document.createElement(tag); if (className) node.className = className; if (style) Object.assign(node.style, style); return node; };
const px = (value) => value + "px";

/** The height that keeps keys square at this width (KeyboardView.height). */
export const viewHeight = (layout, width) => Math.round((width - PADDING.left - PADDING.right) / layout.size.w * layout.size.h + PADDING.top + PADDING.bottom);

export class KeyboardPanel {
  constructor(root, engine, callbacks) {
    this.root = root; this.engine = engine; this.on = callbacks;
    this.layout = null; this.width = 800;
    this.hovered = null; this.pressed = null; this.tooltipIndex = null;
    this.physicalDown = new Set();
    this.showIconTooltips = true; this.tooltipDelay = 0.35;
    this.trusted = true; this.dark = true;
    this.barRows = 0; this.suggestions = []; this.smartCount = 0; this.literalCount = 0; this.badge = null;
    this.barPressed = null; this.barHovered = null;
    this.controls = { volume: 50, muted: false, speed: 1 };
    this.build();
  }

  // ─── Structure ───
  build() {
    const root = this.root;
    root.className = "panel";
    root.setAttribute("role", "group"); root.setAttribute("aria-label", "ArfanKeys1 keyboard (look-alike)");
    this.header = el("div", "panel-header");
    this.closeButton = this.headerButton("xmark", "Hide keyboard", () => this.on.hide());
    this.menuButton = this.headerButton("ellipsis.circle", "Layouts and settings", () => {
      const box = this.menuButton.getBoundingClientRect();
      this.on.menu(box.left, box.bottom + 4);
    });
    this.closeButton.classList.add("close"); this.menuButton.classList.add("more");
    this.title = el("div", "panel-title");
    this.permission = el("button", "panel-permission");
    this.permission.type = "button";
    this.permission.textContent = "⚠ Allow Accessibility access to type";
    this.permission.onclick = () => this.on.permission();
    this.header.append(this.closeButton, this.title, this.permission, this.menuButton);
    this.bar = el("div", "panel-bar");
    this.view = el("div", "panel-keys");
    this.keysLayer = el("div", "keys-layer");
    this.controlsLayer = el("div", "controls-layer");
    this.tooltip = el("div", "key-tooltip");
    this.tooltip.hidden = true;
    this.view.append(this.keysLayer, this.controlsLayer, this.tooltip);
    root.replaceChildren(this.header, this.bar, this.view);

    // The panel never takes the keyboard focus: the sample box keeps its caret, as the front app does.
    root.addEventListener("mousedown", (event) => event.preventDefault());
    this.header.addEventListener("pointerdown", (event) => {
      if (event.button !== 0 || event.target.closest("button")) return;
      this.on.dragStart(event);
    });
    this.view.addEventListener("pointermove", (event) => this.hover(this.point(event)));
    this.view.addEventListener("pointerleave", () => { this.hovered = null; this.dismissTooltip(); this.renderKeys(); });
    this.view.addEventListener("pointerdown", (event) => {
      if (event.target.closest(".control")) return;
      if (event.button === 0) this.mouseDown(this.point(event), event);
      else if (event.button === 1) { event.preventDefault(); this.secondaryClick(this.point(event), 2, event); }
    });
    addEventListener("pointerup", () => { if (this.pressed !== null) this.endPress(); });
    addEventListener("blur", () => { if (this.pressed !== null) this.endPress(); });
    this.view.addEventListener("contextmenu", (event) => { event.preventDefault(); this.secondaryClick(this.point(event), 1, event); });
    this.bar.addEventListener("pointermove", (event) => { const index = this.pillAt(this.barPoint(event)); if (index !== this.barHovered) { this.barHovered = index; this.renderBar(); } });
    this.bar.addEventListener("pointerleave", () => { this.barHovered = null; this.renderBar(); });
    this.bar.addEventListener("pointerdown", (event) => {
      if (event.button !== 0) return;
      const point = this.barPoint(event);
      if (this.badgeRect && inside(this.badgeRect, point)) return this.on.badge();
      this.barPressed = this.pillAt(point); this.renderBar();
      this.bar.setPointerCapture(event.pointerId);
    });
    this.bar.addEventListener("pointerup", (event) => {
      const index = this.barPressed;
      this.barPressed = null;
      const picked = index !== null && index === this.pillAt(this.barPoint(event)) ? this.suggestions[index] : null;
      this.renderBar();
      if (picked) this.on.pick(picked);
    });
  }

  headerButton(symbol, description, action) {
    const button = el("button", "panel-header-button");
    button.type = "button"; button.title = description; button.setAttribute("aria-label", description);
    button.innerHTML = SYMBOLS[symbol];
    button.onclick = action;
    return button;
  }

  point(event) { const box = this.view.getBoundingClientRect(); return { x: event.clientX - box.left, y: event.clientY - box.top }; }
  barPoint(event) { const box = this.bar.getBoundingClientRect(); return { x: event.clientX - box.left, y: event.clientY - box.top }; }

  // ─── Geometry (KeyboardView) ───
  get viewSize() { return { w: this.width, h: this.layout ? viewHeight(this.layout, this.width) : 200 }; }
  get keyArea() { const { w, h } = this.viewSize; return { x: PADDING.left, y: PADDING.top, w: w - PADDING.left - PADDING.right, h: h - PADDING.top - PADDING.bottom }; }
  get unit() { const area = this.keyArea, size = this.layout.size; return { w: area.w / size.w, h: area.h / size.h }; }
  cell(key) {
    const unit = this.unit, area = this.keyArea, frame = key.frame;
    return { x: area.x + frame.x * unit.w, y: area.y + frame.y * unit.h, w: frame.w * unit.w, h: frame.h * unit.h };
  }
  keyIndex(point) {
    if (!this.layout) return null;
    const index = this.layout.keys.findIndex((key) => !key.control && inside(this.cell(key), point));
    return index < 0 ? null : index;
  }
  get panelHeight() { return HEADER_HEIGHT + this.barRows * BAR_HEIGHT + this.viewSize.h; }

  // ─── Whole panel ───
  render() {
    const root = this.root;
    root.classList.toggle("dark", this.dark); root.classList.toggle("light", !this.dark);
    root.style.width = px(this.width);
    root.style.height = px(this.panelHeight);
    this.title.textContent = this.layout?.name ?? "Keyboard";
    this.title.hidden = !this.trusted;
    this.permission.hidden = this.trusted;
    this.bar.hidden = this.barRows === 0;
    this.bar.style.height = px(this.barRows * BAR_HEIGHT);
    this.view.style.height = px(this.viewSize.h);
    this.renderBar();
    this.renderKeys();
    this.renderControls();
  }

  // ─── Keys (KeyboardView.drawKeys) ───
  renderKeys() {
    const layout = this.layout;
    if (!layout) { this.keysLayer.replaceChildren(textBox("No layouts found", { x: 0, y: 0, w: this.width, h: this.viewSize.h }, 13, 400, "var(--secondary)")); return; }
    const unit = this.unit, side = Math.min(unit.w, unit.h);
    const gap = Math.min(Math.max(side * 0.085, 2), 7);
    const nodes = [];
    layout.keys.forEach((key, index) => {
      if (key.control) return;
      const cell = this.cell(key);
      const rect = align({ x: cell.x + gap / 2, y: cell.y + gap / 2, w: cell.w - gap, h: cell.h - gap });
      if (rect.w <= 1 || rect.h <= 1) return;
      nodes.push(this.drawKey(key, index, rect, side));
    });
    this.keysLayer.replaceChildren(...nodes);
    this.drawTooltip();
  }

  drawKey(key, index, rect, side) {
    const engine = this.engine;
    const isCapsLock = key.modifier === "capsLock";
    const latch = isCapsLock || !key.modifier ? "off" : engine.latch(key.modifier);
    const capsOn = isCapsLock && engine.latch("capsLock") !== "off";
    const isDown = this.pressed === index || (!key.text && !key.chord.size && key.code !== undefined && this.physicalDown.has(key.code));
    const iconColor = latch !== "off" ? (key.iconOnly ? "accent" : "white") : "ink";
    const icon = legendIcon(key, iconColor, this.dark);
    const iconOnly = key.iconOnly && Boolean(icon);
    const radius = Math.min(rect.h * 0.2, side * 0.15, 9);
    const node = el("div", "key", { left: px(rect.x), top: px(rect.y), width: px(rect.w), height: px(rect.h), borderRadius: px(radius) });
    node.dataset.index = index;
    node.setAttribute("role", "button");
    node.setAttribute("aria-label", accessibleName(key, engine));
    if (latch !== "off") node.setAttribute("aria-pressed", latch === "locked" ? "true" : "mixed");
    if (!iconOnly) {
      const alpha = isDown ? 0.36 : capsOn ? 0.24 : this.hovered === index ? 0.18 : 0.11;
      node.style.background = latch !== "off" ? `rgba(var(--accent-rgb), ${latch === "locked" ? 0.95 : 0.6})` : `rgba(var(--ink), ${alpha})`;
      if (latch === "off" && key.backgroundTint) node.style.backgroundImage = `linear-gradient(${hexAlpha(key.backgroundTint, 0.14)}, ${hexAlpha(key.backgroundTint, 0.14)})`;
      node.style.borderColor = `rgba(var(--ink), ${latch !== "off" ? 0 : 0.14})`;
    } else node.classList.add("icon-only");
    if (latch === "locked") {
      // A dot marks a modifier that stays on until tapped again.
      const dot = Math.max(side * 0.07, 3);
      node.append(el("span", "key-dot", { left: px(rect.w - dot * 2.2), top: px(dot * 1.2), width: px(dot), height: px(dot) }));
    }
    if (isCapsLock) {
      const light = Math.max(side * 0.085, 3.5), at = light * 1.5;
      if (capsOn) node.append(el("span", "caps-glow", { left: px(at - light * 0.5), top: px(at - light * 0.5), width: px(light * 2), height: px(light * 2) }));
      node.append(el("span", "caps-light" + (capsOn ? " on" : ""), { left: px(at), top: px(at), width: px(light), height: px(light) }));
    }
    const local = { x: 0, y: 0, w: rect.w, h: rect.h };
    if (icon) {
      const hasHint = !iconOnly && key.hint && rect.h >= 26;
      const feedback = iconOnly ? (isDown ? 0.9 : this.hovered === index ? 1.08 : 1) : 1;
      const size = Math.min(side * (iconOnly ? 0.56 : 0.42) * key.iconScale, rect.h * (hasHint ? 0.46 : 0.65), rect.w * 0.75) * feedback;
      const scale = size / Math.max(icon.w, icon.h, 1);
      const w = icon.w * scale, h = icon.h * scale, centreY = hasHint ? rect.h * 0.63 : rect.h / 2;
      icon.node.classList.add("key-icon");
      Object.assign(icon.node.style, { left: px(rect.w / 2 - w / 2), top: px(centreY - h / 2), width: px(w), height: px(h) });
      node.append(icon.node);
      if (hasHint) node.append(textBox(key.hint, { x: 0, y: rect.h * 0.04, w: rect.w, h: rect.h * 0.3 }, side * 0.16, 400, "rgba(var(--ink), .6)"));
    } else {
      const legend = this.engine.legend(key);
      if (legend.primary) {
        const lit = latch !== "off";
        const isArrow = key.code >= 123 && key.code <= 126;
        const multi = graphemes(legend.primary) > 1;
        const scale = isArrow ? 0.2 : multi ? 0.25 : key.isCharacter ? 0.4 : 0.33;
        const size = Math.min(side * scale, rect.h * 0.6);
        const color = lit ? "#fff" : `rgba(var(--ink), ${key.isCharacter ? 0.95 : 0.78})`;
        const weight = multi ? 500 : 400;
        if (legend.secondary && rect.h >= 30) {
          node.append(textBox(legend.secondary, { x: 0, y: rect.h * 0.08, w: rect.w, h: rect.h * 0.36 }, size * 0.62, 400, lit ? "rgba(255,255,255,.7)" : "rgba(var(--ink), .45)"));
          node.append(textBox(legend.primary, { x: 0, y: rect.h * 0.38, w: rect.w, h: rect.h * 0.54 }, size * 0.86, weight, color));
        } else node.append(textBox(legend.primary, local, size, weight, color));
      }
    }
    return node;
  }

  // ─── Native controls in a key's cell (positionControls) ───
  renderControls() {
    const nodes = [];
    for (const key of this.layout?.keys ?? []) {
      if (!key.control) continue;
      const cell = this.cell(key);
      if (key.control === "volume") {
        const rect = inset(cell, 8, 8), vertical = rect.h > rect.w;
        const frame = vertical ? { x: rect.x + rect.w / 2 - 12, y: rect.y, w: 24, h: Math.max(1, rect.h) } : { x: rect.x, y: rect.y + rect.h / 2 - 12, w: Math.max(1, rect.w), h: 24 };
        nodes.push(slider({ frame, vertical, steps: 11, index: Math.round(this.controls.volume / 10), fill: "rgba(var(--accent-rgb), 1)", label: "System volume",
          title: (index) => `Volume: ${index * 10}%`, onChange: (index) => this.on.control("volume", index * 10) }));
      } else if (key.control === "mute") {
        const rect = inset(cell, 3, 3), side = Math.max(1, Math.min(rect.w, rect.h, 40));
        const button = el("button", "control mute-button", { left: px(rect.x + rect.w / 2 - side / 2), top: px(rect.y + rect.h / 2 - side / 2), width: px(side), height: px(side) });
        button.type = "button";
        button.title = this.controls.muted ? "Unmute" : "Mute";
        button.setAttribute("aria-label", button.title);
        button.style.color = this.controls.muted ? "var(--red)" : "rgba(var(--ink), .85)";
        button.innerHTML = this.controls.muted ? SOUND_OFF : SOUND_ON;
        button.onclick = () => this.on.control("mute", !this.controls.muted);
        nodes.push(button);
      } else if (key.control === "youtube-speed") {
        const rect = inset(cell, 8, 0);
        const frame = { x: rect.x, y: rect.y + rect.h / 2 - 12, w: Math.max(1, rect.w), h: 24 };
        const box = el("div", "control speed-control", { left: px(frame.x), top: px(frame.y), width: px(frame.w), height: px(frame.h) });
        box.title = `YouTube speed: ${formatSpeed(this.controls.speed)}`;
        const icon = el("span", "speed-icon");
        icon.innerHTML = SPEED;
        const label = el("span", "speed-label");
        label.textContent = formatSpeed(this.controls.speed);
        const nearest = SPEEDS.reduce((best, speed, index) => Math.abs(speed - this.controls.speed) < Math.abs(SPEEDS[best] - this.controls.speed) ? index : best, 2);
        const track = slider({ frame: { x: 28, y: 0, w: Math.max(1, frame.w - 22 - 46 - 10), h: 24 }, vertical: false, steps: SPEEDS.length, index: nearest,
          fill: "rgb(255, 0, 51)", label: "YouTube playback speed", continuous: false, onChange: (index) => this.on.control("speed", SPEEDS[index]) });
        box.append(icon, track, label);
        nodes.push(box);
      }
    }
    this.controlsLayer.replaceChildren(...nodes);
  }

  // ─── Mouse (KeyboardView) ───
  hover(point) {
    const index = this.keyIndex(point);
    if (index === this.hovered) return;
    this.hovered = index;
    this.dismissTooltip();
    this.renderKeys();
    if (index === null || !this.tooltipText(this.layout.keys[index])) return;
    if (this.tooltipDelay <= 0) return this.showHoveredTooltip();
    this.tooltipTimer = setTimeout(() => this.showHoveredTooltip(), this.tooltipDelay * 1000);
  }
  showHoveredTooltip() {
    clearTimeout(this.tooltipTimer);
    if (this.pressed !== null || this.hovered === null || !this.tooltipText(this.layout.keys[this.hovered])) return;
    this.tooltipIndex = this.hovered;
    this.drawTooltip();
  }
  dismissTooltip() { clearTimeout(this.tooltipTimer); this.tooltipIndex = null; this.tooltip.hidden = true; }

  mouseDown(point, event) {
    this.dismissTooltip();
    const index = this.keyIndex(point);
    if (index === null) return;
    const key = this.layout.keys[index];
    this.pressed = index;
    this.on.press(key);
    if (!key.modifier && !key.text && !key.app && !key.url && !key.targetLayout && key.times === 1) this.startRepeating();
    if (this.layout?.keys[index] === key) this.renderKeys();
    event?.preventDefault();
  }
  endPress() {
    this.dismissTooltip();
    clearTimeout(this.repeatDelay); clearInterval(this.repeatTimer);
    this.on.release();
    this.pressed = null;
    this.renderKeys();
  }
  startRepeating() {
    clearTimeout(this.repeatDelay); clearInterval(this.repeatTimer);
    this.repeatDelay = setTimeout(() => { this.repeatTimer = setInterval(() => this.on.repeat(), REPEAT_INTERVAL); }, REPEAT_DELAY);
  }

  /** Right-click (1) and middle-click (2). Unassigned right-clicks show the keyboard menu. */
  secondaryClick(point, button, event) {
    this.endPress();
    const index = this.keyIndex(point);
    const key = index === null ? null : this.layout.keys[index];
    const action = key ? (button === 1 ? key.rightClick : key.middleClick) : null;
    if (!action) { if (button === 1) this.on.menu(event.clientX, event.clientY); return; }
    if (action.key) return this.on.alternate(action.key);
    this.on.keyMenu(key, action.menu, event.clientX, event.clientY);
  }

  // ─── Tooltip (Tooltip.swift) ───
  tooltipText(key) {
    if (!this.showIconTooltips || !(key.svg || key.symbol || key.app)) return null;
    if (key.tooltip !== undefined) return key.tooltip.trim() ? key.tooltip : null;
    return (key.label ?? key.app ?? this.engine.legend(key).primary) + (key.hint ? "\n" + key.hint : "");
  }
  drawTooltip() {
    const index = this.tooltipIndex, key = index === null ? null : this.layout?.keys[index];
    const text = key && this.tooltipText(key);
    if (!text) { this.tooltip.hidden = true; return; }
    const content = tooltipContent(text, key, (other) => this.engine.legend(other).primary);
    const bounds = this.viewSize, maxWidth = Math.max(80, Math.min(300, bounds.w - 32));
    const bubble = this.tooltip;
    bubble.replaceChildren();
    bubble.style.maxWidth = px(maxWidth + 22);
    const head = el("div", "tip-head");
    head.append(Object.assign(el("div", "tip-title"), { textContent: content.title }));
    if (content.inline) head.append(trailing(content.inline));
    bubble.append(head);
    for (const detail of content.details) bubble.append(Object.assign(el("div", "tip-detail"), { textContent: detail }));
    if (!content.inline && content.rows.length) {
      const table = el("div", "tip-table");
      for (const row of content.rows) {
        table.append(Object.assign(el("span", "tip-trigger"), { textContent: row.trigger }), trailing(row));
      }
      bubble.append(table);
    }
    bubble.hidden = false;
    const anchor = this.cell(key), size = { w: bubble.offsetWidth, h: bubble.offsetHeight };
    let x = anchor.x + anchor.w / 2 - size.w / 2, y = anchor.y - size.h - 6;
    if (y < 6) y = anchor.y + anchor.h + 6;
    x = Math.min(Math.max(x, 6), Math.max(6, bounds.w - size.w - 6));
    y = Math.min(Math.max(y, 6), Math.max(6, bounds.h - size.h - 6));
    bubble.style.left = px(x); bubble.style.top = px(y);
  }

  // ─── Suggestion strip (SuggestionBar) ───
  pillTitle(index) { return index < this.literalCount ? `“${this.suggestions[index]}”` : this.suggestions[index]; }
  isSmart(index) { return index >= this.literalCount && index < this.literalCount + this.smartCount; }
  rowOf(index) { return this.barRows === 2 && !this.isSmart(index) ? 1 : 0; }
  get rowCount() { return Math.max(this.barRows, 1); }
  get badgeRect() {
    if (!this.badge) return null;
    const width = Math.round(textWidth(this.badge.name, 11, 600) + 50);
    return { x: this.width - PADDING.right - 2 - width, y: 8, w: width, h: BAR_HEIGHT - 14 };
  }
  pills() {
    const placed = [], x = Array(this.rowCount).fill(PADDING.left + 2), full = Array(this.rowCount).fill(false), badge = this.badgeRect;
    this.suggestions.forEach((_, index) => {
      const row = this.rowOf(index);
      if (full[row]) return;
      const width = Math.round(textWidth(this.pillTitle(index), 13, 500) + 26);
      const end = row === 0 && badge ? badge.x - 6 : this.width - PADDING.right;
      if (x[row] + width > end) { full[row] = true; return; }
      placed.push({ index, rect: { x: x[row], y: row * BAR_HEIGHT + 5, w: width, h: BAR_HEIGHT - 8 } });
      x[row] += width + 6;
    });
    return placed;
  }
  pillAt(point) { return this.pills().find((pill) => inside(pill.rect, point))?.index ?? null; }
  renderBar() {
    if (!this.barRows) { this.bar.replaceChildren(); return; }
    const nodes = [], badge = this.badge, rect = this.badgeRect;
    if (badge && rect) {
      const node = el("button", "badge", { left: px(rect.x), top: px(rect.y), width: px(rect.w), height: px(rect.h), borderRadius: px(rect.h / 2) });
      node.type = "button"; node.title = badge.detail; node.setAttribute("aria-label", `${badge.name}: ${badge.detail}`);
      node.dataset.activity = badge.activity;
      const symbol = el("span", "badge-symbol");
      symbol.innerHTML = SYMBOLS[badge.symbol] ?? "";
      node.append(el("span", "badge-light"), symbol, Object.assign(el("span", "badge-name"), { textContent: badge.name }));
      nodes.push(node);
    }
    const pills = this.pills();
    for (let row = 0; row < this.rowCount; row++) {
      if (this.suggestions.some((_, index) => this.rowOf(index) === row)) continue;
      // An empty row keeps its height and says what it is for, so nothing moves while typing.
      const text = row === 0 && this.barRows === 2 ? `${badge?.name ?? "AI"} suggestions appear here` : "Suggestions appear here as you type";
      nodes.push(Object.assign(el("div", "bar-empty", { left: px(PADDING.left + 6), top: px(row * BAR_HEIGHT), height: px(BAR_HEIGHT) }), { textContent: text }));
    }
    for (const { index, rect: pill } of pills) {
      const node = el("div", "pill" + (this.isSmart(index) ? " smart" : ""), { left: px(pill.x), top: px(pill.y), width: px(pill.w), height: px(pill.h) });
      node.setAttribute("role", "button");
      node.setAttribute("aria-label", "Suggestion " + this.suggestions[index]);
      node.style.background = `rgba(var(--ink), ${this.barPressed === index ? 0.36 : this.barHovered === index ? 0.18 : 0.11})`;
      node.textContent = this.pillTitle(index);
      nodes.push(node);
    }
    this.bar.replaceChildren(...nodes);
  }
}

// ─── Helpers ───

const inside = (rect, point) => point.x >= rect.x && point.x < rect.x + rect.w && point.y >= rect.y && point.y < rect.y + rect.h;
const inset = (rect, dx, dy) => ({ x: rect.x + dx, y: rect.y + dy, w: rect.w - 2 * dx, h: rect.h - 2 * dy });
const align = (rect) => {
  const x = Math.round(rect.x * 2) / 2, y = Math.round(rect.y * 2) / 2;
  return { x, y, w: Math.round((rect.x + rect.w) * 2) / 2 - x, h: Math.round((rect.y + rect.h) * 2) / 2 - y };
};
const hexAlpha = (hex, alpha) => `rgba(${parseInt(hex.slice(1, 3), 16)}, ${parseInt(hex.slice(3, 5), 16)}, ${parseInt(hex.slice(5, 7), 16)}, ${alpha})`;
export const formatSpeed = (speed) => (Number.isInteger(speed) ? String(speed) : String(speed)) + "×";

/** Centres text in a rectangle, shrinking it to fit the width (KeyboardView.draw). */
function textBox(text, rect, size, weight, color) {
  let fontSize = Math.max(size, 5);
  const width = textWidth(text, fontSize, weight), room = rect.w - 6;
  if (width > room && room > 0) fontSize = Math.max(fontSize * room / width, 5);
  const node = el("span", "key-text", { left: px(rect.x), top: px(rect.y), width: px(rect.w), height: px(rect.h), fontSize: px(fontSize), fontWeight: weight, color });
  node.textContent = text;
  return node;
}

function trailing(row) {
  const box = el("span", "tip-trailing");
  if (row.action) box.append(Object.assign(el("span", "tip-action"), { textContent: row.action }));
  if (row.shortcut) box.append(Object.assign(el("span", "tip-keycap"), { textContent: row.shortcut }));
  if (row.note) box.append(Object.assign(el("span", "tip-note"), { textContent: row.note }));
  return box;
}

function accessibleName(key, engine) {
  const legend = engine.legend(key);
  return key.label ?? (legend.primary || (key.code === 49 ? "space" : "key"));
}

/** The SVG's own size, for its aspect ratio. */
function svgSize(svg) {
  const attribute = (name) => Number(svg.match(new RegExp(`<svg[^>]*\\s${name}="([\\d.]+)`))?.[1]);
  const box = svg.match(/viewBox="([^"]+)"/)?.[1]?.split(/[\s,]+/).map(Number);
  const w = attribute("width") || box?.[2] || 24, h = attribute("height") || box?.[3] || 24;
  return { w, h };
}

/**
 * The icon that replaces a key's legend (KeyboardView.legendIcon): an SVG keeps its own colours with only
 * currentColor resolved, unless it asks to be tinted; an SF Symbol (here a look-alike) is always tinted.
 * Null when the key has none, or the symbol has no look-alike, so the label shows instead.
 */
export function legendIcon(key, color, dark) {
  const tints = !key.svg || key.tintIcon;
  const source = key.svg ?? (key.symbol ? SYMBOLS[key.symbol] : null);
  if (!source) return null;
  const size = svgSize(source);
  const css = color === "white" ? "#FFFFFF" : color === "accent" ? "var(--accent)" : dark ? "#FFFFFF" : "#000000";
  if (tints) {
    const node = el("span", "", { backgroundColor: color === "ink" ? "rgba(var(--ink), .85)" : css, maskImage: `url("${svgURL(source)}")`, webkitMaskImage: `url("${svgURL(source)}")` });
    node.classList.add("tinted");
    return { node, ...size };
  }
  const resolved = color === "accent" ? (dark ? "#0A84FF" : "#007AFF") : css;
  const node = el("img");
  node.alt = "";
  node.src = svgURL(source.replace(/currentColor/gi, resolved));
  return { node, ...size };
}

/** A FilledSliderCell look-alike: thin track, coloured fill from the minimum end, tick dots beside it. */
function slider({ frame, vertical, steps, index, fill, label, title, onChange, continuous = true }) {
  const box = el("div", "control slider" + (vertical ? " vertical" : ""), { left: px(frame.x), top: px(frame.y), width: px(frame.w), height: px(frame.h) });
  box.setAttribute("role", "slider"); box.setAttribute("aria-label", label);
  box.setAttribute("aria-valuemin", 0); box.setAttribute("aria-valuemax", steps - 1);
  const knob = 15, half = knob / 2, thickness = 4;
  const travel = (vertical ? frame.h : frame.w) - knob;
  const track = el("div", "slider-track"), filled = el("div", "slider-fill", { background: fill }), thumb = el("div", "slider-knob");
  const ticks = [];
  for (let step = 0; step < steps; step++) {
    const along = half + travel * step / (steps - 1);
    ticks.push(el("span", "slider-tick", vertical ? { left: px(frame.w / 2 + thickness / 2 + 3), top: px(frame.h - along - 1) } : { left: px(along - 1), top: px(frame.h / 2 + thickness / 2 + 3) }));
  }
  box.append(track, filled, ...ticks, thumb);
  const show = (value) => {
    const along = half + travel * value / (steps - 1);
    box.setAttribute("aria-valuenow", value);
    if (title) box.title = title(value);
    if (vertical) {
      Object.assign(track.style, { left: px(frame.w / 2 - thickness / 2), top: 0, width: px(thickness), height: px(frame.h) });
      Object.assign(filled.style, { left: px(frame.w / 2 - thickness / 2), top: px(frame.h - along), width: px(thickness), height: px(along) });
      Object.assign(thumb.style, { left: px(frame.w / 2 - half), top: px(frame.h - along - half), width: px(knob), height: px(knob) });
    } else {
      Object.assign(track.style, { left: 0, top: px(frame.h / 2 - thickness / 2), width: px(frame.w), height: px(thickness) });
      Object.assign(filled.style, { left: 0, top: px(frame.h / 2 - thickness / 2), width: px(along), height: px(thickness) });
      Object.assign(thumb.style, { left: px(along - half), top: px(frame.h / 2 - half), width: px(knob), height: px(knob) });
    }
  };
  show(index);
  let current = index;
  const valueAt = (event) => {
    const rect = box.getBoundingClientRect();
    const along = vertical ? rect.bottom - event.clientY : event.clientX - rect.left;
    return Math.max(0, Math.min(steps - 1, Math.round((along - half) / travel * (steps - 1))));
  };
  box.addEventListener("pointerdown", (event) => {
    if (event.button !== 0) return;
    event.preventDefault();
    box.setPointerCapture(event.pointerId);
    current = valueAt(event); show(current);
    if (continuous) onChange(current);
  });
  box.addEventListener("pointermove", (event) => {
    if (!box.hasPointerCapture(event.pointerId)) return;
    const value = valueAt(event);
    if (value !== current) { current = value; show(current); if (continuous) onChange(current); }
  });
  box.addEventListener("pointerup", () => { if (!continuous) onChange(current); });
  return box;
}
