// Saved settings (Sources/Settings.swift) and an HTML look-alike of the Settings window
// (Sources/SettingsWindow.swift and Sources/AdvancedLearningView.swift). The preview keeps settings in
// this browser's localStorage under "arfankeys1:" instead of UserDefaults. When the native window
// changes, change this in the same turn.
import { layoutGroups } from "./keys.mjs";
import { PROVIDERS, needsKey } from "./words.mjs";
import { SYMBOLS } from "./symbols.mjs";

export const SIZE_PRESETS = [100, 120, 90, 80, 70, 110, 60];
export const TOOLTIP_DELAYS = [0, 0.15, 0.35, 0.6, 1, 1.5];
export const CORNER_DELAYS = [0, 0.25, 0.5, 1];
export const APPEARANCES = [["dark", "Dark"], ["light", "Light"], ["system", "Match system"]];

const DEFAULTS = {
  layout: "mac-ansi", recentLayouts: [], recentSizes: [],
  // The app starts Dark. The preview starts on Match system, so the keyboard follows the browser's light or dark mode.
  appearance: "system",
  opacity: 1, showAtLaunch: true, keySounds: true, highlightPhysicalKeys: true, showIconTooltips: true, tooltipDelay: 0.35,
  aboveLaunchers: true, smartPunctuation: true, showSuggestions: true, learnWords: true,
  aiProvider: "off", predictNextWord: true, predictCurrentWord: true, readFocusedText: true, spellingWithAI: true, splitAISuggestions: false,
  hotkey: { code: "KeyK", key: "K", flags: ["control", "option", "command"] }, hotCorners: [], hotCornerDelay: 0.25,
  // Only whether a key was "saved" for a provider: the preview never keeps the key itself.
  savedKeys: {}, usageTotals: {},
};

export class Settings {
  constructor() {
    let saved = {};
    try { saved = JSON.parse(localStorage.getItem("settings") ?? "{}") ?? {}; } catch { saved = {}; }
    this.values = { ...structuredClone(DEFAULTS), ...saved };
    this.onChange = () => {};
  }
  get(name) { return this.values[name]; }
  set(name, value, quiet = false) {
    if (name === "layout") {
      const seen = new Set();
      this.values.recentLayouts = [value, this.values.layout, ...this.values.recentLayouts].filter((id) => !seen.has(id) && seen.add(id)).slice(0, 3);
    }
    this.values[name] = value;
    this.save();
    if (!quiet) this.onChange(name);
  }
  recordSize(percent) {
    if (!SIZE_PRESETS.includes(percent)) return;
    this.values.recentSizes = [percent, ...this.values.recentSizes.filter((size) => size !== percent)].slice(0, 2);
    this.save();
  }
  save() { localStorage.setItem("settings", JSON.stringify(this.values)); }
}

export const hotkeyName = (hotkey) => hotkey ? ["control", "option", "shift", "command"].filter((flag) => hotkey.flags.includes(flag)).map((flag) => ({ control: "⌃", option: "⌥", shift: "⇧", command: "⌘" })[flag]).join("") + hotkey.key : null;
const delayTitle = (delay) => delay === 0 ? "Right away" : `After ${delay} s`;
const el = (tag, className, text) => { const node = document.createElement(tag); if (className) node.className = className; if (text !== undefined) node.textContent = text; return node; };

/**
 * The Settings window. `app` supplies: layouts, trusted, predictor, vocabulary, notify, requestPermission,
 * reloadLayouts, testProvider(done), onLearningChange, close.
 */
export class SettingsWindow {
  constructor(root, settings, app) {
    this.root = root; this.settings = settings; this.app = app;
    this.pane = 0; this.checks = {}; this.recording = false; this.section = 0; this.revealed = false;
    this.transferStatus = "JSON backup: learned data and optional usage. API keys and settings are excluded.";
    this.includeUsage = true;
  }

  get isOpen() { return !this.root.hidden; }
  show(pane) {
    if (pane !== undefined) this.pane = pane;
    this.root.hidden = false;
    this.refresh();
  }
  close() { this.stopRecording(); this.revealed = false; this.root.hidden = true; this.app.closed(); }

