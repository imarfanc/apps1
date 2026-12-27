const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const os = require('node:os');
const { startup, render, activate } = require('../extension');
const { currentPath, remember, recents } = require('../history');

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

test('concurrent writes persist, reopening moves a path first, corrupt records are ignored', async t => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'welcome-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  assert.deepEqual(await recents(dir), []);
  const paths = ['/a/repo', '/b/repo', '/c.code-workspace'];
  await Promise.all(paths.map(target => remember(dir, target)));
  await fs.writeFile(path.join(dir, 'a'.repeat(64)), '{');
  await new Promise(resolve => setTimeout(resolve, 10));
  await remember(dir, paths[0]);
  const entries = await recents(dir);
  assert.equal(entries[0], paths[0]);
  assert.deepEqual(entries.sort(), paths);
});

test('escape paths in native keyboard buttons and restrict script execution', () => {
  const html = render(['/tmp/"><script>bad</script>&']);
  assert.match(html, /default-src 'none'/);
  assert.doesNotMatch(html, /<script>bad/);
  assert.match(html, /&quot;&gt;&lt;script&gt;/);
  assert.equal(html.match(/<button/g).length, 2);
});

test('dispatch the native menu command and only known recent paths', async t => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'welcome-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const calls = [];
  let receive;
  const noop = () => {};
  const api = {
    workspace: { onDidChangeWorkspaceFolders: noop },
    commands: { registerCommand: noop, executeCommand: (...args) => calls.push(args) },
    Uri: { file: fsPath => ({ fsPath }) }, ViewColumn: { Active: 1 },
    window: {
      onDidChangeWindowState: noop, tabGroups: { all: [{ tabs: [] }] },
      createWebviewPanel(type, title) {
        assert.equal(title, require('../package.json').contributes.commands[0].category);
        return { webview: { onDidReceiveMessage: fn => { receive = fn; } },
          onDidDispose: noop, onDidChangeViewState: noop };
      }
    }
  };
  const Module = require('node:module');
  const original = Module.prototype.require;
  t.mock.method(Module.prototype, 'require', function (id) {
    return id === 'vscode' ? api : original.call(this, id);
  });
  await remember(path.join(dir, 'recents'), folder.uri.fsPath);
  await activate({ subscriptions: [], globalStorageUri: { fsPath: dir } });
  await receive('open');
  await receive('/unknown');
  await receive(folder.uri.fsPath);
  assert.deepEqual(calls, [['workbench.action.files.openFolder'],
    ['vscode.openFolder', { fsPath: folder.uri.fsPath }]]);
});
