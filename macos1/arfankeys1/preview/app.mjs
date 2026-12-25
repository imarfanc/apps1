// ArfanKeys1 preview: an HTML look-alike of the native keyboard, wired the way Sources/App.swift and
// Sources/KeyboardPanel.swift wire the real one. Query parameters pick the state to show; see README.md.
import { clearStorage, needServer, notify, ready, scopeStorage, showError } from "./page.mjs";
import { KeyboardEngine, LayoutError, NAMED, layoutGroups, parseLayout, soundKind, sortLayouts } from "./keys.mjs";
import { LearnedVocabulary, LearningBuffer, LocalCandidateBuilder, PROVIDERS, Predictor, SUGGESTION_LIMIT, WordList, WordTracker, needsKey } from "./words.mjs";
import { BAR_HEIGHT, DEFAULT_UNIT, HEADER_HEIGHT, KeyboardPanel, PADDING, formatSpeed, legendIcon } from "./panel.mjs";
import { SIZE_PRESETS, Settings, SettingsWindow } from "./settings.mjs";
import { SampleBox } from "./frontapp.mjs";
import { KeySound } from "./sound.mjs";
import { closeMenus, showMenu } from "./nsmenu.mjs";

// The bundled layouts, read from ./Resources/Layouts/<id>.json. The app lists that folder; a browser
// cannot, so this list must gain a name whenever a layout file is added there.
const LAYOUT_FILES = ["mac-ansi", "mac-compact", "mac-full", "numpad", "shortcuts1", "shortcuts2", "shortcuts2-full", "shortcuts3", "youtube1", "youtube2"];
const STORAGE = "arfankeys1";

const params = new URLSearchParams(location.search);
const $ = (id) => document.getElementById(id);

try {
  needServer();
  if (params.has("reset")) clearStorage(STORAGE);
  scopeStorage(STORAGE);
  await start();
} catch (error) { console.error(error); showError(error); }

async function fetchText(path) {
  const response = await fetch(path);
  if (!response.ok) throw new Error(`${new URL(path, location.href).pathname} could not load (${response.status})`);
  return response.text();
}

async function readLayouts() {
  const problems = [], layouts = [];
  await Promise.all(LAYOUT_FILES.map(async (id) => {
    try { layouts.push(parseLayout(await fetchText(`./Resources/Layouts/${id}.json`), id)); } catch (error) {
      problems.push(`${id}.json: ${error instanceof LayoutError ? error.message : error.message}`);
    }
  }));
  return { layouts: sortLayouts(layouts), problems: problems.sort() };
}

