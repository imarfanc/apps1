// Run with playwright-core on NODE_PATH and Chrome available. Pass a VSIX to
// measure that build, or omit it to measure this checkout. No editor/profile used.
const { chromium } = require('playwright-core');
const { execFileSync } = require('node:child_process');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { vscode, reset } = require('../test/fake-vscode');

async function run(temp, browser) {
  let source = path.resolve(__dirname, '..');
  if (process.argv[2]) {
    execFileSync('unzip', ['-q', process.argv[2], '-d', temp]);
    source = path.join(temp, 'extension');
  }
  const { FilesTree } = require(path.join(source, 'lib/files'));
  const { ChangesTree } = require(path.join(source, 'lib/changes'));
  const root = path.join(temp, 'workspace');
  fs.mkdirSync(root);
  const files = Array.from({ length: 1000 }, (_, i) => path.join(root, 'file-' + i + '.js'));
  files.forEach((name) => fs.writeFileSync(name, ''));
  reset([root]);
  const retained = new Set();
  vscode.window.registerWebviewViewProvider = (id, provider, options) => {
    if (options?.webviewOptions?.retainContextWhenHidden) retained.add(id);
    return { dispose() {} };
  };
  const page = await browser.newPage({ viewport: { width: 400, height: 800 } });
  const errors = [];
  page.on('pageerror', (error) => errors.push(error.message));
  const host = path.join(temp, 'host.html');
  fs.writeFileSync(host, '<style>iframe{width:360px;height:740px;border:0}</style>');
  await page.goto(pathToFileURL(host).href);

  // Use the actual page and host. Model the workbench hiding retained frames
  // and unloading other documents. Flush posted messages and force layout.
  let current;
  function mount(tree) {
    const id = tree.viewId;
    const visibility = new vscode.EventEmitter();
    const messages = [];
    let loaded = false;
    let receive;
    const webview = {
      cspSource: 'file:', asWebviewUri: (uri) => pathToFileURL(uri.fsPath),
      onDidReceiveMessage(fn) { receive = fn; },
      postMessage(message) { messages.push(message); },
    };
    const view = { webview, visible: false, onDidChangeVisibility: visibility.event, onDidDispose() {}, show() {} };
    return {
      async show() {
        if (current === this) return;
        if (current) current.hide();
        current = this;
        view.visible = true;
        if (!webview.html) tree.view.resolveWebviewView(view);
        else visibility.fire();
        const html = loaded ? undefined : webview.html;
        await page.evaluate(({ id, html }) => {
          for (const frame of document.querySelectorAll('iframe')) frame.hidden = true;
          let frame = document.getElementById(id);
          if (!html) { frame.hidden = false; return; }
          frame?.remove();
          frame = document.createElement('iframe');
          frame.id = id;
          const ready = new Promise((resolve, reject) => {
            const timer = setTimeout(() => reject(new Error('Tree did not become ready')), 5000);
            window.ready = () => { clearTimeout(timer); resolve(); };
          });
          const nonce = html.match(/nonce="([^"]+)"/)[1];
          frame.srcdoc = html.replace('<head>', '<head><script nonce="' + nonce + '">' +
            'window.acquireVsCodeApi=()=>({getState(){},setState(){},postMessage(m){if(m.type==="ready")parent.ready()}})</script>');
          document.body.append(frame);
          return ready;
        }, { id, html });
        if (html) {
          // Messages sent to a discarded document are not delivered to its replacement.
          messages.length = 0;
          await receive({ type: 'ready' });
        }
        loaded = true;
        await tree.view.queue;
      },
      hide() {
        view.visible = false;
        visibility.fire();
        if (!retained.has(id)) loaded = false;
      },
      async layout() {
        const batches = messages.filter((m) => m.type === 'rows').length;
        const result = await page.evaluate(({ id, batch }) => {
          const win = document.getElementById(id).contentWindow;
          for (const data of JSON.parse(batch)) win.dispatchEvent(new win.MessageEvent('message', { data }));
          const row = win.document.querySelector('.row');
          return [row?.offsetHeight, win.document.querySelector('.selected .label')?.textContent];
        }, { id, batch: JSON.stringify(messages.splice(0)) });
        assert.equal(result[0], 22, 'expected a styled tree row');
        return { batches, selected: result[1] };
      },
    };
  }
  const changes = new ChangesTree('explorer2.changesBar', new Map());
  changes.git = { repositories: [{ rootUri: vscode.Uri.file(root), state: {
    workingTreeChanges: files.slice(0, 100).map((name) => ({ uri: vscode.Uri.file(name), status: 5 })),
  } }] };
  changes.build();
  const from = mount(changes);
  const results = {};
  for (let i = -2; i < 15; i++) {
    const tree = new FilesTree('explorer2.filesBar');
    const to = mount(tree);
    vscode.commands.executeCommand = async (command) => {
      if (command === 'explorer2.filesBar.focus') await to.show();
    };
    for (const kind of ['first', 'warm', 'reveal']) {
      await from.show();
      await from.layout();
      const start = performance.now();
      if (kind === 'reveal') await tree.show(vscode.Uri.file(files[42]));
      else await to.show();
      const { batches, selected } = await to.layout();
      const elapsed = performance.now() - start;
      if (kind === 'reveal') assert.equal(selected, 'file-42.js');
      if (i >= 0) (results[kind] ??= []).push({ elapsed, batches });
    }
    tree.dispose();
  }
  changes.dispose();
  assert.deepEqual(errors, []);
  console.log(require(path.join(source, 'package.json')).version, '1000 files, 100 changes, 15 samples after 2 warmups');
  for (const [kind, samples] of Object.entries(results)) {
    samples.sort((a, b) => a.elapsed - b.elapsed);
    console.log(kind, 'median ms', samples[7].elapsed.toFixed(2), 'row batches', samples[7].batches);
  }
}

(async () => {
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'explorer2-bench-'));
  let browser;
  try {
    browser = await chromium.launch({ channel: 'chrome', headless: true });
    await run(temp, browser);
  } finally {
    await browser?.close();
    fs.rmSync(temp, { recursive: true, force: true });
  }
})().catch((error) => { console.error(error); process.exitCode = 1; });
