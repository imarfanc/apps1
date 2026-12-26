const vscode = require('vscode');
const fs = require('fs/promises');
const os = require('os');
const path = require('path');
const { randomBytes } = require('crypto');
const { iconFolder } = require('./icons');

const MEDIA = vscode.Uri.file(path.join(__dirname, '..', 'media'));

/**
 * A tree drawn in a webview, for what VS Code's own trees cannot do: italic and
 * dimmed rows, and clearing the selection. It takes the same data provider and
 * offers the parts of `TreeView` that Explorer 2 uses.
 *
 * Open folders are the provider's business: rows follow `collapsibleState`, and
 * opening or closing one only fires the event. The page (media/tree.js) draws
 * rows and handles the mouse and keyboard; rows, commands and drops stay here.
 */
class WebTree {
  constructor(viewId, { treeDataProvider, dragAndDropController }) {
    Object.assign(this, { viewId, provider: treeDataProvider, drops: dragAndDropController });
    this.selection = [];
    this.focused = undefined; // the row the keyboard is on, selected or not
    this.children = new Map(); // key ('' at the top) -> nodes, for rows on screen
    this.stale = new Set(); // keys to read again
    this.shown = new Map(); // key -> node
    this.rows = [];
    this.queue = Promise.resolve();
    this.select = new vscode.EventEmitter();
    this.expand = new vscode.EventEmitter();
    this.collapse = new vscode.EventEmitter();
    this.onDidChangeSelection = this.select.event;
    this.onDidExpandElement = this.expand.event;
    this.onDidCollapseElement = this.collapse.event;
    this.disposables = [
      this.select, this.expand, this.collapse,
      treeDataProvider.onDidChangeTreeData((node) => {
        this.invalidate(node ? node.key : '');
        this.update();
      }),
      vscode.window.registerWebviewViewProvider(viewId, this),
    ];
  }

  dispose() {
    this.disposables.forEach((d) => d.dispose());
  }

  get visible() {
    return !!this.view && this.view.visible;
  }

  // --- the page ---

