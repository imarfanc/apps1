const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const { startup, activate } = require('../extension');
const { currentPath, remember, recents, readHistory, setPinned } = require('../history');
const { render, displayPath } = require('../page');
const { settings } = require('../groups');

const folder = { uri: { scheme: 'file', fsPath: '/tmp/repo #1' } };
const stock = { label: 'Welcome', isActive: true };

test('only replace a lone, clean, unpinned stock Welcome in an empty window', () => {
  assert.ok(startup({}, [{ tabs: [] }]));
  assert.ok(startup({}, [{ tabs: [stock] }]));
  for (const changes of [{ input: {} }, { isDirty: true }, { isPinned: true },
    { isActive: false }, { label: 'Welcome 2' }]) {
    assert.ok(!startup({}, [{ tabs: [{ ...stock, ...changes }] }]));
  }
  assert.ok(!startup({}, [{ tabs: [stock, {}] }]));
  assert.ok(!startup({}, [{ tabs: [] }, { tabs: [] }]));
  assert.ok(!startup({ workspaceFolders: [folder] }, [{ tabs: [] }]));
  assert.ok(!startup({ workspaceFile: {} }, [{ tabs: [] }]));
});

test('track a saved workspace as one entry and skip remote and unsaved windows', () => {
  const workspaceFolders = [folder];
  assert.equal(currentPath({ workspaceFolders }), '/tmp/repo #1');
  const workspaceFile = { scheme: 'file', fsPath: '/tmp/example.code-workspace' };
  assert.equal(currentPath({ workspaceFile, workspaceFolders }), workspaceFile.fsPath);
  assert.equal(currentPath({ workspaceFile: { scheme: 'untitled' }, workspaceFolders }), undefined);
  assert.equal(currentPath({ workspaceFolders: [{ uri: { scheme: 'vscode-remote' } }] }), undefined);
  assert.equal(currentPath({}), undefined);
});

async function storage(t) {
  const directory = await fs.mkdtemp(path.join(__dirname, 'welcome-'));
  t.after(() => fs.rm(directory, { recursive: true, force: true }));
  return directory;
}

test('concurrent writes persist, reopening moves a path first, corrupt records are ignored', async t => {
  const dir = await storage(t);
  assert.deepEqual(await recents(dir), []);
  const paths = ['/a/repo', '/b/repo', '/c.code-workspace'];
  await Promise.all(paths.map((target, i) => remember(dir, target, 100 + i)));
  await fs.writeFile(path.join(dir, 'a'.repeat(64)), '{');
  await remember(dir, paths[0], 200);
  const entries = await recents(dir);
  assert.deepEqual(entries[0], { target: paths[0], stamp: 200 });
  assert.deepEqual(entries.map(item => item.target).sort(), paths);
});

test('pin markers survive fresh reads without rewriting legacy history or racing an open', async t => {
  const dir = await storage(t);
  const recent = path.join(dir, 'recents');
  const pins = path.join(dir, 'pins');
  const target = '/test/project.code-workspace';
  const original = JSON.stringify({ target, stamp: 42 });
  const file = path.join(recent, require('node:crypto').createHash('sha256').update(target).digest('hex'));
  await fs.mkdir(recent);
  await fs.writeFile(file, original);
  await setPinned(pins, target, true);
  assert.equal(await fs.readFile(file, 'utf8'), original);
  assert.deepEqual(await readHistory(dir), [{ target, stamp: 42, pinned: true }]);
  await setPinned(pins, target, false);
  assert.equal(await fs.readFile(file, 'utf8'), original);
  await Promise.all([remember(recent, target, 123), setPinned(pins, target, true)]);
  assert.deepEqual(await readHistory(dir), [{ target, stamp: 123, pinned: true }]);
  await setPinned(pins, target, false);
  await setPinned(pins, target, false);
  assert.deepEqual(await readHistory(dir), [{ target, stamp: 123, pinned: false }]);
});

test('shorten only the exact home directory and its descendants', () => {
  const home = '/Users/example';
  assert.equal(displayPath(home, home), '~');
  assert.equal(displayPath(home + '/Documents/test', home), '~/Documents/test');
  for (const target of ['/Users/example2/test', '/tmp/Users/example', '/Users/Example/a', '/']) {
    assert.equal(displayPath(target, home), target);
  }
  assert.equal(displayPath(home, ''), home);
});

