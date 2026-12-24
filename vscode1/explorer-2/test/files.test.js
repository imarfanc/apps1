const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { FilesTree } = require('../lib/files');

/** Makes a workspace in a temp folder and returns helpers for it. */
async function setup(t, files, folderCount = 1) {
  const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'explorer2-')));
  t.after(() => fs.rmSync(base, { recursive: true }));
  const roots = Array.from({ length: folderCount }, (_, i) => path.join(base, `w${i}`));
  for (const root of roots) {
    for (const file of files) {
      fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
      fs.writeFileSync(path.join(root, file), file);
    }
  }
  reset(roots);
  const tree = new FilesTree('explorer2.files');
  await tree.getChildren();
  const at = (p, root = roots[0]) => tree.find(vscode.Uri.file(path.join(root, p)));
  return { tree, at, base, root: roots[0], roots, has: (p) => fs.existsSync(path.join(roots[0], p)) };
}
const drag = (tree, nodes) => { const data = new Map(); tree.handleDrag(nodes, data); return data; };

test('lists files, honoring files.exclude', async (t) => {
  const { tree } = await setup(t, ['.git/config', 'b.txt', 'a.txt', 'src/x.js', 'out/y.js']);
  state.settings['files.exclude'].out = true;
  const nodes = await tree.getChildren();
  assert.deepEqual(nodes.map((n) => n.label), ['src', 'a.txt', 'b.txt']);
  assert.equal(tree.getParent(nodes[0]), undefined);
  assert.equal(tree.getTreeItem(nodes[1]).command.command, 'vscode.open');
});

test('folder clicks open, expand all, collapse all', async (t) => {
  const { tree, at } = await setup(t, ['a/b/c/d.txt', 'a/node_modules/m/i.js']);
  const a = await at('a');
  const shown = async (p) => tree.getTreeItem(await at(p)).collapsibleState;
  assert.equal(await tree.folds.click(a), 'opened');
  assert.deepEqual([await shown('a'), await shown('a/b')], [2, 1]);
  const oldId = tree.getTreeItem(await at('a/b')).id;
  assert.equal(await tree.folds.click(a), 'expanded');
  assert.deepEqual([await shown('a/b'), await shown('a/b/c'), await shown('a/node_modules')], [2, 2, 1]);
  assert.notEqual(tree.getTreeItem(await at('a/b')).id, oldId);
  assert.equal(await tree.folds.click(a), 'collapsed');
  assert.deepEqual([await shown('a'), await shown('a/b'), await shown('a/b/c')], [1, 1, 1]);
});

test('a reveal waits until the tree has stopped redrawing', async (t) => {
  const { tree, at } = await setup(t, ['a/b/c.txt']);
  const a = await at('a');
  await tree.folds.click(a);
  await tree.folds.click(a);
  let busy = true;
  const reveal = tree.view.reveal;
  tree.view.reveal = (...args) => { assert.equal(busy, false); return reveal.apply(tree.view, args); };
  const click = tree.folds.click(a);
  const slowRead = tree.redraw.read(() => new Promise((r) => setTimeout(r, 200))).then(() => { busy = false; });
  await Promise.all([click, slowRead]);
  assert.equal(state.reveals.length, 2);
});

test('refresh confirms, or names the folder it could not read', async (t) => {
  const { tree, at, root } = await setup(t, ['a/b.txt']);
  await tree.refreshNow();
  assert.match(tree.notice.status.text, /EXPLORER 2: refreshed at /);
  await tree.folds.click(await at('a'));
  const read = vscode.workspace.fs.readDirectory;
  t.after(() => { vscode.workspace.fs.readDirectory = read; tree.dispose(); });
  vscode.workspace.fs.readDirectory = async (uri) => {
    if (uri.path === `${root}/a`) throw new Error('no permission');
    return read(uri);
  };
  await tree.refreshNow();
  assert.match(tree.notice.status.text, /refresh failed at .*: a: no permission$/);
});

test('quick clicks run in order', async (t) => {
  const { tree, at } = await setup(t, ['a/b/c.txt']);
  const a = await at('a');
  assert.deepEqual(await Promise.all([1, 2, 3].map(() => tree.folds.click(a))), ['opened', 'expanded', 'collapsed']);
});

