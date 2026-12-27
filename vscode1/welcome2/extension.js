const path = require('node:path');
const showCommand = require('./package.json').contributes.commands.find(item => item.command === 'local.welcome.show');
const { currentPath, remember, readHistory, setPinned } = require('./history');
const { settings, groupHistory } = require('./groups');
const { render } = require('./page');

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
  const storage = context.globalStorageUri.fsPath;
  let panel;
  let entries = [];
  let targets = new Set();
  let previous;
  let timer;
  let revision = 0;

  function updatePage() {
    clearTimeout(timer);
    if (!panel?.visible) return;
    const options = settings(workspace.getConfiguration('welcome2'));
    const { nextChange, pinned, groups } = groupHistory(entries, options, Date.now());
    // Wake at group boundaries, and periodically recheck for wall-clock or zone changes.
    // Only rebuild the webview when the displayed content actually changed.
    timer = setTimeout(updatePage, Math.min(30000, Math.max(1, nextChange - Date.now())));
    const state = JSON.stringify({ pinned, groups, options });
    if (state === previous) return;
    previous = state;
    targets = new Set([...pinned, ...groups.flatMap(group => group.paths)]);
    panel.webview.html = render({ pinned, groups }, options);
  }

  async function refresh() {
    if (!panel) return;
    const id = ++revision;
    const history = await readHistory(storage).catch(error => {
      console.warn('Cannot read recents', error);
      return [];
    });
    if (!panel || id !== revision) return;
    entries = history;
    updatePage();
  }

  async function track() {
    const target = currentPath(workspace);
    if (target) {
      await remember(path.join(storage, 'recents'), target).catch(error => console.warn('Cannot save recent', error));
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
    context.subscriptions.push(panel);
    panel.onDidDispose(() => {
      clearTimeout(timer);
      panel = previous = undefined;
      entries = [];
      targets.clear();
      revision++;
    });
    panel.onDidChangeViewState(() => {
      if (panel?.visible) return refresh();
      clearTimeout(timer);
    });
    panel.webview.onDidReceiveMessage(async message => {
      try {
        if (message === 'open') {
          await commands.executeCommand('workbench.action.files.openFolder');
        } else if (message === 'settings') {
          await commands.executeCommand('workbench.action.openSettings', '@ext:local.welcome');
        } else if (targets.has(message?.path)) {
          const { action, path: target } = message;
          if (action === 'open') {
            await commands.executeCommand('vscode.openFolder', vscode.Uri.file(target));
          } else if (action === 'pin' || action === 'unpin') {
            await setPinned(path.join(storage, 'pins'), target, action === 'pin');
            await refresh();
          }
        }
      } catch (error) {
        window.showErrorMessage(`Welcome 2: ${error.message}`);
      }
    });
    return refresh();
  }

  context.subscriptions.push(
    commands.registerCommand('local.welcome.show', show),
    workspace.onDidChangeWorkspaceFolders(track),
    workspace.onDidChangeConfiguration(event => {
      if (event.affectsConfiguration('welcome2')) updatePage();
    }),
    window.onDidChangeWindowState(state => { if (state.focused) return refresh(); })
  );
  await track();
  const groups = window.tabGroups;
  if (!startup(workspace, groups.all)) return;
  const stock = groups.all[0].tabs[0];
  if (stock && !(await groups.close(stock, true))) return;
  if (!panel && startup(workspace, groups.all) && !groups.all[0].tabs.length) await show();
}

module.exports = { activate, startup };
