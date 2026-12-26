const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { open } = require('./fake-page');
const { FilesTree } = require('../lib/files');
const { activate } = require('../extension');

async function setup(t, files) {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'explorer2-web-')));
  t.after(() => fs.rmSync(root, { recursive: true }));
  for (const file of files) {
    fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
    fs.writeFileSync(path.join(root, file), file);
  }
  reset([root]);
  const tree = new FilesTree('explorer2.files');
  t.after(() => tree.dispose());
  const page = open(tree);
  await page.send({ type: 'ready' });
  const pick = (label, ...more) => page.send({ type: 'state', selected: [label, ...more].map(page.key), focus: page.key(label) });
  return { tree, page, root, pick, has: (file) => fs.existsSync(path.join(root, file)) };
}
const names = (nodes) => nodes.map((node) => node.label);

test('sends rows with what the page and screen readers need', async (t) => {
  const { page } = await setup(t, ['a/b/c.txt', 'd.txt']);
  assert.match(page.html, /Content-Security-Policy" content="default-src 'none'/);
  assert.match(page.html, /role="tree".*aria-multiselectable="true"/);
  await page.send({ type: 'toggle', key: page.key('a'), open: true });
  assert.deepEqual(page.last('rows').rows.map((r) => [r.label, r.kind, r.depth, r.open, r.position, r.size, r.ignored]), [
    ['a', 'folder', 0, true, 1, 2, false], ['b', 'folder', 1, false, 1, 1, false], ['d.txt', 'file', 0, undefined, 2, 2, false],
  ]);
  await page.send({ type: 'toggle', key: page.key('a'), open: false });
  assert.deepEqual(page.labels(), ['a', 'd.txt']);
});

test('clearing the selection reaches commands and touches no editor', async (t) => {
  const { tree, page, root, pick } = await setup(t, ['a/x.txt', 'b.txt']);
  await pick('a');
  assert.deepEqual([names(tree.view.selection), tree.view.focused.label], [['a'], 'a']);
  state.commands.length = 0;
  await page.send({ type: 'state', selected: [], focus: undefined });
  assert.deepEqual([tree.view.selection, tree.view.focused], [[], undefined]);
  assert.deepEqual(state.commands, []);
  await tree.trash();
  await tree.rename();
  assert.deepEqual([state.dialogs, state.trashed], [[], []]);
  state.answers = ['new.txt'];
  await tree.create(undefined, false); // back in the workspace folder, not in a
  assert.ok(fs.existsSync(path.join(root, 'new.txt')));
});

test('keyboard commands use the focused row, or the selection it is part of', async (t) => {
  const { tree, page, pick } = await setup(t, ['a.txt', 'b.txt', 'c.txt']);
  await pick('a.txt', 'b.txt');
  assert.deepEqual(names(tree.targets()), ['a.txt', 'b.txt']);
  await page.send({ type: 'state', selected: [page.key('a.txt')], focus: page.key('c.txt') });
  assert.deepEqual(names(tree.targets()), ['c.txt']);
  assert.equal(tree.current().label, 'c.txt');
});

test('files open as a preview, pinned, or to the side', async (t) => {
  const { page } = await setup(t, ['a.txt']);
  const run = async (options) => {
    await page.send({ type: 'run', key: page.key('a.txt'), ...options });
    return state.commands.at(-1);
  };
  const [command, uri, options] = await run({});
  assert.deepEqual([command, path.basename(uri.path), options], ['vscode.open', 'a.txt', { preview: true, preserveFocus: true }]);
  assert.deepEqual((await run({ pin: true }))[2], { preview: false, preserveFocus: false });
  assert.equal((await run({ side: true }))[2].viewColumn, vscode.ViewColumn.Beside);
});

test('folder clicks open, expand all and collapse all in the page', async (t) => {
  const { tree, page } = await setup(t, ['a/b/c/d/e.txt', 'z.txt']);
  await page.send({ type: 'run', key: page.key('a') });
  assert.deepEqual(state.commands.at(-1), ['explorer2.cycle', 'explorer2.files', page.key('a')]);
  const a = tree.view.shown.get(page.key('a'));
  await tree.folds.click(a);
  assert.deepEqual(page.labels(), ['a', 'b', 'z.txt']);
  assert.deepEqual(page.last('state').selected, [a.key]);
  await tree.folds.click(a);
  assert.deepEqual(page.labels(), ['a', 'b', 'c', 'd', 'e.txt', 'z.txt']);
  await tree.folds.click(a);
  assert.deepEqual(page.labels(), ['a', 'z.txt']);
});

test('reveal opens the folders on the way, and a missing row is an error', async (t) => {
  const { tree, page, root } = await setup(t, ['a/b/c.txt']);
  await tree.show(vscode.Uri.file(path.join(root, 'a/b/c.txt')));
  assert.deepEqual(page.labels(), ['a', 'b', 'c.txt']);
  assert.deepEqual(names(tree.view.selection), ['c.txt']);
  assert.equal(page.last('state').take, true);
  assert.ok(page.shows);
  const node = tree.view.selection[0];
  fs.rmSync(node.uri.path);
  tree.refresh();
  await tree.view.queue;
  assert.deepEqual(tree.view.selection, []);
  await assert.rejects(tree.view.reveal(node), /not in the tree/);
});

test('repeated deletes move on to the next file', async (t) => {
  const { tree, page, pick } = await setup(t, ['a.txt', 'b.txt', 'c.txt']);
  state.settings['explorer2.confirmDelete'] = false;
  t.mock.method(vscode.workspace.fs, 'delete', async (uri) => { fs.rmSync(uri.path); });
  await pick('a.txt');
  await tree.trash();
  assert.deepEqual([names(tree.view.selection), page.labels()], [['b.txt'], ['b.txt', 'c.txt']]);
  await tree.trash();
  assert.deepEqual(page.labels(), ['c.txt']);
});

