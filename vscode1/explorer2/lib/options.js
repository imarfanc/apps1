const { optionsTitle, escapeHtml } = require('./labels');
const vscode = require('vscode');
const path = require('path');
const { randomBytes } = require('crypto');
const { contributes } = require('../package.json');
const { GLYPHS } = require('../media/glyphs');
const { preference, schema, valid } = require('./preferences');
const { variants } = require('./activity');

const MEDIA = vscode.Uri.file(path.join(__dirname, '..', 'media'));
const GIT_ICON = 'git.showInlineOpenFileAction';
const HIDE_ICON = 'revealChangedFile.hideOpenFileIcon';
const labels = new Map([
  ['explorer2.confirmDelete', ['Confirm before deleting', 'Ask before moving files or folders to the Trash.']],
  ['explorer2.filesInActivityBar', ['Explorer 2 in the Activity Bar', 'Add a separate shortcut for the file tree.']],
  ['explorer2.changesInActivityBar', ['Changes 2 in the Activity Bar', 'Add a separate shortcut for Git changes.']],
  ['explorer2.filesActivityBarIcon', ['Explorer 2 icon', 'Choose the file tree shortcut in the Activity Bar.']],
  ['explorer2.changesActivityBarIcon', ['Changes 2 icon', 'Choose the Git changes shortcut in the Activity Bar.']],
  ['revealChangedFile.destination', ['Reveal in', 'Where to highlight files and folders from Changes 2 and Source Control.']],
  ['revealChangedFile.icon', ['Reveal icon', 'Choose the icon shown next to changed files and folders.']],
  ['revealChangedFile.showOnFolders', ['Show on folders', 'Include the reveal icon on folder rows in both trees.']],
  [HIDE_ICON, ['Hide Git’s Open File icon', 'Turning this on turns off git.showInlineOpenFileAction.']],
]);

function override(info) {
  if (info?.workspaceFolderValue !== undefined) return 'Folder';
  if (info?.workspaceValue !== undefined) return 'Workspace';
}

// Use the same unscoped lookup as the trees. Never infer overrides by comparing
// values: even an explicit false or a value equal to the default has a scope.
function read(id) {
  const { info, fallback, value } = preference(id);
  const userValue = info?.globalValue;
  const scope = override(info);
  // The existing Reveal listener mirrors edits into Git's user setting.
  const gitScope = id === HIDE_ICON
    ? override(vscode.workspace.getConfiguration('git').inspect('showInlineOpenFileAction')) : undefined;
  return { id, value, fallback, userValue, scope, gitScope };
}

async function apply({ type, id, value }) {
  if (type === 'settings' && id === undefined) {
    return vscode.commands.executeCommand('workbench.action.openSettings', '@ext:local.explorer-2');
  }
  if (!labels.has(id)) return;
  const current = read(id);
  if (type === 'settings') {
    const key = current.gitScope && !current.scope ? GIT_ICON : id;
    return vscode.commands.executeCommand('workbench.action.openSettings', `@id:${key}`);
  }
  if (current.scope || current.gitScope) throw new Error('An override is active. Edit it in Settings.');
  if (type === 'reset') {
    if (current.userValue === undefined) return;
    value = undefined;
  } else if (type === 'set') {
    if (!valid(id, value)) return;
  } else return;

  const [section, key] = id.split('.');
  await vscode.workspace.getConfiguration(section).update(key, value, vscode.ConfigurationTarget.Global);
}