async function start() {
  const [store, english, phrases] = await Promise.all([readLayouts(), fetchText("./Resources/Words/english.txt"), fetchText("./Resources/Words/phrases.txt")]);
  const settings = new Settings();
  applyParams(settings, store);

  const sampleBox = $("sample");
  const output = new SampleBox(sampleBox, notify);
  let trusted = params.get("trusted") !== "0";
  let lastDrop = 0;
  // Without Accessibility access macOS drops every key event an app posts.
  const system = {
    post: (stroke) => { if (trusted) output.post(stroke); else dropped(); },
    type: (text) => { if (trusted) output.type(text); else dropped(); },
    open: (app) => output.open(app),
    openURL: (url, app) => output.openURL(url, app),
    get capsLock() { return output.capsLock; },
    set capsLock(value) {
      output.capsLock = value;
      if (!capsNoted) { capsNoted = true; notify("In the app ⇪ switches the Mac's real Caps Lock, light included. Here it only changes the preview."); }
    },
    get heldFlags() { return output.heldFlags; },
  };
  let capsNoted = false, youtubeNoted = false;
  function dropped() {
    if (Date.now() - lastDrop < 3000) return;
    lastDrop = Date.now();
    notify("macOS drops keys from an app without Accessibility access, so nothing is typed. Click the yellow line in the keyboard's header.");
  }

  const engine = new KeyboardEngine(system);
  engine.textBeforeCursor = () => readsFocusedText ? output.textBeforeCursor() : null;
  const tracker = new WordTracker();
  const vocabulary = new LearnedVocabulary({
    load: () => { try { return JSON.parse(localStorage.getItem("learned") ?? "null"); } catch { return null; } },
    save: (snapshot) => localStorage.setItem("learned", JSON.stringify(snapshot)),
  });
  if (params.get("sample") === "1" && !Object.keys(vocabulary.snapshot.words).length) seedSample(vocabulary);
  const builder = new LocalCandidateBuilder(phrases);
  const words = new WordList(english);
  const predictor = new Predictor();
  predictor.totals = structuredClone(settings.get("usageTotals"));
  predictor.hasKey = (provider) => Boolean(settings.get("savedKeys")[provider]);
  const sound = new KeySound();

  // ─── Panel controller state (KeyboardPanelController) ───
  let layout = null, visible = true, quit = false;
  let wantsSuggestions = false, showsSuggestions = false, splitsSmart = false, readsFocusedText = false, followsPhysical = false;
  let candidateSnapshot = [], query = null;
  let desiredUnit = Number(localStorage.getItem("unit")) || DEFAULT_UNIT;
  const offset = { x: 0, y: 0 };

  const panel = new KeyboardPanel($("panel"), engine, {
    hide: () => hide(),
    menu: (x, y) => showMenu(makeMenu(), x, y),
    keyMenu: (key, entries, x, y) => showMenu(keyMenu(key, entries), x, y),
    permission: () => requestPermission(),
    press: (key) => {
      sound.play(soundKind(key));
      if (layout?.category === "YouTube" && key.code !== undefined && !key.modifier && !youtubeNoted) {
        youtubeNoted = true;
        notify("These keys send YouTube's own shortcuts (K, J, L, arrows…) to the app in front. In the app that is YouTube in Chrome; here the sample box just receives the keys.");
      }
      engine.press(key);
    },
    release: () => engine.release(),
    repeat: () => engine.repeatHeld(),
    alternate: (key) => { sound.play(soundKind(key)); engine.press(key); engine.release(); panel.renderKeys(); },
    pick: (suggestion) => {
      const change = tracker.replacement(suggestion);
      sound.play("key");
      engine.insert(change.text, change.deleting);
      if (tracker.keepsContext) tracker.accept(suggestion); else tracker.reset();
      readContext(120);
    },
    badge: () => openSettings(1),
    control: (name, value) => control(name, value),
    dragStart: (event) => dragPanel(event),
  });

  engine.onChange = () => panel.renderKeys();
  engine.onSwitchLayout = (id) => setTimeout(() => {
    if (!store.layouts.some((each) => each.id === id)) return notify(`No layout called “${id}”. The app beeps.`);
    settings.set("layout", id);
  });
  engine.onInput = (input) => {
    if (!showsSuggestions) return;
    tracker.handle(input);
    readContext();
  };
  tracker.onChange = () => refreshSuggestions();
  tracker.learning.commit = (word, history) => vocabulary.record(word, history);
  predictor.onSuggestions = (answered) => { if (query && JSON.stringify(answered) === JSON.stringify(query)) showSuggestions(); };
  predictor.onStatus = () => { updateBadge(); panel.renderBar(); if (settingsWindow.pane === 1) settingsWindow.refresh(); };
  predictor.onUsage = () => settings.set("usageTotals", structuredClone(predictor.totals), true);
  vocabulary.onChange = () => { if (settingsWindow.pane === 3) settingsWindow.refresh(); };

  const settingsWindow = new SettingsWindow($("settings"), settings, {
    get layouts() { return store.layouts; },
    get trusted() { return trusted; },
    predictor, vocabulary, notify,
    currentLayoutID: () => layout?.id,
    layoutProblems: () => store.problems,
    requestPermission: () => requestPermission(),
    reloadLayouts: async () => {
      const fresh = await readLayouts();
      store.layouts = fresh.layouts; store.problems = fresh.problems;
      sync();
      notify(`Reloaded ${fresh.layouts.length} layouts from Resources/Layouts. Your own layouts folder is not in the preview.`);
    },
    testProvider: (done) => predictor.test(done),
    keyChanged: () => { predictor.forget(); sync(); },
    onLearningChange: () => { tracker.reset(); predictor.forget(); refreshSuggestions(); },
    closed: () => {},
  });

  // ─── App.sync: brings every part in line with the settings ───
  function sync() {
    if (!trusted) engine.reset();
    const provider = settings.get("showSuggestions") ? settings.get("aiProvider") : "off";
    predictor.setProvider(provider);
    splitsSmart = settings.get("splitAISuggestions") && provider !== "off" && (!needsKey(provider) || predictor.hasKey(provider));
    predictor.predictsNextWord = settings.get("predictNextWord");
    predictor.predictsCurrentWord = settings.get("predictCurrentWord");
    readsFocusedText = settings.get("showSuggestions") && settings.get("readFocusedText") && trusted;
    tracker.keepsContext = settings.get("showSuggestions");
    tracker.learnsWords = settings.get("showSuggestions") && settings.get("learnWords");
    engine.smartPunctuation = settings.get("smartPunctuation");
    layout = store.layouts.find((each) => each.id === settings.get("layout")) ?? store.layouts[0] ?? null;
    panel.layout = layout;
    sound.enabled = settings.get("keySounds");
    panel.showIconTooltips = settings.get("showIconTooltips");
    if (!panel.showIconTooltips) panel.dismissTooltip();
    panel.tooltipDelay = settings.get("tooltipDelay");
    panel.trusted = trusted;
    followsPhysical = settings.get("highlightPhysicalKeys");
    if (!followsPhysical || !trusted) panel.physicalDown.clear();
    $("panel").style.opacity = settings.get("opacity");
    wantsSuggestions = settings.get("showSuggestions");
    applySuggestionStrip();
    updateBadge();
    refreshSuggestions();
    placePanel();
  }

  function applySuggestionStrip() {
    const shows = wantsSuggestions && layout?.showsSuggestions !== false;
    panel.barRows = shows ? (splitsSmart ? 2 : 1) : 0;
    if (shows !== showsSuggestions) { showsSuggestions = shows; tracker.reset(); }
  }

  function updateDark() {
    const appearance = settings.get("appearance");
    panel.dark = appearance === "dark" || (appearance === "system" && matchMedia("(prefers-color-scheme: dark)").matches);
  }
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { updateDark(); panel.render(); });

  settings.onChange = (name) => {
    sync();
    if (name !== "opacity") settingsWindow.refresh();
  };

  // ─── Suggestions (KeyboardPanelController.refreshSuggestions / showSuggestions) ───
  const spelling = () => (settings.get("spellingWithAI") || predictor.provider === "off") ? tracker.suggestions(12) : [];
  function refreshSuggestions() {
    const enabled = tracker.word ? predictor.predictsCurrentWord : predictor.predictsNextWord;
    candidateSnapshot = enabled && showsSuggestions ? builder.candidates(tracker.context, tracker.word, vocabulary, words, spelling()) : [];
    const ranks = Boolean(PROVIDERS[predictor.provider].ranksOnly);
    query = { context: tracker.context, word: tracker.word, candidates: ranks ? candidateSnapshot : [], picksFew: ranks, local: candidateSnapshot };
    showSuggestions();
    predictor.update(showsSuggestions ? query : null);
  }
  function showSuggestions() {
    const smart = (query && predictor.cached(query)) ?? [];
    const literal = tracker.word ? [tracker.word] : [];
    const seen = new Set(literal);
    const lead = smart.slice(0, SUGGESTION_LIMIT).filter((word) => !seen.has(word) && seen.add(word));
    const local = [...candidateSnapshot, ...spelling()].filter((word) => !seen.has(word) && seen.add(word));
    panel.suggestions = [...literal, ...lead, ...local.slice(0, splitsSmart ? 12 : Math.max(12 - lead.length, 0))];
    panel.literalCount = literal.length;
    panel.smartCount = lead.length;
    panel.renderBar();
  }
  function updateBadge() {
    const provider = predictor.provider, info = PROVIDERS[provider];
    if (provider === "off") { panel.badge = null; return; }
    const usage = predictor.session[provider] ?? { sent: 0, answered: 0 };
    let detail = `${info.title}: ${usage.sent} requests sent, ${usage.answered} answered since the app opened. (Preview: acted out, nothing is sent.)`;
    if (predictor.status) detail = `${info.title}: ${predictor.status}`;
    panel.badge = { name: info.badge.name, symbol: info.badge.symbol, activity: predictor.status ? "failed" : predictor.activity, detail };
  }
  function readContext(delay = 60) {
    if (!readsFocusedText || !showsSuggestions || !tracker.keepsContext) return;
    clearTimeout(readContext.timer);
    readContext.timer = setTimeout(() => tracker.adopt(output.textBeforeCursor()), delay);
  }

  // ─── Size and place (setLayout, resize(to:), place) ───
  function room() {
    const menuBar = $("menubar").offsetHeight;
    return { w: innerWidth - 16, h: innerHeight - menuBar - 16 };
  }
  function placePanel() {
    updateDark();
    if (!layout) { panel.width = Math.min(800, room().w); panel.render(); return; }
    const space = room(), bar = panel.barRows * BAR_HEIGHT;
    const unit = Math.max(8, Math.min(desiredUnit,
      (space.w - PADDING.left - PADDING.right) / layout.size.w,
      (space.h - HEADER_HEIGHT - bar - PADDING.top - PADDING.bottom) / layout.size.h));
    panel.width = Math.round(unit * layout.size.w + PADDING.left + PADDING.right);
    panel.currentUnit = unit;
    panel.render();
    position();
  }
  function position() {
    const node = $("panel"), menuBar = $("menubar").offsetHeight;
    const width = panel.width, height = panel.panelHeight;
    // A new keyboard opens centred near the bottom of the screen.
    let left = (innerWidth - width) / 2 + offset.x, top = innerHeight - 24 - height + offset.y;
    left = Math.min(Math.max(left, 0), Math.max(0, innerWidth - width));
    top = Math.min(Math.max(top, menuBar), Math.max(menuBar, innerHeight - height));
    node.style.left = left + "px"; node.style.top = top + "px";
  }
  function resizeTo(percent) {
    desiredUnit = DEFAULT_UNIT * percent / 100;
    localStorage.setItem("unit", desiredUnit);
    settings.recordSize(percent);
    placePanel();
  }
  const currentSizePreset = () => SIZE_PRESETS.find((percent) => Math.abs(panel.currentUnit - DEFAULT_UNIT * percent / 100) < 0.01);
  addEventListener("resize", () => { if (layout) placePanel(); });

  function dragPanel(event) {
    const start = { x: event.clientX, y: event.clientY, ox: offset.x, oy: offset.y };
    const move = (moved) => { offset.x = start.ox + moved.clientX - start.x; offset.y = start.oy + moved.clientY - start.y; position(); };
    const up = () => { removeEventListener("pointermove", move); removeEventListener("pointerup", up); };
    addEventListener("pointermove", move); addEventListener("pointerup", up);
  }

  // ─── Showing and hiding ───
  function show() {
    if (quit || visible) return;
    visible = true;
    $("panel").hidden = false;
    placePanel();
    readContext();
  }
  function hide() {
    if (!visible) return;
    visible = false;
    panel.endPress();
    engine.reset();
    tracker.reset();
    predictor.update(null);
    closeMenus();
    $("panel").hidden = true;
  }
  const toggle = () => visible ? hide() : show();

  function requestPermission() {
    notify("In the app this adds ArfanKeys1 to System Settings → Privacy & Security → Accessibility, switched off, and opens that pane. Here it acts out switching it on.");
    setTimeout(() => {
      trusted = true;
      sync();
      settingsWindow.refresh();
    }, 1500);
  }

  function openSettings(pane) {
    // Opening Settings releases latched modifiers, as in the app.
    engine.reset();
    settingsWindow.show(pane);
  }

  function control(name, value) {
    if (name === "volume") {
      panel.controls.volume = value;
      notify(`In the app this sets the Mac's output volume to ${value}%. The preview changes nothing.`);
    } else if (name === "mute") {
      panel.controls.muted = value;
      panel.renderControls();
      notify(value ? "In the app this mutes the Mac's sound output. The preview changes nothing." : "In the app this unmutes the Mac's sound output.");
    } else if (name === "speed") {
      panel.controls.speed = value;
      panel.renderControls();
      notify(`In the app this sets the YouTube tab in Google Chrome to ${formatSpeed(value)} (it needs Chrome's Allow JavaScript from Apple Events). The preview has no video.`);
    }
  }

  // ─── Menus (App.makeMenu, KeyboardMenus.addChoices, KeyboardView.secondaryClick) ───
  function makeMenu() {
    const current = layout?.id;
    const layoutItem = (each) => ({ title: each.name, checked: each.id === current, run: () => settings.set("layout", each.id) });
    const seen = new Set();
    const recent = [current, ...settings.get("recentLayouts"), ...store.layouts.map((each) => each.id)]
      .map((id) => store.layouts.find((each) => each.id === id)).filter((each) => each && !seen.has(each.id) && seen.add(each.id));
    const size = currentSizePreset();
    const sizeItem = (percent) => ({ title: percent === 100 ? "Reset to 100%" : `${percent}%`, checked: percent === size, run: () => resizeTo(percent) });
    const seenSizes = new Set();
    const recentSizes = [...settings.get("recentSizes"), 100, 90, ...SIZE_PRESETS].filter((percent) => SIZE_PRESETS.includes(percent) && !seenSizes.has(percent) && seenSizes.add(percent));
    return [
      { title: visible ? "Hide Keyboard" : "Show Keyboard", run: toggle },
      "-",
      { header: "Layout" },
      ...recent.slice(0, 3).map(layoutItem),
      ...(store.layouts.length ? [{ title: "All", submenu: layoutGroups([...store.layouts]).map((group) => ({ title: group.name, submenu: group.layouts.map(layoutItem) })) }] : []),
      "-",
      { header: "Resize" },
      ...recentSizes.slice(0, 2).map(sizeItem),
      { title: "All", submenu: [...SIZE_PRESETS].sort((a, b) => a - b).map(sizeItem) },
      "-",
      { title: "Settings…", run: () => openSettings() },
      { title: "Quit ArfanKeys1", run: () => quitApp() },
    ];
  }
  function keyMenu(key, entries) {
    const items = entries.map((entry) => {
      if (!entry) return "-";
      const title = (entry.label ?? entry.app ?? engine.legend(entry).primary) + (entry.hint ? "  " + entry.hint : "");
      const icon = legendIcon(entry, "ink", !matchMedia("(prefers-color-scheme: light)").matches);
      return { title, icon: icon ? iconMarkup(icon.node) : undefined, run: () => { sound.play(soundKind(entry)); engine.press(entry); engine.release(); panel.renderKeys(); } };
    });
    return [...items, "-", { title: "Keyboard", submenu: makeMenu() }];
  }
  const iconMarkup = (node) => { node.style.cssText += ";display:inline-block;width:16px;height:16px;position:static"; return node.outerHTML; };

  function quitApp() {
    hide();
    quit = true;
    $("status-item").hidden = true;
    $("quit-note").hidden = false;
    notify("In the app this quits ArfanKeys1 and its menu bar icon goes away. Reload this page to start it again.");
  }

  // ─── The menu bar icon (acted out) and the global shortcut ───
  $("status-item").addEventListener("click", (event) => {
    if (event.ctrlKey) return;
    toggle();
  });
  $("status-item").addEventListener("contextmenu", (event) => {
    event.preventDefault();
    const box = event.currentTarget.getBoundingClientRect();
    showMenu(makeMenu(), box.left, box.bottom + 2);
  });
  addEventListener("keydown", (event) => {
    const hotkey = settings.get("hotkey");
    if (!hotkey || settingsWindow.recording) return;
    const flags = [["ctrlKey", "control"], ["altKey", "option"], ["shiftKey", "shift"], ["metaKey", "command"]].filter(([property]) => event[property]).map(([, flag]) => flag);
    if (event.code === hotkey.code && flags.length === hotkey.flags.length && flags.every((flag) => hotkey.flags.includes(flag))) {
      event.preventDefault();
      toggle();
    }
  }, true);

  // ─── The physical keyboard and mouse, in the sample box (KeyboardPanelController.physical) ───
  const PHYSICAL = physicalCodes();
  const heldModifier = { ShiftLeft: "shift", ShiftRight: "shift", ControlLeft: "control", ControlRight: "control", AltLeft: "option", AltRight: "option", MetaLeft: "command", MetaRight: "command" };
  function noteHeld(event, withCaps = true) {
    const held = new Set([["shiftKey", "shift"], ["ctrlKey", "control"], ["altKey", "option"], ["metaKey", "command"]].filter(([property]) => event[property]).map(([, flag]) => flag));
    const caps = withCaps ? event.getModifierState?.("CapsLock") ?? output.capsLock : output.capsLock;
    const changed = [...held].sort().join() !== [...output.heldFlags].sort().join() || caps !== output.capsLock;
    output.heldFlags = held; output.capsLock = caps;
    return changed;
  }
  // Modifiers held on the physical keyboard combine with keys you click: a click says which are down.
  $("panel").addEventListener("pointerdown", (event) => { if (noteHeld(event, false)) panel.renderKeys(); }, true);
  sampleBox.addEventListener("keydown", (event) => {
    if (!visible || !trusted) return;
    let redraw = noteHeld(event);
    const code = PHYSICAL[event.code];
    // Latched modifiers reach physical keys: the key is sent with them, then one-shot latches let go.
    const latched = Object.values(engine.latches).some((state) => state !== "off");
    if (latched && code !== undefined && !heldModifier[event.code] && event.code !== "CapsLock") {
      event.preventDefault();
      const flags = new Set([...engine.activeFlags]);
      output.post({ code, down: true, flags });
      engine.noteExternalInput();
      if (showsSuggestions) tracker.reset();
      engine.clearOnce();
      readContext();
      redraw = true;
    } else {
      engine.noteExternalInput();
      if (showsSuggestions && !heldModifier[event.code]) {
        const movesCursor = ["Escape", "Home", "PageUp", "Delete", "End", "PageDown", "ArrowLeft", "ArrowRight", "ArrowDown", "ArrowUp"].includes(event.key);
        if (movesCursor || event.metaKey || event.ctrlKey) tracker.reset();
        else if (event.key === "Backspace") tracker.handle({ deleteBackward: true });
        else tracker.typed(event.key === "Enter" ? "\r" : event.key === "Tab" ? "\t" : event.key.length === 1 ? event.key : "");
        readContext();
      }
    }
    if (followsPhysical && code !== undefined) { panel.physicalDown.add(code); redraw = true; }
    if (redraw) panel.renderKeys();
  });
  sampleBox.addEventListener("keyup", (event) => {
    let redraw = noteHeld(event);
    const code = PHYSICAL[event.code];
    if (code !== undefined && panel.physicalDown.delete(code)) redraw = true;
    if (event.key === "Meta") { panel.physicalDown.clear(); redraw = true; } // macOS sends no keyup for keys released while ⌘ is down
    if (redraw) panel.renderKeys();
  });
  sampleBox.addEventListener("blur", () => { output.heldFlags = new Set(); if (panel.physicalDown.size) { panel.physicalDown.clear(); panel.renderKeys(); } });
  sampleBox.addEventListener("pointerdown", () => {
    if (!visible) return;
    engine.noteExternalInput();
    if (trusted) engine.clearOnce();
    tracker.reset();
    readContext(150);
  });
  // Pasting, cutting or dictating in the box changes the text without keys the tracker followed.
  sampleBox.addEventListener("input", (event) => { if (event.inputType?.startsWith("insertFrom") || event.inputType?.startsWith("deleteBy")) { tracker.reset(); readContext(); } });

  // ─── Start ───
  sync();
  settingsWindow.root.hidden = true;
  if (params.has("text")) {
    sampleBox.value = params.get("text");
    sampleBox.focus({ preventScroll: true });
    sampleBox.setSelectionRange(sampleBox.value.length, sampleBox.value.length);
    if (readsFocusedText) tracker.adopt(sampleBox.value); else tracker.typed(sampleBox.value);
  } else sampleBox.focus({ preventScroll: true });
  for (const modifier of (params.get("latch") ?? "").split(",").filter(Boolean)) engine.latches[modifier] = "once";
  for (const modifier of (params.get("lock") ?? "").split(",").filter(Boolean)) engine.latches[modifier] = "locked";
  if (params.get("caps") === "1") output.capsLock = true;
  panel.renderKeys();
  if (params.get("hidden") === "1" || (!settings.get("showAtLaunch") && !params.has("layout"))) {
    hide();
    if (!settings.get("showAtLaunch")) notify("The keyboard starts hidden: Show the keyboard when ArfanKeys1 opens is off. Click the keyboard icon in the menu bar.");
  }
  if (params.get("menu") === "1") {
    const box = panel.menuButton.getBoundingClientRect();
    showMenu(makeMenu(), box.left, box.bottom + 4);
  }
  const panes = { general: 0, suggestions: 1, showhide: 2, advanced: 3 };
  if (params.has("settings")) openSettings(panes[params.get("settings")] ?? 0);
  if (params.has("tooltip") && layout) {
    const index = layout.keys.findIndex((key) => key.label === params.get("tooltip"));
    if (index >= 0) { panel.hovered = index; panel.renderKeys(); panel.showHoveredTooltip(); }
  }
  ready();
}

