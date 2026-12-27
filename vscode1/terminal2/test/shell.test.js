const { test } = require('node:test');
const assert = require('node:assert/strict');
const { join } = require('node:path');
const Module = require('node:module');

// Exercise the editor's actual PTY, substituting only its view API.
test('run in the workspace, resize and restart', { timeout: 12000 }, async (t) => {
  let provider, send, dispose, finish;
  const folder = { uri: { scheme: 'file', fsPath: process.cwd() } };
  const api = {
    env: { appRoot: process.env.TEST_EDITOR_ROOT || '/Applications/RSCode.app/Contents/Resources/app' },
    workspace: { workspaceFolders: [folder] },
    Uri: { joinPath: join },
    window: { registerWebviewViewProvider(id, value) { provider = value; } }
  };
  const original = Module.prototype.require;
  t.mock.method(Module.prototype, 'require', function (id) {
    return id === 'vscode' ? api : original.call(this, id);
  });
  require('../extension').activate({ extensionUri: process.cwd(), subscriptions: [] });
  let output = '', started;
  provider.resolveWebviewView({
    onDidDispose(fn) { dispose = fn; },
    webview: {
      asWebviewUri: path => path,
      onDidReceiveMessage(fn) { send = fn; return { dispose() {} }; },
      postMessage({ type, data }) {
        if (type === 'exit') finish(data);
        else {
          output += data;
          started();
        }
      }
    }
  });
  try {
    for (const cols of [48, 72]) {
      output = '';
      const done = new Promise(resolve => { finish = resolve; });
      // Wait for the login shell before resizing the new PTY.
      const ready = new Promise(resolve => { started = resolve; });
      send({ type: 'start', cols: 80, rows: 24 });
      await Promise.race([ready, done.then(reason => { throw new Error(reason); })]);
      send({ type: 'resize', cols, rows: 30 });
      send({ type: 'input', data: 'pwd; stty size; exit 0\r' });
      assert.equal(await done, 'Shell exited (0).');
      assert.ok(output.includes(process.cwd()), output);
      assert.ok(output.includes(`30 ${cols}`), output);
    }
  } finally {
    dispose();
  }
});
