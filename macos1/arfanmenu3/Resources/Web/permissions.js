// The permission steps, drawn in two places from the same State Snapshot:
// the Permissions Page in the Settings Section, and the standalone Permissions
// window (permissions.html) that opens at first launch and whenever macOS has
// not let ArfanMenu3 control the Mac.
//
// Loaded after bridge.js, before settings.js, which uses `menu3.permissions`.

(function () {
  "use strict";

  const menu3 = window.menu3;
  const { request, on, el, toggle, symbolElement, report } = menu3;

  /** What macOS calls the permission to control the Mac: Accessibility, or from macOS 27.3 System & App Protection Override. */
  function controlName(state) {
    return state.permissions.splitAccessibility ? "System & App Protection Override" : "Accessibility";
  }

  /** The app icon, which drags the app itself into a System Settings list (`app.dragIcon`). */
  function dragIcon(className, size) {
    return el("img", {
      class: className, src: "app-icon.png", alt: "", width: size, height: size, draggable: "false",
      title: "Drag into a list in System Settings › Privacy & Security",
      onpointerdown: (event) => { if (event.button === 0) request("app.dragIcon").catch(() => {}); },
      ondragstart: (event) => event.preventDefault(),
    });
  }

  function button(label, onclick, className) {
    return el("button", { class: "btn" + (className ? " " + className : ""), text: label, onclick });
  }

  function row(title, detail, actions) {
    return el("div", { class: "row" }, [
      el("div", { class: "row-body" }, [el("strong", { text: title }), detail ? el("span", { text: detail }) : null]),
      el("div", { class: "row-actions" }, actions),
    ]);
  }

  function card(heading, rows, footnote) {
    return el("section", { class: "card" }, [
      heading ? el("h2", { text: heading }) : null,
      ...rows.filter(Boolean),
      footnote ? el("p", { class: "footnote", text: footnote }) : null,
    ]);
  }

  /** One numbered step. */
  function step(number, { title, need, detail, granted, waiting, action, steps, notes }) {
    const status = waiting
      ? el("span", { class: "perm-status waiting" }, [symbolElement("arrow.clockwise.circle.fill", 13), "Restart to finish"])
      : granted
        ? el("span", { class: "perm-status good" }, [symbolElement("checkmark.circle.fill", 13), "Allowed"])
        : el("span", { class: "perm-status" }, [symbolElement("circle.dashed", 13), "Not yet"]);
    const open = !granted && !waiting;
    return el("section", { class: "card perm-step" + (granted ? " done" : "") }, [
      el("div", { class: "row perm-step-head" }, [
        el("span", { class: "perm-number", "aria-hidden": "true", text: granted ? "✓" : String(number) }),
        el("div", { class: "row-body" }, [
          el("strong", {}, [title, el("span", { class: "perm-need", text: need })]),
          el("span", { text: detail }),
        ]),
        el("div", { class: "row-actions" }, [status, open && action ? action : null]),
      ]),
      open && steps ? el("ol", { class: "perm-howto" }, steps.map((text) => el("li", { text }))) : null,
      ...(notes || []).filter(Boolean).map((text) => el("p", { class: "perm-note", text })),
    ]);
  }

  /**
   * Everything under a heading. `done` runs on Done or Skip for Now;
   * `standalone` marks the window, so a relaunch comes back to it.
   */
  function render(state, { done, standalone }) {
    const permissions = state.permissions;
    const split = permissions.splitAccessibility;
    const waiting = permissions.waitingForRelaunch || [];
    const controlGranted = permissions.accessibilityGranted;
    const names = { accessibility: controlName(state), screenRecording: "Screen recording" };
    // Quits and opens ArfanMenu3 again, back on this screen.
    const restart = () => request("permissions.relaunch", { window: Boolean(standalone) }).catch(report);
    const relaunch = waiting.length
      ? el("div", { class: "banner perm-relaunch", role: "status" }, [
          symbolElement("arrow.clockwise.circle.fill", 16),
          el("div", { class: "row-body" }, [
            el("strong", { text: "Restart to finish" }),
            el("span", { text: waiting.map((kind) => names[kind] || kind).join(" and ") + " is allowed. macOS lets ArfanMenu3 use it after a restart, which takes a second and comes back here." }),
          ]),
          button("Restart Now", restart, "primary"),
        ])
      : null;
    const dragHint = el("div", { class: "row perm-drag" }, [
      dragIcon("perm-app-icon", 36),
      el("div", { class: "row-body" }, [
        el("span", { text: "Tip: instead of using +, you can drag this icon into a list in System Settings." }),
      ]),
    ]);
    return [
      relaunch,
      step(1, {
        title: "Control your Mac",
        need: "Needed",
        detail: "Called " + controlName(state) + " in System Settings. It lets ArfanMenu3 see and send key presses and clicks, and move and switch windows. Shortcuts, gestures, SuperKey, MiddleClick, Hot Corners, window cycling, App Switcher and App Palette all use it.",
        granted: controlGranted,
        waiting: waiting.includes("accessibility"),
        action: button("Allow…", () => request("permissions.request").catch(report), "primary"),
        steps: split
          ? [
              "Press Allow. System Settings opens at System & App Protection Override.",
              "Click +, choose ArfanMenu3 in Applications, and turn it on.",
              "Let it control all apps, at any time. With Ask First, or only some apps chosen, shortcuts and window controls stop working everywhere else.",
            ]
          : [
              "Press Allow, then Open System Settings in the macOS message.",
              "Turn on ArfanMenu3 in the Accessibility list.",
              "Already on but this still says Not yet? macOS treats each new build as a new app. Select ArfanMenu3, remove it with −, then add it again with +.",
            ],
        notes: [
          split && controlGranted ? "While ArfanMenu3 controls another app, macOS shows a blue indicator in the menu bar. That's expected." : null,
        ],
      }),
      controlGranted ? null : dragHint,
      step(2, {
        title: "Screen recording",
        need: "Optional",
        detail: "Called Screen & System Audio Recording in System Settings. For Screenshots and the window previews in the center switcher.",
        granted: permissions.screenRecordingGranted,
        waiting: waiting.includes("screenRecording"),
        action: button("Allow…", () => request("permissions.screenRecording").catch(report)),
        steps: split
          ? [
              "Press Allow. System Settings opens at Screen & System Audio Recording.",
              "Click +, choose ArfanMenu3, and turn it on.",
              "Come back here. ArfanMenu3 offers to restart, which macOS needs before screen recording works.",
            ]
          : [
              "Press Allow, then Open System Settings in the macOS message.",
              "Turn on ArfanMenu3 in the list.",
              "If macOS offers Quit & Reopen, choose it. Otherwise come back here and ArfanMenu3 offers to restart.",
            ],
      }),
      card("Asked the first time you use them", [
        row("System audio", "For turning an app down in Sound & display. macOS asks the first time you turn one down.", [
          button("Open", () => request("volume.openPrivacy").catch(report)),
        ]),
        row("Automation", "For shortcuts and presets that control another app. macOS asks once for each app they control.", [
          button("Open", () => request("permissions.openPrivacy", { pane: "automation" }).catch(report)),
        ]),
      ], "Nothing else needs a permission. MiddleClick and gestures read the trackpad directly."),
      card("Startup", [
        row("Open ArfanMenu3 at login", "So shortcuts and gestures are ready whenever you log in.", [
          toggle(state.settings.launchAtLogin, (value) => request("settings.set", { key: "launchAtLogin", value }).catch(report)),
        ]),
      ]),
      el("div", { class: "perm-footer" }, [
        el("span", {
          text: controlGranted
            ? "You can come back to this any time from Settings › Permissions."
            : "ArfanMenu3 shows this at launch until it can control your Mac.",
        }),
        el("div", { class: "perm-footer-buttons" }, [
          el("button", { class: "btn", text: "Restart ArfanMenu3", title: "Quit and open ArfanMenu3 again, back on this screen", onclick: restart }),
          button(controlGranted ? "Done" : "Skip for Now", done, controlGranted ? "primary" : ""),
        ]),
      ]),
    ];
  }

  menu3.permissions = { controlName, dragIcon, render };

  // --- the standalone window ------------------------------------------------

  const root = document.getElementById("permissions-window");
  if (!root) return;
  let state = null;

  function draw() {
    if (!state) return;
    const scroll = root.scrollTop;
    root.replaceChildren(
      el("header", { class: "perm-window-header" }, [
        el("img", { src: "app-icon.png", alt: "", width: 56, height: 56 }),
        el("div", {}, [
          el("h1", { text: "Set up ArfanMenu3" }),
          el("p", { text: "macOS asks you to allow a few things before ArfanMenu3 can work. Allow them here, step by step. Anything that needs a restart says so." }),
        ]),
      ]),
      ...render(state, { standalone: true, done: () => request("permissions.close").catch(report) }).filter(Boolean),
    );
    root.scrollTop = scroll;
    menu3.reportChrome([]);
  }

  on("state", (snapshot) => { state = snapshot; draw(); });
  request("state.get").then((snapshot) => { state = snapshot; draw(); }).catch(report);
})();
