const path = require('node:path');
const os = require('node:os');
const { randomBytes } = require('node:crypto');

function escape(value) {
  return value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;').replaceAll('\r', '&#13;').replaceAll('\n', '&#10;');
}

function displayPath(target, home) {
  if (!home) return target;
  if (target === home) return '~';
  const prefix = home.endsWith(path.sep) ? home : home + path.sep;
  return target.startsWith(prefix) ? '~' + path.sep + target.slice(prefix.length) : target;
}

function row(target, pinned, home) {
  const full = escape(target);
  const name = escape(path.basename(target) || target);
  const action = pinned ? 'Unpin' : 'Pin';
  return `<div class="row">
    <button data-action="open" data-path="${full}" title="${full}">
      <strong>${name}</strong>
      <span>${escape(displayPath(target, home))}</span>
    </button>
    <button class="pin" data-action="${action.toLowerCase()}" data-path="${full}"
      aria-label="${action} ${full}" title="${action} ${name}">
      <svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" stroke="currentColor"
        stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" fill="${pinned ? 'currentColor' : 'none'}">
        <path d="M14 3l7 7-3 1-4 4v4l-9-9h4l4-4zM9.5 14.5L3 21"/>
      </svg>
    </button>
  </div>`;
}

function render({ pinned, groups }, options) {
  const nonce = randomBytes(16).toString('hex');
  const home = options.shortenHome ? os.homedir() : '';
  const favorites = pinned.length ? `<h2>${escape(options.pinnedTitle)}</h2>
    ${pinned.map(target => row(target, true, home)).join('')}` : '';
  const recent = groups.map(({ label, paths }) => `<h3>${escape(label)}</h3>
    ${paths.map(target => row(target, false, home)).join('')}`).join('');
  return `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}'">
<style nonce="${nonce}">
  body { color: var(--vscode-foreground); background: var(--vscode-editor-background);
    font-family: "${options.fontFamily}", Avenir, var(--vscode-font-family, system-ui), sans-serif;
    font-size: ${options.fontSize}px; font-weight: ${options.fontWeight}; overflow-wrap: anywhere; }
  main { max-width: ${options.pageWidth}px; margin: clamp(32px, 12vh, 120px) auto; }
  header, .row { display: flex; align-items: center; justify-content: space-between; gap: 4px; }
  header { margin-bottom: 14px; }
  h1, h2, h3, strong { font-weight: ${Math.min(900, options.fontWeight + 200)}; }
  h1, h2 { margin: 0; font-size: 1.35em; }
  h2 { margin: 36px 0 10px; }
  h3 { margin: 18px 0 3px; font-size: 0.95em; color: var(--vscode-descriptionForeground); }
  button { display: block; font: inherit; color: var(--vscode-textLink-foreground);
    background: transparent; border: 1px solid transparent; border-radius: 4px;
    padding: 9px 12px; min-width: 0; text-align: left; cursor: pointer; overflow-wrap: anywhere; }
  button:hover { background: var(--vscode-list-hoverBackground); }
  button:focus-visible { outline: 2px solid var(--vscode-focusBorder); outline-offset: 1px; }
  #open { color: var(--vscode-button-foreground); background: var(--vscode-button-background); }
  #open:hover { background: var(--vscode-button-hoverBackground); }
  #settings { font-size: .9em; padding: 5px 8px; }
  .row button:first-child { flex: 1; }
  .pin { display: grid; place-items: center; flex: none; padding: 9px; }
  #settings, [data-action="pin"] { color: var(--vscode-descriptionForeground); }
  span, p { display: block; margin-top: 3px; color: var(--vscode-descriptionForeground); }
</style></head>
<body><main>
  <header><h1>${escape(options.pageTitle)}</h1><button id="settings" aria-label="Welcome 2 settings">Settings</button></header>
  <button id="open">Open Folder</button>
  ${favorites}
  <h2>${escape(options.recentsTitle)}</h2>
  ${recent || '<p>No recent folders or workspaces yet.</p>'}
</main>
<script nonce="${nonce}">
  const api = acquireVsCodeApi();
  for (const button of document.querySelectorAll('button')) {
    button.onclick = () => {
      const { action, path } = button.dataset;
      api.postMessage(button.id || { action, path });
    };
  }
</script></body></html>`;
}

module.exports = { render, displayPath };
