const { vscode, state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { isShownInBrowser, openInBrowser } = require('../lib/browser');

function setup(t, names) {
  reset();
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'explorer2-browser-'));
  t.after(() => fs.rmSync(root, { recursive: true }));
  const calls = [];
  const exec = async (file, args) => { calls.push([path.basename(file), ...args]); return { stdout: '/Applications/Some Browser.app\n' }; };
  const uris = names.map((name) => { fs.writeFileSync(path.join(root, name), ''); return vscode.Uri.file(path.join(root, name)); });
  return { root, calls, uris, exec };
}

test('only what a browser can show, and only on this computer', () => {
  const shown = (name) => isShownInBrowser(vscode.Uri.file(`/a/${name}`));
  assert.deepEqual(['a.html', 'A.HTM', 'b.svg', 'c.pdf', 'd.PNG', 'e.webp'].map(shown), Array(6).fill(true));
  assert.deepEqual(['a.js', 'html', 'b.html.txt', '.svg'].map(shown), Array(4).fill(false));
  assert.equal(isShownInBrowser(new vscode.Uri('vscode-remote', '/a/a.html')), false);
});

test('files go to the default browser as plain paths, all in one go', async (t) => {
  const { calls, uris, exec } = setup(t, ['a b#1 100%?é.html', "it's.pdf"]);
  await openInBrowser(uris, { platform: 'darwin', exec });
  assert.deepEqual(calls.at(-1), ['open', '-a', '/Applications/Some Browser.app', ...uris.map((u) => u.fsPath)]);
});

test('too many files, or one that is gone, opens nothing', async (t) => {
  const { root, calls, uris, exec } = setup(t, Array.from({ length: 11 }, (_, i) => `${i}.html`));
  const options = { platform: 'darwin', exec };
  await assert.rejects(openInBrowser(uris, options), /up to 10 files at a time\. 11 are selected/);
  await assert.rejects(openInBrowser([uris[0], vscode.Uri.file(`${root}/gone.html`)], options), /“gone\.html” is not on the disk/);
  await openInBrowser([], options);
  assert.deepEqual(calls, []);
  await openInBrowser(uris.slice(0, 10), options);
  assert.equal(calls.length, 2);
});

test('elsewhere VS Code opens them', async (t) => {
  const { calls, uris, exec } = setup(t, ['a.html', 'b.svg']);
  await openInBrowser(uris, { platform: 'linux', exec });
  assert.deepEqual([calls, state.external], [[], uris]);
});
