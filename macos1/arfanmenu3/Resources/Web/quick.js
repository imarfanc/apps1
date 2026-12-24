// The Quick Panel: search, pick with the arrow keys, run with Return.
//
// The panel is summoned by a hotkey from anywhere, so the keyboard is the
// primary input and the search field keeps focus throughout — the arrow keys
// are handled here rather than moving focus between tiles.

(function () {
  "use strict";

  const { request, on, symbolElement, el, report } = window.menu3;

  const COLUMNS = 6;

  let state = null;
  let search = "";
  let category = "All";
  let selected = 0;

  const searchField = document.getElementById("search");
  const filtersNode = document.getElementById("filters");
  const gridNode = document.getElementById("grid");
  const resultNode = document.getElementById("result");

  window.menu3.symbol("magnifyingglass", 17).then((url) => {
    document.getElementById("search-icon").style.webkitMaskImage = "url(" + url + ")";
  }, () => {});

  function filtered() {
    if (!state) return [];
    const needle = search.trim().toLowerCase();
    return state.shortcuts.items.filter((item) =>
      (category === "All" || item.category === category) &&
      (!needle || item.name.toLowerCase().includes(needle)));
  }

  function runSelected() {
    const items = filtered();
    if (!items[selected]) return;
    request("shortcuts.run", { id: items[selected].id }).catch(report);
  }

  function renderFilters() {
    const values = ["All"].concat(state.shortcuts.categories);
    filtersNode.replaceChildren(
      ...values.map((value) =>
        el("button", {
          text: value,
          "aria-pressed": String(value === category),
          onclick: () => {
            category = value;
            selected = 0;
            render();
          },
        }))
    );
  }

  function renderGrid() {
    const items = filtered();
    if (!items.length) {
      gridNode.replaceChildren(el("div", { class: "empty-state", style: "grid-column: 1 / -1" }, [
        el("p", { text: search ? "No shortcuts match “" + search + "”" : "No shortcuts yet" }),
      ]));
      return;
    }
    if (selected >= items.length) selected = items.length - 1;
    gridNode.replaceChildren(
      ...items.map((item, index) =>
        el("button", {
          class: "tile",
          "aria-selected": String(index === selected),
          onclick: () => {
            selected = index;
            render();
            request("shortcuts.run", { id: item.id }).catch(report);
          },
        }, [
          symbolElement(item.validSymbol, 24, "glyph"),
          el("span", { class: "name", text: item.name }),
          item.isRunning
            ? el("span", { class: "state", text: "Running…" })
            : item.lastResult
              ? el("span", { class: "state", text: item.lastResult.succeeded ? "✓" : "Exit " + item.lastResult.exitCode })
              : null,
        ].filter(Boolean)))
    );
    // Colour the glyph the way the shortcut is coloured.
    items.forEach((item, index) => {
      const glyph = gridNode.children[index].firstChild;
      if (glyph) glyph.style.color = item.colorHex;
    });
    const active = gridNode.children[selected];
    if (active && active.scrollIntoView) active.scrollIntoView({ block: "nearest" });
  }

  function renderResult() {
    const item = filtered()[selected];
    const result = item && item.lastResult;
    if (!result) {
      resultNode.textContent = "";
      resultNode.className = "result";
      return;
    }
    const output = (result.stderr || result.stdout).trim();
    resultNode.textContent = output || (result.succeeded
      ? "Finished with no output."
      : "Exited with status " + result.exitCode + ".");
    resultNode.className = "result" + (result.succeeded ? "" : " note warn");
  }

  function render() {
    if (!state) return;
    renderFilters();
    renderGrid();
    renderResult();
  }

  searchField.addEventListener("input", () => {
    search = searchField.value;
    selected = 0;
    render();
  });

  // The field never gives up focus, so every key is handled in one place.
  document.addEventListener("keydown", (event) => {
    const items = filtered();
    switch (event.key) {
      case "Escape":
        event.preventDefault();
        request("quickPanel.close").catch(report);
        return;
      case "Enter":
        event.preventDefault();
        runSelected();
        return;
      case "ArrowLeft":
      case "ArrowRight":
      case "ArrowUp":
      case "ArrowDown": {
        if (!items.length) return;
        event.preventDefault();
        const step = event.key === "ArrowLeft" ? -1
          : event.key === "ArrowRight" ? 1
          : event.key === "ArrowUp" ? -COLUMNS : COLUMNS;
        selected = Math.min(Math.max(0, selected + step), items.length - 1);
        render();
        return;
      }
      default:
        searchField.focus();
    }
  });

  on("state", (snapshot) => {
    state = snapshot;
    render();
  });

  // Reopening the panel should start clean rather than resume the last search.
  on("quickPanel.opened", () => {
    search = "";
    category = "All";
    selected = 0;
    searchField.value = "";
    searchField.focus();
    render();
  });

  request("state.get").then((snapshot) => {
    state = snapshot;
    render();
    searchField.focus();
  }, report);
})();
