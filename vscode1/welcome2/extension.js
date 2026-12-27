const path = require('node:path');
const showCommand = require('./package.json').contributes.commands.find(item => item.command === 'local.welcome.show');
const { randomBytes } = require('node:crypto');
const { currentPath, remember, recents } = require('./history');

function startup(workspace, groups) {
  if (workspace.workspaceFile || workspace.workspaceFolders?.length || groups.length !== 1) return false;
  const { tabs } = groups[0];
  if (!tabs.length) return true;
  // RSCode reports its built-in Welcome as an unknown tab input.
  const tab = tabs[0];
  return tabs.length === 1 && tab.isActive && !tab.isDirty && !tab.isPinned && !tab.input && tab.label === 'Welcome';
}

async function activate(context) {
  const vscode = require('vscode');
  const { window, workspace, commands } = vscode;
  const directory = path.join(context.globalStorageUri.fsPath, 'recents');
  let panel;
  let targets;
  let revision = 0;

  async function refresh() {
    if (!panel) return;
    const id = ++revision;
    const entries = await recents(directory).catch(error => {
      console.warn('Cannot read recents', error);
      return [];
    });
    if (!panel || id !== revision || JSON.stringify(entries) === JSON.stringify(targets)) return;
    targets = entries;
    panel.webview.html = render(entries);
  }

  async function track() {
    const target = currentPath(workspace);
    if (target) {
      await remember(directory, target).catch(error => console.warn('Cannot save recent', error));
      await refresh();
    }
  }

  function show() {
    if (panel) {
      panel.reveal();
      return refresh();
    }
    panel = window.createWebviewPanel('local.welcome', showCommand.category, vscode.ViewColumn.Active,
      { enableScripts: true, localResourceRoots: [] });
    targets = [];
    panel.webview.html = render(targets);
    context.subscriptions.push(panel);
    panel.onDidDispose(() => { panel = targets = undefined; });
    panel.onDidChangeViewState(() => { if (panel?.visible) refresh(); });
    panel.webview.onDidReceiveMessage(async message => {
      try {
        if (message === 'open') {
          await commands.executeCommand('workbench.action.files.openFolder');
        } else if (typeof message === 'string' && targets?.includes(message)) {
          await commands.executeCommand('vscode.openFolder', vscode.Uri.file(message));
        }
      } catch (error) {
        window.showErrorMessage(`Could not open folder or workspace: ${error.message}`);
      }
    });
    return refresh();
  }

  context.subscriptions.push(
    commands.registerCommand('local.welcome.show', show),
    workspace.onDidChangeWorkspaceFolders(track),
    window.onDidChangeWindowState(state => { if (state.focused) refresh(); })
  );
  await track();
  const groups = window.tabGroups;
  if (!startup(workspace, groups.all)) return;
  const stock = groups.all[0].tabs[0];
  if (stock && !(await groups.close(stock, true))) return;
  if (!panel && startup(workspace, groups.all) && !groups.all[0].tabs.length) await show();
}

function escape(value) {
  return value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
}

function render(entries) {
  const nonce = randomBytes(16).toString('hex');
  const rows = entries.map(target => `<button data-path="${escape(target)}">
    <strong>${escape(path.basename(target) || target)}</strong>
    <span>${escape(target)}</span></button>`).join('');
  return `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}'">
<style nonce="${nonce}">
  body { color: var(--vscode-foreground); background: var(--vscode-editor-background); }
  main { max-width: 540px; margin: clamp(32px, 12vh, 120px) auto; }
  h1, h2 { margin: 0 0 14px; font-size: 1.35em; font-weight: 500; }
  h2 { margin-top: 40px; }
  button { display: block; font: inherit; color: var(--vscode-textLink-foreground);
    background: transparent; border: 1px solid transparent; border-radius: 4px;
    padding: 9px 12px; width: 100%; text-align: left; cursor: pointer; overflow-wrap: anywhere; }
  button:hover { background: var(--vscode-list-hoverBackground); }
  button:focus-visible { outline: 2px solid var(--vscode-focusBorder); outline-offset: 1px; }
  #open { width: auto; color: var(--vscode-button-foreground); background: var(--vscode-button-background); }
  #open:hover { background: var(--vscode-button-hoverBackground); }
  span, p { display: block; margin-top: 4px; color: var(--vscode-descriptionForeground); }
</style></head>
<body><main>
  <h1>welcome</h1>
  <button id="open">Open Folder</button>
  <h2>recents</h2>
  ${rows || '<p>No recent folders or workspaces yet.</p>'}
</main>
<script nonce="${nonce}">
  const api = acquireVsCodeApi();
  for (const button of document.querySelectorAll('button')) {
    button.onclick = () => api.postMessage(button.dataset.path ?? 'open');
  }
</script></body></html>`;
}

module.exports = { activate, startup, render };
