const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const { ChangesTree, changeColors } = require('../lib/changes');

const change = (root, file, status, from) => ({
  uri: vscode.Uri.file(`${root}/${file}`), originalUri: vscode.Uri.file(`${root}/${from || file}`), status,
});

function fakeRepo(root, { merge = [], staged = [], working = [], untracked = [] } = {}) {
  const calls = [];
  const changed = new vscode.EventEmitter();
  const fire = () => changed.fire();
  const list = (items) => items.map((args) => change(root, ...args));
  return {
    calls,
    status: async () => fire(),
    rootUri: vscode.Uri.file(root),
    inputBox: { value: '' },
    state: {
      HEAD: { name: 'main' }, submodules: [], onDidChange: changed.event,
      mergeChanges: list(merge), indexChanges: list(staged), workingTreeChanges: list(working), untrackedChanges: list(untracked),
    },
    add: async (paths) => calls.push(['add', ...paths]),
    revert: async (paths) => calls.push(['revert', ...paths]),
    clean: async (paths) => calls.push(['clean', ...paths]),
  };
}

const DATA = {
  staged: [['src/a.js', 0], ['new.js', 3, 'old.js']],
  working: [['src/a.js', 5], ['src/deep/b.js', 6], ['notes.txt', 7]],
};

async function setup(repos, saved = {}) {
  reset();
  const api = {
    repositories: repos,
    onDidOpenRepository: () => ({ dispose() {} }), onDidCloseRepository: () => ({ dispose() {} }),
    toGitUri: (uri, ref) => uri.with({ scheme: 'git', query: ref }),
  };
  state.extensions['vscode.git'] = { activate: async () => ({ enabled: true, getAPI: () => api }) };
  const tree = new ChangesTree('explorer2.changes', { get: (k) => saved[k], update: async (k, v) => { saved[k] = v; } });
  await tree.connect();
  state.commands = [];
  const at = (group, file = '', root = '/r') => tree.nodes.get(`${root}|${group}${file && `|${file}`}`);
  return { tree, at, saved, labels: () => tree.getChildren().filter((n) => n.isGroup).map((n) => n.label) };
}

test('groups, folders and status letters', async () => {
  const { tree, at, labels } = await setup([fakeRepo('/r', DATA)]);
  assert.deepEqual(labels(), ['Staged Changes', 'Changes']);
  assert.deepEqual(at('working').children.map((n) => n.label), ['src', 'notes.txt']);
  const letter = (node) => tree.getTreeItem(node).description;
  assert.deepEqual([at('staged', 'new.js'), at('working', 'src/deep/b.js'), at('working', 'notes.txt')].map(letter), ['R ← old.js', 'D', 'U']);
  const color = (uri) => changeColors.provideFileDecoration(uri)?.color.id;
  assert.equal(color(tree.getTreeItem(at('staged', 'src/a.js')).resourceUri), 'gitDecoration.modifiedResourceForeground');
  assert.equal(color(vscode.Uri.file('/r/src/a.js')), undefined);
});

test('All, Staged and Changes choose the groups and are remembered', async () => {
  const repo = fakeRepo('/r', { ...DATA, merge: [['c.txt', 18]] });
  const { tree, labels, saved } = await setup([repo]);
  assert.deepEqual(labels(), ['Merge Changes', 'Staged Changes', 'Changes']);
  const buttons = () => tree.getChildren().slice(0, 3).map((n) => {
    const row = tree.getTreeItem(n);
    return `${row.label} ${row.description}`;
  });
  assert.deepEqual(buttons(), ['All 6 · selected', 'Staged 2', 'Changes 4']);
  await tree.show('staged');
  assert.deepEqual(labels(), ['Staged Changes']);
  assert.deepEqual(buttons(), ['All 6', 'Staged 2 · selected', 'Changes 4']);
  await tree.show('changes');
  assert.deepEqual(labels(), ['Merge Changes', 'Changes']);
  assert.equal(saved.changesFilter, 'changes');
  const again = await setup([fakeRepo('/r', { staged: DATA.staged })], saved);
  assert.deepEqual(again.labels(), []);
  assert.equal(again.tree.getChildren().at(-1).label, 'No unstaged changes.');
});

test('dividers are plain, dimmed lines above Staged Changes and Changes only', async () => {
  const { tree } = await setup([fakeRepo('/r', { ...DATA, merge: [['c.txt', 18]] })]);
  const roots = tree.getChildren();
  const dividers = roots.filter((n) => n.divider);
  assert.deepEqual(dividers.map((n) => roots[roots.indexOf(n) + 1].label), ['Staged Changes', 'Changes']);
  for (const node of dividers) {
    const row = tree.getTreeItem(node);
    assert.equal(row.label, ''); // the label would be bright
    assert.match(row.description, /^─+$/); // end caps would leave gaps
    assert.equal(row.accessibilityInformation.role, 'separator');
    assert.equal(row.command, undefined);
    assert.equal(row.iconPath, undefined);
    assert.deepEqual(node.children, []);
  }
  assert.equal(new Set(dividers.map((n) => tree.getTreeItem(n).id)).size, 2);
});

