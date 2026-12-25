const vscode = require('vscode');
const path = require('node:path');
const os = require('node:os');
const { randomBytes } = require('node:crypto');

function activate(context) {
  const media = vscode.Uri.joinPath(context.extensionUri, 'media');
  const provider = {
    resolveWebviewView(view) {
      const { webview } = view;
      webview.options = { enableScripts: true, localResourceRoots: [media] };
      let shell;
      const listener = webview.onDidReceiveMessage(message => {
        if (message.type === 'input' && typeof message.data === 'string') {
          shell?.write(message.data);
          return;
        }
        const { cols, rows } = message;
        if (![cols, rows].every(n => Number.isInteger(n) && n > 0 && n <= 4096)) return;
        if (message.type === 'resize') {
          shell?.resize(cols, rows);
          return;
        }
        if (message.type !== 'start' || shell) return;
        try {
          const pty = require(path.join(vscode.env.appRoot, 'node_modules', 'node-pty'));
          const folder = vscode.workspace.workspaceFolders?.[0]?.uri;
          shell = pty.spawn(process.env.SHELL || '/bin/zsh', ['-l'], {
            name: 'xterm-256color', cols, rows,
            cwd: folder?.scheme === 'file' ? folder.fsPath : os.homedir()
          });
          shell.onData(data => webview.postMessage({ type: 'output', data }));
          shell.onExit(({ exitCode }) => {
            if (!shell) return;
            shell = undefined;
            webview.postMessage({ type: 'exit', data: `Shell exited (${exitCode}).` });
          });
        } catch (error) {
          webview.postMessage({ type: 'exit', data: error.message });
        }
      });
      view.onDidDispose(() => {
        listener.dispose();
        shell?.kill();
        shell = undefined;
      });
      webview.html = render(webview, media);
    }
  };
  context.subscriptions.push(vscode.window.registerWebviewViewProvider(
    'right-terminal.shell', provider, { webviewOptions: { retainContextWhenHidden: true } }
  ));
}

function render(webview, media) {
  const url = file => webview.asWebviewUri(vscode.Uri.joinPath(media, file));
  const nonce = randomBytes(16).toString('hex');
  return `<!doctype html>
<html><head>
  <meta charset="utf-8">
  <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src ${webview.cspSource} 'unsafe-inline'; script-src 'nonce-${nonce}'">
  <link rel="stylesheet" href="${url('vendor/xterm.css')}">
  <style>
    body { margin: 0; padding: 0; overflow: hidden; background: var(--vscode-sideBar-background); }
    #terminal { position: absolute; inset: 6px 0 4px 6px; }
  </style>
</head><body>
  <div id="terminal"></div>
  <script nonce="${nonce}" src="${url('vendor/xterm.js')}"></script>
  <script nonce="${nonce}" src="${url('vendor/addon-fit.js')}"></script>
  <script nonce="${nonce}" src="${url('terminal.js')}"></script>
</body></html>`;
}

module.exports = { activate };