test('escape settings and paths, with separate labelled keyboard buttons and strict CSP', () => {
  const bad = '"><script>bad</script>&';
  const options = settings({ get: key => key.endsWith('Title') || key === 'fontFamily' ? bad : undefined });
  const html = render({ pinned: ['/a'], groups: [{ label: bad, paths: ['/tmp/' + bad] }] }, options);
  assert.match(html, /default-src 'none'; style-src 'nonce-([a-f0-9]+)'; script-src 'nonce-\1'/);
  assert.doesNotMatch(html, /<script>bad|unsafe-inline/);
  assert.match(html, /font-family: "Avenir Next"/);
  assert.match(html, /<h1>&quot;&gt;&lt;script&gt;/);
  assert.match(html, /<h3>&quot;&gt;&lt;script&gt;/);
  assert.match(html, /title="\/tmp\/&quot;&gt;&lt;script&gt;/);
  assert.match(html, /aria-label="Pin \/tmp\//);
  assert.match(html, /aria-label="Unpin \/a"/);
  assert.equal(html.match(/<button/g).length, 6);
  assert.doesNotMatch(html, /<button[^>]*>(?:(?!<\/button>)[\s\S])*<button/);
});

async function openWindow(t, dir, config = {}) {
  const calls = [];
  const events = {};
  const noop = () => {};
  const panel = {
    visible: true,
    webview: { onDidReceiveMessage: fn => { events.receive = fn; } },
    onDidDispose: fn => { events.dispose = fn; },
    onDidChangeViewState: fn => { events.view = fn; }
  };
  const api = {
    workspace: {
      onDidChangeWorkspaceFolders: noop, getConfiguration: () => ({ get: key => config[key] }),
      onDidChangeConfiguration: fn => { events.configure = fn; }
    },
    commands: { registerCommand: noop, executeCommand: (...args) => calls.push(args) },
    Uri: { file: fsPath => ({ fsPath }) }, ViewColumn: { Active: 1 },
    window: {
      onDidChangeWindowState: fn => { events.focus = fn; }, tabGroups: { all: [{ tabs: [] }] },
      createWebviewPanel(type, title) {
        assert.equal(title, require('../package.json').contributes.commands[0].category);
        return panel;
      }
    }
  };
  const Module = require('node:module');
  const original = Module.prototype.require;
  const mock = t.mock.method(Module.prototype, 'require', function (id) {
    return id === 'vscode' ? api : original.call(this, id);
  });
  await activate({ subscriptions: [], globalStorageUri: { fsPath: dir } });
  mock.mock.restore();
  t.after(events.dispose);
  return { calls, ...events, panel, html: () => panel.webview.html };
}

test('only displayed paths can be opened or pinned, settings update immediately', async t => {
  const dir = await storage(t);
  const recent = path.join(dir, 'recents');
  const target = folder.uri.fsPath;
  await remember(recent, target, 100);
  await remember(recent, '/hidden', 50);
  const config = { maxRecents: 1 };
  const { calls, receive, configure, html } = await openWindow(t, dir, config);
  await receive('open');
  await receive('settings');
  for (const path of ['/unknown', '/hidden', null]) {
    await receive({ action: 'open', path });
    await receive({ action: 'pin', path });
  }
  assert.deepEqual(await fs.readdir(dir), ['recents']);
  await receive({ action: 'open', path: target });
  assert.deepEqual(calls, [['workbench.action.files.openFolder'],
    ['workbench.action.openSettings', '@ext:local.welcome'], ['vscode.openFolder', { fsPath: target }]]);
  await receive({ action: 'pin', path: target });
  assert.match(html(), /aria-label="Unpin \/tmp\/repo #1"/);
  assert.match(html(), /\/hidden/);
  Object.assign(config, { showPinned: false, pageTitle: 'Projects', fontSize: 18, pageWidth: 680 });
  configure({ affectsConfiguration: key => key === 'welcome2' });
  assert.doesNotMatch(html(), /repo #1/);
  assert.match(html(), /<h1>Projects<\/h1>/);
  assert.match(html(), /font-size: 18px/);
  assert.match(html(), /max-width: 680px/);
  await receive({ action: 'unpin', path: target });
  assert.equal((await readHistory(dir))[0].pinned, true);
});

test('other windows pick up pins on focus and visibility changes', async t => {
  const dir = await storage(t);
  const target = '/example/workspace.code-workspace';
  await remember(path.join(dir, 'recents'), target, 100);
  const first = await openWindow(t, dir);
  const second = await openWindow(t, dir);
  await first.receive({ action: 'pin', path: target });
  await second.focus({ focused: true });
  assert.match(second.html(), /aria-label="Unpin /);
  await second.receive({ action: 'unpin', path: target });
  await first.view();
  assert.doesNotMatch(first.html(), /aria-label="Unpin /);
});

test('visible pages regroup on expiry and clock jumps, hidden pages catch up on reveal', async t => {
  const dir = await storage(t);
  const now = new Date(2026, 5, 14, 23, 59, 55).getTime();
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now });
  await remember(path.join(dir, 'recents'), '/project', now - 1799000);
  const win = await openWindow(t, dir);
  assert.match(win.html(), /Last half hour/);
  t.mock.timers.tick(1000);
  assert.match(win.html(), /<h3>Today/);
  t.mock.timers.tick(4000);
  assert.match(win.html(), /<h3>Yesterday/);
  const realTime = Date.now;
  t.mock.method(Date, 'now', () => realTime() - 65000);
  t.mock.timers.tick(30000);
  assert.match(win.html(), /Last half hour/);
  win.panel.visible = false;
  win.view();
  t.mock.timers.tick(86400000);
  assert.match(win.html(), /Last half hour/);
  win.panel.visible = true;
  await win.view();
  assert.match(win.html(), /<h3>Yesterday/);
});