test('only selected file and folder rows are marked to show buttons', async () => {
  const { tree, at } = await setup([fakeRepo('/r', DATA)]);
  const row = at('working', 'src/a.js');
  tree.view.select([tree.getChildren()[0], at('working'), at('staged'), row]); // the first is the All row
  assert.deepEqual(state.commands.at(-1), ['setContext', 'explorer2.changes.selected', [tree.getTreeItem(row).contextValue]]);
  assert.match(tree.getTreeItem(row).contextValue, /^working\.file\|/);
});

test('refresh confirms only after Git has finished, even with no changes', async () => {
  const repo = fakeRepo('/r');
  const { tree } = await setup([repo]);
  const finish = repo.status;
  let release;
  repo.status = () => new Promise((resolve) => { release = () => { finish(); resolve(); }; });
  const refresh = tree.refreshNow();
  await new Promise((r) => setTimeout(r, 50));
  assert.match(tree.notice.status.text, /CHANGES 2: refreshing…$/);
  release();
  await refresh;
  assert.match(tree.notice.status.text, /CHANGES 2: refreshed at /);
  assert.equal(tree.notice.status.shown, true);
  assert.equal(tree.view.message, undefined); // nothing above the rows, so they stay put
  tree.dispose();
});

test('refresh says when it failed', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree } = await setup([repo]);
  repo.status = async () => { throw Object.assign(new Error('Failed to execute git'), { stderr: 'fatal: bad index\nmore' }); };
  await tree.refreshNow();
  assert.match(tree.notice.status.text, /refresh failed at .*: fatal: bad index$/);
  // Git's API returns quietly when a check is cancelled. That is not a refresh.
  repo.status = async () => {};
  await assert.rejects(tree.checkStatus(repo, 20), /did not finish/);
  const { tree: empty } = await setup([]);
  await empty.refreshNow();
  assert.match(empty.notice.status.text, /failed.*No Git repository is open/);
});

test('staged and working headers cycle like folders and have distinct icons', async () => {
  const { tree, at } = await setup([fakeRepo('/r', DATA)]);
  tree.folds.collapseAll();
  for (const group of ['staged', 'working']) {
    const node = at(group);
    const item = tree.getTreeItem(node);
    if (group === 'staged') assert.match(item.iconPath.fsPath, /media\/staged\.svg$/);
    else assert.equal(item.iconPath.id, 'edit');
    assert.equal(item.command.command, 'explorer2.cycle');
    assert.deepEqual(item.command.arguments, [tree.viewId, node.key]);
    assert.equal(await tree.folds.click(node), 'opened');
    assert.equal(await tree.folds.click(node), 'expanded');
    assert.ok(tree.below(node).filter(n => !n.file).every(n => tree.folds.open.has(n.key)));
    assert.equal(await tree.folds.click(node), 'collapsed');
    assert.equal(tree.folds.open.size, 0);
  }
});

test('folder clicks open, expand all, collapse all', async () => {
  const { tree, at } = await setup([fakeRepo('/r', DATA)]);
  const steps = [];
  for (let i = 0; i < 3; i++) steps.push(await tree.folds.click(at('working', 'src/')));
  assert.deepEqual(steps, ['opened', 'expanded', 'collapsed']);
});

test('stage and unstage a folder, a file, and both halves of a rename', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree, at } = await setup([repo]);
  await tree.stage([at('working', 'src/'), at('working', 'src/a.js')]);
  await tree.unstage([at('staged', 'new.js')]);
  assert.deepEqual(repo.calls, [['add', '/r/src/deep/b.js', '/r/src/a.js'], ['revert', '/r/new.js', '/r/old.js']]);
});

test('Git is never called with an empty list', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree, at } = await setup([repo]);
  await tree.stage([]);
  await tree.stage([at('staged')]);
  await tree.unstage([at('working')]);
  await tree.discard([at('staged')]);
  assert.deepEqual(repo.calls, []);
});

test('discard asks first and says what is lost', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree, at } = await setup([repo]);
  await tree.discard([at('working')]);
  assert.deepEqual(repo.calls, [], 'cancelled');
  assert.match(state.dialogs[0].options.detail, /2 tracked files will be lost.*1 untracked file will be moved to the Trash/s);
  state.answers = ['Move to Trash'];
  await tree.discard([at('working', 'notes.txt')]);
  assert.deepEqual(repo.calls, [['clean', '/r/notes.txt']]);
  state.settings['git.discardUntrackedChangesToTrash'] = false;
  await tree.discard([at('working', 'notes.txt')]);
  assert.match(state.dialogs.at(-1).options.detail, /deleted permanently/);
});

