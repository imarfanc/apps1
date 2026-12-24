// The Preset Shortcuts group: four ready-made Pages in the one window.
//
// These are not scripts the user wrote. Each page is one fixed job the app
// already knows how to do — open a group of apps, quit what is running, survey
// every window, pick the default browser — so the native side does the work
// and the page only asks.

(function () {
  "use strict";

  const menu3 = window.menu3;
  const { request, on, symbolElement, reportChrome, el, report, appIcon } = menu3;

  const PAGES = menu3.presetPages;

  const GROUPS = ["Apps", "Windows", "Web"];

  let state = null;
  let route = "launch";

  // Page-local working state. None of it is settings: it is what the last query
  // answered, plus what the user has half-done.
  let runningApps = [];
  let appFilter = "";
  let appView = "list";
  let editing = false;
  let pendingQuit = null;
  let windowRows = null;
  let windowFilter = "";
  let windowError = null;
  let surveying = false;
  let browsers = null;
  let browserPending = null;
  let browserError = null;

  // --- shared bits ---------------------------------------------------------

  function header(page) {
    return el("div", { class: "page-header" }, [
      el("h1", { text: page.title }),
      el("p", { text: page.lede }),
    ]);
  }

  function button(label, onclick, className) {
    return el("button", { class: "btn" + (className ? " " + className : ""), text: label, onclick });
  }

  function card(children, footnote) {
    return el("section", { class: "card" }, [
      ...children.filter(Boolean),
      footnote ? el("p", { class: "footnote", text: footnote }) : null,
    ]);
  }

  /** The macOS segmented control, for a view that has two shapes. */
  function segmented(options, current, onChange) {
    return el("div", { class: "segmented" }, options.map((option) =>
      el("button", {
        "aria-pressed": String(option.id === current),
        title: option.title,
        "aria-label": option.title,
        onclick: () => onChange(option.id),
      }, [symbolElement(option.symbol, 13)])));
  }

  function emptyState(title, detail) {
    return el("div", { class: "empty-state" }, [
      el("p", { text: title }),
      detail ? el("p", { text: detail }) : null,
    ]);
  }

  // --- launch apps ---------------------------------------------------------

  function setGroups(groups) {
    request("presets.groups.set", { groups }).catch(report);
  }

  /** Replaces one group, leaving the rest of the list alone. */
  function replaceGroup(id, change) {
    setGroups(state.launchGroups.map((entry) => entry.id !== id ? entry : Object.assign({}, entry, change)));
  }

  function groupCard(group) {
    // Out of edit mode the card is a launcher and nothing else: no × on the
    // tiles, no rename, no way to lose a group by a stray click.
    const name = editing
      ? el("input", {
          type: "text",
          value: group.name,
          "aria-label": "Group name",
          onchange: (event) => replaceGroup(group.id, { name: event.target.value.trim() || group.name }),
        })
      : el("h2", { text: group.name });

    const head = el("div", { class: "group-head" }, [
      name,
      editing ? el("span", { class: "spacer" }) : null,
      button("Launch All", () => request("presets.launchGroup", { id: group.id }).catch(report), "primary"),
      editing ? button("Add Apps…", () => request("presets.chooseApps", { groupID: group.id }).catch(report)) : null,
      editing ? button("Remove Group", () => setGroups(state.launchGroups.filter((entry) => entry.id !== group.id))) : null,
    ].filter(Boolean));

    const tiles = group.apps.length
      ? el("div", { class: "tiles" }, group.apps.map((app) => {
          const running = runningApps.some((entry) => entry.bundleID === app.bundleID);
          return el("button", {
            class: "app-tile",
            title: app.bundleID,
            onclick: () => request("presets.launch", { bundleID: app.bundleID }).then(refreshApps, report),
          }, [
            appIcon(app.bundleID, 44),
            running ? el("span", { class: "running", title: "Already running" }) : null,
            el("span", { class: "label", text: app.name }),
            editing
              ? el("span", {
                  class: "remove",
                  role: "button",
                  "aria-label": "Remove " + app.name,
                  text: "×",
                  onclick: (event) => {
                    event.stopPropagation();
                    replaceGroup(group.id, { apps: group.apps.filter((one) => one.bundleID !== app.bundleID) });
                  },
                })
              : null,
          ]);
        }))
      : emptyState("No apps in this group",
                   editing ? "Add Apps… picks them out of your Applications folder."
                           : "Turn on Edit to add some.");

    return card([head, tiles]);
  }

  /** A new group gets a name that does not collide with an existing one. */
  function addGroup() {
    const taken = new Set(state.launchGroups.map((group) => group.id));
    let index = state.launchGroups.length + 1;
    while (taken.has("group-" + index)) index += 1;
    setGroups(state.launchGroups.concat([{ id: "group-" + index, name: "Group " + index, apps: [] }]));
  }

  // --- quit apps -----------------------------------------------------------

  function refreshApps() {
    return request("presets.apps").then((apps) => {
      runningApps = apps;
      render();
    }, report);
  }

  /**
   * Quitting is two presses either way: the first arms the app, the second
   * sends the request. Arming one disarms the last, so only ever one is live.
   */
  function armQuit(app) {
    if (pendingQuit !== app.pid) {
      pendingQuit = app.pid;
      render();
      return;
    }
    pendingQuit = null;
    request("presets.quit", { pid: app.pid }).then(refreshApps, (error) => {
      report(error);
      refreshApps();
    });
  }

  function quitTile(app) {
    const armed = pendingQuit === app.pid;
    return el("button", {
      class: "app-tile" + (armed ? " armed" : "") + (app.guarded ? " locked" : ""),
      title: app.guarded ? app.name + " is protected" : app.bundleID + " · PID " + app.pid,
      disabled: app.guarded,
      onclick: () => armQuit(app),
    }, [
      appIcon(app.bundleID, 44),
      app.guarded ? symbolElement("lock.fill", 11, "lock") : null,
      el("span", { class: "label", text: armed ? "Quit?" : app.name }),
    ]);
  }

  function quitRow(app) {
    const guarded = app.guarded;
    const armed = pendingQuit === app.pid;
    return el("div", { class: "row" + (guarded ? " disabled" : "") }, [
      appIcon(app.bundleID, 24),
      el("div", { class: "row-body" }, [
        el("strong", { text: app.name }),
        el("span", { text: (app.bundleID || "—") + " · PID " + app.pid }),
      ]),
      el("div", { class: "row-actions" }, [
        guarded
          ? el("span", { class: "note", text: "Protected" })
          : button(armed ? "Confirm Quit" : "Quit", () => armQuit(app), armed ? "primary" : null),
      ]),
    ]);
  }

  // --- window sizes --------------------------------------------------------

  function survey() {
    surveying = true;
    windowError = null;
    render();
    request("presets.windows", { filter: windowFilter.trim() }).then((value) => {
      surveying = false;
      windowRows = value.rows;
      render();
    }, (error) => {
      surveying = false;
      windowRows = [];
      windowError = String(error.message || error);
      render();
    });
  }

  /**
   * Clicking a row copies the frame, which is the reason to look it up. The
   * async Clipboard API is not granted over file://, so this goes through a
   * throwaway textarea and the editing command instead.
   */
  function copyFrame(row) {
    const text = row.slice(2).join(" ");
    const field = document.createElement("textarea");
    field.value = text;
    field.setAttribute("aria-hidden", "true");
    field.style.cssText = "position:fixed;top:-100px;opacity:0";
    document.body.append(field);
    field.select();
    try {
      document.execCommand("copy");
    } finally {
      field.remove();
    }
  }

  /**
   * The survey answers with process names, not bundle identifiers, so match a
   * row back to a running app to find its icon. An app that has since quit
   * simply gets no icon.
   */
  function bundleFor(processName) {
    const match = runningApps.find((app) => app.name === processName);
    return match ? match.bundleID : "";
  }

  function windowTable() {
    if (!windowRows.length) {
      return emptyState(windowError ? "The survey did not finish" : "No windows matched",
                        windowError || "Try a different app name, or clear the filter.");
    }
    return el("div", { class: "table-scroll" }, [
      el("table", { class: "data-table" }, [
        el("thead", {}, [
          el("tr", {}, ["App", "Window", "X", "Y", "Width", "Height"].map((label) =>
            el("th", { text: label }))),
        ]),
        el("tbody", {}, windowRows.map((row) =>
          el("tr", {
            title: "Click to copy “" + row.slice(2).join(" ") + "”",
            onclick: () => copyFrame(row),
          }, [
            el("td", {}, [el("span", { class: "with-icon" }, [appIcon(bundleFor(row[0]), 16), row[0]])]),
            el("td", { text: row[1] || "(untitled)" }),
            ...row.slice(2).map((value) => el("td", { class: "num", text: value })),
          ]))),
      ]),
    ]);
  }

  // --- default browser -----------------------------------------------------

  function refreshBrowsers() {
    return request("presets.browsers").then((value) => {
      browsers = value.browsers;
      render();
    }, report);
  }

  /**
   * macOS puts up its own alert for the change and the reply waits for it, so
   * the page holds a pending state until the person has answered there.
   */
  function chooseBrowser(browser) {
    browserPending = browser.bundleID;
    browserError = null;
    render();
    request("presets.setBrowser", { bundleID: browser.bundleID }).then((value) => {
      browsers = value.browsers;
    }, (error) => {
      browserError = String(error.message || error);
    }).then(() => {
      browserPending = null;
      render();
    });
  }

  function browserRow(browser) {
    const pending = browserPending === browser.bundleID;
    return el("div", { class: "row" }, [
      appIcon(browser.bundleID, 24),
      el("div", { class: "row-body" }, [
        el("strong", { text: browser.name }),
        el("span", { text: browser.bundleID }),
      ]),
      el("div", { class: "row-actions" }, [
        browser.isDefault
          ? el("span", { class: "note good", text: "Default" })
          : el("button", {
              class: "btn",
              text: pending ? "Waiting for macOS…" : "Make Default",
              disabled: browserPending !== null,
              onclick: () => chooseBrowser(browser),
            }),
      ]),
    ]);
  }

  // --- pages ---------------------------------------------------------------

  const pages = {
    launch(page) {
      return [
        header(page),
        el("div", { class: "toolbar" }, [
          editing ? button("New Group", addGroup) : null,
          el("span", { class: "spacer" }),
          button("Refresh", refreshApps),
          button(editing ? "Done" : "Edit", () => { editing = !editing; render(); },
                 editing ? "primary" : null),
        ].filter(Boolean)),
        ...(state.launchGroups.length
          ? state.launchGroups.map(groupCard)
          : [card([emptyState("No Launch Groups yet",
                              editing ? "New Group starts one; Add Apps… fills it."
                                      : "Turn on Edit to start one.")])]),
      ];
    },

    quit(page) {
      const filter = appFilter.trim().toLowerCase();
      const shown = runningApps.filter((app) =>
        !filter || app.name.toLowerCase().includes(filter) || app.bundleID.toLowerCase().includes(filter));
      const guarded = runningApps.filter((app) => app.guarded).length;
      return [
        header(page),
        el("div", { class: "toolbar" }, [
          el("input", {
            type: "search",
            value: appFilter,
            placeholder: "Search running apps",
            "aria-label": "Search running apps",
            oninput: (event) => { appFilter = event.target.value; render(); },
          }),
          segmented([
            { id: "list", title: "List", symbol: "list.bullet" },
            { id: "icons", title: "Icons", symbol: "square.grid.2x2" },
          ], appView, (value) => { appView = value; pendingQuit = null; render(); }),
          button("Refresh", refreshApps),
        ]),
        card(shown.length
          ? (appView === "icons"
              ? [el("div", { class: "tiles" }, shown.map(quitTile))]
              : shown.map(quitRow))
          : [emptyState("Nothing matched")],
             runningApps.length + " apps running, " + guarded + " protected."),
      ];
    },

    windows(page) {
      return [
        header(page),
        el("div", { class: "toolbar" }, [
          el("input", {
            type: "search",
            value: windowFilter,
            placeholder: "Only this app",
            "aria-label": "Only show windows belonging to this app",
            oninput: (event) => { windowFilter = event.target.value; },
            onkeydown: (event) => { if (event.key === "Enter") survey(); },
          }),
          button(surveying ? "Surveying…" : "Survey Windows", survey),
        ]),
        card([
          windowRows === null
            ? emptyState("No survey yet", "Survey Windows asks System Events for every open window.")
            : windowTable(),
        ], windowRows && windowRows.length ? windowRows.length + " windows. Click a row to copy its frame." : null),
      ];
    },

    browser(page) {
      return [
        header(page),
        el("div", { class: "toolbar" }, [
          el("span", { class: "spacer" }),
          button("Refresh", refreshBrowsers),
        ]),
        browserError ? el("p", { class: "note warn", text: browserError }) : null,
        card(browsers === null
          ? [emptyState("Looking for browsers…")]
          : browsers.length
            ? browsers.map(browserRow)
            : [emptyState("No browsers found", "A browser is an app that opens web links and HTML files.")],
             "Apps that open http, https, and HTML files. The Popover's Presets tab switches between them too."),
      ];
    },
  };

  // --- rendering -----------------------------------------------------------

  function renderSidebar() {
    document.getElementById("sidebar-presets").replaceChildren(
      ...GROUPS.map((name) =>
        menu3.group(name, PAGES.filter((page) => page.group === name).map((page) =>
          el("li", {}, [
            el("button", {
              "aria-current": String(page.id === route && menu3.section === "presets"),
              onclick: () => {
                menu3.activate("presets");
                show(page.id);
              },
            }, [
              symbolElement(page.symbol, 14),
              el("span", { class: "name" }, [
                el("strong", { text: page.title }),
                el("span", { text: page.brief }),
              ]),
            ]),
          ]))))
        .filter(Boolean)
    );
  }

  function render() {
    if (!state) return;
    renderSidebar();
    // Snapshots redraw the page on show; its scrolling table keeps its place. A newly shown page starts at the top.
    const shown = document.getElementById("page-" + route);
    const table = shown && !shown.hidden && shown.querySelector(".table-scroll");
    const tableTop = table ? table.scrollTop : 0;
    for (const page of PAGES) {
      const section = document.getElementById("page-" + page.id);
      section.hidden = page.id !== route;
      if (page.id === route) section.replaceChildren(...pages[page.id](page).filter(Boolean));
    }
    const freshTable = shown && shown.querySelector(".table-scroll");
    if (freshTable) freshTable.scrollTop = tableTop;
    reportChrome();
  }

  function show(next) {
    if (!PAGES.some((page) => page.id === next)) return;
    route = next;
    pendingQuit = null;
    document.getElementById("content-presets").scrollTop = 0;
    render();
    refreshPage();
  }

  function refreshPage() {
    // The running list goes stale the moment the window is out of the way.
    if (route === "quit" || route === "launch") refreshApps();
    // Another app, or System Settings, may have changed it since.
    if (route === "browser") refreshBrowsers();
  }

  on("state", (snapshot) => {
    state = snapshot;
    render();
  });

  on("navigate", (payload) => {
    // The Section's own name brings it forward on the Page it was left on.
    if (payload.route === "presets") { menu3.activate("presets"); refreshPage(); return; }
    if (!PAGES.some((page) => page.id === payload.route)) return;
    menu3.activate("presets");
    show(payload.route);
  });

  // A change made from the Popover arrives here too.
  on("presets.browsers", (payload) => {
    browsers = payload.browsers;
    render();
  });

  menu3.onSection(render);

  request("state.get").then((snapshot) => {
    state = snapshot;
    render();
    refreshApps();
  }, report);
})();