test('a hidden view reads nothing, and catches up when shown', async (t) => {
  const { tree, page, root } = await setup(t, ['a.txt']);
  page.setVisible(false);
  const before = page.messages.length;
  fs.writeFileSync(path.join(root, 'b.txt'), '');
  tree.refresh();
  await tree.view.queue;
  assert.equal(page.messages.length, before);
  page.setVisible(true);
  await tree.view.queue;
  assert.deepEqual(page.labels(), ['a.txt', 'b.txt']);
});

test('rows dropped on a folder move, and a drop on a vanished row does nothing', async (t) => {
  const { page, has } = await setup(t, ['a/x.txt', 'b.txt']);
  state.settings['explorer.confirmDragAndDrop'] = false;
  await page.send({ type: 'drop', target: 'gone', keys: [page.key('b.txt')] });
  assert.ok(has('b.txt'));
  await page.send({ type: 'drop', target: page.key('a'), keys: [page.key('b.txt')] });
  assert.ok(has('a/b.txt') && !has('b.txt'));
  await page.send({ type: 'drop', keys: [page.key('b.txt')] }); // empty space
  assert.ok(has('b.txt'));
});

test('files from outside are copied, never over a file or out of the folder', async (t) => {
  const { page, root, has } = await setup(t, ['a/x.txt']);
  const data = Buffer.from('new');
  const target = page.key('a');
  await page.send({ type: 'drop', target, files: [{ path: 'dir' }, { path: 'dir/in side.txt', data }, { path: 'y.txt', data }] });
  assert.deepEqual(state.errors, []);
  assert.ok(has('a/dir/in side.txt') && has('a/y.txt'));
  await page.send({ type: 'drop', target, files: [{ path: 'x.txt', data }] });
  assert.match(state.errors[0], /already exists/);
  assert.equal(fs.readFileSync(path.join(root, 'a/x.txt'), 'utf8'), 'a/x.txt');
  await page.send({ type: 'drop', target, files: [{ path: '../x.txt', data }] });
  assert.match(state.errors[1], /not a valid name/);
  assert.deepEqual(fs.readdirSync(os.tmpdir()).filter((name) => name.startsWith('explorer2-drop-')), []);
});

test('no folder open shows the empty page', async () => {
  reset();
  const tree = new FilesTree('explorer2.files');
  const page = open(tree);
  await page.send({ type: 'ready' });
  assert.equal(page.last('rows').empty, true);
  await page.send({ type: 'openFolder' });
  assert.equal(state.commands.at(-1)[0], 'vscode.openFolder');
  tree.dispose();
});

test('a menu names its row, and a row that has gone away stops the command', async (t) => {
  const { root } = await setup(t, ['a.txt', 'b.txt']);
  reset([root]);
  state.settings['explorer2.confirmDelete'] = false;
  const context = { subscriptions: [], workspaceState: { get() {}, async update() {} } };
  await activate(context);
  t.after(() => context.subscriptions.forEach((d) => d.dispose()));
  const tree = { view: state.webviews['explorer2.filesBar'] };
  const page = open(tree);
  await page.send({ type: 'ready' });
  await page.send({ type: 'state', selected: ['a.txt', 'b.txt'].map(page.key), focus: page.key('a.txt') });
  const menu = (key) => ({ webview: 'explorer2.filesBar', explorer2View: 'explorer2.filesBar', explorer2Key: key, explorer2Keys: ['a.txt', 'b.txt'].map(page.key) });
  await state.registered['explorer2.copyPath'](menu(page.key('b.txt')));
  assert.deepEqual(state.commands.at(-1)[2].map((uri) => path.basename(uri.path)), ['a.txt', 'b.txt']);
  await state.registered['explorer2.delete'](menu('gone'));
  assert.deepEqual(state.trashed, []);
  assert.match(state.errors[0], /no longer there/);
});

test('rows say what other apps can use: a path, and whether a browser shows them', async (t) => {
  const { page, root } = await setup(t, ['a/x.txt', 'p#1 é.html']);
  const row = (label) => page.last('rows').rows.find((r) => r.label === label);
  assert.deepEqual([row('p#1 é.html').path, row('p#1 é.html').browser], [path.join(root, 'p#1 é.html'), true]);
  assert.deepEqual([row('a').path, row('a').browser, row('a').draggable], [path.join(root, 'a'), false, true]);
});

test('a drag shows up in the other copy of the view, asks, and moves every file', async (t) => {
  const { page, has } = await setup(t, ['a/x.txt', 'b.txt', 'c d.txt']);
  const other = new FilesTree('explorer2.filesBar');
  t.after(() => other.dispose());
  const second = open(other);
  await second.send({ type: 'ready' });
  assert.equal(second.last('visiting').text, undefined);
  const keys = ['b.txt', 'c d.txt'].map(page.key);
  await page.send({ type: 'drag', keys, text: 'the text' });
  assert.equal(second.last('visiting').text, 'the text');
  assert.equal(page.messages.filter((m) => m.type === 'visiting').at(-1).text, undefined); // not in its own
  state.answers = ['Move'];
  await second.send({ type: 'drop', target: second.key('a'), visiting: true });
  assert.match(state.dialogs[0].message, /Move 2 items into “a”/);
  assert.ok(has('a/b.txt') && has('a/c d.txt') && !has('b.txt'));
  await page.send({ type: 'dragend' });
  assert.equal(second.last('visiting').text, undefined);
  await second.send({ type: 'drop', visiting: true }); // too late
  assert.ok(has('a/b.txt'));
});