  refresh() {
    if (this.root.hidden) return;
    const scroll = this.root.querySelector(".settings-content")?.scrollTop ?? 0;
    // Rebuilding the pane must not lose the keyboard focus: put it back on the same control.
    const controls = () => [...this.root.querySelectorAll("button, input, select, [tabindex]")];
    const focused = controls().indexOf(document.activeElement);
    queueMicrotask(() => { if (focused >= 0) controls()[focused]?.focus({ preventScroll: true }); });
    const win = el("div", "settings-window");
    win.setAttribute("role", "dialog"); win.setAttribute("aria-label", "ArfanKeys1 Settings");
    const bar = el("div", "settings-titlebar");
    const lights = el("div", "traffic-lights");
    const red = el("button", "light red"); red.type = "button"; red.title = "Close"; red.setAttribute("aria-label", "Close Settings"); red.onclick = () => this.close();
    lights.append(red, el("span", "light off"), el("span", "light off"));
    bar.append(lights, el("div", "settings-title", "ArfanKeys1 Settings"));
    const content = el("div", "settings-content");
    const segments = el("div", "segmented");
    segments.setAttribute("role", "tablist");
    ["General", "Suggestions", "Show & Hide", "Advanced"].forEach((title, index) => {
      const button = el("button", "", title);
      button.type = "button"; button.setAttribute("role", "tab"); button.setAttribute("aria-selected", String(index === this.pane));
      button.onclick = () => { this.stopRecording(); this.revealed = false; this.pane = index; this.refresh(); };
      segments.append(button);
    });
    content.append(segments, [this.general, this.suggestions, this.showing, this.advanced][this.pane].call(this));
    win.append(bar, content);
    this.root.replaceChildren(win);
    content.scrollTop = scroll;
  }

  // ─── Building blocks ───
  grid(rows) {
    const grid = el("div", "form-grid");
    for (const row of rows) {
      if (!row) continue;
      if (row === "-") { grid.append(el("hr", "form-separator")); continue; }
      const [label, ...views] = row;
      grid.append(el("div", "form-label", label ?? ""));
      const cell = el("div", "form-cell");
      cell.append(...views);
      grid.append(cell);
    }
    return grid;
  }
  checkbox(title, name, { enabled = true, onChange } = {}) {
    const label = el("label", "checkbox");
    const input = el("input");
    input.type = "checkbox"; input.checked = Boolean(this.settings.get(name)); input.disabled = !enabled;
    input.onchange = () => { this.settings.set(name, input.checked); onChange?.(input.checked); };
    label.append(input, el("span", "", title));
    if (!enabled) label.classList.add("disabled");
    return label;
  }
  popup(options, value, onChange, enabled = true) {
    const select = el("select", "popup");
    for (const option of options) {
      if (option.header) { const group = el("optgroup"); group.label = option.header; select.append(group); continue; }
      const item = el("option", "", option.title);
      item.value = option.value;
      (select.lastElementChild?.tagName === "OPTGROUP" && option.grouped ? select.lastElementChild : select).append(item);
    }
    select.value = String(value);
    select.disabled = !enabled;
    select.onchange = () => onChange(select.value);
    return select;
  }
  button(title, action, { enabled = true } = {}) {
    const button = el("button", "push", title);
    button.type = "button"; button.disabled = !enabled; button.onclick = action;
    return button;
  }
  note(text, className = "note") { return el("div", className, text); }
  row(...views) { const row = el("div", "form-row"); row.append(...views); return row; }

