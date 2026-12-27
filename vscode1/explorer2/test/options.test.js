const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const { contributes } = require('../package.json');
const { activate } = require('../extension');

const command = 'explorer2.openOptions';
const confirm = 'explorer2.confirmDelete';
const icon = 'revealChangedFile.icon';
const hide = 'revealChangedFile.hideOpenFileIcon';
const git = 'git.showInlineOpenFileAction';
const schema = Object.assign({}, ...contributes.configuration.map((group) => group.properties));
const bundled = require('../lib/schema').sourceDefaults();

async function setup(t) {
  reset();
  const panels = [];
  const writes = [];
  const folder = {};
  const workspace = {};
  const defaults = {};
  const change = (id) => Promise.all(state.configListeners.map((listener) =>
    listener({ affectsConfiguration: (key) => key === id || id.startsWith(key + '.') })));
  t.mock.method(vscode.workspace, 'getConfiguration', (section) => ({
    inspect(key) {
      const id = section + '.' + key;
      return { defaultValue: defaults[id], globalValue: state.settings[id], workspaceValue: workspace[id], workspaceFolderValue: folder[id] };
    },
    get(key, fallback) {
      const info = this.inspect(key);
      return info.workspaceFolderValue ?? info.workspaceValue ?? info.globalValue ?? info.defaultValue ?? fallback;
    },
    async update(key, value, target) {
      const id = section + '.' + key;
      writes.push([id, value, target]);
      if (state.failure) throw new Error(state.failure);
      if (value === undefined) delete state.settings[id];
      else state.settings[id] = value;
      await change(id);
    },
  }));
  vscode.window.createWebviewPanel = (type, title, column, options) => {
    const disposed = new vscode.EventEmitter();
    const visibility = new vscode.EventEmitter();
    const messages = [];
    const panel = {
      type, title, column, options, messages, visible: true, reveals: 0,
      reveal() { this.reveals++; visibility.fire(); },
      onDidChangeViewState: visibility.event,
      onDidDispose: disposed.event,
      dispose() { disposed.fire(); },
      webview: {
        cspSource: 'web:', asWebviewUri: (uri) => 'web:' + uri.path,
        postMessage: (message) => messages.push(message),
        onDidReceiveMessage(fn) { panel.send = fn; return { dispose() { delete panel.send; } }; },
      },
      row: (id) => messages.at(-1).rows.find((row) => row.id === id),
    };
    panels.push(panel);
    return panel;
  };
  const subscriptions = [];
  t.after(() => {
    subscriptions.forEach((item) => item.dispose());
    delete vscode.window.createWebviewPanel;
    delete state.failure;
  });
  await activate({ subscriptions, workspaceState: { get() {}, async update() {} } });
  const listeners = state.configListeners.length;
  const open = state.registered[command];
  await open();
  const [panel] = panels;
  await panel.send({ type: 'ready' });
  return { panel, panels, open, listeners, change, writes, folder, workspace, defaults };
}

test('Open Options is on the palette and both copies of each view, with one disposable panel', async (t) => {
  const { commands, menus } = contributes;
  const entry = commands.find((item) => item.command === command);
  assert.equal(entry.category, contributes.configuration[0].title);
  assert.equal(entry.title, 'Open Options');
  assert.ok(!menus.commandPalette.some((item) => item.command === command));
  const menu = menus['view/title'].find((item) => item.command === command);
  const pattern = new RegExp(menu.when.split('/')[1]);
  for (const id of ['files', 'changes', 'filesBar', 'changesBar']) assert.match('explorer2.' + id, pattern);
  assert.doesNotMatch('explorer2.other', pattern);

  const { panel, panels, open, listeners, writes } = await setup(t);
  assert.equal(panel.column, vscode.ViewColumn.Active);
  assert.equal(panel.options.enableScripts, true);
  assert.deepEqual(panel.options.localResourceRoots.map((uri) => uri.path.split('/').at(-1)), ['media']);
  const { html } = panel.webview;
  assert.match(html, /default-src 'none'/);
  const nonce = html.match(/script-src 'nonce-([a-f0-9]+)'/)[1];
  assert.ok(html.includes(`<script nonce="${nonce}" src="web:`));
  assert.match(html, /options\.css/);
  assert.match(html, /options\.js/);
  assert.equal(html.match(/type="checkbox"/g).length, 5);
  for (const value of schema[icon].enum) assert.ok(html.includes(`value="${value}"`));
  await open();
  assert.equal(panel.reveals, 1);
  assert.equal(panels.length, 1);
  panel.dispose();
  assert.equal(state.configListeners.length, listeners);
  assert.equal(panel.send, undefined);
  await open();
  assert.equal(panels.length, 2);
  assert.ok(!panels[1].webview.html.includes(nonce));
  assert.deepEqual(writes, []);
});

test('reads all editor values and defaults on ready, change and reveal without writing', async (t) => {
  const { panel, change, defaults, writes } = await setup(t);
  assert.equal(panel.messages.at(-1).rows.length, Object.keys(schema).length);
  for (const id of Object.keys(schema)) {
    assert.equal(panel.row(id).value, bundled[id]);
    assert.equal(panel.row(id).fallback, bundled[id]);
    assert.equal(panel.row(id).userValue, undefined);
  }
  defaults[confirm] = false;
  state.settings[confirm] = false;
  await change(confirm);
  assert.equal(panel.row(confirm).fallback, false);
  assert.equal(panel.row(confirm).userValue, false);
  const count = panel.messages.length;
  await change('files.exclude');
  assert.equal(panel.messages.length, count);
  state.settings[icon] = 'target';
  panel.reveal();
  assert.equal(panel.row(icon).value, 'target');
  state.settings[icon] = 'files';
  await panel.send({ type: 'ready' });
  assert.equal(panel.row(icon).value, 'files');
  assert.deepEqual(writes, []);
});

