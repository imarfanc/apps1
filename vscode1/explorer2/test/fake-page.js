const { vscode } = require('./fake-vscode');

/** A stand-in for the page: keeps what it is sent, and can answer. */
function open(tree, visible = true) {
  const received = new vscode.EventEmitter();
  const visibility = new vscode.EventEmitter();
  const page = {
    messages: [], shows: 0,
    last: (type) => page.messages.filter((m) => m.type === type).at(-1),
    labels: () => page.last('rows').rows.map((row) => row.label),
    key: (label) => page.last('rows').rows.find((row) => row.label === label).key,
    send: (message) => tree.view.receive(message),
    setVisible(value) { view.visible = value; visibility.fire(); },
  };
  const view = {
    visible,
    show() { page.shows++; },
    onDidDispose: () => {},
    onDidChangeVisibility: visibility.event,
    webview: {
      cspSource: 'csp:', asWebviewUri: (uri) => `web:${uri.path}`, onDidReceiveMessage: received.event,
      postMessage: (message) => page.messages.push(message),
    },
  };
  tree.view.resolveWebviewView(view);
  page.html = view.webview.html;
  return page;
}

module.exports = { open };
