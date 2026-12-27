const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const { open } = require('./fake-page');
const { ChangesTree } = require('../lib/changes');
const { WebTree } = require('../lib/webtree');
const { GLYPHS } = require('../media/glyphs');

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
    git: { path: 'git' },
    repositories: repos,
    onDidOpenRepository: () => ({ dispose() {} }), onDidCloseRepository: () => ({ dispose() {} }),
    toGitUri: (uri, ref) => uri.with({ scheme: 'git', query: ref }),
  };
  state.extensions['vscode.git'] = { activate: async () => ({ enabled: true, getAPI: () => api }) };
  WebTree.all.clear();
  const tree = new ChangesTree('explorer2.changes', { get: (k) => saved[k], update: async (k, v) => { saved[k] = v; } });
  await tree.connect();
  const page = open(tree);
  await page.send({ type: 'ready' });
  state.commands = [];
  const at = (group, file = '', root = '/r') => tree.nodes.get(`${root}|${group}${file && `|${file}`}`);
  const row = (group, file, root) => page.last('rows').rows.find((r) => r.key === at(group, file, root).key);
  /** Git reports again: the lists are replaced and the page is redrawn. */
  const report = async (repo, lists) => {
    Object.assign(repo.state, fakeRepo(repo.rootUri.path, lists).state, { onDidChange: repo.state.onDidChange });
    tree.build();
    await tree.view.queue;
  };
  return { tree, page, row, report, at, saved, labels: () => tree.getChildren().filter((n) => n.isGroup).map((n) => n.label) };
}