test('staging a conflict asks first', async () => {
  const repo = fakeRepo('/r', { merge: [['c.txt', 18]] });
  const { tree, at } = await setup([repo]);
  await tree.stage([at('merge')]);
  assert.deepEqual(repo.calls, []);
  state.answers = ['Mark as Resolved'];
  await tree.stage([at('merge')]);
  assert.deepEqual(repo.calls, [['add', '/r/c.txt']]);
});

test('commit hands the message to Git, and cancelling does nothing', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree } = await setup([repo]);
  state.settings['git.useEditorAsCommitInput'] = true; // the default: still ask here
  await tree.commit();
  assert.deepEqual(state.commands, []);
  assert.equal(state.dialogs.length, 1);
  state.answers = ['fix it'];
  await tree.commit();
  assert.equal(repo.inputBox.value, 'fix it');
  assert.deepEqual(state.commands, [['git.commit', repo.rootUri]]);
  // A long message from Source Control is kept whole.
  repo.inputBox.value = 'title\n\nbody';
  state.answers = ['Commit'];
  await tree.commit();
  assert.equal(repo.inputBox.value, 'title\n\nbody');
});

test('diffs compare the right versions', async () => {
  const { tree, at } = await setup([fakeRepo('/r', DATA)]);
  const opened = async (node) => {
    await tree.openChange(node);
    return state.commands.at(-1).filter((a) => a instanceof vscode.Uri).map(String);
  };
  assert.deepEqual(await opened(at('staged', 'src/a.js')), ['git:///r/src/a.js?HEAD', 'git:///r/src/a.js']);
  assert.deepEqual(await opened(at('working', 'src/a.js')), ['git:///r/src/a.js?~', 'file:///r/src/a.js']);
  assert.deepEqual(await opened(at('staged', 'new.js')), ['git:///r/old.js?HEAD', 'git:///r/new.js']);
  assert.deepEqual(await opened(at('working', 'src/deep/b.js')), ['git:///r/src/deep/b.js?HEAD']);
  assert.deepEqual(await opened(at('working', 'notes.txt')), ['file:///r/notes.txt']);
});

test('drag between groups stages and unstages', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree, at } = await setup([repo]);
  const drop = async (node, target) => { const data = new Map(); tree.handleDrag([node], data); await tree.handleDrop(target, data); };
  await drop(at('working', 'notes.txt'), at('staged'));
  await drop(at('staged', 'src/a.js'), at('working', 'src/'));
  await drop(at('working', 'notes.txt'), at('working', 'src/')); // same group: nothing
  assert.deepEqual(repo.calls, [['add', '/r/notes.txt'], ['revert', '/r/src/a.js']]);
});

test('two repositories stay separate', async () => {
  const one = fakeRepo('/one', DATA);
  const two = fakeRepo('/two', DATA);
  const { tree, at } = await setup([one, two]);
  assert.equal(tree.getTreeItem(at('staged', '', '/one')).description, '2 · one');
  await tree.stage([at('working', 'notes.txt', '/one'), at('working', 'notes.txt', '/two')]);
  assert.deepEqual([one.calls, two.calls], [[['add', '/one/notes.txt']], [['add', '/two/notes.txt']]]);
});

test('Changes 2 expands a group without replacing rows or redrawing the tree', async () => {
  const { tree, at } = await setup([fakeRepo('/r', DATA)]);
  const folder = at('working', 'src/');
  const id = tree.getTreeItem(folder).id;
  const redraws = [];
  tree.onDidChangeTreeData(row => redraws.push(row));
  assert.equal(await tree.folds.click(at('working')), 'expanded');
  assert.equal(state.reveals.at(-1)[1].expand, 3);
  assert.equal(tree.getTreeItem(folder).id, id);
  assert.deepEqual(redraws, []);
});

test('Changes resolves Icons 2 by current filename and longest suffix without losing Git colors', async (t) => {
  const { resetIcons } = require('../lib/icons');
  const { tree, at } = await setup([fakeRepo('/r', {
    staged: [['package.json', 3, 'old.js']], working: [['types.d.ts', 5], ['app.JS', 5]],
  })]);
  state.settings['workbench.iconTheme'] = 'icons2';
  state.extensions['local.icons2'] = { extensionPath: require('path').resolve(__dirname, '../../icons2') };
  resetIcons();
  t.after(resetIcons);
  const row = tree.getTreeItem(at('staged', 'package.json'));
  assert.match(row.iconPath.fsPath, /nodejs\.svg$/);
  assert.ok(changeColors.provideFileDecoration(row.resourceUri));
  assert.match(tree.getTreeItem(at('working', 'types.d.ts')).iconPath.fsPath, /typescript-def\.svg$/);
  assert.match(tree.getTreeItem(at('working', 'app.JS')).iconPath.fsPath, /javascript\.svg$/);
  state.settings['workbench.iconTheme'] = 'other';
  assert.equal(tree.getTreeItem(at('working', 'app.JS')).iconPath, undefined);
});