class Options {
  open() {
    if (this.panel) {
      this.panel.reveal();
      return;
    }
    const panel = vscode.window.createWebviewPanel('explorer2.options', optionsTitle,
      vscode.ViewColumn.Active, { enableScripts: true, localResourceRoots: [MEDIA] });
    this.panel = panel;
    const send = (done, error) => {
      if (this.panel !== panel) return;
      panel.webview.postMessage({ type: 'options', rows: Array.from(labels.keys(), read), done, error });
    };
    this.refresh = () => send();
    const listeners = [
      panel.webview.onDidReceiveMessage(async (message) => {
        if (message?.type === 'ready') return send();
        if (message?.type === 'defaults') {
          try {
            await this.editDefaults();
          } catch (error) {
            send(undefined, error.message || String(error));
          }
          return;
        }
        if (!['set', 'reset', 'settings'].includes(message?.type)) return;
        try {
          await apply(message);
          send(message.id);
        } catch (error) {
          send(message.id, error.message || String(error));
        }
      }),
      vscode.workspace.onDidChangeConfiguration((event) => {
        if ([...labels.keys(), GIT_ICON].some((key) => event.affectsConfiguration(key))) send();
      }),
      panel.onDidChangeViewState(() => { if (panel.visible) send(); }),
    ];
    panel.onDidDispose(() => {
      this.panel = undefined;
      this.refresh = undefined;
      listeners.forEach((listener) => listener.dispose());
    });
    panel.webview.html = html(panel.webview);
  }

  dispose() {
    this.panel?.dispose();
  }
}

// Only bundled copy and drawings go into the markup. Configuration values
// arrive after the ready message and never become HTML.
function row(id, media) {
  const [title, description] = labels.get(id);
  const choices = schema[id].enum;
  const names = { files: 'Files', 'folder-opened': 'Folder', 'list-tree': 'Tree', target: 'Target', location: 'Pin', eye: 'Eye' };
  const bar = id.match(/^explorer2\.(files|changes)ActivityBarIcon$/);
  const icons = bar && variants(bar[1]);
  const preview = (name, i) => {
    if (icons) return `<img alt="" src="${media(path.basename(icons[i].icon))}">${schema[id].enumItemLabels[i]}`;
    if (schema[id].enumItemLabels) return schema[id].enumItemLabels[i];
    return `<svg viewBox="0 0 16 16" aria-hidden="true"><path d="${GLYPHS[name]}"/></svg>${names[name]}`;
  };
  const controls = choices ? `
    <div class="choices ${icons ? 'bar-icons' : choices.length === 2 ? 'destinations' : ''}" role="radiogroup" aria-labelledby="${id}-label" aria-describedby="${id}-help ${id}-source">
      ${choices.map((name, i) => `<label class="choice">
        <input type="radio" name="${id}" value="${name}">
        ${preview(name, i)}
      </label>`).join('')}
    </div>` : '';
  return `<div class="row" id="${id}">
    <div class="setting">
      ${choices ? `<strong id="${id}-label">${title}</strong>` : `<label>
        <input type="checkbox" aria-describedby="${id}-help ${id}-source">${title}
      </label>`}
      <p id="${id}-help">${description}</p>
    </div>
    <div class="meta">
      <span id="${id}-source"></span>
      <button type="button" hidden></button>
    </div>
    ${controls}
    <p class="override"></p>
    <p role="alert"></p>
  </div>`;
}

function html(webview) {
  const nonce = randomBytes(16).toString('hex');
  const media = (name) => webview.asWebviewUri(vscode.Uri.joinPath(MEDIA, name));
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src ${webview.cspSource}; style-src ${webview.cspSource}; script-src 'nonce-${nonce}';">
<link rel="stylesheet" href="${media('options.css')}">
<title>${escapeHtml(optionsTitle)}</title>
</head>
<body>
<main>
  <header>
    <h1>${escapeHtml(optionsTitle)}</h1>
    <div class="links">
      <button type="button" id="defaults">Edit Defaults</button>
      <button type="button" id="settings">Open in Settings</button>
    </div>
  </header>
  <p>Changes save automatically to User settings.</p>
  <p id="status" role="status">Loading settings…</p>
  <div id="groups" hidden>
    ${contributes.configuration.map(({ title, properties }) => `
      <section>
        <h2>${escapeHtml(title)}</h2>
        ${Object.keys(properties).filter((id) => labels.has(id)).map((id) => row(id, media)).join('')}
      </section>`).join('')}
  </div>
</main>
<script nonce="${nonce}" src="${media('options.js')}"></script>
</body>
</html>`;
}

module.exports = { Options };
