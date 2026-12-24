// A local editor draft; Save sends the complete collection to the native store.
(function () {
  "use strict";
  const { el, symbolElement, request } = window.menu3;
  let draft = null;
  let selected = null;
  let error = "";
  let saving = false;
  const copy = (value) => JSON.parse(JSON.stringify(value));
  const icons = ["list.bullet", "star", "bolt", "terminal", "folder", "heart", "gearshape", "command"];

  window.renderMenuBarItems = function (state, ui) {
    const { card, row, button, render, actionPicker, actionDestination, pageTabs } = ui;
    const items = draft || state.menuBarItems || [];
    if (!items.some((item) => item.id === selected)) selected = items[0]?.id || null;
    const item = items.find((item) => item.id === selected);
    function edit() {
      if (!draft) draft = copy(state.menuBarItems || []);
      return draft.find((entry) => entry.id === selected);
    }
    function field(label, value, update, maxLength) {
      return el("input", { type: "text", value, "aria-label": label, maxlength: maxLength,
        oninput: (event) => { update(event.target.value); error = ""; } });
    }
    function removeItem() {
      edit();
      draft = draft.filter((entry) => entry.id !== selected);
      selected = draft[0]?.id || null;
      render();
    }
    function moveEntry(index, delta) {
      const entries = edit().entries;
      [entries[index], entries[index + delta]] = [entries[index + delta], entries[index]];
      render();
    }
    function addEntry(kind) {
      edit().entries.push({ id: crypto.randomUUID(), title: kind === "separator" ? "" : "New entry", kind,
        builtInAction: null, shortcutID: null, keyboardShortcut: null });
      render();
    }
    function save() {
      const next = copy(draft || items);
      if (next.some((entry) => entry.entries.some((child) => child.kind !== "separator" && !child.title.trim()))) {
        error = "Give each dropdown action entry a title.";
        render(); return;
      }
      for (const menu of next) for (const entry of menu.entries) {
        if (entry.kind === "website") {
          try { const url = new URL(entry.destination); if (!["http:", "https:"].includes(url.protocol) || !url.hostname) throw new Error(); }
          catch (_) { error = "Enter a full http:// or https:// website address."; render(); return; }
        }
        if (entry.kind === "file" && !entry.destination?.startsWith("/")) {
          error = "Choose a file or folder, or enter its full path starting with /."; render(); return;
        }
      }
      saving = true; error = ""; render();
      request("settings.set", { key: "menuBarItems", value: next })
        .then(() => request("state.get"))
        .then((snapshot) => {
          draft = null; saving = false;
          window.menu3.dispatch({ event: "state", payload: snapshot });
          render();
        })
        .catch((failure) => { saving = false; error = failure.message || String(failure); render(); });
    }
    /** One item drawn as it looks in the menu bar: a line, a gap, its symbol, its text, or both. */
    function preview(entry) {
      const mode = entry.displayMode || (entry.symbolName ? "symbol" : "text");
      const text = entry.customText ?? entry.title;
      const parts = mode === "verticalLine" ? [el("span", { class: "mbi-line" })]
        : mode === "blank" ? [el("span", { class: "mbi-blank" })]
        : [["symbol", "both"].includes(mode) && entry.symbolName ? symbolElement(entry.symbolName, 14) : null,
           ["text", "both"].includes(mode) && text ? el("span", { text }) : null].filter(Boolean);
      if (!parts.length) parts.push(el("span", { class: "mbi-blank" }));
      return el("button", { class: "mbi-item" + (entry.id === selected ? " is-selected" : "") + (entry.enabled === false ? " is-off" : ""),
        title: (entry.title || "Untitled") + (entry.enabled === false ? " (hidden)" : ""), "aria-label": entry.title || "Untitled",
        "aria-pressed": String(entry.id === selected), onclick: () => { selected = entry.id; render(); } }, parts);
    }
    const now = new Date();
    const collection = card("Your menu bar items", [
      el("div", { class: "mbi-bar", role: "group", "aria-label": "Menu bar items" }, [
        el("span", { class: "mbi-hint", text: items.length ? "Click one to edit it" : "No items yet" }),
        el("div", { class: "mbi-items" }, [
          ...items.map(preview),
          el("button", { class: "mbi-add", title: "Add menu bar item", "aria-label": "Add menu bar item", text: "+", disabled: items.length >= 20, onclick: () => {
            edit(); selected = crypto.randomUUID();
            draft.push({ id: selected, title: "My menu", enabled: true, symbolName: "list.bullet", entries: [] }); render();
          } }),
          el("span", { class: "mbi-clock", text: now.toLocaleDateString(undefined, { weekday: "short", day: "numeric", month: "short" }) + "  " + now.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" }) }),
        ]),
      ]),
      item ? el("p", { class: "note", text: "Editing “" + (item.title || "Untitled") + "”. Dimmed items are turned off and stay out of the real menu bar." }) : null,
      !items.length ? el("p", { class: "note", text: "Create a menu for the shortcuts you use together. Nothing is added to the menu bar until you save." }) : null,
    ]);
    const content = [collection];
    if (item) {
      const mode = item.displayMode || (item.symbolName ? "symbol" : "text");
      const iconChoices = [["", "No icon (title only)"], ...icons.map((icon) => [icon, icon]), ["custom", "Custom SF Symbol…"]];
      const chosen = !item.symbolName || icons.includes(item.symbolName) ? item.symbolName : "custom";
      const appearance = [card("Appearance", [
        row("Name", "Identifies this item in Settings and its tooltip.", [
          field("Menu bar item title", item.title, (value) => { edit().title = value; }, 80)]),
        row("Display", "Vertical line draws a thin divider. A blank item keeps a clickable space.", [
          el("select", { "aria-label": "Menu bar item display", onchange: (event) => {
            edit().displayMode = event.target.value; render();
          } }, [["verticalLine", "Vertical line"], ["blank", "No icon or title"], ["text", "No icon (text only)"], ["symbol", "Symbol only"], ["both", "Custom text and symbol"]].map(([value, text]) => el("option", { value, text, selected: mode === value }))),
        ]),
        ["text", "both"].includes(mode) ? row("Custom text", "The text shown in the menu bar. It can be empty.", [
          field("Menu bar custom text", item.customText ?? item.title, (value) => { edit().customText = value; }, 80)]) : null,
        row("Enabled", "Keep the configuration when hiding this item.", [window.menu3.toggle(item.enabled, (value) => { edit().enabled = value; render(); })]),
        ["symbol", "both"].includes(mode) ? row("Icon", "Choose a symbol or enter a custom SF Symbol name, like Custom Shortcuts.", [
          item.symbolName ? symbolElement(item.symbolName, 18) : null,
          el("select", { "aria-label": "Menu bar item icon", onchange: (event) => {
            edit().symbolName = event.target.value === "custom" ? "sparkles" : event.target.value;
            if (!event.target.value) edit().displayMode = "text";
            render();
          } }, iconChoices.map(([value, title]) => el("option", { value, text: title, selected: chosen === value }))),
        ]) : null,
        ["symbol", "both"].includes(mode) && chosen === "custom" ? row("Custom symbol", "Unknown names use terminal as a fallback.", [
          field("Custom menu bar SF Symbol", item.symbolName, (value) => { edit().symbolName = value; }, 150)]) : null,
        row("Remove item", "Removal takes effect when you save. Discard restores the saved collection.", [button("Remove menu bar item", removeItem)]),
      ])];
      const entries = [card("Dropdown entries", [
        ...item.entries.map((entry, index) => {
          const controls = el("div", { class: "menu-entry-tools" }, [
            el("strong", { text: entry.kind === "separator" ? "Separator" : "Entry " + (index + 1) }),
            el("button", { class: "btn", text: "↑", "aria-label": "Move entry " + (index + 1) + " up", disabled: index === 0, onclick: () => moveEntry(index, -1) }),
            el("button", { class: "btn", text: "↓", "aria-label": "Move entry " + (index + 1) + " down", disabled: index === item.entries.length - 1, onclick: () => moveEntry(index, 1) }),
            button("Remove", () => { edit().entries.splice(index, 1); render(); }),
          ]);
          if (entry.kind === "separator") return el("div", { class: "menu-entry" }, [controls]);
          const current = { builtInAction: entry.builtInAction, scriptShortcutID: entry.shortcutID, keyboardShortcut: entry.keyboardShortcut,
            openTarget: ["website", "file"].includes(entry.kind) ? { kind: entry.kind, destination: entry.destination || "" } : null };
          const store = (change) => {
            const target = edit().entries[index];
            target.kind = change.openTarget ? change.openTarget.kind : "action";
            target.destination = change.openTarget ? change.openTarget.destination : null;
            target.shortcutID = change.scriptShortcutID;
            target.builtInAction = change.builtInAction;
            target.keyboardShortcut = change.keyboardShortcut;
          };
          const label = "Entry " + (index + 1);
          return el("div", { class: "menu-entry" }, [controls,
            el("label", {}, [el("span", { text: "Label" }), field(label + " label", entry.title, (value) => { edit().entries[index].title = value; }, 120)]),
            el("div", { class: "menu-entry-action" }, [el("span", { text: "Action" }), el("div", { class: "menu-entry-picker" },
              actionPicker(current, (change) => { store(change); render(); },
                { clearable: true, label: label + " action" }))]),
            current.openTarget ? el("div", { class: "menu-entry-action" }, [el("span", { text: entry.kind === "website" ? "URL" : "Path" }),
              actionDestination(current, store, { live: true, label, onError: (failure) => { error = failure.message || String(failure); render(); } })]) : null,
          ]);
        }),
        !item.entries.length ? el("p", { class: "note", text: "Add an action or separator to build this dropdown." }) : null,
        row("Add entry", "Run built-in tools, Custom Shortcuts or keyboard shortcuts, or open websites and files. Unassigned entries are disabled.", [
          el("button", { class: "btn", text: "Add action", disabled: item.entries.length >= 100, onclick: () => addEntry("action") }),
          el("button", { class: "btn", text: "Add separator", disabled: item.entries.length >= 100, onclick: () => addEntry("separator") }),
        ]),
      ])];
      // The item picker stays above the tabs, so it is always clear which item is being edited.
      content.push(...pageTabs("menuBarItems", "Menu bar item settings", [["appearance", "Appearance", appearance], ["entries", "Dropdown entries", entries]]));
    }
    content.push(card(null, [
      error ? el("p", { class: "note warn", role: "alert", text: error }) : null,
      row("Save your changes", "Edits stay here while you visit other Pages. Save applies the whole collection.", [
        button(saving ? "Saving…" : "Save menu bar items", save, "primary"),
        button("Discard changes", () => { draft = null; error = ""; render(); }),
      ]),
    ]));
    return [el("fieldset", { class: "menu-bar-items-editor", disabled: saving }, content)];
  };
})();
