import { test, mock, expect } from 'bun:test';
import { join } from 'node:path';

// Exercise the actual RSCode PTY, substituting only the editor's view API.
test('run in the workspace, resize and restart', async () => {
  let provider, send, dispose, finish;
  const folder = { uri: { scheme: 'file', fsPath: process.cwd() } };
  mock.module('vscode', () => ({
    env: { appRoot: '/Applications/RSCode.app/Contents/Resources/app' },
    workspace: { workspaceFolders: [folder] },
    Uri: { joinPath: join },
    window: { registerWebviewViewProvider(id, value) { provider = value; } }
  }));
  require('../extension').activate({ extensionUri: process.cwd(), subscriptions: [] });
  let output = '';
  provider.resolveWebviewView({
    onDidDispose(fn) { dispose = fn; },
    webview: {
      asWebviewUri: path => path,
      onDidReceiveMessage(fn) { send = fn; return { dispose() {} }; },
      postMessage({ type, data }) {
        if (type === 'exit') finish(data);
        else output += data;
      }
    }
  });
  try {
    for (const cols of [48, 72]) {
      output = '';
      const done = new Promise(resolve => { finish = resolve; });
      send({ type: 'start', cols: 80, rows: 24 });
      send({ type: 'resize', cols, rows: 30 });
      send({ type: 'input', data: 'pwd; stty size; exit 0\r' });
      expect(await done).toBe('Shell exited (0).');
      expect(output).toContain(process.cwd());
      expect(output).toContain(`30 ${cols}`);
    }
  } finally {
    dispose();
  }
});
