// Clipboard History: what was copied lately, as cards. Type to search, move with
// the arrow keys, Return pastes into the app you were in.
//
// Cards sit on boards: Main (everything), Pinned, and the Trash, where deleted
// cards wait to be restored. ⌘↑/⌘↓ switch boards in every layout, and plain
// ↑/↓ too in the shelf, where they don't move between cards. Pinned cards take
// ⌘Delete, not Delete.
//
// Summoned by a hotkey from anywhere, so the keyboard comes first and the
// search field keeps focus throughout. The items and the Options come from
// `clipboard.items` (a request on load, then an event on every change); the
// panel never keeps its own copy of the history. Escape never reaches a web
// view, so it arrives as the `clipboard.escape` event.

(function () {
  "use strict";

  const { request, on, el, report, contextMenu, symbolElement } = window.menu3;
  const card = window.clipboardCard;

  // In ↑/↓ order. More boards can join this list later.
  const BOARDS = [
    { id: "main", title: "Main", symbol: "tray.full" },
    { id: "pinned", title: "Pinned", symbol: "pin" },
    { id: "trash", title: "Trash", symbol: "trash" },
  ];
  const FILTERS = [
    ["all", "All"], ["text", "Text"], ["link", "Links"], ["image", "Images"],
    ["file", "Files"], ["color", "Colours"],
  ];
  const LAYOUTS = ["bottom", "left", "right", "window"];

  let items = [];
  let options = { layout: "bottom", pasteOnReturn: true, pinnedInMain: false, closeOnCopy: true, boardResetMinutes: 3, tintBoards: true, look: Object.assign({}, card.defaultLook) };
  /** The layout the panel opened with; the Options' own until `clipboard.opened` says otherwise. */
  let openedLayout = null;
  let loaded = false;
  let query = "";
  let board = "main";
  /** When the panel was last used (opened, clicked, typed in): the board resets to Main after Options' boardResetMinutes of not using it. */
  let lastUsed = 0;
  let filter = "all";
  let selected = 0;
  /** The items on screen, in keyboard order. */
  let order = [];

  const root = document.getElementById("clip");
  const searchField = document.getElementById("search");
  const itemsNode = document.getElementById("items");
  const boardsNode = document.getElementById("boards");
  const filtersNode = document.getElementById("filters");
  const clearTrashButton = document.getElementById("clear-trash");
  const namer = document.getElementById("namer");
  const nameField = document.getElementById("name-field");
  const countNode = document.getElementById("count");
  const hintsNode = document.getElementById("hints");
  const peek = document.getElementById("peek");
  const peekSheet = document.getElementById("peek-sheet");

  window.menu3.symbol("magnifyingglass", 14).then((url) => {
    document.getElementById("search-icon").style.webkitMaskImage = "url(" + url + ")";
  }, () => {});

  // --- model -----------------------------------------------------------------

  function layout() {
    const value = openedLayout || options.layout;
    return LAYOUTS.includes(value) ? value : "bottom";
  }

  function look() {
    return Object.assign({}, card.defaultLook, options.look || {});
  }

  function onBoard(item, id = board) {
    switch (id) {
      case "trash": return !!item.trashed;
      case "pinned": return !item.trashed && !!item.pinned;
      default: return !item.trashed && (!item.pinned || options.pinnedInMain === true);
    }
  }

  function matchesFilter(item) {
    switch (filter) {
      case "all": return true;
      case "text": return item.kind === "text" || item.kind === "code";
      default: return item.kind === filter;
    }
  }

  function searchText(item) {
    const words = card.details(item);
    return [item.name, item.text, item.title, item.app, (card.kinds[item.kind] || {}).name, words.title, words.rest, ...(item.files || [])]
      .filter(Boolean).join(" ").toLowerCase();
  }

  /** Pinned first, each part in the order the app sent (newest first); the Trash newest deleted first. */
  function visible() {
    const terms = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const list = items.filter((item) => onBoard(item) && matchesFilter(item) && (!terms.length || terms.every((term) => searchText(item).includes(term))));
    if (board === "trash") return list.sort((a, b) => (b.trashedAt || 0) - (a.trashedAt || 0));
    return list.filter((item) => item.pinned).concat(list.filter((item) => !item.pinned));
  }

  function selectedItem() {
    return order[selected];
  }

  // --- drawing ---------------------------------------------------------------

  function applyLook() {
    const current = look();
    const [width, height] = card.sizes[current.size] || card.sizes.m;
    root.dataset.layout = layout();
    root.dataset.size = current.size;
    root.style.setProperty("--card-w", width + "px");
    root.style.setProperty("--card-h", height + "px");
  }

  /** The boards: a segmented control with an icon each, set apart from the kind filters. */
  function drawBoards() {
    const buttons = BOARDS.map((entry) => {
      const count = items.filter((item) => onBoard(item, entry.id)).length;
      return el("button", {
        type: "button", tabindex: "-1", role: "tab", "data-board": entry.id, "aria-selected": String(entry.id === board),
        title: entry.title + (count ? " (" + count + ")" : ""),
      }, [
        symbolElement(entry.symbol, 13),
        el("span", { text: entry.title }),
        count && entry.id !== "main" ? el("span", { class: "clip-board-count", text: String(count) }) : null,
      ]);
    });
    // A placeholder for boards of your own, coming later: shown, not usable, and skipped by ⌘↑↓.
    const more = el("button", { type: "button", tabindex: "-1", class: "clip-board-soon", disabled: true, title: "Boards of your own: coming soon", "aria-label": "More boards, coming soon" }, [
      symbolElement("plus", 13),
      el("span", { text: "More" }),
      el("span", { class: "clip-board-soon-tag", text: "Soon" }),
    ]);
    buttons.splice(BOARDS.findIndex((entry) => entry.id === "trash"), 0, more);
    boardsNode.replaceChildren(...buttons);
    root.dataset.board = board;
    root.dataset.tint = String(options.tintBoards !== false);
    clearTrashButton.hidden = board !== "trash";
    clearTrashButton.disabled = !items.some((item) => item.trashed);
  }

  function drawFilters() {
    filtersNode.replaceChildren(...FILTERS.map(([value, title]) => el("button", {
      type: "button", tabindex: "-1", "data-filter": value, "aria-pressed": String(value === filter), text: title,
    })));
  }

  /** ⌘↑/⌘↓ switch boards everywhere; plain ↑/↓ too where they don't move between cards (the shelf). */
  function boardKeys() {
    return layout() === "bottom" ? "↑↓ Board" : "⌘↑↓ Board";
  }

  function drawHints() {
    const paste = options.pasteOnReturn === false ? "↩ Copy" : "↩ Paste";
    const hints = board === "trash"
      ? ["↩ Restore", "⌘⌫ Delete now", "Space Preview", boardKeys()]
      : [paste, "⌘1–9 That one", "Space Preview", board === "pinned" ? "⌘⌫ Delete" : "⌫ Delete (pinned ⌘⌫)", "⌘P Pin", "⌘R Name", "⌘C Copy", boardKeys()];
    hintsNode.replaceChildren(...hints.map((text) => el("span", { text })));
  }

  function emptyState() {
    if (!loaded) return el("div", { class: "clip-empty" }, [el("span", { text: "Loading…" })]);
    if (!items.length) {
      return el("div", { class: "clip-empty" }, [
        el("strong", { text: "No clipboard history yet" }),
        el("span", { text: "Copy something and it shows up here." }),
      ]);
    }
    const searching = query.trim() || filter !== "all";
    const what = query.trim() ? "Nothing matches “" + query.trim() + "”"
      : searching ? "Nothing here"
      : board === "pinned" ? "Nothing pinned" : board === "trash" ? "The Trash is empty" : "Nothing here";
    const hint = searching ? "Try another filter, or clear the search."
      : board === "pinned" ? (options.pinnedInMain ? "Press ⌘P on a card to keep it here and at the front of Main." : "Press ⌘P on a card to keep it here.")
      // 30 is ClipboardHistory.trashDays.
      : board === "trash" ? "Deleted cards wait here for 30 days, so you can bring them back."
      : "Try another filter, or clear the search.";
    return el("div", { class: "clip-empty" }, [el("strong", { text: what }), el("span", { text: hint })]);
  }

  /** `reveal` scrolls the selected card into view; a new list from the app redraws in place instead. */
  function render(reveal = true) {
    applyLook();
    const current = look();
    order = visible();
    selected = Math.min(selected, Math.max(0, order.length - 1));
    if (!order.length) {
      itemsNode.replaceChildren(emptyState());
    } else {
      itemsNode.replaceChildren(...order.map((item, index) => card(item, current, index)));
    }
    if (!countNode.classList.contains("flash")) {
      const total = items.filter((item) => onBoard(item)).length;
      countNode.textContent = loaded && total ? (order.length === total ? total + (total === 1 ? " item" : " items") : order.length + " of " + total) : "";
    }
    drawBoards();
    markSelection(reveal);
  }

  function markSelection(reveal = true) {
    const cards = itemsNode.querySelectorAll(".clip-card");
    cards.forEach((node, index) => node.setAttribute("aria-selected", String(index === selected)));
    const node = cards[selected];
    if (node) searchField.setAttribute("aria-activedescendant", "clip-" + node.dataset.id);
    if (node) node.id = "clip-" + node.dataset.id;
    if (reveal && node) node.scrollIntoView({ block: "nearest", inline: "nearest" });
  }

  function select(index) {
    if (!order.length) return;
    selected = Math.min(Math.max(0, index), order.length - 1);
    markSelection();
  }

  function setItems(payload) {
    items = (payload && Array.isArray(payload.items)) ? payload.items : [];
    if (payload && payload.options) {
      // A changed layout setting wins over the one the panel opened with.
      if (options.layout !== payload.options.layout) openedLayout = null;
      options = payload.options;
    }
    loaded = true;
    // Keep the same item selected when the list changes under it, if it is still there.
    const keep = selectedItem();
    order = visible();
    const at = keep ? order.findIndex((item) => item.id === keep.id) : -1;
    if (at >= 0) selected = at;
    drawHints();
    render(false);
    if (!peek.hidden) {
      const shown = items.find((item) => item.id === peek.dataset.id);
      if (shown) showPeek(shown); else closePeek();
    }
  }

  // --- actions ---------------------------------------------------------------

  function paste(item) {
    if (item) request("clipboard.paste", { id: item.id }).catch(report);
  }

  function copy(item) {
    if (!item) return;
    request("clipboard.copy", { id: item.id }).then(() => { if (options.closeOnCopy !== false) close(); else flash("Copied"); }, report);
  }

  /** Delete moves a card to the Trash; a pinned one needs ⌘Delete (`command`). From the Trash, ⌘Delete is for good. */
  function remove(item, command) {
    if (!item) return;
    if (item.trashed) {
      if (command) request("clipboard.delete", { id: item.id }).then(() => flash("Deleted"), report);
      else flash("⌘⌫ deletes it for good");
      return;
    }
    if (item.pinned && !command) { flash("Pinned: ⌘⌫ to delete"); return; }
    request("clipboard.trash", { id: item.id }).then(() => flash("Moved to the Trash"), report);
  }

  function restore(item) {
    if (item && item.trashed) request("clipboard.restore", { id: item.id }).then(() => flash("Restored"), report);
  }

  function switchBoard(step) {
    const at = BOARDS.findIndex((entry) => entry.id === board);
    const next = BOARDS[Math.min(BOARDS.length - 1, Math.max(0, at + step))];
    if (next.id !== board) showBoard(next.id);
  }

  function showBoard(id) {
    board = id;
    selected = 0;
    drawHints();
    render();
    itemsNode.scrollTop = 0;
    itemsNode.scrollLeft = 0;
  }

  // --- custom names (⌘R) ------------------------------------------------------

  function openNamer(item) {
    if (!item) return;
    namer.dataset.id = item.id;
    nameField.value = item.name || "";
    document.getElementById("namer-title").textContent = item.name ? "Edit custom name" : "Add custom name";
    namer.hidden = false;
    nameField.focus();
    nameField.select();
  }

  function closeNamer() {
    namer.hidden = true;
    delete namer.dataset.id;
    searchField.focus();
  }

  function saveName() {
    const id = namer.dataset.id;
    const name = nameField.value.trim();
    closeNamer();
    if (id) request("clipboard.rename", { id, name: name || null }).then(() => flash(name ? "Named" : "Name removed"), report);
  }

  function togglePin(item) {
    if (item) request("clipboard.pin", { id: item.id, pinned: !item.pinned }).catch(report);
  }

  function close() {
    request("clipboard.close").catch(report);
  }

  let flashTimer = null;
  function flash(text) {
    countNode.textContent = text;
    countNode.classList.add("flash");
    clearTimeout(flashTimer);
    flashTimer = setTimeout(() => { countNode.classList.remove("flash"); render(false); }, 1200);
  }

  function clearSearch() {
    query = searchField.value = "";
    selected = 0;
    render();
  }

  /** Escape closes the name editor or preview first, then clears the search, and closes only an empty panel. */
  function escape() {
    if (!namer.hidden) closeNamer();
    else if (!peek.hidden) closePeek();
    else if (query) clearSearch();
    else close();
  }

  // --- preview sheet (Space) -----------------------------------------------------

  function showPeek(item) {
    const kind = card.kinds[item.kind] || card.kinds.text;
    const words = card.details(item);
    const head = el("div", { class: "clip-peek-head" }, [
      el("div", {}, [
        el("strong", { text: item.title || kind.name }),
        el("small", { text: [kind.name, item.app ? "from " + item.app : null, card.ago(item.copiedAt, Date.now())].filter(Boolean).join(" · ") }),
      ]),
    ]);
    if (item.bundleID) head.prepend(el("span", { class: "clip-card-icon" }, [window.menu3.appIcon(item.bundleID, 30)]));
    let content;
    switch (item.kind) {
      case "image":
        content = item.thumb ? el("img", { class: "clip-peek-image", alt: "", src: item.thumb }) : null;
        break;
      case "file":
        content = el("div", {}, [
          item.thumb ? el("img", { class: "clip-peek-image", alt: "", src: item.thumb }) : null,
          el("ul", { class: "clip-peek-files" }, (item.files && item.files.length ? item.files : [item.text]).map((path) => el("li", { text: path }))),
        ]);
        break;
      case "color": {
        const swatch = el("div", { class: "clip-peek-swatch" });
        swatch.style.background = item.text;
        content = swatch;
        break;
      }
      case "code":
        content = el("pre", { class: "clip-peek-text clip-peek-code", text: item.text });
        break;
      default:
        content = el("p", { class: "clip-peek-text", text: item.text });
    }
    peekSheet.replaceChildren(head, content, el("div", { class: "clip-peek-foot", text: [words.title, words.rest].filter(Boolean).join(" · ") }));
    peek.dataset.id = item.id;
    peek.hidden = false;
  }

  function closePeek() {
    peek.hidden = true;
    delete peek.dataset.id;
    searchField.focus();
  }

  // --- keyboard ----------------------------------------------------------------

  /** Left/right (or up/down) step through the order; in the window's grid up and down go to the nearest card in the next row. */
  function move(direction) {
    if (!order.length) return;
    if (layout() !== "window" || direction === "left" || direction === "right") {
      select(selected + (direction === "left" || direction === "up" ? -1 : 1));
      return;
    }
    const boxes = Array.from(itemsNode.querySelectorAll(".clip-card")).map((node) => node.getBoundingClientRect());
    const current = boxes[selected];
    if (!current) return;
    const centre = current.left + current.width / 2;
    const below = direction === "down";
    const rows = boxes.map((box, index) => ({ box, index }))
      .filter(({ box }) => below ? box.top > current.top + 1 : box.top < current.top - 1);
    if (!rows.length) return;
    const top = below ? Math.min(...rows.map(({ box }) => box.top)) : Math.max(...rows.map(({ box }) => box.top));
    const row = rows.filter(({ box }) => Math.abs(box.top - top) < 2);
    row.sort((a, b) => Math.abs(a.box.left + a.box.width / 2 - centre) - Math.abs(b.box.left + b.box.width / 2 - centre));
    select(row[0].index);
  }

  /** Which arrow keys move the selection in each layout; the others stay with the search field's caret. */
  function arrowDirection(key) {
    const current = layout();
    const map = {
      bottom: { ArrowLeft: "left", ArrowRight: "right" },
      left: { ArrowUp: "up", ArrowDown: "down" },
      right: { ArrowUp: "up", ArrowDown: "down" },
      window: { ArrowLeft: "left", ArrowRight: "right", ArrowUp: "up", ArrowDown: "down" },
    }[current];
    return map[key];
  }

  searchField.addEventListener("input", () => {
    query = searchField.value;
    selected = 0;
    render();
  });

  // The field never gives up focus, so every key is handled here.
  document.addEventListener("keydown", (event) => {
    if (event.isComposing) return;
    // The name editor has the keyboard while it shows; Escape comes as `clipboard.escape`.
    if (!namer.hidden) {
      if (event.key === "Enter") { event.preventDefault(); saveName(); }
      return;
    }
    const item = selectedItem();
    const command = event.metaKey && !event.ctrlKey && !event.altKey;
    const plain = !event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey;
    const option = event.altKey && !event.metaKey && !event.ctrlKey && !event.shiftKey;
    const key = event.key.length === 1 ? event.key.toLowerCase() : event.key;
    const vertical = key === "ArrowUp" || key === "ArrowDown";
    let handled = true;

    if (!peek.hidden) {
      // The preview takes Space, Escape and Return; everything else is ignored while it shows.
      if (key === " " || key === "Escape") closePeek();
      else if (key === "Enter") { closePeek(); paste(item); }
      else if (command && key === "c" && !String(window.getSelection())) copy(item);
      else if (command && key === "c") handled = false;
      if (handled) event.preventDefault();
      return;
    }

    if (key === "Escape") escape();
    else if (key === "Enter" && !event.metaKey && board === "trash") restore(item);
    else if (key === "Enter" && !event.metaKey) paste(item);
    // ⌘↑/⌘↓ (or ⌥) always switch boards; plain ↑/↓ do where they don't move between cards.
    else if (vertical && (command || option || (plain && !arrowDirection(key)))) switchBoard(key === "ArrowUp" ? -1 : 1);
    else if (plain && arrowDirection(key)) move(arrowDirection(key));
    else if (key === "Tab" && !event.metaKey) move(event.shiftKey ? "left" : "right");
    else if (command && /^[1-9]$/.test(key)) paste(order[Number(key) - 1]);
    else if (key === " " && plain && !query) { if (item) showPeek(item); }
    else if ((key === "Backspace" || key === "Delete") && !query && !event.ctrlKey && !event.altKey) remove(item, event.metaKey);
    else if (command && !event.shiftKey && key === "p" && board !== "trash") togglePin(item);
    else if (command && !event.shiftKey && key === "r" && board !== "trash") openNamer(item);
    // ⌘C copies the item, unless text in the search field is selected.
    else if (command && !event.shiftKey && key === "c" && searchField.selectionStart === searchField.selectionEnd) copy(item);
    else if (command && key === "w") close();
    // ArfanMenu3's own menu would quit, hide or minimize it rather than the app behind.
    else if (command && ["q", "h", "m"].includes(key)) {}
    else {
      handled = false;
      if (document.activeElement !== searchField) searchField.focus();
    }
    if (handled) event.preventDefault();
  });

  // --- pointer -----------------------------------------------------------------

  function cardIndex(target) {
    const node = target.closest(".clip-card");
    return node ? Array.prototype.indexOf.call(itemsNode.querySelectorAll(".clip-card"), node) : -1;
  }

  // Keep the search field focused, so typing still searches after a click.
  root.addEventListener("mousedown", (event) => {
    if (event.target !== searchField) event.preventDefault();
  });

  itemsNode.addEventListener("click", (event) => {
    const index = cardIndex(event.target);
    if (index >= 0) select(index);
    searchField.focus();
  });

  itemsNode.addEventListener("dblclick", (event) => {
    const index = cardIndex(event.target);
    if (index >= 0) paste(order[index]);
  });

  itemsNode.addEventListener("contextmenu", (event) => {
    const index = cardIndex(event.target);
    if (index < 0) { event.preventDefault(); return; }
    select(index);
    const item = order[index];
    const entries = item.trashed
      ? [
          { id: "restore", title: "Restore", symbol: "arrow.uturn.backward" },
          { id: "paste", title: options.pasteOnReturn === false ? "Copy and Close" : "Paste" },
          { id: "preview", title: "Preview", symbol: "eye" },
          { separator: true },
          { id: "deleteNow", title: "Delete Now", symbol: "trash.slash" },
        ]
      : [
          { id: "paste", title: options.pasteOnReturn === false ? "Copy and Close" : "Paste" },
          { id: "copy", title: "Copy", symbol: "doc.on.doc" },
          { id: "preview", title: "Preview", symbol: "eye" },
          { separator: true },
          { id: "name", title: item.name ? "Edit Custom Name…" : "Add Custom Name…", symbol: "character.cursor.ibeam" },
          item.name ? { id: "unname", title: "Remove Custom Name", symbol: "xmark" } : null,
          item.pinned ? { id: "unpin", title: "Unpin", symbol: "pin.slash" } : { id: "pin", title: "Pin", symbol: "pin" },
          { id: "delete", title: "Move to Trash", symbol: "trash" },
        ].filter(Boolean);
    contextMenu(event, entries).then((choice) => {
      switch (choice) {
        case "paste": paste(item); break;
        case "copy": copy(item); break;
        case "preview": showPeek(item); break;
        case "name": openNamer(item); return;
        case "unname": request("clipboard.rename", { id: item.id, name: null }).then(() => flash("Name removed"), report); break;
        case "pin": case "unpin": togglePin(item); break;
        // A menu choice is deliberate, so a pinned card goes too.
        case "delete": remove(item, true); break;
        case "restore": restore(item); break;
        case "deleteNow": remove(item, true); break;
      }
      searchField.focus();
    }, report);
  });

  // A shelf scrolls sideways; let a mouse wheel's up and down do that.
  itemsNode.addEventListener("wheel", (event) => {
    if (layout() !== "bottom" || Math.abs(event.deltaX) >= Math.abs(event.deltaY)) return;
    itemsNode.scrollLeft += event.deltaY;
    event.preventDefault();
  }, { passive: false });

  boardsNode.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-board]");
    if (button) showBoard(button.dataset.board);
    searchField.focus();
  });

  clearTrashButton.addEventListener("click", () => {
    request("clipboard.emptyTrash").then(() => flash("Trash cleared"), report);
    searchField.focus();
  });

  namer.addEventListener("mousedown", (event) => {
    if (event.target === namer) { event.preventDefault(); closeNamer(); }
  });
  document.getElementById("name-save").addEventListener("click", saveName);
  document.getElementById("name-cancel").addEventListener("click", closeNamer);

  filtersNode.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-filter]");
    if (!button) return;
    filter = button.dataset.filter;
    selected = 0;
    drawFilters();
    render();
    searchField.focus();
  });

  peek.addEventListener("mousedown", (event) => {
    if (event.target === peek) { event.preventDefault(); closePeek(); }
  });
  peek.addEventListener("dblclick", () => paste(order.find((item) => item.id === peek.dataset.id)));

  // --- events ----------------------------------------------------------------

  on("clipboard.items", setItems);
  on("clipboard.escape", escape);

  // Each opening starts clean rather than resuming the last search.
  on("clipboard.opened", (payload) => {
    if (payload && LAYOUTS.includes(payload.layout)) openedLayout = payload.layout;
    if (!peek.hidden) closePeek();
    if (!namer.hidden) closeNamer();
    query = searchField.value = "";
    // Stay on the board you left unless the panel went unused for the set time.
    const minutes = Number(options.boardResetMinutes ?? 3);
    if (minutes === 0 || (minutes > 0 && Date.now() - lastUsed > minutes * 60000)) board = "main";
    lastUsed = Date.now();
    filter = "all";
    selected = 0;
    drawFilters();
    drawHints();
    render(false);
    itemsNode.scrollTop = 0;
    itemsNode.scrollLeft = 0;
    searchField.focus();
  });

  for (const type of ["keydown", "pointerdown", "wheel"]) document.addEventListener(type, () => { lastUsed = Date.now(); }, true);

  drawFilters();
  drawHints();
  render(false);
  request("clipboard.items").then((payload) => {
    setItems(payload);
    searchField.focus();
  }, report);
})();
