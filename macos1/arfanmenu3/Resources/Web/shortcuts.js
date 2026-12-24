// The Custom Shortcuts group: library list, tabbed editor, and run console.
//
// The list and the run status come from the State Snapshot. The editor does
// not: it holds a draft, and a snapshot must never overwrite a field the user
// is part-way through typing. There is no Save button — every edit schedules
// one, and switching shortcut, running, or closing the window flushes it.

(function () {
  "use strict";

  const menu3 = window.menu3;
  const { request, on, symbolElement, reportChrome, recordHotkey, contextMenu, el, toggle, report } = menu3;

  let state = null;
  let draft = null;
  let selection = null;
  let search = "";
  let category = "All";
  let saveError = null;
  let editorTab = "shortcut";
  // The Shortcut and tab the editor last showed: only a different one starts at the top.
  let editorShown = "";

  // Autosave. `dirty` is the draft differing from what was last sent, not from
  // what is stored: a save in flight has already taken that difference.
  const SAVE_DELAY = 700;
  let dirty = false;
  let saving = false;
  let saveTimer = null;
  let savedAt = null;

  /// The editor is one form per Shortcut, not one long scroll: each tab is one
  /// decision about the script, and the tab bar stays put while you move
  /// between shortcuts in the library.
  const TABS = [
    { id: "shortcut", title: "Shortcut", symbol: "slider.horizontal.3" },
    { id: "appearance", title: "Appearance", symbol: "paintpalette" },
    { id: "hotkey", title: "Hotkey", symbol: "command" },
    { id: "script", title: "Script", symbol: "curlybraces" },
    { id: "output", title: "Last run", symbol: "text.alignleft" },
  ];

  const searchField = document.getElementById("search");
  const listNode = document.getElementById("list");
  const filterNode = document.getElementById("filter");
  const libraryActionsNode = document.getElementById("library-actions");
  const editorNode = document.getElementById("editor");
  const tabsNode = document.getElementById("editor-tabs");
  const actionsNode = document.getElementById("editor-actions");

  // --- helpers -------------------------------------------------------------

  function button(label, onclick, className) {
    return el("button", { class: "btn" + (className ? " " + className : ""), text: label, onclick });
  }

  function iconButton(symbol, title, onclick, disabled) {
    return el("button", { class: "btn icon", title, "aria-label": title, onclick, disabled }, [symbolElement(symbol, 13)]);
  }

  function field(label, control) {
    return el("div", { class: "field" }, [el("label", { text: label }), control]);
  }

  /// Swift writes UUIDs uppercase and `crypto.randomUUID` produces lowercase,
  /// so never compare identifiers exactly.
  function sameID(left, right) {
    return !!left && !!right && left.toUpperCase() === right.toUpperCase();
  }

  function shortcutByID(id) {
    return (state && state.shortcuts.items.find((item) => sameID(item.id, id))) || null;
  }

  function filtered() {
    if (!state) return [];
    const needle = search.trim().toLowerCase();
    return state.shortcuts.items.filter((item) =>
      (category === "All" || item.category === category) &&
      (!needle || item.name.toLowerCase().includes(needle)));
  }

  function loadDraft() {
    const stored = shortcutByID(selection);
    draft = stored ? JSON.parse(JSON.stringify(stored)) : null;
    saveError = null;
  }

  function selectShortcut(id) {
    if (sameID(id, selection)) return;
    flush();
    selection = id;
    loadDraft();
    render();
  }

  // --- autosave ------------------------------------------------------------

  /**
   * One edit. Discrete controls — a swatch, a switch, a select — redraw the
   * form; typing passes `quiet` so the field the caret is in is left alone and
   * only the Sidebar row and the status line follow along.
   */
  function touch(options) {
    dirty = true;
    saveError = null;
    clearTimeout(saveTimer);
    saveTimer = setTimeout(flush, SAVE_DELAY);
    if (options && options.quiet) {
      renderList();
      renderActions();
    } else {
      render();
    }
  }

  /** Sends the draft now. Safe to call when there is nothing to send. */
  async function flush() {
    clearTimeout(saveTimer);
    if (!draft || !dirty || saving) return;
    const sent = JSON.parse(JSON.stringify(draft));
    dirty = false;
    saving = true;
    renderActions();
    try {
      const saved = await request("shortcuts.upsert", { shortcut: sent });
      // The draft is the user's, not the reply's: they may have typed on while
      // this was in flight. Only the identity and the stamp come back.
      if (draft && sameID(draft.id, sent.id)) {
        draft.id = saved.id;
        draft.updatedAt = saved.updatedAt;
      }
      if (sameID(selection, sent.id)) selection = saved.id;
      saveError = null;
      savedAt = Date.now();
    } catch (error) {
      // Put the change back: it never reached the library.
      dirty = true;
      saveError = error.message;
    } finally {
      saving = false;
      renderList();
      renderActions();
    }
  }

  /** What the editor bar says about the draft's state. */
  function saveStatus() {
    if (saveError) return { text: saveError, className: "note warn" };
    if (saving) return { text: "Saving…", className: "note" };
    if (dirty) return { text: "Editing…", className: "note" };
    if (savedAt) return { text: "Saved", className: "note good" };
    return null;
  }

  // --- syntax highlighting -------------------------------------------------

  /**
   * One scanner per language, small on purpose. Each is an ordered list of
   * patterns; the first that matches at the cursor wins, and anything matching
   * nothing is copied through as plain text. The ordering is the whole design:
   * comments and strings come first, so a `#` inside a string stays a string
   * and a keyword inside a comment stays a comment.
   */
  const GRAMMARS = {
    zsh: [
      ["comment", /^#[^\n]*/],
      ["string", /^"(?:\\.|[^"\\])*"?/],
      ["string", /^'[^']*'?/],
      ["variable", /^\$(?:\{[^}]*\}?|[A-Za-z_][A-Za-z0-9_]*|[0-9@*#?$!])/],
      ["keyword", /^\b(?:if|then|elif|else|fi|for|while|until|do|done|case|esac|function|select|in|return|break|continue|local|export|typeset|readonly|set|unset|source|alias)\b/],
      ["number", /^\b\d+(?:\.\d+)?\b/],
    ],
    appleScript: [
      ["comment", /^--[^\n]*/],
      ["comment", /^#[^\n]*/],
      ["comment", /^\(\*[\s\S]*?(?:\*\)|$)/],
      ["string", /^"(?:\\.|[^"\\])*"?/],
      ["keyword", /^\b(?:tell|end|if|then|else|repeat|times|while|until|set|to|of|the|application|activate|display|dialog|on|return|try|error|with|without|my|its|copy|get|make|delay|considering|ignoring|script|property|global|local|is|not|and|or|as|run|quit)\b/],
      ["number", /^\b\d+(?:\.\d+)?\b/],
    ],
    python: [
      ["comment", /^#[^\n]*/],
      ["string", /^[rbfu]{0,2}(?:"""[\s\S]*?(?:"""|$)|'''[\s\S]*?(?:'''|$))/],
      ["string", /^[rbfu]{0,2}(?:"(?:\\.|[^"\\\n])*"?|'(?:\\.|[^'\\\n])*'?)/],
      ["keyword", /^\b(?:def|class|import|from|as|return|yield|if|elif|else|for|while|break|continue|pass|with|try|except|finally|raise|lambda|global|nonlocal|assert|del|in|is|not|and|or|None|True|False|async|await)\b/],
      ["number", /^\b\d+(?:\.\d+)?\b/],
      ["variable", /^@[A-Za-z_][A-Za-z0-9_.]*/],
    ],
  };

  const ESCAPES = { "&": "&amp;", "<": "&lt;", ">": "&gt;" };

  function escapeHTML(text) {
    return text.replace(/[&<>]/g, (character) => ESCAPES[character]);
  }

  /**
   * Returns HTML for one script. Every character goes through `escapeHTML`, so
   * nothing in the source can become markup.
   */
  function highlight(source, language) {
    const rules = GRAMMARS[language];
    if (!rules) return escapeHTML(source) + "\n";
    let rest = source;
    let plain = "";
    let html = "";
    const flush = () => {
      if (!plain) return;
      html += escapeHTML(plain);
      plain = "";
    };
    while (rest) {
      let matched = null;
      for (const [kind, pattern] of rules) {
        const found = pattern.exec(rest);
        if (found && found[0]) {
          matched = [kind, found[0]];
          break;
        }
      }
      if (matched) {
        flush();
        html += '<span class="tok-' + matched[0] + '">' + escapeHTML(matched[1]) + "</span>";
        rest = rest.slice(matched[1].length);
      } else {
        // A whole run of word characters at a time; one character per pass
        // would re-run every pattern far more often than it needs to.
        const run = /^[A-Za-z0-9_]+|^[\s\S]/.exec(rest)[0];
        plain += run;
        rest = rest.slice(run.length);
      }
    }
    flush();
    // A <pre> swallows one trailing newline, which would leave the last line
    // out of step with the textarea's.
    return html + "\n";
  }

  /** The highlighted <pre> under a transparent textarea, kept in step. */
  function codeEditor() {
    const painted = el("pre", { "aria-hidden": "true" });
    const source = el("textarea", { spellcheck: "false", "aria-label": "Script source" });
    source.value = draft.source;

    const repaint = () => { painted.innerHTML = highlight(source.value, draft.language); };
    repaint();

    source.addEventListener("input", () => {
      draft.source = source.value;
      repaint();
      touch({ quiet: true });
    });
    source.addEventListener("scroll", () => {
      painted.scrollTop = source.scrollTop;
      painted.scrollLeft = source.scrollLeft;
    });
    source.addEventListener("keydown", (event) => {
      if (event.key !== "Tab") return;
      event.preventDefault();
      const at = source.selectionStart;
      source.setRangeText("  ", at, source.selectionEnd, "end");
      draft.source = source.value;
      repaint();
      touch({ quiet: true });
    });
    return el("div", { class: "code" }, [painted, source]);
  }

  // --- library -------------------------------------------------------------

  /** One Sidebar row for a Shortcut. The icon is a mask, so it is painted after. */
  function libraryRow(item) {
    const icon = el("span", { class: "sym", style: "color: " + item.colorHex }, []);
    menu3.symbol(item.validSymbol, 14).then((url) => {
      icon.style.webkitMaskImage = "url(" + url + ")";
    }, () => {});
    const current = sameID(item.id, selection) && menu3.section === "shortcuts";
    // Second line: what running it takes, or failing that what it is written
    // in. The category is the group heading above, so it is not repeated here.
    const detail = item.isRunning ? "Running…" : (item.hotkeyDisplayName || languageTitle(item.language));
    return el("li", {}, [
      el("button", {
        class: item.isRunning ? "running" : null,
        "aria-current": String(current),
        title: item.name,
        onclick: () => {
          menu3.activate("shortcuts");
          selectShortcut(item.id);
        },
        oncontextmenu: (event) => rowMenu(event, item),
      }, [
        icon,
        el("span", { class: "name" }, [
          el("strong", { text: item.name }),
          el("span", { text: detail }),
        ]),
        item.isPinned ? symbolElement("pin.fill", 10, "trailing") : null,
      ]),
    ]);
  }

  /** The right-click menu on a library row: a real NSMenu, chosen natively. */
  async function rowMenu(event, item) {
    try {
      const choice = await contextMenu(event, [
        { id: "run", title: item.isRunning ? "Stop" : "Run", symbol: item.isRunning ? "stop.fill" : "play.fill" },
        { id: "pin", title: item.isPinned ? "Unpin from Menu Bar" : "Pin to Menu Bar", symbol: item.isPinned ? "pin.slash" : "pin" },
        { separator: true },
        { id: "duplicate", title: "Duplicate", symbol: "plus.square.on.square" },
        { id: "delete", title: "Delete", symbol: "trash" },
      ]);
      switch (choice) {
        case "run": await request(item.isRunning ? "shortcuts.stop" : "shortcuts.run", { id: item.id }); break;
        case "pin": await request("shortcuts.togglePin", { id: item.id }); break;
        case "duplicate": duplicate(item.id); break;
        case "delete": remove(item.id); break;
      }
    } catch (error) {
      report(error);
    }
  }

  function languageTitle(id) {
    const entry = state.shortcuts.languages.find((value) => value.id === id);
    return entry ? entry.title : id;
  }

  /**
   * The library, grouped by category in the order the categories appear, with
   * a count beside each heading. A row's second line says what running it
   * takes, so the heading is the only place the category is written.
   */
  function renderList() {
    const items = filtered();
    if (!items.length) {
      const narrowed = search.trim() || category !== "All";
      listNode.replaceChildren(el("div", { class: "empty-state" }, [
        el("p", { text: narrowed ? "Nothing matches" : "No Shortcuts" }),
        el("p", { text: narrowed ? "Try another search, or All categories." : "Add one with + above." }),
        narrowed ? button("Clear Filters", clearFilters) : null,
      ].filter(Boolean)));
      return;
    }
    const categories = [];
    for (const item of items) {
      if (!categories.includes(item.category)) categories.push(item.category);
    }
    listNode.replaceChildren(...categories.map((name) => {
      const rows = items.filter((item) => item.category === name);
      return el("section", { class: "group" }, [
        el("h2", { class: "group-label" }, [
          el("span", { text: name }),
          el("span", { class: "count", text: String(rows.length) }),
        ]),
        el("ul", {}, rows.map(libraryRow)),
      ]);
    }));
  }

  function clearFilters() {
    search = "";
    category = "All";
    searchField.value = "";
    render();
  }

  /** Up and down move through the list as it is filtered, from anywhere in it. */
  function step(delta) {
    const items = filtered();
    if (!items.length) return;
    const at = items.findIndex((item) => sameID(item.id, selection));
    const next = items[Math.min(items.length - 1, Math.max(0, (at < 0 ? 0 : at + delta)))];
    if (next) selectShortcut(next.id);
  }

  /** The category filter belongs under the search field: both narrow the list. */
  function renderFilter() {
    const select = el("select", {
      "aria-label": "Category",
      onchange: (event) => { category = event.target.value; render(); },
    }, [
      el("option", { value: "All", text: "All categories" }),
      ...state.shortcuts.categories.map((value) => el("option", { value, text: value })),
    ]);
    select.value = state.shortcuts.categories.includes(category) ? category : "All";
    filterNode.replaceChildren(select);
    // Adding and removing act on the Library, so they sit with it rather than
    // under the editor.
    libraryActionsNode.replaceChildren(
      iconButton("plus", "New shortcut", create),
      iconButton("minus", "Delete shortcut", () => remove(selection), !selection)
    );
  }

  /**
   * Import and Export act on the whole Library and open a native panel, so
   * they sit in the wide editor bar rather than in the Sidebar's narrow header
   * beside adding and removing one shortcut.
   */
  function libraryButtons() {
    return [
      iconButton("square.and.arrow.down", "Import Shortcut Library…", () => request("shortcuts.import").catch(report)),
      iconButton("square.and.arrow.up", "Export Shortcut Library…", () => request("shortcuts.export").catch(report)),
    ];
  }

  // --- editor --------------------------------------------------------------

  function renderEditor() {
    renderTabs();
    if (!draft) {
      editorShown = "";
      editorNode.replaceChildren(el("div", { class: "empty-state" }, [
        el("p", { text: "No Shortcut Selected" }),
        el("p", { text: "Choose a shortcut on the left, or add one with +." }),
      ]));
      renderActions();
      return;
    }
    const stored = shortcutByID(draft.id);
    editorNode.replaceChildren(
      ...panels[editorTab](stored, !!(stored && stored.isRunning), stored && stored.lastResult).filter(Boolean));
    // Edits and state snapshots redraw the same form, so they keep its scroll.
    const shown = `${draft.id.toUpperCase()}/${editorTab}`;
    if (shown !== editorShown) {
      editorShown = shown;
      editorNode.scrollTop = 0;
    }
    renderActions();
  }

  /**
   * The bar under the editor. It carries the Library's own actions, what the
   * draft is doing — there is no Save button, so this line is how a save is
   * seen — and Run.
   */
  function renderActions() {
    const stored = draft && shortcutByID(draft.id);
    const isRunning = !!(stored && stored.isRunning);
    const status = draft && saveStatus();
    actionsNode.replaceChildren(...[
      ...libraryButtons(),
      draft ? button("Duplicate", () => duplicate(draft.id)) : null,
      status ? el("span", { class: status.className, text: status.text }) : el("span", { class: "spacer" }),
      status ? el("span", { class: "spacer" }) : null,
      isRunning ? button("Stop", () => request("shortcuts.stop", { id: draft.id }).catch(report)) : null,
      draft ? button(isRunning ? "Running…" : "Run", saveAndRun, "primary") : null,
    ].filter(Boolean));
  }

  /** The tab strip. The Last run tab carries a dot for how the last one went. */
  function renderTabs() {
    const stored = draft && shortcutByID(draft.id);
    const result = stored && stored.lastResult;
    if (!draft) return tabsNode.replaceChildren();
    tabsNode.replaceChildren(...TABS.map((tab) =>
      el("button", {
        role: "tab",
        "aria-current": String(tab.id === editorTab),
        onclick: () => { editorTab = tab.id; render(); },
      }, [
        symbolElement(tab.symbol, 12),
        tab.title,
        tab.id === "output" && result
          ? el("span", { class: "badge", style: "background: var(--" + (result.succeeded ? "good" : "danger") + ")" })
          : null,
      ])));
  }

  const panels = {
    shortcut() {
      const name = el("input", { type: "text", class: "grow", value: draft.name });
      name.addEventListener("input", () => { draft.name = name.value; touch({ quiet: true }); });

      const presets = state.shortcuts.presetCategories;
      const choices = presets.includes(draft.category) ? presets : presets.concat([draft.category]);
      const categorySelect = el("select", {}, choices.map((value) => el("option", { value, text: value })));
      categorySelect.value = draft.category;
      categorySelect.addEventListener("change", () => { draft.category = categorySelect.value; touch(); });

      const customCategory = el("input", { type: "text", class: "grow", value: draft.category, placeholder: "Type a category" });
      customCategory.addEventListener("input", () => { draft.category = customCategory.value; touch({ quiet: true }); });

      return [
        el("section", { class: "card" }, [
          field("Name", name),
          field("Category", categorySelect),
          field("Custom category", customCategory),
          field("Show in the menu bar", toggle(draft.isPinned, (value) => { draft.isPinned = value; touch(); })),
        ]),
      ];
    },

    appearance() {
      const swatches = el("div", { class: "swatches" }, state.shortcuts.colors.map((color) =>
        el("button", {
          class: "swatch",
          title: color,
          "aria-label": color,
          "aria-pressed": String(color === draft.color),
          style: "background: " + state.shortcuts.colorHexes[color],
          onclick: () => { draft.color = color; touch(); },
        })));

      // Grouped, because a flat wall of icons is searched rather than read.
      // The group a shortcut's icon is in stays visible while you pick.
      const groups = state.shortcuts.symbolGroups.map((group) =>
        el("div", { class: "icon-group" }, [
          el("h3", { text: group.title }),
          el("div", { class: "icons" }, group.symbols.map((symbol) =>
            el("button", {
              title: symbol,
              "aria-label": symbol,
              "aria-pressed": String(symbol === draft.symbolName),
              style: symbol === draft.symbolName ? "color: " + state.shortcuts.colorHexes[draft.color] : null,
              onclick: () => { draft.symbolName = symbol; touch(); },
            }, [symbolElement(symbol, 15)]))),
        ]));

      const customSymbol = el("input", { type: "text", class: "grow", value: draft.symbolName, placeholder: "Custom SF Symbol name" });
      customSymbol.addEventListener("change", () => { draft.symbolName = customSymbol.value; touch(); });

      return [
        el("section", { class: "card" }, [
          field("Color", swatches),
          el("div", { class: "field" }, [
            el("label", { text: "Icon" }),
            el("div", { class: "grow icon-groups" }, groups),
          ]),
          field("Symbol name", customSymbol),
        ]),
      ];
    },

    hotkey() {
      // The native side decides when a hotkey takes window cycling's chord; the
      // notice belongs to the saved hotkey, so it hides while a new one is pending.
      const saved = state.shortcuts.items.find((item) => item.id === draft.id);
      const notice = saved && saved.hotkeyNotice && saved.hotkeyDisplayName === draft.hotkeyDisplayName ? saved.hotkeyNotice : null;
      return [
        el("section", { class: "card" }, [
          field("Hotkey", el("div", { class: "row-actions" }, hotkeyControls())),
          notice ? el("p", { class: "note warn", text: notice }) : null,
          el("p", { class: "footnote", text: "A hotkey runs this shortcut from anywhere, whether or not a ArfanMenu3 window is open." }),
        ]),
      ];
    },

    script() {
      // Language belongs with the script it interprets, not with the name and
      // the category: changing it can change what is in the box below.
      const language = el("select", {}, state.shortcuts.languages.map((entry) =>
        el("option", { value: entry.id, text: entry.title })));
      language.value = draft.language;
      language.addEventListener("change", () => {
        // The same rule as ScriptLanguage.sourceAfterChanging: an untouched
        // template is replaced, an edited script is left alone.
        const previous = state.shortcuts.languages.find((entry) => entry.id === draft.language);
        const next = state.shortcuts.languages.find((entry) => entry.id === language.value);
        if (!draft.source.trim() || draft.source === (previous && previous.sample)) draft.source = next.sample;
        draft.language = language.value;
        touch();
      });

      return [
        el("section", { class: "card" }, [
          field("Language", language),
          el("div", { class: "field" }, [
            el("div", { class: "grow" }, [
              codeEditor(),
              el("p", { class: "footnote", text: "Scripts run locally with the same permissions as ArfanMenu3." }),
            ]),
          ]),
        ]),
      ];
    },

    output(stored, isRunning, result) {
      if (!result) {
        return [el("div", { class: "empty-state" }, [
          el("p", { text: isRunning ? "Running…" : "No runs yet" }),
          el("p", { text: "Run sends the saved script and shows its output here." }),
        ])];
      }
      return [
        el("section", { class: "card" }, [
          el("div", { class: "field" }, [
            el("p", { class: "note " + (result.succeeded ? "good" : "warn") }, [
              symbolElement(result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", 13),
              (result.wasCancelled ? "Stopped" : result.succeeded ? "Finished" : "Failed") + " · exit " + result.exitCode,
            ]),
          ]),
          el("div", { class: "field" }, [
            el("pre", { class: "console grow", text: (result.stderr || result.stdout) || "No output" }),
          ]),
        ]),
      ];
    },
  };

  function hotkeyControls() {
    const pill = el("button", {
      class: "pill" + (draft.hotkey ? "" : " empty"),
      text: draft.hotkey ? draft.hotkeyDisplayName : "Record Hotkey",
      onclick: async () => {
        try {
          const recorded = await recordHotkey(pill);
          if (!recorded) return;
          draft.hotkey = { keyCode: recorded.keyCode, modifiers: recorded.modifiers };
          draft.hotkeyDisplayName = recorded.displayName;
          const conflict = await request("hotkey.conflict", { hotkey: draft.hotkey, excludingShortcutID: draft.id });
          if (conflict) {
            // Saving it would only bounce, so hold it here and say why.
            saveError = conflict;
            render();
            return;
          }
          touch();
        } catch (error) {
          report(error);
        }
      },
    });
    if (!draft.hotkey) return [pill];
    return [pill, button("Clear", () => {
      draft.hotkey = null;
      draft.hotkeyDisplayName = null;
      saveError = null;
      touch();
    })];
  }

  // --- actions -------------------------------------------------------------

  async function saveAndRun() {
    await flush();
    if (saveError) return;
    request("shortcuts.run", { id: selection }).catch(report);
  }

  function create() {
    flush();
    const now = new Date();
    const stamp = [
      String(now.getFullYear()).slice(2), now.getMonth() + 1, now.getDate(),
    ].join(".") + "_" + String(now.getHours()).padStart(2, "0") + "." + String(now.getMinutes()).padStart(2, "0");
    const language = state.shortcuts.languages[0];
    draft = {
      id: crypto.randomUUID().toUpperCase(),
      name: "shortcut-" + stamp,
      language: language.id,
      category: "General",
      color: "blue",
      symbolName: "terminal",
      source: language.sample,
      hotkey: null,
      hotkeyDisplayName: null,
      isPinned: false,
      origin: "user",
      order: 0,
      createdAt: now.toISOString().replace(/\.\d+Z$/, "Z"),
      updatedAt: now.toISOString().replace(/\.\d+Z$/, "Z"),
    };
    selection = draft.id;
    saveError = null;
    editorTab = "shortcut";
    dirty = true;
    flush().then(render);
  }

  function remove(id) {
    if (!id) return;
    // Whatever was pending was for the shortcut being deleted.
    clearTimeout(saveTimer);
    dirty = false;
    request("shortcuts.delete", { id }).then(() => {
      selection = null;
      loadDraft();
      render();
    }, report);
  }

  function duplicate(id) {
    flush();
    request("shortcuts.duplicate", { id }).then((newID) => {
      if (newID) selection = newID;
      loadDraft();
      render();
    }, report);
  }

  searchField.addEventListener("input", () => {
    search = searchField.value;
    renderList();
  });

  searchField.addEventListener("keydown", (event) => {
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      step(event.key === "ArrowDown" ? 1 : -1);
    } else if (event.key === "Escape" && search) {
      event.preventDefault();
      clearFilters();
    }
  });

  // ⌘F puts the caret in the search field wherever you are in the section.
  document.addEventListener("keydown", (event) => {
    if (menu3.section !== "shortcuts" || !event.metaKey || event.key !== "f") return;
    event.preventDefault();
    searchField.focus();
    searchField.select();
  });

  // --- rendering -----------------------------------------------------------

  function render() {
    if (!state) return;
    renderList();
    renderFilter();
    renderEditor();
    // The tab strip lies under the native Drag Strip and is rebuilt on every
    // render, so the regions have to be re-reported with it.
    reportChrome(Array.from(tabsNode.children));
  }

  on("state", (snapshot) => {
    state = snapshot;
    if (selection && !shortcutByID(selection) && draft && !sameID(draft.id, selection)) selection = null;
    if (!selection && state.shortcuts.items.length && !draft) {
      selection = state.shortcuts.items[0].id;
      loadDraft();
    }
    // Autosave means snapshots arrive while the user is typing, and rebuilding
    // the form under a caret would lose the caret. The Sidebar and the bar are
    // safe to redraw; the open field is not.
    if (editorNode.contains(document.activeElement)) {
      renderList();
      renderFilter();
      renderActions();
      return;
    }
    render();
  });

  on("navigate", (payload) => {
    if (payload.route !== "shortcuts") return;
    menu3.activate("shortcuts");
    render();
  });

  menu3.onSection(render);

  on("run.finished", render);
  on("run.started", render);

  // A window on its way out still owes the library whatever was typed last.
  window.addEventListener("blur", () => flush());
  window.addEventListener("pagehide", () => flush());

  reportChrome([]);
  request("state.get").then((snapshot) => {
    state = snapshot;
    if (state.shortcuts.items.length) {
      selection = state.shortcuts.items[0].id;
      loadDraft();
    }
    render();
  }, report);
})();
