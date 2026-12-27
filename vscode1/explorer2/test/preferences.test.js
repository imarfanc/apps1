const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const { parse, schema, get, defaultsFile } = require('../lib/preferences');
const { syncGitDefault } = require('../lib/reveal');
const bundled = require('../lib/schema').sourceDefaults();

test('defaults file covers all options and rejects unknown keys, invalid switches and icon names', () => {
  assert.deepEqual(Object.keys(bundled).sort(), Object.keys(schema).sort());
  assert.deepEqual(parse(JSON.stringify(bundled)), bundled);
  assert.deepEqual(parse('{}'), {});
  for (const text of ['null', '[]', '{', '{"__proto__":true}', '{"explorer2.confirmDelete":"false"}',
    '{"explorer2.filesActivityBarIcon":"branch"}', '{"revealChangedFile.destination":"unknown"}']) {
    assert.throws(() => parse(text));
  }
});

test('Edit Defaults creates a personal copy, honors explicit settings and keeps the last good save', async (t) => {
  reset();
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'explorer2-defaults-'));
  const context = { globalStorageUri: vscode.Uri.file(dir), subscriptions: [], globalState: new Map() };
  context.globalState.update = (key, value) => context.globalState.set(key, value);
  const { workspace, window } = vscode;
  let save, opened;
  const disposable = { dispose() {} };
  const patch = (object, key, value) => {
    const previous = object[key];
    object[key] = value;
    t.after(() => { if (previous === undefined) delete object[key]; else object[key] = previous; });
  };
  patch(vscode, 'RelativePattern', class {});
  patch(workspace, 'onDidSaveTextDocument', (handler) => { save = handler; return disposable; });
  patch(workspace.fs, 'readFile', (uri) => fs.readFile(uri.fsPath).catch((e) => {
    if (e.code === 'ENOENT') e.code = 'FileNotFound';
    throw e;
  }));
  patch(workspace.fs, 'writeFile', (uri, bytes) => fs.writeFile(uri.fsPath, bytes));
  patch(window, 'showTextDocument', (uri) => { opened = uri; });
  const config = workspace.getConfiguration;
  const overrides = {};
  patch(workspace, 'getConfiguration', (section) => ({
    ...config(section),
    inspect: (key) => ({ globalValue: state.settings[section + '.' + key], workspaceValue: overrides[section + '.' + key] }),
  }));
  t.after(async () => {
    context.subscriptions.forEach((item) => item.dispose());
    await fs.rm(dir, { recursive: true });
  });
  const edit = await defaultsFile(context, () => syncGitDefault(context));
  await edit();
  assert.equal(opened.fsPath, path.join(dir, 'defaults.json'));
  assert.deepEqual(JSON.parse(await fs.readFile(opened.fsPath, 'utf8')), bundled);
  const id = 'revealChangedFile.destination';
  const git = 'git.showInlineOpenFileAction';
  const write = async (data) => {
    await fs.writeFile(opened.fsPath, JSON.stringify(data));
    await save({ uri: opened });
  };
  await write({ [id]: 'explorer2', 'revealChangedFile.hideOpenFileIcon': true });
  assert.equal(get(id), 'explorer2');
  assert.equal(state.settings[git], false);
  await edit();
  assert.equal(JSON.parse(await fs.readFile(opened.fsPath, 'utf8'))[id], 'explorer2');
  await write({ [id]: 'bad' });
  assert.match(state.dialogs.at(-1).message, /unchanged/);
  assert.equal(get(id), 'explorer2');
  state.settings[id] = 'explorer';
  assert.equal(get(id), 'explorer');
  overrides[id] = 'explorer2';
  assert.equal(get(id), 'explorer2');
  delete overrides[id];
  delete state.settings[id];
  await write({ 'revealChangedFile.hideOpenFileIcon': false });
  assert.equal(get(id), bundled[id]);
  assert.equal(state.settings[git], undefined);
  state.settings[git] = true;
  await write({ 'revealChangedFile.hideOpenFileIcon': true });
  assert.equal(state.settings[git], true);
  await write({});
});