/** Parameters set saved choices, as in the other previews. */
function applyParams(settings, store) {
  const set = (name, value) => settings.set(name, value, true);
  if (params.has("layout") && store.layouts.some((layout) => layout.id === params.get("layout"))) set("layout", params.get("layout"));
  if (params.has("provider") && PROVIDERS[params.get("provider")]) {
    const provider = params.get("provider");
    set("aiProvider", provider);
    if (needsKey(provider) && params.get("key") !== "0") set("savedKeys", { ...settings.get("savedKeys"), [provider]: true });
  }
  if (params.has("split")) set("splitAISuggestions", params.get("split") === "1");
  if (params.has("suggestions")) set("showSuggestions", params.get("suggestions") === "1");
  if (["dark", "light", "system"].includes(params.get("appearance"))) set("appearance", params.get("appearance"));
  if (params.has("size") && SIZE_PRESETS.includes(Number(params.get("size")))) localStorage.setItem("unit", DEFAULT_UNIT * Number(params.get("size")) / 100);
}

/** The same sample learning as the app's `--render-settings --advanced`. */
function seedSample(vocabulary) {
  const buffer = new LearningBuffer();
  buffer.commit = (word, history) => vocabulary.record(word, history);
  for (let count = 0; count < 3; count++) { buffer.reset(); buffer.typed("we use ArfanKeys for typing "); }
  buffer.reset(); buffer.typed("a major upgrade ");
}