test('groups, folders, counts, status letters and colors', async () => {
  const { tree, at, row, labels } = await setup([fakeRepo('/r', DATA)]);
  assert.deepEqual(labels(), ['Staged Changes', 'Changes']);
  assert.deepEqual(at('working').children.map((n) => n.label), ['src', 'notes.txt']);
  const letter = (node) => tree.getTreeItem(node).description;
  assert.deepEqual([at('staged', 'new.js'), at('working', 'src/deep/b.js'), at('working', 'notes.txt')].map(letter), ['R ← old.js', 'D', 'U']);
  assert.deepEqual([row('staged', 'new.js').detail, row('staged', 'new.js').color], ['R ← old.js', 'renamed']);
  assert.deepEqual([row('working', 'notes.txt').color, row('staged').detail], ['untracked', '2']);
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

test('dividers are above Staged Changes and Changes only, and nothing can be done to them', async () => {
  const { page } = await setup([fakeRepo('/r', { ...DATA, merge: [['c.txt', 18]] })]);
  const { rows } = page.last('rows');
  const dividers = rows.filter((r) => r.divider);
  assert.deepEqual(dividers.map((r) => rows[rows.indexOf(r) + 1].label), ['Staged Changes', 'Changes']);
  for (const divider of dividers) assert.deepEqual([divider.skip, divider.draggable, divider.buttons], [true, undefined, undefined]);
  assert.equal(new Set(dividers.map((r) => r.key)).size, 2);
});

test('each row has its buttons, and Open File is only for selected files', async () => {
  const { tree, page, row } = await setup([fakeRepo('/r', { ...DATA, merge: [['c.txt', 18]] })]);
  state.settings['revealChangedFile.showOnFolders'] = true;
  assert.deepEqual(row('working', 'src/a.js')?.buttons, undefined); // src is closed
  await page.send({ type: 'toggle', key: row('working', 'src/').key, open: true });
  assert.deepEqual(row('working', 'src/a.js').buttons, ['reveal', 'openFile', 'discard', 'stage']);
  assert.deepEqual(row('working', 'src/').buttons, ['reveal', 'discard', 'stage']);
  assert.deepEqual(row('working').buttons, ['discard', 'stage']);
  assert.deepEqual(row('staged').buttons, ['unstage']);
  assert.deepEqual(row('staged', 'new.js').buttons, ['reveal', 'openFile', 'unstage']);
  assert.deepEqual(row('merge', 'c.txt').buttons, ['reveal', 'openFile', 'stage']);
  const { actions } = page.last('rows');
  assert.deepEqual(Object.keys(actions).filter((id) => actions[id].selected), ['openFile']);
  for (const { icon } of Object.values(actions)) assert.ok(GLYPHS[icon], icon);
  for (const { glyph } of page.last('rows').rows) if (glyph) assert.ok(GLYPHS[glyph], glyph);
  state.settings['revealChangedFile.showOnFolders'] = false;
  state.settings['revealChangedFile.icon'] = 'target';
  tree.refresh();
  await tree.view.queue;
  assert.deepEqual(row('working', 'src/').buttons, ['discard', 'stage']);
  assert.equal(page.last('rows').actions.reveal.icon, 'target');
});

test('a button acts on its row, or on the selection it is part of', async () => {
  const { page, row, at } = await setup([fakeRepo('/r', DATA)]);
  const notes = row('working', 'notes.txt').key;
  const src = row('working', 'src/').key;
  await page.send({ type: 'action', id: 'stage', key: notes, keys: [notes, src] });
  assert.deepEqual(state.commands.at(-1), ['explorer2.stage', at('working', 'notes.txt'), [at('working', 'notes.txt'), at('working', 'src/')]]);
  await page.send({ type: 'action', id: 'reveal', key: notes, keys: [notes] });
  assert.deepEqual(state.commands.at(-1).slice(0, 2), ['revealChangedFile.revealInExplorer', at('working', 'notes.txt')]);
  const before = state.commands.length;
  await page.send({ type: 'action', id: 'discard', key: 'gone', keys: ['gone', notes] });
  assert.equal(state.commands.length, before);
  assert.match(state.errors[0], /no longer there/);
});

test('refresh confirms only after Git has finished, even with no changes', async () => {
  const repo = fakeRepo('/r');
  const { tree } = await setup([repo]);
  const finish = repo.status;
  let release;
  repo.status = () => new Promise((resolve) => { release = () => { finish(); resolve(); }; });
  const refresh = tree.refreshNow();
  await new Promise((r) => setTimeout(r, 50));
  assert.ok(tree.notice.status.text.endsWith(require('../lib/labels').changesTitle + ': refreshing…'));
  release();
  await refresh;
  assert.ok(tree.notice.status.text.includes(require('../lib/labels').changesTitle + ': refreshed at '));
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

test('discard reaches only the rows that were shown, however the list changes meanwhile', async (t) => {
  const { activate } = require('../extension');
  const repo = fakeRepo('/r', { working: [['a.txt', 5], ['b.txt', 5], ['c.txt', 5]] });
  const { report, tree } = await setup([repo]);
  const context = { subscriptions: [], workspaceState: { get() {}, async update() {} } };
  await activate(context);
  t.after(() => context.subscriptions.forEach((d) => d.dispose()));
  const discard = state.registered['explorer2.discard'];
  const view = [...WebTree.all].find((v) => v.viewId === 'explorer2.changesBar');
  const page = open({ view });
  await page.send({ type: 'ready' });
  const key = (name) => page.key(name);
  const [a, b, c] = ['a.txt', 'b.txt', 'c.txt'].map(key);
  const relist = async (working) => { await report(repo, { working }); view.provider.build(); await view.queue; };
  // The menu opened with a and b selected. Then a was staged elsewhere and the
  // user's selection moved to c: only b is left of what the menu was for.
  const menu = { explorer2View: 'explorer2.changesBar', explorer2Key: b, explorer2Keys: [a, b] };
  await relist([['b.txt', 5], ['c.txt', 5], ['d.txt', 5]]);
  await page.send({ type: 'state', selected: [b, c], focus: c });
  state.answers = ['Discard'];
  await discard(menu);
  assert.match(state.dialogs.at(-1).message, /“b\.txt”/);
  assert.deepEqual(repo.calls, [['clean', '/r/b.txt']]);
  // The row itself is gone: nothing happens to the one that took its place.
  await relist([['c.txt', 5], ['d.txt', 5]]);
  await discard({ ...menu, explorer2Keys: [b] });
  assert.match(state.errors.at(-1), /no longer there/);
  // The list changes while the question is open.
  const file = tree.nodes.get(c);
  state.answers = [async () => { await report(repo, { working: [['c.txt', 7], ['d.txt', 5]] }); return 'Discard'; }];
  await assert.rejects(tree.discard([file]), /nothing was discarded/);
  state.answers = [async () => { await report(repo, { working: [['c.txt', 7], ['d.txt', 5], ['e.txt', 5]] }); return 'Move to Trash'; }];
  await tree.discard([tree.nodes.get(c)]); // others came, this one is as it was
  assert.deepEqual(repo.calls.slice(1), [['clean', '/r/c.txt']]);
});

test('a refresh moving one selected file to staged cancels the entire discard', async () => {
  const repo = fakeRepo('/r', { working: [['a.txt', 5], ['b.txt', 5]] });
  const { tree, at, report } = await setup([repo]);
  state.answers = [async () => {
    await report(repo, { staged: [['b.txt', 0]], working: [['a.txt', 5], ['new.txt', 5]] });
    return 'Discard';
  }];
  await assert.rejects(tree.discard([at('working', 'a.txt'), at('working', 'b.txt')]), /nothing was discarded/);
  assert.deepEqual(repo.calls, []);
});

test('a folder that gets a new file while the question is open keeps that file', async () => {
  const repo = fakeRepo('/r', { working: [['src/a.js', 5]] });
  const { tree, at, report } = await setup([repo]);
  state.answers = [async () => { await report(repo, { working: [['src/a.js', 5], ['src/new.js', 7]] }); return 'Discard'; }];
  await tree.discard([at('working', 'src/')]);
  assert.deepEqual(repo.calls, [['clean', '/r/src/a.js']]);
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

test('rows go between the two copies of the view, but not to or from other places', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree, page, row, at } = await setup([repo]);
  const other = new ChangesTree('explorer2.changesBar', { get() {}, async update() {} });
  await other.connect();
  const second = open(other);
  await second.send({ type: 'ready' });
  await page.send({ type: 'drag', keys: [row('working', 'notes.txt').key], text: '/r/notes.txt' });
  assert.equal(second.last('visiting').text, '/r/notes.txt');
  await second.send({ type: 'drop', target: at('staged').key, visiting: true });
  assert.deepEqual(repo.calls, [['add', '/r/notes.txt']]);
  await page.send({ type: 'dragend' });
  const files = { takesFrom: ChangesTree.prototype.takesFrom };
  assert.equal(files.takesFrom({}), false);
  assert.deepEqual([page.last('rows').drops, page.last('rows').outside], ['groups', undefined]);
  assert.deepEqual(['staged', 'working'].map((g) => row(g).takesDrops), [true, true]);
  tree.dispose();
  other.dispose();
});

test('deleted files have no path to drag out and nothing to open in a browser', async () => {
  const { tree, at } = await setup([fakeRepo('/r', {
    staged: [['gone.html', 2], ['later.html', 0], ['ok.html', 0]],
    working: [['later.html', 6], ['old/x.svg', 6], ['page.html', 5], ['a.js', 5]],
    untracked: [['new.png', 7]],
  })]);
  const seen = (group, file) => { const { path, browser } = tree.getTreeItem(at(group, file)).row; return [path, browser]; };
  assert.deepEqual(seen('staged', 'gone.html'), [undefined, false]);
  assert.deepEqual(seen('staged', 'later.html'), [undefined, false]); // staged, then deleted
  assert.deepEqual(seen('working', 'later.html'), [undefined, false]);
  assert.deepEqual(seen('working', 'old/'), [undefined, false]); // nothing left in it
  assert.deepEqual(seen('staged', 'ok.html'), ['/r/ok.html', true]);
  assert.deepEqual(seen('working', 'page.html'), ['/r/page.html', true]);
  assert.deepEqual(seen('working', 'a.js'), ['/r/a.js', false]);
  assert.deepEqual(seen('untracked', 'new.png'), ['/r/new.png', true]);
  const data = new Map();
  tree.handleDrag([at('staged', 'gone.html'), at('working', 'page.html')], data);
  assert.equal(data.get('text/uri-list').value, 'file:///r/page.html');
});

test('a double-click or Enter keeps the diff open', async () => {
  const { page, tree, row } = await setup([fakeRepo('/r', DATA)]);
  await page.send({ type: 'run', key: row('staged', 'new.js').key, pin: true });
  assert.deepEqual(state.commands.at(-1).slice(0, 1), ['explorer2.openChange']);
  const [, , key, options] = state.commands.at(-1);
  await tree.openChange(tree.nodes.get(key), options);
  assert.deepEqual(state.commands.at(-1).at(-1), { preview: false, preserveFocus: false });
});

test('the selected filter button stays selected, and messages reach the page', async () => {
  const { tree, page } = await setup([fakeRepo('/r', DATA)]);
  await page.send({ type: 'state', selected: ['filter|staged'], focus: 'filter|staged' });
  await tree.show('staged');
  await tree.view.queue;
  assert.deepEqual(tree.view.selection.map((n) => n.key), ['filter|staged']);
  const { page: none } = await setup([]);
  assert.equal(none.last('rows').message, 'No Git repository is open.');
  assert.equal(none.last('rows').rows.length, 0);
});

test('two repositories stay separate', async () => {
  const one = fakeRepo('/one', DATA);
  const two = fakeRepo('/two', DATA);
  const { tree, at } = await setup([one, two]);
  assert.equal(tree.getTreeItem(at('staged', '', '/one')).description, '2 · one');
  await tree.stage([at('working', 'notes.txt', '/one'), at('working', 'notes.txt', '/two')]);
  assert.deepEqual([one.calls, two.calls], [[['add', '/one/notes.txt']], [['add', '/two/notes.txt']]]);
});

test('Changes 2 expands a group in one go', async () => {
  const { tree, page, at } = await setup([fakeRepo('/r', DATA)]);
  const folder = at('working', 'src/');
  assert.equal(await tree.folds.click(at('working')), 'expanded');
  assert.ok(tree.folds.open.has(folder.key));
  assert.ok(page.last('rows').rows.some((r) => r.label === 'b.js'));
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
  assert.equal(row.row.color, 'renamed');
  assert.match(tree.getTreeItem(at('working', 'types.d.ts')).iconPath.fsPath, /typescript-def\.svg$/);
  assert.match(tree.getTreeItem(at('working', 'app.JS')).iconPath.fsPath, /javascript\.svg$/);
  state.settings['workbench.iconTheme'] = 'other';
  assert.equal(tree.getTreeItem(at('working', 'app.JS')).iconPath, undefined);
});

test('a retained Changes view catches up with Git and the reveal settings in one snapshot', async () => {
  const repo = fakeRepo('/r', DATA);
  const { tree, page, report } = await setup([repo]);
  const key = page.key('notes.txt');
  await page.send({ type: 'state', selected: [key], focus: key });
  page.messages.length = 0;
  page.setVisible(false);
  await report(repo, { staged: [['notes.txt', 0]] });
  await report(repo, { working: [['deleted.js', 6]], staged: [['final.js', 0]] });
  state.settings['revealChangedFile.icon'] = 'location';
  tree.refresh();
  await tree.view.queue;
  assert.deepEqual(page.messages, []);
  page.setVisible(true);
  await tree.view.queue;
  assert.equal(page.messages.length, 1);
  assert.equal(page.last('rows').actions.reveal.icon, 'location');
  assert.ok(page.labels().includes('final.js'));
  assert.ok(!page.labels().includes('notes.txt'));
  assert.equal(page.last('rows').rows.find((row) => row.label === 'deleted.js').path, undefined);
  assert.deepEqual(tree.view.selection, []);
  tree.dispose();
});