  // ─── General ───
  general() {
    const settings = this.settings, app = this.app, trusted = app.trusted;
    const options = [];
    for (const group of layoutGroups([...app.layouts])) {
      options.push({ header: group.name });
      for (const layout of group.layouts) options.push({ title: layout.name, value: layout.id, grouped: true });
    }
    const layoutPopup = this.popup(options, app.currentLayoutID(), (id) => settings.set("layout", id));
    const opacity = el("input", "range");
    opacity.type = "range"; opacity.min = 0.3; opacity.max = 1; opacity.step = 0.01; opacity.value = settings.get("opacity");
    opacity.setAttribute("aria-label", "Opacity");
    const opacityLabel = el("span", "mono", `${Math.round(settings.get("opacity") * 100)}%`);
    opacity.oninput = () => { opacityLabel.textContent = `${Math.round(opacity.value * 100)}%`; settings.set("opacity", Number(opacity.value)); };
    const problems = app.layoutProblems();
    return this.grid([
      ["Layout:", layoutPopup],
      [null, this.row(
        this.button("Export…", () => app.notify("In the app Export… saves a copy of this layout to edit, in ~/Library/Application Support/ArfanKeys1/Layouts. Not in the preview.")),
        this.button("Open Folder", () => app.notify("In the app this opens your layouts folder in Finder. Not in the preview.")),
        this.button("Reload", () => app.reloadLayouts()))],
      [null, this.note("Layouts are JSON files. Export gives you a copy of this one to edit; copies kept in the folder join the list. README.md has the format.")],
      problems.length ? [null, this.note(problems.join("\n"), "note error")] : null,
      ["Appearance:", this.popup(APPEARANCES.map(([value, title]) => ({ value, title })), settings.get("appearance"), (value) => settings.set("appearance", value))],
      ["Opacity:", this.row(opacity, opacityLabel)],
      ["Options:", this.checkbox("Show the keyboard when ArfanKeys1 opens", "showAtLaunch")],
      [null, (() => {
        const label = el("label", "checkbox");
        const input = el("input"); input.type = "checkbox"; input.checked = false;
        input.onchange = () => { input.checked = false; app.notify("In the app this adds ArfanKeys1 to your login items (it must be in /Applications). Not in the preview."); };
        label.append(input, el("span", "", "Open ArfanKeys1 at login"));
        return label;
      })()],
      [null, this.checkbox("Play a sound when a key is pressed", "keySounds")],
      [null, this.checkbox("Light up keys pressed on the physical keyboard", "highlightPhysicalKeys")],
      [null, this.checkbox("Show tooltips when hovering over icons", "showIconTooltips")],
      [null, this.row(el("span", "", "Tooltip delay:"), this.popup(TOOLTIP_DELAYS.map((delay) => ({ value: delay, title: delayTitle(delay) })), settings.get("tooltipDelay"), (value) => settings.set("tooltipDelay", Number(value)), settings.get("showIconTooltips")))],
      [null, this.checkbox("Keep keyboard above launchers and floating apps", "aboveLaunchers")],
      "-",
      ["Typing:", this.checkbox("Move the space before . , ; : ! ? to after it", "smartPunctuation")],
      [null, this.note(trusted ? "Accessibility access is on." : "Needs Accessibility access to type.", trusted ? "note" : "note warning")],
      trusted ? null : [null, this.button("Open Accessibility Settings…", () => app.requestPermission())],
    ]);
  }