  resolveWebviewView(view) {
    this.view = view;
    this.ready = false;
    const { webview } = view;
    this.allowIcons();
    const nonce = randomBytes(16).toString('hex');
    const media = (name) => webview.asWebviewUri(vscode.Uri.joinPath(MEDIA, name));
    view.onDidDispose(() => { if (this.view === view) this.view = undefined; });
    view.onDidChangeVisibility(() => { if (this.view === view) this.update(); });
    webview.onDidReceiveMessage((message) => this.receive(message));
    webview.html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src ${webview.cspSource}; style-src ${webview.cspSource}; script-src 'nonce-${nonce}';">
<link rel="stylesheet" href="${media('tree.css')}">
</head>
<body data-vscode-context='{"preventDefaultContextMenuItems":true}'>
<div id="tree" role="tree" aria-label="EXPLORER 2" aria-multiselectable="true" tabindex="0"><div id="rows" role="presentation"></div></div>
<div id="empty" hidden><p>No folder is open.</p><button id="open">Open Folder</button></div>
<script nonce="${nonce}" src="${media('selection.js')}"></script>
<script nonce="${nonce}" src="${media('tree.js')}"></script>
</body>
</html>`;
  }

  /** Lets the page load icons, which live in the icon theme's own folder. */
  allowIcons() {
    const icons = iconFolder();
    this.view.webview.options = {
      enableScripts: true,
      localResourceRoots: [MEDIA, ...(icons ? [vscode.Uri.file(icons)] : [])],
    };
  }

  post(message) {
    if (this.ready && this.view) this.view.webview.postMessage(message);
  }

  async receive(message) {
    try {
      const node = this.shown.get(message.key);
      switch (message.type) {
        case 'ready':
          this.ready = true;
          await this.update();
          this.sendRows();
          this.sendState(false);
          break;
        case 'state':
          this.setState(message.selected.map((key) => this.shown.get(key)).filter(Boolean), this.shown.get(message.focus));
          break;
        case 'toggle':
          if (!node) break;
          (message.open ? this.expand : this.collapse).fire({ element: node });
          await this.update();
          break;
        case 'run':
          if (node) await this.run(node, message);
          break;
        case 'drop':
          await this.drop(message);
          break;
        case 'problem':
          throw new Error(message.text);
        case 'openFolder':
          await vscode.commands.executeCommand('vscode.openFolder');
          break;
      }
    } catch (error) {
      vscode.window.showErrorMessage(`Explorer 2: ${error.message || error}`);
    }
  }

  /** Runs a row's command. Files open the way they do from VS Code's own trees. */
  async run(node, { pin, side }) {
    const { command } = this.provider.getTreeItem(node);
    const args = [...command.arguments];
    if (command.command === 'vscode.open') {
      args.push({ preview: !pin, preserveFocus: !pin, ...(side && { viewColumn: vscode.ViewColumn.Beside }) });
    }
    await vscode.commands.executeCommand(command.command, ...args);
  }

  async drop({ target, keys, uris, files }) {
    if (files) return this.dropFiles(target, files);
    const data = new vscode.DataTransfer();
    if (keys) this.drops.handleDrag(keys.map((key) => this.shown.get(key)).filter(Boolean), data);
    else data.set('text/uri-list', new vscode.DataTransferItem(uris));
    // A row that has gone away must not turn into a drop on the workspace folder.
    if (target !== undefined && !this.shown.has(target)) return;
    await this.drops.handleDrop(this.shown.get(target), data);
  }

  /** Files whose contents came from the page: saved to a temporary folder, then dropped from there. */
  async dropFiles(target, files) {
    const folder = await fs.mkdtemp(path.join(os.tmpdir(), 'explorer2-drop-'));
    try {
      const tops = new Set();
      for (const file of files) {
        const parts = file.path.split('/');
        if (parts.some((part) => !part || part === '.' || part === '..')) throw new Error(`${file.path} is not a valid name.`);
        const to = path.join(folder, ...parts);
        tops.add(vscode.Uri.file(path.join(folder, parts[0])).toString());
        if (file.data) await fs.writeFile(to, file.data);
        else await fs.mkdir(to);
      }
      await this.drop({ target, uris: [...tops].join('\r\n') });
    } finally {
      await fs.rm(folder, { recursive: true, force: true });
    }
  }

  // --- rows ---

  /** Marks a folder, and every open one below it, to be read again. */
  invalidate(key) {
    this.stale.add(key);
    for (const child of this.children.get(key) || []) {
      if (this.children.has(child.key)) this.invalidate(child.key);
    }
  }

  /** Reads what is missing, then draws. With nothing to read it only draws again. */
  update() {
    const run = this.queue.then(() => this.settle());
    this.queue = run.catch((error) => console.error('Explorer 2', error));
    return run;
  }

  async settle() {
    if (!this.visible) return; // drawn when it comes on screen
    let rows;
    for (;;) {
      const missing = [];
      rows = this.walk(missing);
      if (!missing.length) break;
      await Promise.all(missing.map(async (node) => {
        const key = node ? node.key : '';
        this.stale.delete(key);
        this.children.set(key, await this.provider.getChildren(node));
      }));
    }
    this.rows = rows;
    this.shown = new Map(rows.map((row) => [row.node.key, row.node]));
    const open = new Set(rows.filter((row) => row.open).map((row) => row.node.key));
    for (const key of this.children.keys()) if (key && !open.has(key)) this.children.delete(key);
    this.sendRows();
    const still = (node) => node && this.shown.get(node.key) === node;
    this.setState(this.selection.filter(still), still(this.focused) ? this.focused : undefined);
  }

  /** Lists the rows on screen, and adds the folders that must be read first to `missing`. */
  walk(missing) {
    const rows = [];
    const below = (node, depth) => {
      const key = node ? node.key : '';
      const children = this.children.get(key);
      if (!children || this.stale.has(key)) {
        missing.push(node);
        return;
      }
      children.forEach((child, i) => {
        const item = this.provider.getTreeItem(child);
        const { None, Expanded } = vscode.TreeItemCollapsibleState;
        const open = item.collapsibleState === None ? undefined : item.collapsibleState === Expanded;
        rows.push({ node: child, item, depth, open, position: i + 1, size: children.length });
        if (open) below(child, depth + 1);
      });
    };
    below(undefined, 0);
    return rows;
  }

  sendRows() {
    if (!this.ready || !this.view) return;
    const icons = [];
    const known = new Map();
    const icon = (value) => {
      const pair = value && value.dark ? [value.light, value.dark] : value instanceof vscode.Uri ? [value, value] : undefined;
      if (!pair) return -1; // the page draws a plain one
      const id = pair.join('|');
      if (!known.has(id)) known.set(id, icons.push(pair.map((uri) => String(this.view.webview.asWebviewUri(uri)))) - 1);
      return known.get(id);
    };
    const tree = vscode.workspace.getConfiguration('workbench.tree');
    this.post({
      type: 'rows',
      viewId: this.viewId,
      indent: tree.get('indent', 8),
      guides: tree.get('renderIndentGuides', 'onHover'),
      empty: !(vscode.workspace.workspaceFolders || []).length,
      icons,
      rows: this.rows.map(({ node, item, depth, open, position, size }) => ({
        key: node.key, label: item.label, title: item.tooltip, kind: item.contextValue, ignored: !!item.ignored,
        icon: icon(item.iconPath), depth, open, position, size,
      })),
    });
  }

  // --- selection ---

  setState(selection, focused) {
    this.focused = focused;
    const same = selection.length === this.selection.length && selection.every((node, i) => node === this.selection[i]);
    this.selection = selection;
    if (!same) this.select.fire({ selection });
  }

  /** @param focus  also move the keyboard into the tree */
  sendState(focus) {
    this.post({ type: 'state', selected: this.selection.map((n) => n.key), focus: this.focused && this.focused.key, take: focus });
  }

  /** Like `TreeView.reveal`: opens the folders on the way, and the view if needed. */
  async reveal(node, { select = true, focus = false, expand = false } = {}) {
    if (!this.visible) await this.open();
    for (let up = this.provider.getParent(node); up; up = this.provider.getParent(up)) this.openRow(up);
    await this.openLevels(node, Number(expand));
    await this.update();
    if (this.shown.get(node.key) !== node) {
      const parent = this.provider.getParent(node);
      this.invalidate(parent ? parent.key : '');
      await this.update();
    }
    if (this.shown.get(node.key) !== node) throw new Error(`${node.label} is not in the tree.`);
    if (select) this.setState([node], node);
    else if (focus) this.focused = node;
    if (!select && !focus) return; // only opening folders, so leave the scroll position alone
    if (focus && this.view) this.view.show(false);
    this.sendState(focus);
    this.post({ type: 'scroll', key: node.key });
  }

  openRow(node) {
    if (this.provider.getTreeItem(node).collapsibleState === vscode.TreeItemCollapsibleState.Collapsed) {
      this.expand.fire({ element: node });
    }
  }

  async openLevels(node, levels) {
    if (!levels || this.provider.getTreeItem(node).collapsibleState === vscode.TreeItemCollapsibleState.None) return;
    this.openRow(node);
    if (levels === 1) return;
    await this.update();
    await Promise.all((this.children.get(node.key) || []).map((child) => this.openLevels(child, levels - 1)));
  }

  async open() {
    await vscode.commands.executeCommand(`${this.viewId}.focus`);
    const giveUp = Date.now() + 3000;
    while (!(this.visible && this.ready) && Date.now() < giveUp) await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

module.exports = { WebTree };
