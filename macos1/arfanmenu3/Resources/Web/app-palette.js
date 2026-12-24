// The App Palette Page: which apps get a palette beside their windows, each
// app's actions, and where the palette sits and how it looks.
//
// Every change sends the whole `AppPaletteSettings` to `settings.set`, and the
// page redraws from the snapshot that follows. Titles and symbol names are the
// only drafts: they are sent when the field is left.
(function () {
  "use strict";
  const { el, symbolElement, request, recordHotkey, sortable, toggle, on } = window.menu3;
  let selected = null;
  let error = null;
  // "Edit Finder Actions…" in a palette's menu opens this page on that app's Actions tab.
  let pendingTab = null;
  let redraw = null;
  on("appPalette.select", (payload) => {
    selected = payload.bundleID;
    pendingTab = payload.tab;
    if (redraw) redraw();
  });
  const copy = (value) => JSON.parse(JSON.stringify(value));
  const sides = [["left", "Left"], ["top", "Top"]];
  const displays = [["icons", "Icons"], ["text", "Text"], ["iconsAndText", "Icons and text"]];
  const clicks = [["rightClick", "Right-click"], ["middleClick", "Middle-click"]];

  window.renderAppPalette = function (state, ui) {
    const { card, row, button, render, pageTabs, appListRow, header, page } = ui;
    redraw = render;
    if (pendingTab) { ui.chooseTab("palette", pendingTab); pendingTab = null; }
    const palette = state.appPalette;
    const settings = palette.settings;
    if (!settings.apps.some((app) => app.bundleID === selected)) selected = settings.apps[0]?.bundleID ?? null;
    const app = settings.apps.find((entry) => entry.bundleID === selected);

    function fail(reason) { error = reason ? reason.message || String(reason) : null; render(); }
    function send(type, payload) {
      return request(type, payload).then((message) => fail(typeof message === "string" ? message : null), fail);
    }
    /** Changes a copy of the saved settings and sends the whole of it. */
    function save(change) {
      const next = copy(settings);
      change(next);
      return send("settings.set", { key: "appPalette", value: next });
    }
    const appIn = (next) => next.apps.find((entry) => entry.bundleID === selected);
    const titleOf = (choices, value) => choices.find(([id]) => id === value)?.[1] ?? value;

    function segmented(label, choices, current, choose) {
      return el("div", { class: "segmented", role: "radiogroup", "aria-label": label }, choices.map(([value, title]) =>
        el("button", { text: title, role: "radio", "aria-checked": String(current === value), "aria-pressed": String(current === value),
          onclick: () => choose(value) })));
    }
    /** A choice that can also follow the default, shown as "Default (Left)". */
    function override(label, choices, current, fallback, choose) {
      return el("select", { "aria-label": label, onchange: (event) => choose(event.target.value || null) }, [
        el("option", { value: "", text: "Default (" + titleOf(choices, fallback) + ")", selected: current == null }),
        ...choices.map(([value, title]) => el("option", { value, text: title, selected: current === value })),
      ]);
    }
    function summary(entry) {
      const side = titleOf(sides, (entry.placement || settings.placement).side);
      const look = titleOf(displays, entry.display || settings.display);
      return entry.actions.length + (entry.actions.length === 1 ? " action" : " actions") + " · " + side + " · " + look;
    }

    // --- Apps ---------------------------------------------------------------

    const presetsLeft = palette.presets.filter((preset) => !preset.added);
    const apps = [
      card("Apps", [
        row("Add apps", "Each app starts with its preset's actions, or Hide, Quit, New and New with Shift.", [
          button("Add apps…", () => send("appPalette.addApps"))]),
        ...settings.apps.map((entry) => appListRow(entry, summary(entry), [
          toggle(entry.enabled, (on) => save((next) => { next.apps.find((x) => x.bundleID === entry.bundleID).enabled = on; })),
          button("Actions…", () => { selected = entry.bundleID; ui.selectTab("palette", "actions"); }),
          button("Remove", () => save((next) => { next.apps = next.apps.filter((x) => x.bundleID !== entry.bundleID); })),
        ])),
      ], settings.apps.length ? "Each app's palette shows beside every one of its windows while the switch is on." : "No apps yet. Add one, or a preset below."),
      presetsLeft.length ? card("Presets", presetsLeft.map((preset) => appListRow(
        { name: preset.name, bundleID: preset.bundleID },
        preset.installed ? "Ready-made actions for " + preset.name + "." : "Not installed. You can still add it for later.",
        [button("Add", () => send("appPalette.addPreset", { bundleID: preset.bundleID }))]))) : null,
    ];

    // --- Actions ------------------------------------------------------------

    function actionRow(action, index) {
      const titleField = el("input", { type: "text", value: action.title, maxlength: 64, "aria-label": "Title", "data-keep-draft": "true",
        onchange: (event) => {
          const title = event.target.value.trim();
          if (!title) { event.target.value = action.title; return; }
          save((next) => { appIn(next).actions[index].title = title; });
        } });
      const symbolField = el("input", { type: "text", value: action.symbol, maxlength: 64, spellcheck: "false", autocapitalize: "off",
        "aria-label": "SF Symbol name", "data-keep-draft": "true", class: "palette-symbol-field",
        onchange: (event) => {
          const symbol = event.target.value.trim();
          if (!symbol) { event.target.value = action.symbol; return; }
          save((next) => { appIn(next).actions[index].symbol = symbol; });
        } });
      /** Records a chord into `key` (shortcut, rightClick or middleClick) of this action. */
      function chordPill(key, label, empty) {
        const current = action[key];
        const pill = el("button", { class: "pill" + (current ? "" : " empty"), text: current ? current.displayName : empty,
          "aria-label": label + " for " + action.title,
          onclick: async () => {
            const value = await recordHotkey(pill).catch(fail);
            if (value) save((next) => { appIn(next).actions[index][key] = { keyCode: value.keyCode, modifiers: value.modifiers }; });
          } });
        return pill;
      }
      const entry = el("div", { class: "row palette-action", "data-id": action.id }, [
        el("div", { class: "palette-action-main" }, [
          el("div", { class: "palette-action-symbol", "aria-hidden": "true" }, [symbolElement(action.symbol, 16)]),
          el("div", { class: "palette-action-fields" }, [titleField, symbolField]),
          el("div", { class: "row-actions" }, [chordPill("shortcut", "Shortcut", ""),
            el("button", { class: "btn", text: "Remove", "aria-label": "Remove " + action.title, disabled: app.actions.length === 1,
              onclick: () => save((next) => { appIn(next).actions.splice(index, 1); }) })]),
        ]),
        el("div", { class: "palette-action-clicks" }, clicks.map(([key, label]) => el("span", { class: "palette-action-click" }, [
          el("span", { text: label }),
          chordPill(key, label, key === "rightClick" ? "Opens menu" : "None"),
          action[key] ? el("button", { class: "btn", text: "Clear", "aria-label": "Clear " + label.toLowerCase() + " for " + action.title,
            onclick: () => save((next) => { delete appIn(next).actions[index][key]; }) }) : null,
        ]))),
      ]);
      return entry;
    }

    async function addAction(control) {
      const value = await recordHotkey(control).catch(fail);
      if (!value) return;
      save((next) => {
        const actions = appIn(next).actions;
        let id = "action-" + Date.now().toString(36);
        while (actions.some((existing) => existing.id === id)) id += "-2";
        actions.push({ id, title: "New action", symbol: "command", shortcut: { keyCode: value.keyCode, modifiers: value.modifiers } });
      });
    }

    let actionCard = null;
    if (app) {
      actionCard = card(app.name + " actions", [
        row("Choose app", null, [el("select", { "aria-label": "App", onchange: (event) => { selected = event.target.value; render(); } },
          settings.apps.map((entry) => el("option", { value: entry.bundleID, text: entry.name, selected: entry.bundleID === selected })))]),
        ...app.actions.map(actionRow),
        row("Add an action", "Press the shortcut to send. Then give it a title and an SF Symbol.", [
          (() => { const control = button("Record shortcut…", () => addAction(control)); return control; })(),
          button("Reset to preset", () => send("appPalette.resetActions", { bundleID: app.bundleID })),
        ]),
      ], "Drag actions to reorder them. Each one brings its window forward, then sends the app the shortcut for the button you pressed. Right-clicking an action with no right-click shortcut, or the palette's background or count, opens the palette's menu.");
      sortable(actionCard, {
        items: () => Array.from(actionCard.querySelectorAll(".palette-action[data-id]")),
        onMove: (moved, target) => save((next) => {
          const actions = appIn(next).actions;
          const from = actions.findIndex((action) => action.id === moved.dataset.id);
          const to = actions.findIndex((action) => action.id === target.dataset.id);
          actions.splice(to, 0, actions.splice(from, 1)[0]);
        }),
      });
    }
    const actions = app ? [
      actionCard,
      card("This app's palette", [
        row("Side", "Where this app's palette sits.", [override("Side for " + app.name, sides, app.placement?.side ?? null, settings.placement.side,
          (side) => save((next) => { appIn(next).placement = side ? { ...settings.placement, side } : null; }))]),
        row("Show", "Icons, or the action titles.", [override("Show for " + app.name, displays, app.display ?? null, settings.display,
          (display) => save((next) => { appIn(next).display = display; }))]),
      ]),
    ] : [card(null, [row("No apps yet", "Add an app on the Apps tab, then edit its actions here.", [])])];

    // --- Placement & look ---------------------------------------------------

    /** The start gap, as Settings' other number fields: type, or step by 4. */
    function gapStepper() {
      const saved = settings.placement.offset;
      const commit = (value) => {
        if (!Number.isInteger(value) || value < 0 || value > 200) { input.value = String(saved); return; }
        if (value !== saved) save((next) => { next.placement.offset = value; });
      };
      const input = el("input", { type: "number", min: 0, max: 200, step: 1, value: saved, "aria-label": "Start gap",
        onchange: () => commit(input.valueAsNumber),
        onkeydown: (event) => { if (event.key === "Enter") { event.preventDefault(); input.blur(); } } });
      const step = (amount) => commit(Math.max(0, Math.min(200, (Number.isFinite(input.valueAsNumber) ? input.valueAsNumber : saved) + amount)));
      return el("div", { class: "number-stepper" }, [input, el("div", { class: "number-stepper-buttons" }, [
        el("button", { type: "button", text: "+", "aria-label": "Increase start gap", onpointerdown: (event) => event.preventDefault(), onclick: () => step(4) }),
        el("button", { type: "button", text: "−", "aria-label": "Decrease start gap", onpointerdown: (event) => event.preventDefault(), onclick: () => step(-4) }),
      ])]);
    }

    const look = [
      card("Every app", [
        row("Side", "Left runs down the window's left edge; top runs along its title bar. Both start at the traffic lights.", [
          segmented("Default side", sides, settings.placement.side, (side) => save((next) => { next.placement.side = side; }))]),
        row("Start gap", "Space between the traffic-light corner and the palette: down the window's edge on the left, in from its left edge on top (0–200 points).", [
          gapStepper()]),
        row("Show", "Icons show the title when you point at them.", [
          segmented("Default display", displays, settings.display, (display) => save((next) => { next.display = display; }))]),
        row("Window count", "How many windows the app has open, last on its palette.", [
          toggle(settings.showWindowCount, (on) => save((next) => { next.showWindowCount = on; }))]),
        row("Hide while dragging", "Put the palette away while its window is dragged, and show it again where the window lands.", [
          toggle(settings.hideWhileDragging, (on) => save((next) => { next.hideWhileDragging = on; }))]),
        row("Active window only", "Show the palette only beside the window you are working in. Off, every window of the app has one.", [
          toggle(settings.activeWindowOnly, (on) => save((next) => { next.activeWindowOnly = on; }))]),
      ], "An app set to its own side or display on the Actions tab keeps it. Against a screen edge, the palette moves inside the window. Right-click a palette's background or count for its menu; click the count for the app's next window."),
    ];

    const status = !state.permissions.accessibilityGranted
      ? el("p", { class: "note warn", role: "alert" }, [
        "App Palette needs Accessibility permission to follow windows and send shortcuts. ",
        el("button", { class: "btn", text: "Grant Access…", onclick: () => request("permissions.request").catch(fail) })])
      : error ? el("p", { class: "note warn", role: "alert", text: error })
      : palette.running ? el("p", { class: "note", text: palette.windows === 1 ? "1 window has a palette now." : palette.windows + " windows have a palette now." })
      : null;

    // Import & Export opens with only the App Palette part ticked.
    return [header(page, ui.transferLink("Export or import App Palette settings…", ["appPalette"])), ...pageTabs("palette", "App Palette settings",
      [["apps", "Apps", apps], ["actions", "Actions", actions], ["look", "Placement & look", look]], status)];
  };
})();