  // ─── Suggestions ───
  suggestions() {
    const settings = this.settings, app = this.app, provider = settings.get("aiProvider"), info = PROVIDERS[provider];
    const showing = settings.get("showSuggestions"), active = showing && provider !== "off";
    const hasKey = needsKey(provider) && Boolean(settings.get("savedKeys")[provider]);
    const check = this.checks[provider];
    const providerPopup = this.popup(Object.entries(PROVIDERS).map(([value, item]) => ({ value, title: item.company ? `${item.title} (${item.company})` : item.title })), provider, (value) => {
      this.revealed = false;
      settings.set("aiProvider", value);
    }, showing);
    const rows = [
      ["Suggestions:", this.checkbox("Suggest words above the keys", "showSuggestions")],
      "-",
      ["AI suggestions:", providerPopup],
      [null, this.checkbox("Show AI suggestions on their own line", "splitAISuggestions", { enabled: active })],
      [null, this.checkbox("Predict the word being typed, after each letter", "predictCurrentWord", { enabled: showing })],
      [null, this.checkbox("Predict the next word", "predictNextWord", { enabled: showing })],
      [null, this.checkbox("Show macOS spelling suggestions too", "spellingWithAI", { enabled: active })],
      [null, this.checkbox("Read the text before the cursor from the app in front", "readFocusedText", { enabled: showing && app.trusted })],
    ];
    if (needsKey(provider)) {
      const field = el("input", "text-field");
      field.type = "password"; field.autocomplete = "off"; field.spellcheck = false;
      field.placeholder = hasKey ? "Paste a key to replace it" : `Paste your ${info.company} key`;
      field.setAttribute("aria-label", "API key");
      const save = this.button("Save", () => {
        // The typed key is dropped here and never stored; only "a key was saved" is remembered.
        field.value = "";
        settings.set("savedKeys", { ...settings.get("savedKeys"), [provider]: true });
        delete this.checks[provider];
        app.keyChanged(provider);
        app.notify(`In the app the key goes into your login Keychain as "ArfanKeys1 API key for ${info.title}". The preview threw it away and only remembers that one was saved.`);
      }, { enabled: false });
      field.oninput = () => { save.disabled = !field.value; };
      field.onkeydown = (event) => { if (event.key === "Enter" && field.value) save.click(); };
      const view = this.button(this.revealed ? "Hide Key" : "View Key", () => { this.revealed = !this.revealed; this.refresh(); }, { enabled: hasKey });
      view.title = "View or hide the saved API key";
      rows.push(["API key:", this.row(field, save, view)]);
      if (hasKey) {
        const icon = el("span", "key-state-icon");
        const [symbol, tint, text] = check === "testing" ? ["clock", "secondary", "Saved key  testing…"] : check?.works ? ["checkmark.circle.fill", "green", "demo…key  works"]
          : check?.failed ? ["xmark.circle.fill", "red", "demo…key  failed"] : ["key.fill", "secondary", "Saved key — click Test"];
        icon.innerHTML = SYMBOLS[symbol]; icon.dataset.tint = tint; icon.hidden = !check;
        rows.push([null, this.row(icon, el("span", "mono key-label", text),
          this.button("Test", () => this.test(provider), { enabled: check !== "testing" }),
          this.button("Remove", () => {
            const keys = { ...settings.get("savedKeys") }; delete keys[provider];
            delete this.checks[provider]; this.revealed = false;
            settings.set("savedKeys", keys);
            app.keyChanged(provider);
            app.notify("In the app Remove deletes the key from your Keychain.");
          }))]);
      }
      if (this.revealed && hasKey) rows.push(["Saved key:", el("div", "mono revealed", "The preview keeps no keys. The app shows the full saved key here, selectable, until you hide it.")]);
    } else if (provider !== "off") {
      const icon = el("span", "key-state-icon");
      const [symbol, tint, text] = check === "testing" ? ["clock", "secondary", "On this Mac  testing…"] : check?.works ? ["checkmark.circle.fill", "green", "On this Mac  works"]
        : check?.failed ? ["xmark.circle.fill", "red", "On this Mac  failed"] : ["key.fill", "secondary", "On this Mac  untested"];
      icon.innerHTML = SYMBOLS[symbol]; icon.dataset.tint = tint;
      rows.push([null, this.row(icon, el("span", "mono key-label", text), this.button("Test", () => this.test(provider), { enabled: check !== "testing" }))]);
    }
    rows.push([null, this.note(providerNote(provider, settings, settings.get("readFocusedText") && app.trusted))]);
    let problem = !showing ? null : needsKey(provider) && !hasKey ? `Add an API key to use ${info.title}.` : app.predictor.status;
    if (check?.failed) problem = check.failed;
    if (provider !== "off" && problem) rows.push([null, this.note(problem, "note error")]);
    if (provider !== "off") rows.push([null, this.note("Preview: nothing is sent. Answers are acted out on this page; see the preview's README.", "note preview-label")]);
    const usage = { session: app.predictor.session[provider], total: app.predictor.totals[provider] ?? settings.get("usageTotals")[provider] };
    if (provider !== "off" && usage.total?.sent) rows.push(["Usage:", this.usageTable(usage)]);
    return this.grid(rows);
  }

  test(provider) {
    this.checks[provider] = "testing";
    this.refresh();
    this.app.testProvider((result) => {
      this.checks[provider] = result.error ? { failed: result.error } : { works: true };
      this.refresh();
    });
  }

