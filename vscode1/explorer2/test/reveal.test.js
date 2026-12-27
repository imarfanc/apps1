const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { activateReveal } = require('../lib/reveal');
const { contributes } = require('../package.json');

function setup(t) {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'explorer2-')));
  t.after(() => fs.rmSync(root, { recursive: true }));
  fs.mkdirSync(path.join(root, 'src/deep'), { recursive: true });
  fs.writeFileSync(path.join(root, 'src/a.js'), '');
  fs.writeFileSync(path.join(root, 'src/deep/b.js'), '');
  reset([root]);
  state.settings['revealChangedFile.destination'] = 'explorer';
  const custom = [];
  activateReveal({ subscriptions: [] }, (uri) => custom.push(path.relative(root, uri.path)));
  const row = (file) => ({ resourceUri: vscode.Uri.file(path.join(root, file)) });
  const run = async (command, ...rows) => {
    state.commands = [];
    await state.registered[`revealChangedFile.${command}`](...rows);
    return state.commands.filter(([id]) => id === 'revealInExplorer').map(([, uri]) => path.relative(root, uri.path));
  };
  return { root, row, run, custom };
}

test('a file row reveals the file, a folder row the folder its files share', async (t) => {
  const { row, run } = setup(t);
  assert.deepEqual(await run('revealInExplorer', row('src/a.js'), row('src/deep/b.js')), ['src/a.js']);
  assert.deepEqual(await run('revealInExplorer.eye', row('src/a.js')), ['src/a.js']);
  assert.deepEqual(await run('revealFolderInExplorer', row('src/a.js'), row('src/deep/b.js')), ['src']);
});

test('Changes 2 reveals exact file and folder paths with the eye action', async (t) => {
  const { row, run } = setup(t);
  for (const name of ['src/a.js', 'src/deep']) {
    assert.deepEqual(await run('revealInExplorer.eye', { uri: row(name).resourceUri }), [name]);
  }
});

test('changing destination routes every icon, exact folders and deleted files without reactivation', async (t) => {
  const { row, run, custom } = setup(t);
  state.settings['revealChangedFile.destination'] = 'explorer2';
  for (const { command } of contributes.commands.filter((c) => c.command.startsWith('revealChangedFile.reveal'))) {
    const result = await run(command.split('.').slice(1).join('.'), row('src/deep/b.js'), row('src/a.js'));
    assert.deepEqual(result, []);
    assert.equal(custom.pop(), command.includes('Folder') ? 'src' : 'src/deep/b.js');
  }
  await run('revealInExplorer', { uri: row('src/deep').resourceUri });
  await run('revealInExplorer', row('src/gone/x.js'));
  state.settings['revealChangedFile.destination'] = 'explorer';
  assert.deepEqual(await run('revealInExplorer', row('src/a.js')), ['src/a.js']);
  assert.deepEqual(custom, ['src/deep', 'src']);
  assert.deepEqual(state.errors, []);
});

test('a deleted file reveals the closest folder left', async (t) => {
  const { row, run } = setup(t);
  assert.deepEqual(await run('revealInExplorer', row('src/gone/x.js')), ['src']);
  assert.match(state.dialogs[0].message, /x.js was deleted. Showing src instead/);
});

test('Shift+Space opens, expands, collapses, and gives the clipboard back', async (t) => {
  const { root, run } = setup(t);
  state.clipboard = 'mine';
  state.explorerSelection = path.join(root, 'src');
  const collapses = () => state.commands.filter(([id]) => id === 'list.collapse').length;
  assert.equal((await run('cycleFolder')).at(-1), 'src');
  assert.equal(collapses(), 0);
  assert.ok((await run('cycleFolder')).includes('src/deep/b.js'));
  await run('cycleFolder');
  assert.equal(collapses(), 2);
  assert.equal(state.clipboard, 'mine');
  const binding = contributes.keybindings.find((k) => k.command === 'revealChangedFile.cycleFolder');
  assert.equal(binding.key, 'shift+space');
  assert.equal(binding.when, 'filesExplorerFocus && explorerResourceIsFolder && !inputFocus');
});

test('the Open File icon setting stays opposite to the Git one', async (t) => {
  setup(t);
  const change = (key, value) => {
    state.settings[key] = value;
    return Promise.all(state.configListeners.map((fn) => fn({ affectsConfiguration: (k) => k === key })));
  };
  await change('revealChangedFile.hideOpenFileIcon', true);
  assert.equal(state.settings['git.showInlineOpenFileAction'], false);
  await change('git.showInlineOpenFileAction', true);
  assert.equal(state.settings['revealChangedFile.hideOpenFileIcon'], false);
});

test('steps aside while the old extension is installed', () => {
  reset();
  state.extensions['local.reveal-changed-file'] = {};
  activateReveal({ subscriptions: [] });
  assert.deepEqual(state.registered, {});
  assert.match(state.dialogs[0].message, /Uninstall the old/);
});