/** KeyboardEvent.code → the key code the app's catalog uses, for lighting keys pressed on the physical keyboard. */
function physicalCodes() {
  const map = {};
  for (const letter of "abcdefghijklmnopqrstuvwxyz") map["Key" + letter.toUpperCase()] = NAMED[letter].code;
  for (const digit of "0123456789") { map["Digit" + digit] = NAMED[digit].code; map["Numpad" + digit] = NAMED["kp" + digit].code; }
  const named = { Minus: "-", Equal: "=", BracketLeft: "[", BracketRight: "]", Backslash: "\\", Semicolon: ";", Quote: "'", Comma: ",", Period: ".", Slash: "/",
    Backquote: "`", IntlBackslash: "§", ShiftLeft: "shift", ShiftRight: "rshift", ControlLeft: "ctrl", ControlRight: "rctrl", AltLeft: "opt", AltRight: "ropt",
    MetaLeft: "cmd", MetaRight: "rcmd", CapsLock: "caps", Escape: "esc", Tab: "tab", Enter: "return", Space: "space", Backspace: "delete", Delete: "forwarddelete",
    ArrowLeft: "left", ArrowRight: "right", ArrowUp: "up", ArrowDown: "down", Home: "home", End: "end", PageUp: "pageup", PageDown: "pagedown",
    NumpadDecimal: "kp.", NumpadAdd: "kp+", NumpadSubtract: "kp-", NumpadMultiply: "kp*", NumpadDivide: "kp/", NumpadEqual: "kp=", NumpadEnter: "kpenter", NumLock: "kpclear" };
  for (const [code, name] of Object.entries(named)) map[code] = NAMED[name].code;
  for (let index = 1; index <= 20; index++) map["F" + index] = NAMED["f" + index].code;
  return map;
}