  usageTable({ session = {}, total = {} }) {
    const table = el("div", "usage-table");
    table.append(el("span"), el("span", "usage-head right", "This session"), el("span", "usage-head right", "All time"));
    for (const [title, field] of [["Requests sent", "sent"], ["Answered", "answered"]]) {
      table.append(el("span", "usage-head", title), el("span", "mono right", (session[field] ?? 0).toLocaleString()), el("span", "mono right", (total[field] ?? 0).toLocaleString()));
    }
    const predictor = this.app.predictor;
    const words = predictor.lastCount === null ? null : predictor.lastCount === 0 ? "no words" : predictor.lastCount === 1 ? "1 word" : `${predictor.lastCount} words`;
    const last = [predictor.lastLatency === null ? null : `${Math.round(predictor.lastLatency * 1000)} ms`, words].filter(Boolean).join(", ") || "none yet";
    table.append(el("span", "usage-head", "Last answer"), Object.assign(el("span", "mono span2", last)));
    return table;
  }

  // ─── Show & Hide ───
  showing() {
    const settings = this.settings, hotkey = settings.get("hotkey");
    const recorder = this.button(this.recording ? "Type a shortcut…" : hotkeyName(hotkey) ?? "Record Shortcut", () => this.recording ? this.stopRecording() : this.startRecording());
    recorder.classList.add("recorder");
    const picker = el("div", "corner-picker");
    picker.setAttribute("role", "group");
    const corners = settings.get("hotCorners");
    picker.setAttribute("aria-label", "Hot corners: " + (corners.length ? corners.join(", ") : "none"));
    for (const corner of ["topLeft", "topRight", "bottomLeft", "bottomRight"]) {
      const spot = el("button", "corner " + corner);
      spot.type = "button"; spot.setAttribute("aria-pressed", String(corners.includes(corner)));
      spot.setAttribute("aria-label", { topLeft: "Top left", topRight: "Top right", bottomLeft: "Bottom left", bottomRight: "Bottom right" }[corner]);
      spot.onclick = () => settings.set("hotCorners", corners.includes(corner) ? corners.filter((name) => name !== corner) : [...corners, corner]);
      picker.append(spot);
    }
    picker.append(el("span", "corner-text", corners.length ? `${corners.length} on` : "Click a corner"));
    return this.grid([
      ["Shortcut:", this.row(recorder, this.button("Clear", () => settings.set("hotkey", null), { enabled: Boolean(hotkey) }))],
      [null, this.note("Shows or hides the keyboard from any app. Press Esc to cancel recording.")],
      [null, this.note("Preview: the shortcut works only while this page has the keyboard focus.", "note preview-label")],
      ["Hot corners:", picker],
      [null, this.note("Move the pointer into a chosen corner to show or hide the keyboard. A corner that macOS Hot Corners also uses does both.")],
      [null, this.note("Preview: hot corners are saved but not watched; the app watches the screen's corners.", "note preview-label")],
      ["Corner delay:", this.popup(CORNER_DELAYS.map((delay) => ({ value: delay, title: delayTitle(delay) })), settings.get("hotCornerDelay"), (value) => settings.set("hotCornerDelay", Number(value)))],
    ]);
  }

  startRecording() {
    this.recording = true;
    this.listener = (event) => {
      event.preventDefault(); event.stopPropagation();
      if (event.key === "Escape") return this.stopRecording();
      if (["Shift", "Control", "Alt", "Meta", "CapsLock", "Fn"].includes(event.key)) return;
      const flags = [["ctrlKey", "control"], ["altKey", "option"], ["shiftKey", "shift"], ["metaKey", "command"]].filter(([property]) => event[property]).map(([, flag]) => flag);
      const isFunction = /^F\d+$/.test(event.code);
      // A bare letter would be swallowed everywhere, so only an F-key may stand alone.
      if (!flags.length && !isFunction) return;
      const key = event.code === "Space" ? "Space" : isFunction ? event.code : event.code.replace(/^(Key|Digit)/, "").toUpperCase();
      this.settings.set("hotkey", { code: event.code, key, flags });
      this.stopRecording();
    };
    addEventListener("keydown", this.listener, true);
    this.refresh();
  }
  stopRecording() {
    if (!this.recording) return;
    this.recording = false;
    removeEventListener("keydown", this.listener, true);
    this.refresh();
  }

