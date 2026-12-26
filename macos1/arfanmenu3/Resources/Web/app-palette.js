// The App Palette Page: which apps get a palette beside their windows, each
// app's actions, and where the palette sits and how it looks.
//
// Single-app edits use settings.set. Shared layouts stay local until confirmed.
(function () {
  "use strict";
  const { el, appIcon, symbolElement, request, recordHotkey, sortable, toggle, on } = window.menu3;
  let selected = null;
  let shared = null;
  function selectOne(id) { selected = id; shared = null; }
  // Ignore generated IDs and localized shortcut display names when comparing layouts.
  function layoutKey(items, includeIDs = false) {
    const chord = (key) => key && [key.keyCode, key.modifiers];
    return JSON.stringify(items.map((item) => [includeIDs ? item.id : null, item.kind || "shortcut", item.title, item.symbol,
      chord(item.shortcut), chord(item.rightClick), chord(item.middleClick)]));
  }
  let error = null;
  // "Edit Finder Actions…" in a palette's menu opens this page on that app's Actions tab.
  let pendingTab = null;
  let redraw = null;
  on("appPalette.select", (payload) => {
    selectOne(payload.bundleID);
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
    if (!settings.apps.some((app) => app.bundleID === selected)) selectOne(settings.apps[0]?.bundleID ?? null);
    if (shared && !shared.ids.every((id) => {
      const current = settings.apps.find((entry) => entry.bundleID === id);
      return current && layoutKey(current.actions, true) === shared.originals.get(id);
    })) {
      shared = null;
      error = "A selected layout changed outside this draft. No shared changes were saved.";
    }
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
    const appIn = (next) => next.apps.find((entry) => entry.bundleID === app.bundleID);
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
      return entry.actions.length + (entry.actions.length === 1 ? " item" : " items") + " · " + side + " · " + look;
    }

    // --- Apps ---------------------------------------------------------------

    const presetsLeft = palette.presets.filter((preset) => !preset.added);
    const apps = [
      card("Apps", [
        row("Add apps", "Each app starts with its preset's actions, or Hide, Quit, New and New with Shift.", [
          button("Add apps…", () => send("appPalette.addApps"))]),
        ...settings.apps.map((entry) => appListRow(entry, summary(entry), [
          toggle(entry.enabled, (on) => save((next) => { next.apps.find((x) => x.bundleID === entry.bundleID).enabled = on; })),
          button("Actions…", () => { selectOne(entry.bundleID); ui.selectTab("palette", "actions"); }),
          button("Remove", () => save((next) => { next.apps = next.apps.filter((x) => x.bundleID !== entry.bundleID); })),
        ])),
      ], settings.apps.length ? "Each app's palette shows beside every one of its windows while the switch is on." : "No apps yet. Add one, or a preset below."),
      presetsLeft.length ? card("Presets", presetsLeft.map((preset) => appListRow(
        { name: preset.name, bundleID: preset.bundleID },
        preset.installed ? "Ready-made actions for " + preset.name + "." : "Not installed. You can still add it for later.",
        [button("Add", () => send("appPalette.addPreset", { bundleID: preset.bundleID }))]))) : null,
    ];

    // --- Actions ------------------------------------------------------------

    const session = shared;
    const items = session?.items ?? app?.actions;
    const targets = session?.ids.map((id) => settings.apps.find((entry) => entry.bundleID === id)) ?? [];
    const differs = targets.some((entry) => layoutKey(entry.actions) !== layoutKey(app.actions));
    function edit(change) {
      if (shared !== session || selected !== app.bundleID) return;
      if (session) {
        change(session.items);
        render();
      } else {
        const next = copy(ui.currentPalette());
        const target = appIn(next);
        if (!target || layoutKey(target.actions, true) !== layoutKey(items, true)) return fail("Layout changed. Review it and try again.");
        change(target.actions);
        send("settings.set", { key: "appPalette", value: next });
      }
    }
    function choose(entry, index) {
      const id = entry.bundleID;
      if (!session) selectOne(id);
      else if (id !== selected) {
        if (session.ids.includes(id)) session.ids = session.ids.filter((other) => other !== id);
        else {
          session.ids.push(id);
          session.originals.set(id, layoutKey(entry.actions, true));
        }
      }
      render();
      document.querySelectorAll(".palette-app")[index]?.focus();
    }
    function appPicker() {
      return el("div", { class: "palette-apps", role: "group", "aria-label": "Choose apps" }, settings.apps.map((entry, index) => {
        const icon = appIcon(entry.bundleID, 32);
        icon.onerror = () => icon.removeAttribute("src");
        return el("button", { class: "palette-app", type: "button", tabindex: 0, title: entry.name + " — " + entry.bundleID,
          "aria-label": entry.name + (session && entry === app ? " (source)" : ""),
          "aria-pressed": String(session ? session.ids.includes(entry.bundleID) : entry === app),
          onclick: () => choose(entry, index), onkeydown: (event) => {
            const last = settings.apps.length - 1;
            const next = { ArrowLeft: index ? index - 1 : last, ArrowRight: index === last ? 0 : index + 1, Home: 0, End: last }[event.key];
            if (!Number.isInteger(next)) return;
            event.preventDefault();
            event.currentTarget.parentElement.children[next].focus();
          } }, [el("span", { class: "app-list-icon", "aria-hidden": "true" }, [symbolElement("app", 28), icon]),
            el("span", { text: entry.name })]);
      }));
    }
    function endShared() { shared = null; render(); }
    function confirmShared() {
      const cancel = button("Cancel", () => dialog.close());
      cancel.autofocus = true;
      const dialog = el("dialog", { class: "palette-confirm", "aria-labelledby": "palette-warning",
        onclose: () => { dialog.remove(); if (shared === session) endShared(); } }, [
        el("h2", { id: "palette-warning", text: "Replace layouts for " + targets.length + " apps?" }),
        el("p", { text: (differs ? "These apps have different layouts. " : "") +
          "The shared layout based on " + app.name + " will replace all actions, dividers and spacers for: " +
          targets.map((entry) => entry.name + " (" + entry.bundleID + ")").join(", ") + "." }),
        el("div", { class: "row-actions" }, [cancel, button("Replace layouts", () => {
          dialog.close();
          const next = copy(ui.currentPalette());
          const destinations = session.ids.map((id) => next.apps.find((entry) => entry.bundleID === id));
          if (shared !== session || destinations.some((entry) => !entry ||
              layoutKey(entry.actions, true) !== session.originals.get(entry.bundleID))) {
            return fail("A layout changed. Review the apps before trying again.");
          }
          for (const entry of destinations) entry.actions = copy(session.items);
          shared = null;
          send("settings.set", { key: "appPalette", value: next });
        })]),
      ]);
      document.body.append(dialog);
      dialog.showModal();
    }
    function move(from, to) {
      if (from >= 0 && to >= 0 && to < items.length && from !== to) edit((list) => list.splice(to, 0, list.splice(from, 1)[0]));
    }
    function actionRow(action, index) {
      const name = action.kind === "divider" ? "Divider" : action.kind === "spacer" ? "Blank spacer" : action.title;
      const controls = [
        el("button", { class: "btn", text: "↑", "aria-label": "Move " + name + " up", disabled: !index, onclick: () => move(index, index - 1) }),
        el("button", { class: "btn", text: "↓", "aria-label": "Move " + name + " down", disabled: index === items.length - 1, onclick: () => move(index, index + 1) }),
        el("button", { class: "btn", text: "Remove", "aria-label": "Remove " + name, onclick: () => edit((list) => list.splice(index, 1)) }),
      ];
      if (action.kind === "divider" || action.kind === "spacer") {
        return el("div", { class: "row palette-action", "data-id": action.id }, [el("div", { class: "palette-action-main" }, [
          el("span", { class: "palette-action-symbol", "aria-hidden": "true", text: action.kind === "divider" ? "―" : "" }),
          el("strong", { class: "palette-action-fields", text: name }), el("div", { class: "row-actions" }, controls),
        ])]);
      }
      const titleField = el("input", { type: "text", value: action.title, maxlength: 64, "aria-label": "Title", "data-keep-draft": "true",
        onchange: (event) => {
          const title = event.target.value.trim();
          if (!title || title === action.title) { event.target.value = action.title; return; }
          edit((list) => { list[index].title = title; });
        } });
      const symbolField = el("input", { type: "text", value: action.symbol, maxlength: 64, spellcheck: "false", autocapitalize: "off",
        "aria-label": "SF Symbol name", "data-keep-draft": "true", class: "palette-symbol-field",
        onchange: (event) => {
          const symbol = event.target.value.trim();
          if (!symbol || symbol === action.symbol) { event.target.value = action.symbol; return; }
          edit((list) => { list[index].symbol = symbol; });
        } });
      /** Records a chord into `key` (shortcut, rightClick or middleClick) of this action. */
      function chordPill(key, label, empty) {
        const current = action[key];
        const pill = el("button", { class: "pill" + (current ? "" : " empty"), text: current ? current.displayName : empty,
          "aria-label": label + " for " + action.title,
          onclick: async () => {
            const value = await recordHotkey(pill).catch(fail);
            if (value) edit((list) => { list[index][key] = { keyCode: value.keyCode, modifiers: value.modifiers, displayName: value.displayName }; });
          } });
        return pill;
      }
      const entry = el("div", { class: "row palette-action", "data-id": action.id }, [
        el("div", { class: "palette-action-main" }, [
          el("div", { class: "palette-action-symbol", "aria-hidden": "true" }, [symbolElement(action.symbol, 16)]),
          el("div", { class: "palette-action-fields" }, [titleField, symbolField]),
          el("div", { class: "row-actions" }, [chordPill("shortcut", "Shortcut", ""),
            ...controls]),
        ]),
        el("div", { class: "palette-action-clicks" }, clicks.map(([key, label]) => el("span", { class: "palette-action-click" }, [
          el("span", { text: label }),
          chordPill(key, label, key === "rightClick" ? "Opens menu" : "None"),
          action[key] ? el("button", { class: "btn", text: "Clear", "aria-label": "Clear " + label.toLowerCase() + " for " + action.title,
            onclick: () => edit((list) => { delete list[index][key]; }) }) : null,
        ]))),
      ]);
      return entry;
    }

    function append(item) {
      edit((list) => {
        if (list.length >= 24) return;
        list.push({ id: crypto.randomUUID(), ...item });
      });
    }
    async function addAction(control) {
      const value = await recordHotkey(control).catch(fail);
      if (value) append({ kind: "shortcut", title: "New action", symbol: "command", shortcut: { keyCode: value.keyCode, modifiers: value.modifiers, displayName: value.displayName } });
    }

    let actionCard = null;
    if (app) {
      const record = button("Record shortcut…", () => addAction(record));
      const apply = button("Apply to selected…", confirmShared);
      apply.disabled = targets.length < 2;
      actionCard = card(app.name + " actions", [
        appPicker(),
        session ? row(targets.length + " selected · Source: " + app.name,
          (differs ? "Layouts differ. " : "") + "Edits stay in this draft until you confirm replacement for all selected apps.",
          [button("Cancel", endShared), apply]) : row("Choose an app", "Edit one palette, or use it as the starting layout for several apps.", [
            settings.apps.length > 1 ? button("Select multiple", () => {
              shared = { ids: [app.bundleID], items: copy(app.actions), originals: new Map([[app.bundleID, layoutKey(app.actions, true)]]) };
              error = null;
              render();
              document.querySelector('.palette-app[aria-pressed="true"]')?.focus();
            }) : null]),
        ...items.map(actionRow),
        items.length < 24 ? el("div", { class: "row palette-tools" }, [record, button("Add divider", () => append({ kind: "divider" })),
          button("Add spacer", () => append({ kind: "spacer" }))]) : row("24 items", "Remove an item to add another.", []),
        session ? null : row("Preset", "Restore this app’s original actions.", [button("Reset to preset", () => send("appPalette.resetActions", { bundleID: app.bundleID }))]),
      ], "Drag or use the arrows to reorder items. A spacer takes one button slot. Dividers and spacers never send shortcuts.");
      sortable(actionCard, {
        items: () => Array.from(actionCard.querySelectorAll(".palette-action[data-id]")),
        onMove: (moved, target) => move(items.findIndex((item) => item.id === moved.dataset.id), items.findIndex((item) => item.id === target.dataset.id)),
      });
    }
    const actions = app ? [actionCard] : [card(null, [row("No apps yet", "Add an app on the Apps tab, then edit its actions here.", [])])];
    if (app && !session) actions.push(card("This app's palette", [
      row("Side", "Where this app's palette sits.", [override("Side for " + app.name, sides, app.placement?.side ?? null, settings.placement.side,
        (side) => save((next) => { appIn(next).placement = side ? { ...settings.placement, side } : null; }))]),
      row("Show", "Icons, or the action titles.", [override("Show for " + app.name, displays, app.display ?? null, settings.display,
        (display) => save((next) => { appIn(next).display = display; }))]),
    ]));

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
