// The Popover: what drops from the Menu Bar Icon on a left click.
//
// Five tabs over the things worth reaching without opening the window: the
// display and sound levels with each app's volume, the feature switches, the
// pinned shortcuts, the Preset Shortcuts, and whether the app is actually working. Each tab groups its tiles under a label. Anything longer lives in
// the window, one icon-only button away above Restart and Quit.

(function () {
  "use strict";

  const menu3 = window.menu3;
  const { request, on, symbolElement, contextMenu, el, toggle, report, appIcon } = menu3;

  const TABS = [
    { id: "sound", symbol: "speaker.wave.2", label: "Sound & display" },
    { id: "features", symbol: "switch.2", label: "Features" },
    { id: "shortcuts", symbol: "command", label: "Shortcuts" },
    { id: "presets", symbol: "rectangle.3.group", label: "Presets" },
    { id: "status", symbol: "info.circle", label: "Status" },
  ];

  let state = null;
  let tab = "sound";
  // Asked for, not in the State Snapshot: the default browser is the
  // system's, and enumerating browsers on every snapshot would be waste.
  let browsers = null;
  let browserPending = null;
  let browserError = null;

  document.getElementById("crest").append(symbolElement("cursorarrow.motionlines", 34));

  const tabsNode = document.getElementById("tabs");
  const listNode = document.getElementById("list");
  const jumpNode = document.getElementById("jump");
  const footerNode = document.getElementById("footer");

  function set(key, value) {
    request("settings.set", { key, value }).catch(report);
  }

  /** A tile with an icon, a title, one line saying what it does, and a control. */
  function tile(options) {
    // A chevron promises somewhere to go, so only a row that actually does
    // something gets one.
    const control = options.control || (options.action ? el("span", { class: "chev sym" }) : null);
    if (control && control.classList.contains("chev")) {
      window.menu3.symbol("chevron.right", 12).then((url) => {
        control.style.webkitMaskImage = "url(" + url + ")";
      }, () => {});
    }
    const body = [
      symbolElement(options.symbol, 20, "glyph"),
      el("div", { class: "text" }, [
        el("strong", { text: options.title }),
        options.detail instanceof Node ? options.detail : el("span", { text: options.detail }),
      ]),
      control,
    ].filter(Boolean);
    // A switch row is not a button: the switch is the control, and a click
    // anywhere else on the row would fire it twice.
    return options.action
      ? el("button", { class: "tile", onclick: options.action, oncontextmenu: options.menu }, body)
      : el("div", { class: "tile" }, body);
  }

  /** A titled run of tiles. Every tab is grouped, so nothing floats loose. */
  /** Why key presses may be doing nothing. Shown above every tab, since this
   *  is where people look when Option-Tab or a hotkey stops working. */
  function keyboardWarnings() {
    const d = state.diagnostics;
    return [
      d.secureInput ? tile({ symbol: "lock.fill", title: "Keys blocked by Secure Input", detail: d.secureInput }) : null,
      d.centerSwitcher ? tile({ symbol: "keyboard", title: "Center switcher is not listening", detail: d.centerSwitcher }) : null,
    ].filter(Boolean);
  }

  function group(heading, tiles) {
    const rows = tiles.filter(Boolean);
    if (!rows.length) return null;
    return el("section", { class: "tile-group" }, [
      el("h2", { class: "group-label", text: heading }),
      ...rows,
    ]);
  }

  // --- default browser -----------------------------------------------------

  function refreshBrowsers() {
    request("presets.browsers").then((value) => {
      browsers = value.browsers;
      render();
    }, report);
  }

  /** The reply waits for the person to answer macOS's own alert. */
  function chooseBrowser(browser) {
    if (browser.isDefault || browserPending) return;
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

  /** One icon per browser, the current default ringed. A click asks macOS to switch. */
  function browserSwitcher() {
    const current = (browsers || []).find((browser) => browser.isDefault);
    const caption = browserError
      || (browserPending ? "Confirm the change in the macOS alert."
        : browsers === null ? "Looking for browsers…"
          : !browsers.length ? "No browsers found."
            : current ? current.name + " opens links." : "No default browser is set.");
    return el("div", { class: "browser-switch" }, [
      browsers && browsers.length
        ? el("div", { class: "browser-options", role: "radiogroup", "aria-label": "Default browser" },
            browsers.map((browser) => el("button", {
              role: "radio",
              "aria-checked": String(browser.isDefault),
              class: browserPending === browser.bundleID ? "pending" : "",
              title: browser.isDefault ? browser.name + " is the default" : "Make " + browser.name + " the default",
              disabled: Boolean(browserPending),
              onclick: () => chooseBrowser(browser),
            }, [appIcon(browser.bundleID, 28), el("span", { text: browser.name })])))
        : null,
      el("p", { class: "caption" + (browserError ? " warn" : ""), text: caption }),
    ]);
  }

  // --- app volume ----------------------------------------------------------

  function setVolume(app, volume, muted) {
    request("volume.set", { bundleID: app.bundleID, volume, muted }).catch(report);
  }

  /** One saved app: its name and state, then mute, a slider and remove. */
  function appVolumeRow(app) {
    const status = app.playing ? "Playing" : app.running ? "Quiet" : "Not running · applies when it plays";
    const output = el("output", { text: app.muted ? "Muted" : app.volume + "%" });
    const slider = el("input", {
      type: "range", min: 0, max: 100, step: 5, value: app.volume, "aria-label": app.name + " volume",
      style: "--level: " + app.volume + "%",
      oninput: (event) => {
        output.textContent = event.target.value + "%";
        event.target.style.setProperty("--level", Number(event.target.value) + "%");
      },
      // Moving the slider is a way of unmuting, as it is in Control Centre.
      onchange: (event) => setVolume(app, Number(event.target.value), false),
    });
    const mute = el("button", {
      class: "icon-btn" + (app.muted ? " on" : ""), title: app.muted ? "Unmute " + app.name : "Mute " + app.name,
      "aria-pressed": String(app.muted), onclick: () => setVolume(app, app.volume, !app.muted),
    }, [symbolElement(app.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", 14)]);
    const remove = el("button", {
      class: "icon-btn", title: "Back to 100% and remove " + app.name,
      onclick: () => request("volume.remove", { bundleID: app.bundleID }).catch(report),
    }, [symbolElement("xmark", 11)]);
    return el("div", { class: "app-volume" + (app.running ? "" : " idle") + (app.muted ? " muted" : "") }, [
      el("div", { class: "app-volume-head" }, [
        appIcon(app.bundleID, 22),
        el("div", { class: "text" }, [el("strong", { text: app.name }), el("span", { text: status })]),
        remove,
      ]),
      el("div", { class: "display-control" }, [mute, slider, output]),
    ]);
  }

  /** The apps that hold audio now; a click adds one at 100% to set it from there. */
  function audioAppPicker(apps) {
    if (!apps.length) {
      return el("p", { class: "caption", text: "Apps appear here once they open a sound connection, for example by playing something." });
    }
    return el("div", { class: "browser-switch" }, [
      el("div", { class: "browser-options audio-apps" }, apps.map((app) => el("button", {
        class: app.playing ? "playing" : "",
        title: (app.playing ? app.name + " is playing. " : "") + "Set the volume of " + app.name,
        onclick: () => setVolume(app, 100, false),
      }, [appIcon(app.bundleID, 28), el("span", { text: app.name })]))),
      el("p", { class: "caption", text: "Click an app to give it a volume of its own. Apps playing now have a dot." }),
    ]);
  }

  /** Opens the window at one Preset Page and puts the Popover away. */
  function openPreset(route) {
    request("window.open", { name: "main", route }).catch(report);
    request("popover.close").catch(report);
  }

  /** One card for every level of sound: the Mac's, then each saved app's. */
  function volumeCard(apps) {
    return el("div", { class: "display-controls volume-controls" }, [
      menu3.displayControl(state.systemControls, "volume"),
      ...apps.map(appVolumeRow),
    ]);
  }

  /** The volumes, then the apps that could be turned down. */
  function volumeGroups() {
    const volume = state.volume;
    if (!volume.supported) {
      return [group("Volume", [volumeCard([]), tile({ symbol: "speaker.slash", title: "Per-app volume", detail: volume.diagnostic || "Needs macOS 14.2 or later." })])];
    }
    return [
      group("Volume", [volumeCard(volume.adjusted)]),
      volume.needsPermission ? group("Permission", [tile({
        symbol: "exclamationmark.triangle.fill",
        title: "Allow System Audio Recording",
        detail: "macOS must let ArfanMenu3 take an app’s sound before it can make it quieter.",
        action: () => request("volume.openPrivacy").catch(report),
      })]) : null,
      group(volume.adjusted.length ? "Add an app" : "Apps with sound", [audioAppPicker(volume.apps.filter((app) => !app.adjusted))]),
    ];
  }

  const tabs = {
    sound() {
      const s = state.settings;
      return [
        group("Display", [
          tile({
            symbol: "cup.and.saucer",
            title: "Keep awake",
            detail: menu3.keepAwakeStatus(),
            control: toggle(s.keepAwakeEnabled, (value) => set("keepAwakeEnabled", value)),
          }),
          el("div", { class: "display-controls" }, [
            menu3.displayControl(state.systemControls, "brightness"),
            menu3.displayControl(s, "oledDimmer"),
            menu3.displayControl(s, "warmScreen"),
          ]),
        ]),
        ...volumeGroups(),
      ];
    },

    features() {
      const s = state.settings;
      return [
        group("Input", [
          tile({
            symbol: "computermouse",
            title: "MiddleClick",
            detail: "Three-finger press, middle click.",
            control: toggle(s.middleClickEnabled, (value) => set("middleClickEnabled", value)),
          }),
          tile({
            symbol: "keyboard",
            title: "SuperKey",
            detail: "Hold " + (s.superKeyTrigger === "fn" ? "Fn" : "Caps Lock") + " for ⌃⌥⇧⌘.",
            control: toggle(s.superKeyEnabled, (value) => set("superKeyEnabled", value)),
          }),
          tile({
            symbol: "dock.rectangle",
            title: "DockClick",
            detail: "Click a Dock icon to cycle windows.",
            control: toggle(s.dockClickEnabled, (value) => set("dockClickEnabled", value)),
          }),
          tile({
            symbol: "hand.draw",
            title: "Gesture notifications",
            detail: "Show the gesture on screen.",
            control: toggle(s.gestureNotificationsEnabled, (value) => set("gestureNotificationsEnabled", value)),
          }),
        ]),
        group("Finder", [
          tile({
            symbol: "folder",
            title: "Fit Finder columns",
            detail: "Auto-adjust widths to filenames.",
            control: toggle(s.finderAutoFitColumnsEnabled, (value) => set("finderAutoFitColumnsEnabled", value)),
          }),
        ]),
        group("App", [
          tile({
            symbol: "power",
            title: "Launch at login",
            detail: "Start ArfanMenu3 with your Mac.",
            control: toggle(s.launchAtLogin, (value) => set("launchAtLogin", value)),
          }),
          tile({
            symbol: "dock.rectangle",
            title: "Dock icon",
            detail: { always: "Always in the Dock and ⌘Tab.", whileWindowOpen: "Only while a window is open.", never: "Never; the menu bar is the way in." }[s.dockIconMode] || "",
            control: el("div", { class: "segmented compact", role: "radiogroup" }, [
              ["always", "Always"], ["whileWindowOpen", "Window"], ["never", "Never"],
            ].map(([value, label]) => el("button", {
              text: label, role: "radio",
              "aria-pressed": String(s.dockIconMode === value),
              "aria-checked": String(s.dockIconMode === value),
              onclick: () => set("dockIconMode", value),
            }))),
          }),
        ]),
      ];
    },

    shortcuts() {
      const pinned = state.shortcuts.items.filter((item) => item.isPinned);
      if (!pinned.length) {
        return [
          el("div", { class: "empty-state" }, [
            el("p", { text: "No pinned shortcuts" }),
            el("p", { text: "Pin one in Custom Shortcuts to reach it here." }),
          ]),
        ];
      }
      // Grouped by the same categories the library and the Menu Panel use, so
      // a pinned shortcut sits where you already expect to find it.
      const categories = [];
      for (const item of pinned) {
        if (!categories.includes(item.category)) categories.push(item.category);
      }
      return categories.map((category) =>
        group(category, pinned.filter((item) => item.category === category).map((item) =>
          tile({
            symbol: item.validSymbol,
            title: item.name,
            detail: item.isRunning
              ? "Running…"
              : item.lastResult
                ? (item.lastResult.succeeded ? "Last run finished." : "Last run failed with exit " + item.lastResult.exitCode + ".")
                : (item.hotkeyDisplayName || "Run this shortcut."),
            action: () => request("shortcuts.run", { id: item.id }).catch(report),
            menu: (event) => contextMenu(event, [
              { id: "run", title: "Run", symbol: "play.fill" },
              { id: "unpin", title: "Unpin from Menu Bar", symbol: "pin.slash" },
            ]).then((choice) => {
              if (choice === "run") return request("shortcuts.run", { id: item.id });
              if (choice === "unpin") return request("shortcuts.togglePin", { id: item.id });
            }).catch(report),
          }))));
    },

    presets() {
      return [
        group("Default browser", [browserSwitcher()]),
        group("Preset Shortcuts", menu3.presetPages.map((page) => tile({
          symbol: page.symbol,
          title: page.title,
          detail: page.brief + ".",
          action: () => openPreset(page.id),
        }))),
      ];
    },

    status() {
      const granted = state.permissions.accessibilityGranted;
      const name = state.permissions.splitAccessibility ? "System & App Protection Override" : "Accessibility";
      const waiting = (state.permissions.waitingForRelaunch || []).length > 0;
      const health = [
        tile({
          symbol: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
          title: granted ? name + " allowed" : name + " is off",
          detail: granted
            ? "Gestures and key presses work."
            : "Features stay off until macOS allows it. Opens the Permissions page.",
          action: granted ? undefined : () => {
            request("permissions.show").catch(report);
            request("popover.close").catch(report);
          },
        }),
        waiting
          ? tile({
              symbol: "arrow.clockwise.circle.fill",
              title: "Restart to finish",
              detail: "A permission you allowed starts working after a restart.",
              action: () => request("permissions.relaunch", { window: false }).catch(report),
            })
          : null,
      ].filter(Boolean);
      const notes = keyboardWarnings();
      if (state.diagnostics.superKeyMessage) {
        notes.push(tile({ symbol: "keyboard", title: "SuperKey", detail: state.diagnostics.superKeyMessage }));
      }
      if (state.diagnostics.touch) {
        notes.push(tile({ symbol: "hand.draw", title: "Trackpad", detail: state.diagnostics.touch }));
      }
      if (state.shortcuts.loadError) {
        notes.push(tile({ symbol: "doc", title: "Shortcut library", detail: state.shortcuts.loadError }));
      }
      return [
        group("Permission", health),
        notes.length ? group("Diagnostics", notes) : null,
        group("This app", [
          tile({
            symbol: "arrow.clockwise",
            title: "Restart ArfanMenu3",
            detail: "Quit and open the app again.",
            action: () => request("app.restart").catch(report),
          }),
          el("div", { class: "status-line" }, [
            symbolElement("info.circle", 15),
            el("div", { class: "text" }, [
              el("strong", { text: state.app.name + " " + state.app.version }),
              el("span", { text: "Runs entirely on your Mac" }),
            ]),
          ]),
        ]),
      ];
    },
  };

  function renderTabs() {
    tabsNode.replaceChildren(
      ...TABS.map((entry) =>
        el("button", {
          role: "tab",
          title: entry.label,
          "aria-label": entry.label,
          "aria-selected": String(entry.id === tab),
          onclick: () => {
            tab = entry.id;
            render();
            if (tab === "presets") refreshBrowsers();
          },
        }, [symbolElement(entry.symbol, 15)]))
    );
  }

  function render() {
    if (!state) return;
    renderTabs();
    // Status lists the same warnings under Diagnostics.
    const warnings = tab === "status" ? null : group("Needs attention", keyboardWarnings());
    listNode.replaceChildren(...[warnings, ...tabs[tab]()].filter(Boolean));
    // The way in: one icon-only button per Sidebar group, plus the Quick
    // Panel and the App Launcher, above Restart and Quit rather than among the tiles.
    jumpNode.replaceChildren(...menu3.sectionButtons({ closePopover: true }));
    footerNode.replaceChildren(
      el("button", { class: "btn", onclick: () => request("app.restart").catch(report) },
        [symbolElement("arrow.clockwise", 13), "Restart"]),
      el("button", { class: "btn", onclick: () => request("app.quit").catch(report) },
        [symbolElement("power", 13), "Quit"])
    );
    reportHeight();
  }

  /** The popover sizes itself to the page rather than to a guess. */
  function reportHeight() {
    // Two frames: the first lays the new tiles out, the second measures them.
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        const height = document.querySelector(".panel").getBoundingClientRect().height;
        if (height > 0) request("popover.height", { height: Math.ceil(height) }).catch(() => {});
      });
    });
  }

  let interacting = false;
  let deferredRender = false;
  // A snapshot must not replace a pressed button before its click fires.
  // Include tabs, navigation, Restart and Quit, not just sliders and switches.
  document.addEventListener("pointerdown", () => { interacting = true; }, true);
  function endInteraction() {
    interacting = false;
    // Let the release's change/click handler finish before replacing its node.
    setTimeout(() => {
      if (!interacting && deferredRender) {
        deferredRender = false;
        render();
      }
    }, 0);
  }
  window.addEventListener("pointerup", endInteraction);
  window.addEventListener("pointercancel", endInteraction);
  window.addEventListener("blur", endInteraction);
  setInterval(() => {
    // Hardware levels change from the keyboard without telling the app, and
    // apps start and stop playing.
    if (document.hidden || interacting || tab !== "sound") return;
    request("state.get").then(snapshot => {
      if (interacting) return;
      if (JSON.stringify(snapshot) !== JSON.stringify(state)) { state = snapshot; render(); }
    }, report);
  }, 1500);

  on("state", (snapshot) => {
    state = snapshot;
    if (interacting) deferredRender = true;
    else { deferredRender = false; render(); }
  });

  // The Popover's page lives between openings, and the default browser may
  // have changed meanwhile. Opening the Popover focuses its web view.
  window.addEventListener("focus", () => {
    if (tab === "presets" && !browserPending) refreshBrowsers();
  });

  on("presets.browsers", (payload) => {
    browsers = payload.browsers;
    if (interacting) deferredRender = true;
    else render();
  });

  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape") request("popover.close").catch(report);
  });

  request("state.get").then((snapshot) => {
    state = snapshot;
    if (interacting) deferredRender = true;
    else render();
  }, report);
})();