  // ─── Advanced (AdvancedLearningView) ───
  advanced() {
    const settings = this.settings, vocabulary = this.app.vocabulary, saved = vocabulary.snapshot;
    const pane = el("div", "advanced");
    const learning = this.checkbox("Learn words and word sequences as I type", "learnWords");
    const words = Object.keys(saved.words).length, sequences = Object.keys(saved.sequences).length;
    const sections = el("div", "segmented small");
    ["Words", "Sequences", "Raw JSON"].forEach((title, index) => {
      const button = el("button", "", title);
      button.type = "button"; button.setAttribute("aria-selected", String(index === this.section));
      button.onclick = () => { this.section = index; this.refresh(); };
      sections.append(button);
    });
    let text;
    if (this.section === 2) text = vocabulary.rawJSON();
    else {
      const entries = Object.values(this.section === 0 ? saved.words : saved.sequences).sort((a, b) => a.count === b.count ? (a.text < b.text ? -1 : 1) : b.count - a.count);
      text = !entries.length ? "Nothing learned yet. Completed words typed while the keyboard and suggestions are visible will appear here.\n\nThe bundled starter vocabulary is separate and is not counted as your data."
        : "COUNT  WORD / SEQUENCE  ·  LAST USED\n\n" + entries.map((entry) => `${entry.count}  ${entry.text}  ·  ${new Date(entry.lastUsed).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" })}`).join("\n");
    }
    const data = el("pre", "data-view", text);
    data.tabIndex = 0;
    const forget = el("input", "text-field");
    forget.placeholder = "Word to forget"; forget.setAttribute("aria-label", "Word to forget");
    const actions = this.row(forget,
      this.button("Forget Word", () => { vocabulary.remove(forget.value.trim()); this.app.onLearningChange(); this.refresh(); }),
      this.button("Clear All…", () => this.confirm("Clear all learned words and sequences?", "This deletes your local learning history. Bundled words and API keys are unchanged.", "Clear All", () => { vocabulary.clear(); this.app.onLearningChange(); this.refresh(); })),
      this.button("Refresh", () => this.refresh()));
    const include = el("label", "checkbox");
    const includeBox = el("input"); includeBox.type = "checkbox"; includeBox.checked = this.includeUsage;
    includeBox.onchange = () => { this.includeUsage = includeBox.checked; };
    include.append(includeBox, el("span", "", "Include all-time usage"));
    include.title = "Include usage totals when exporting or importing. This session's counters are unchanged.";
    const file = el("input"); file.type = "file"; file.accept = ".json,application/json"; file.hidden = true;
    file.onchange = () => this.importFile(file.files[0]);
    const transfers = this.row(this.button("Export…", () => this.exportData()), this.button("Import…", () => file.click()), include, file);
    pane.append(learning,
      this.note("Local, non-LLM learning uses completed words and two-/three-word sequences. No full sentences, app names or keystroke log are saved. Secure fields and this app’s own fields are excluded. Pausing stops new learning; saved words remain available until deleted."),
      this.note("Local predictions work with AI off. When a cloud provider is on, the current context and shortlisted learned words can be sent to it. The full learned-data file is never uploaded."),
      el("div", "summary", `${settings.get("learnWords") ? "Learning on" : "Learning paused"} · ${words} words · ${sequences} sequences`),
      sections, data, actions, transfers, this.note(this.transferStatus, "note tiny"),
      this.note("Stored in this browser (localStorage, arfankeys1:learned). The app stores ~/Library/Application Support/ArfanKeys1/learned-words.json.\nLimit: 5,000 words and 12,000 sequences; oldest entries are pruned.", "note tiny"));
    return pane;
  }

  exportData() {
    const usage = this.includeUsage;
    const backup = { format: "ArfanKeys1-data", version: 1, exportedAt: new Date().toISOString().replace(/\.\d+Z$/, "Z"), learned: this.app.vocabulary.snapshot };
    if (usage) backup.usageTotals = this.settings.get("usageTotals");
    const day = new Date().toISOString().slice(2, 10).replaceAll("-", ".");
    const link = el("a");
    link.href = URL.createObjectURL(new Blob([JSON.stringify(backup, null, 2)], { type: "application/json" }));
    link.download = `ArfanKeys1-data-${day}.json`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
    this.transferStatus = `Exported ${Object.keys(backup.learned.words).length} words and ${Object.keys(backup.learned.sequences).length} sequences${usage ? " with all-time usage" : ""} to ${link.download}.`;
    this.refresh();
  }