test('destination and both Activity Bar previews have independent choices, validation and resets', async (t) => {
  const { panel, writes } = await setup(t);
  assert.match(panel.webview.html, /Edit Defaults/);
  assert.equal(panel.webview.html.match(/<img alt=""/g).length, 6);
  assert.doesNotMatch(panel.webview.html, /undefined/);
  for (const id of ['explorer2.filesActivityBarIcon', 'explorer2.changesActivityBarIcon', 'revealChangedFile.destination']) {
    const initial = bundled[id];
    const value = schema[id].enum.find((name) => name !== initial);
    assert.equal(panel.row(id).value, initial);
    assert.ok(panel.webview.html.includes(`name="${id}" value="${value}"`));
    const before = writes.length;
    await panel.send({ type: 'set', id, value: 'invalid' });
    assert.equal(writes.length, before);
    await panel.send({ type: 'set', id, value });
    assert.equal(panel.row(id).value, value);
    await panel.send({ type: 'reset', id });
    assert.equal(panel.row(id).value, initial);
  }
});

test('edits and resets only the requested user value and leaves Git mirroring to Reveal', async (t) => {
  const { panel, writes } = await setup(t);
  const global = vscode.ConfigurationTarget.Global;
  state.settings['other.preference'] = 123;
  for (const [id, value] of [[confirm, false], ['explorer2.filesInActivityBar', false],
    ['explorer2.changesInActivityBar', false], ['revealChangedFile.showOnFolders', false],
    ...schema[icon].enum.map((value) => [icon, value])]) {
    await panel.send({ type: 'set', id, value });
    assert.deepEqual(writes.at(-1), [id, value, global]);
    assert.equal(panel.row(id).value, value);
  }
  await panel.send({ type: 'reset', id: confirm });
  assert.deepEqual(writes.at(-1), [confirm, undefined, global]);
  assert.equal(panel.row(confirm).value, bundled[confirm]);
  assert.equal(panel.row(confirm).userValue, undefined);
  state.settings[git] = !bundled[hide];
  await panel.send({ type: 'set', id: hide, value: !bundled[hide] });
  assert.deepEqual(writes.slice(-2), [[hide, !bundled[hide], global], [git, bundled[hide], global]]);
  await panel.send({ type: 'reset', id: hide });
  assert.deepEqual(writes.slice(-2), [[hide, undefined, global], [git, !bundled[hide], global]]);
  assert.equal(panel.row(hide).value, bundled[hide]);
  assert.equal(state.settings['other.preference'], 123);
  assert.ok(state.commands.some(([cmd, key, value]) => cmd === 'setContext' && key === 'explorer2.hide.files' && value));
});

test('workspace, folder and linked Git overrides block stale edits and resets', async (t) => {
  const { panel, workspace, folder, change, writes } = await setup(t);
  state.settings[confirm] = true;
  workspace[confirm] = false;
  folder[icon] = 'eye';
  workspace[git] = bundled[hide];
  await change(git);
  assert.equal(panel.row(confirm).value, false);
  assert.equal(panel.row(confirm).scope, 'Workspace');
  assert.equal(panel.row(confirm).userValue, true);
  assert.equal(panel.row(icon).scope, 'Folder');
  assert.equal(panel.row(hide).gitScope, 'Workspace');
  for (const id of [confirm, icon, hide]) {
    await panel.send({ type: 'set', id, value: id === icon ? 'files' : true });
    assert.match(panel.messages.at(-1).error, /override/);
    await panel.send({ type: 'reset', id });
    await panel.send({ type: 'settings', id });
    assert.deepEqual(state.commands.at(-1), ['workbench.action.openSettings', '@id:' + (id === hide ? git : id)]);
  }
  assert.deepEqual(writes, []);
  delete workspace[confirm];
  await change(confirm);
  assert.equal(panel.row(confirm).value, true);
  assert.equal(panel.row(confirm).scope, undefined);
});

test('rejects unexpected requests and reports failed writes with the actual value', async (t) => {
  const { panel, writes } = await setup(t);
  const count = state.commands.length;
  for (const message of [null, {}, { type: 'run', id: 'workbench.action.quit' },
    { type: 'settings', id: 'unrelated' }, { type: 'set', id: git, value: false },
    { type: 'reset', id: '__proto__' }, { type: 'set', id: confirm, value: 'false' },
    { type: 'set', id: icon, value: 'unknown' }, { type: 'set', id: icon, value: ['eye'] }]) {
    await panel.send(message);
  }
  assert.deepEqual(writes, []);
  assert.equal(state.commands.length, count);
  await panel.send({ type: 'settings' });
  assert.deepEqual(state.commands.at(-1), ['workbench.action.openSettings', '@ext:local.explorer-2']);
  state.failure = 'Read-only settings';
  await panel.send({ type: 'set', id: confirm, value: false });
  assert.equal(panel.messages.at(-1).error, state.failure);
  assert.equal(panel.row(confirm).value, bundled[confirm]);
});
