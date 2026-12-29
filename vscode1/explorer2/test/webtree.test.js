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

test('the tab menu reveals the clicked file in Explorer 2 even when Changes targets Explorer View', async (t) => {
  const { root } = await setup(t, ['active.txt', 'src/clicked.txt']);
  reset([root]);
  state.settings['revealChangedFile.destination'] = 'explorer';
  const active = vscode.Uri.file(path.join(root, 'active.txt'));
  const clicked = vscode.Uri.file(path.join(root, 'src/clicked.txt'));
  vscode.window.activeTextEditor = { document: { uri: active } };
  t.after(() => { delete vscode.window.activeTextEditor; });
  const subscriptions = [];
  t.after(() => subscriptions.forEach((item) => item.dispose()));
  await activate({ subscriptions, workspaceState: new Map() });
  const view = state.webviews['explorer2.filesBar'];
  const page = open({ view });
  await page.send({ type: 'ready' });
  const reveal = state.registered['explorer2.revealInExplorer2'];
  await reveal(clicked, { groupId: 1, editorIndex: 0 });
  assert.deepEqual(view.selection.map((row) => row.uri.path), [clicked.path]);
  assert.equal(page.last('scroll').key, page.key('clicked.txt'));
  await reveal();
  assert.equal(view.focused.uri.path, clicked.path);
  assert.equal(state.commands.some(([id]) => id === 'revealInExplorer' || id === 'vscode.open'), false);
  await state.registered['revealChangedFile.revealInExplorer.eye'](active);
  assert.deepEqual(state.commands.at(-1), ['revealInExplorer', active]);
  assert.deepEqual(state.errors, []);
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

test('prepares rows before ready and sends one snapshot, then skips clean switches', async (t) => {
  const { root } = await setup(t, ['src/a.js', 'b.js']);
  const tree = new FilesTree('explorer2.filesBar');
  t.after(() => tree.dispose());
  const page = open(tree);
  await tree.view.queue;
  assert.equal(tree.view.rows.length, 2);
  assert.deepEqual(page.messages, []);
  await page.send({ type: 'ready' });
  assert.equal(page.messages.filter((m) => m.type === 'rows').length, 1);
  const nonce = page.html.match(/script-src 'nonce-([a-f0-9]+)'/)[1];
  assert.equal(page.html.match(new RegExp('nonce="' + nonce + '"', 'g')).length, 5);
  assert.doesNotMatch(page.html, /unsafe-inline|<script[^>]* src=|<link rel="stylesheet"/);

  await page.send({ type: 'toggle', key: page.key('src'), open: true });
  const key = page.key('a.js');
  await page.send({ type: 'state', selected: [key], focus: key });
  page.messages.length = 0;
  const walk = t.mock.method(tree.view, 'walk');
  for (let i = 0; i < 3; i++) {
    page.setVisible(false);
    page.setVisible(true);
    await tree.view.queue;
  }
  assert.equal(walk.mock.callCount(), 0);
  assert.deepEqual(page.messages, []);
  assert.equal(tree.view.focused.key, key);

  // The host may discard the frame despite retention, or select a different icon.
  await page.send({ type: 'ready' });
  assert.deepEqual(page.labels(), ['src', 'a.js', 'b.js']);
  assert.deepEqual(page.last('state').selected, [key]);
  assert.equal(walk.mock.callCount(), 0);
  page.setVisible(false);
  const variant = open(tree);
  await variant.send({ type: 'ready' });
  assert.deepEqual(variant.last('state').selected, [key]);
  await page.send({ type: 'state', selected: [] }); // obsolete document
  assert.equal(tree.view.focused.key, key);
  variant.setVisible(false);
  fs.writeFileSync(path.join(root, 'src/new.js'), '');
  tree.refresh();
  page.setVisible(true);
  await tree.view.queue;
  assert.deepEqual(page.labels(), ['src', 'a.js', 'new.js', 'b.js']);
  assert.equal(page.last('state').focus, key);
});

test('invalidation during a read survives hiding and coalesces with hidden settings changes', async (t) => {
  const { tree, page, root } = await setup(t, ['old.js']);
  const read = vscode.workspace.fs.readDirectory;
  const started = Promise.withResolvers();
  const resume = Promise.withResolvers();
  let reads = 0;
  t.mock.method(vscode.workspace.fs, 'readDirectory', async (uri) => {
    const rows = await read(uri);
    if (++reads === 1) {
      started.resolve();
      await resume.promise;
    }
    return rows;
  });
  page.messages.length = 0;
  tree.refresh();
  await started.promise;
  page.setVisible(false);
  fs.renameSync(path.join(root, 'old.js'), path.join(root, 'new.js'));
  tree.refresh();
  state.settings['workbench.tree.indent'] = 19;
  tree.view.update();
  resume.resolve();
  await tree.view.queue;
  assert.equal(reads, 1);
  assert.deepEqual(page.messages, []);
  page.setVisible(true);
  await tree.view.queue;
  assert.equal(reads, 2);
  assert.deepEqual(page.labels(), ['new.js']);
  assert.equal(page.last('rows').indent, 19);
  assert.equal(page.messages.length, 1);
});

test('revealing into a retained tree waits for rows without a native redraw delay', async (t) => {
  const { tree, page, root } = await setup(t, ['src/a.js']);
  page.setVisible(false);
  const idle = t.mock.method(tree.redraw, 'idle');
  t.mock.method(vscode.commands, 'executeCommand', async (id) => {
    assert.equal(id, 'explorer2.files.focus');
    page.setVisible(true);
  });
  page.messages.length = 0;
  await tree.show(vscode.Uri.file(path.join(root, 'src/a.js')));
  assert.equal(idle.mock.callCount(), 0);
  assert.equal(page.messages.filter((m) => m.type === 'rows').length, 1);
  assert.equal(page.last('state').focus, page.key('a.js'));
  assert.equal(page.last('scroll').key, page.key('a.js'));
});

test('a hidden icon change reuses the page and reads the current theme once per walk', async (t) => {
  const { resetIcons } = require('../lib/icons');
  const { tree, page, root } = await setup(t, ['one.js', 'two.js', 'three.js']);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'explorer2-icons-'));
  t.after(() => { resetIcons(); fs.rmSync(dir, { recursive: true }); });
  fs.writeFileSync(path.join(dir, 'theme.json'), JSON.stringify({
    fileExtensions: { js: 'javascript' }, iconDefinitions: { javascript: { iconPath: 'js.svg' } },
  }));
  state.extensions['local.icons2'] = { extensionPath: dir };
  resetIcons();
  const webview = tree.view.view.webview;
  tree.view.allowIcons();
  const options = webview.options;
  assert.ok(options.localResourceRoots.some((uri) => uri.fsPath === dir));
  assert.ok(!options.localResourceRoots.some((uri) => uri.fsPath === root));
  tree.view.allowIcons();
  assert.equal(webview.options, options);
  const config = t.mock.method(vscode.workspace, 'getConfiguration');
  page.setVisible(false);
  state.settings['workbench.iconTheme'] = 'icons2';
  await tree.view.update();
  page.setVisible(true);
  await tree.view.queue;
  assert.equal(config.mock.calls.filter((call) => call.arguments[0] === 'workbench').length, 1);
  assert.equal(page.last('rows').icons.length, 1);
  assert.match(page.last('rows').icons[0][0], /js\.svg$/);
  assert.ok(page.last('rows').rows.every((row) => row.icon === 0));
  state.settings['workbench.iconTheme'] = 'other';
  await tree.view.update();
  assert.deepEqual(page.last('rows').icons, []);
});