  async importFile(file) {
    if (!file) return;
    try {
      if (file.size > 10 * 1024 * 1024) throw new Error("The data file is too large (maximum 10 MB).");
      const root = JSON.parse(await file.text());
      // A backup, the app's learned-words.json, or Raw JSON.
      const learned = root.format === "ArfanKeys1-data" ? root.learned : root;
      if (!learned || learned.version !== 1 || typeof learned.words !== "object" || typeof learned.sequences !== "object") throw new Error("Expected an ArfanKeys1 data backup or learned-words.json file.");
      const usage = this.includeUsage && root.usageTotals ? "All-time usage will also be merged, keeping the higher total for each counter." : "Usage totals will stay unchanged.";
      this.confirm("Import learned data?", `${Object.keys(learned.words).length} words and ${Object.keys(learned.sequences).length} sequences. New entries are added; existing entries keep the higher count and newest timestamp.\n\n${usage} Reimporting the same file does not double-count.`, "Import", () => {
        this.app.vocabulary.merge(learned);
        if (this.includeUsage && root.usageTotals) {
          const totals = { ...this.settings.get("usageTotals") };
          for (const [provider, counts] of Object.entries(root.usageTotals)) {
            const old = totals[provider] ?? {};
            totals[provider] = Object.fromEntries(["sent", "answered", "tokensIn", "tokensOut"].map((field) => [field, Math.max(old[field] ?? 0, counts[field] ?? 0)]));
          }
          this.settings.set("usageTotals", totals, true);
          this.app.predictor.totals = totals;
        }
        this.app.onLearningChange();
        this.transferStatus = `Import complete. ${Object.keys(this.app.vocabulary.snapshot.words).length} words and ${Object.keys(this.app.vocabulary.snapshot.sequences).length} sequences stored.`;
        this.refresh();
      });
    } catch (error) {
      this.confirm("Could not transfer data", error.message, null, null);
    }
  }

  /** An NSAlert sheet look-alike. */
  confirm(title, text, action, run) {
    const sheet = el("div", "sheet-backdrop");
    const alert = el("div", "alert");
    alert.setAttribute("role", "alertdialog");
    alert.append(el("div", "alert-title", title), el("div", "alert-text", text));
    const buttons = el("div", "alert-buttons");
    const close = () => sheet.remove();
    if (action) {
      buttons.append(this.button("Cancel", close));
      const main = this.button(action, () => { close(); run(); });
      main.classList.add("default");
      buttons.append(main);
    } else {
      const ok = this.button("OK", close); ok.classList.add("default"); buttons.append(ok);
    }
    alert.append(buttons);
    sheet.append(alert);
    this.root.querySelector(".settings-window").append(sheet);
  }
}

/** Says plainly where the typed text goes (SettingsWindowController.note(for:)). */
function providerNote(provider, settings, reads) {
  const current = settings.get("predictCurrentWord"), next = settings.get("predictNextWord");
  const words = current && next ? "the word you are typing and the next one" : current ? "the word you are typing" : next ? "the next word" : "nothing: both kinds of prediction are off";
  const text = reads ? "the text before the cursor (up to 300 characters, read from the app in front)" : "the last few sentences you type";
  const privacy = reads ? "Password fields are never read." : "Nothing typed into a password field is used, and the text is forgotten when you click elsewhere or switch apps.";
  if (provider === "off") return "Local word and sequence statistics, a bundled vocabulary and macOS spelling provide suggestions immediately. No model is used and nothing leaves this Mac. Inspect or clear personal learning in Advanced.";
  if (provider === "apple") return `Predicts ${words} with the model built into macOS, from ${text}. Nothing leaves this Mac. ${privacy}`;
  const info = PROVIDERS[provider];
  let job = `which predicts ${words}.`;
  if (info.ranksOnly) {
    const parts = [];
    if (current) parts.push("Word completions combine your learned vocabulary, the dictionary and enabled spelling suggestions.");
    if (next) parts.push("Next words use learned two-/three-word sequences and bundled examples.");
    job = "which can choose among words but not think of any. " + (parts.length ? parts.join(" ") : "Both kinds of prediction are off.");
  }
  return `Sends ${text}${info.ranksOnly ? " and up to 64 candidate words, including learned words," : ""} to ${info.company}, ${job} Local suggestions appear first. Each request is billed to your key. ${privacy}`;
}