test('new file and folder', async (t) => {
  const { tree, at, has } = await setup(t, ['a/x.txt']);
  state.answers = [async ({ options }) => {
    assert.match(await options.validateInput('x.txt'), /already exists/);
    assert.equal(await options.validateInput('n/y.txt'), undefined);
    return 'n/y.txt';
  }, 'made'];
  await tree.create(await at('a/x.txt'), false); // next to the clicked file
  assert.ok(has('a/n/y.txt'));
  assert.equal(state.commands.at(-1)[0], 'vscode.open');
  await tree.create(await at('a'), true);
  assert.ok(has('a/made'));
});

test('rename refuses a taken name, allows a change of case, keeps folders open', async (t) => {
  const { tree, at, has } = await setup(t, ['a/in/x.txt', 'b/y.txt']);
  await tree.folds.click(await at('a'));
  await tree.folds.click(await at('a/in'));
  state.answers = [async ({ options }) => {
    assert.match(await options.validateInput('b'), /already exists/);
    assert.equal(await options.validateInput('A'), undefined);
    return 'c';
  }];
  await tree.rename(await at('a'));
  assert.ok(has('c/in/x.txt') && !has('a'));
  assert.equal(tree.getTreeItem(await at('c/in')).collapsibleState, 2);
});

test('delete asks first and only ever uses the Trash', async (t) => {
  const { tree, at, root } = await setup(t, ['a/x.txt', 'b.txt']);
  const nodes = [await at('a'), await at('a/x.txt'), await at('b.txt')];
  await tree.trash(nodes[0], nodes); // no answer: cancelled
  assert.deepEqual(state.trashed, []);
  state.answers = ['Move to Trash'];
  await tree.trash(nodes[0], nodes);
  const options = { recursive: true, useTrash: true };
  assert.deepEqual(state.trashed, [[`${root}/a`, options], [`${root}/b.txt`, options]]);
});

test('workspace folders cannot be renamed, dragged or deleted', async (t) => {
  const { tree } = await setup(t, ['a.txt'], 2);
  const [root] = await tree.getChildren();
  await tree.rename(root);
  await tree.trash(root);
  assert.equal(state.dialogs.length, 0);
  assert.equal(drag(tree, [root]).size, 0);
});

test('drag and drop moves after asking', async (t) => {
  const { tree, at, has } = await setup(t, ['a/x.txt', 'b/y.txt']);
  const data = drag(tree, [await at('a/x.txt')]);
  await tree.handleDrop(await at('b'), data);
  assert.ok(has('a/x.txt'), 'cancelled');
  state.answers = ['Move'];
  await tree.handleDrop(await at('b/y.txt'), data); // onto a file: its folder
  assert.ok(has('b/x.txt') && !has('a/x.txt'));
  state.answers = ['Move'];
  await tree.handleDrop(undefined, drag(tree, [await at('b/x.txt')])); // empty space
  assert.ok(has('x.txt'));
});

test('a drop never overwrites, and a folder cannot go inside itself', async (t) => {
  const { tree, at, has } = await setup(t, ['a/x.txt', 'b/x.txt', 'a/sub/z.txt']);
  await tree.handleDrop(await at('b'), drag(tree, [await at('a/x.txt')]));
  await tree.handleDrop(await at('a/sub'), drag(tree, [await at('a')]));
  assert.match(state.errors[0], /already exists/);
  assert.match(state.errors[1], /inside itself/);
  assert.ok(has('a/x.txt') && has('b/x.txt') && has('a/sub/z.txt'));
});

test('files dropped from outside are copied', async (t) => {
  const { tree, at, base, has } = await setup(t, ['a/x.txt']);
  const outside = path.join(base, 'from finder.txt');
  fs.writeFileSync(outside, 'hi');
  const data = new Map([['text/uri-list', new vscode.DataTransferItem(vscode.Uri.file(outside).toString())]]);
  await tree.handleDrop(await at('a'), data);
  assert.deepEqual(state.errors, []);
  assert.ok(has('a/from finder.txt') && fs.existsSync(outside));
});

test('two workspace folders show as rows', async (t) => {
  const { tree, at, roots } = await setup(t, ['s/a.txt'], 2);
  assert.deepEqual((await tree.getChildren()).map((n) => tree.getTreeItem(n).contextValue), ['root', 'root']);
  assert.notEqual((await at('s', roots[0])).key, (await at('s', roots[1])).key);
});
