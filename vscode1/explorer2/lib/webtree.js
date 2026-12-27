const { escapeHtml } = require('./labels');
const vscode = require('vscode');
const fs = require('fs/promises');
const os = require('os');
const path = require('path');
const { randomBytes } = require('crypto');
const { iconFolder } = require('./icons');
const { GLYPHS } = require('../media/glyphs');

const MEDIA = vscode.Uri.file(path.join(__dirname, '..', 'media'));

// Avoid five separate resource requests through the webview bridge on
// first paint. Only the extension's fixed assets go in these nonce tags.
let assets;
function treeAssets() {
  if (!assets) {
    const read = (name) => require('fs').readFileSync(path.join(MEDIA.fsPath, name), 'utf8');
    assets = { css: read('tree.css'), scripts: ['selection.js', 'paths.js', 'glyphs.js', 'tree.js'].map(read) };
  }
  return assets;
}

/**
 * A tree drawn in a webview, for what VS Code's own trees cannot do: italic and
 * dimmed rows, and clearing the selection. It takes the same data provider and
 * offers the parts of `TreeView` that Explorer 2 uses.
 *
 * Both EXPLORER 2 and CHANGES 2 are drawn with it. What only one of them has comes
 * from its provider:
 * - `webOptions`: `title`, `mime` for its own drags, `drops` ('folders' or
 *   'groups'), `outside` if it takes files from elsewhere, `needsFolder`
 * - `actions()`: the buttons rows can have, id -> { icon, title, command, selected }
 * - `takesFrom(provider)`: whether rows of another view may be dropped here
 * - `item.row` in `getTreeItem`: more for the page to know about a row
 *
 * Open folders are the provider's business: rows follow `collapsibleState`, and
 * opening or closing one only fires the event. The page (media/tree.js) draws
 * rows and handles the mouse and keyboard; rows, commands and drops stay here.
 */
class WebTree {
  constructor(viewId, { treeDataProvider, dragAndDropController }) {
    Object.assign(this, { viewId, provider: treeDataProvider, drops: dragAndDropController });
    WebTree.all.add(this);
    this.selection = [];
    this.focused = undefined; // the row the keyboard is on, selected or not
    this.children = new Map(); // key ('' at the top) -> nodes, for rows on screen
    this.stale = new Set(); // keys to read again
    this.shown = new Map(); // key -> node
    this.rows = [];
    this.queue = Promise.resolve();
    this.dirty = true; // provider rows need rebuilding
    this.needsRows = true; // current document needs a snapshot
    this.iconRoots = new WeakMap();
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
      this.register(viewId),
    ];
  }

  register(id) {
    return vscode.window.registerWebviewViewProvider(id, this, {
      webviewOptions: { retainContextWhenHidden: true },
    });
  }

  dispose() {
    this.view = undefined;
    WebTree.all.delete(this);
    if (WebTree.drag && WebTree.drag.tree === this) WebTree.drag = undefined;
    this.disposables.forEach((d) => d.dispose());
  }

  get visible() {
    return !!this.view && this.view.visible;
  }

  /** A line above the rows, like `TreeView.message`. */
  set message(text) {
    if (this.note === text) return;
    this.note = text;
    this.needsRows = true;
    this.flush();
  }

  get message() {
    return this.note;
  }

  // --- the page ---

  resolveWebviewView(view) {
    // Activity Bar icon variants share a provider. Reattach the retained
    // document when switching back to a previously chosen icon.
    let ready = false;
    const attach = () => {
      this.view = view;
      this.ready = ready;
      this.needsRows = this.restore = true;
      this.allowIcons();
    };
    const { webview } = view;
    attach();
    const nonce = randomBytes(16).toString('hex');
    const { css, scripts } = treeAssets();
    view.onDidDispose(() => { if (this.view === view) this.view = undefined; });
    view.onDidChangeVisibility(() => {
      if (!view.visible) return;
      if (this.view !== view) attach();
      this.flush();
    });
    webview.onDidReceiveMessage((message) => {
      if (message.type === 'ready') ready = true;
      if (this.view === view) return this.receive(message);
    });
    webview.html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src ${webview.cspSource}; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}';">
<style nonce="${nonce}">${css}</style>
</head>
<body data-vscode-context='{"preventDefaultContextMenuItems":true}'>
<div id="message" hidden></div>
<div id="tree" role="tree" aria-label="${escapeHtml(this.provider.webOptions.title)}" aria-multiselectable="true" tabindex="0"><div id="rows" role="presentation"></div></div>
<div id="empty" hidden><p>No folder is open.</p><button id="open">Open Folder</button></div>
${scripts.map((code) => `<script nonce="${nonce}">${code}</script>`).join('\n')}
</body>
</html>`;
    this.flush(); // read in parallel with loading the page
  }

  /** Lets the page load icons, which live in the icon theme's own folder. */
  allowIcons() {
    const icons = iconFolder();
    const { webview } = this.view;
    if (this.iconRoots.has(webview) && this.iconRoots.get(webview) === icons) return;
    this.iconRoots.set(webview, icons);
    webview.options = {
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
          // A host can still recreate a document after it was hidden.
          this.needsRows = this.restore = true;
          await this.flush();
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
        case 'action': {
          const action = this.provider.actions()[message.id];
          if (!node || !action) throw new Error('That row is no longer there.');
          await vscode.commands.executeCommand(action.command, node, message.keys.map((key) => this.shown.get(key)).filter(Boolean));
          break;
        }
        case 'drag':
          WebTree.drag = { tree: this, nodes: message.keys.map((key) => this.shown.get(key)).filter(Boolean), text: message.text };
          for (const tree of WebTree.all) tree.sendDrag();
          break;
        case 'dragend':
          WebTree.drag = undefined;
          for (const tree of WebTree.all) tree.sendDrag();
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
    } else if (command.command === 'explorer2.openChange') args.push({ pin, side });
    await vscode.commands.executeCommand(command.command, ...args);
  }

  /** Tells the page about a drag that started in another view, or that it ended. */
  sendDrag() {
    const { drag } = WebTree;
    const here = drag && drag.tree !== this && this.provider.takesFrom(drag.tree.provider);
    this.post({ type: 'visiting', text: here ? drag.text : undefined });
  }

  async drop({ target, keys, visiting, uris, files }) {
    if (files) return this.dropFiles(target, files);
    const data = new vscode.DataTransfer();
    if (visiting) {
      if (!WebTree.drag) return;
      WebTree.drag.tree.drops.handleDrag(WebTree.drag.nodes, data);
    } else if (keys) this.drops.handleDrag(keys.map((key) => this.shown.get(key)).filter(Boolean), data);
    else data.set('text/uri-list', new vscode.DataTransferItem(uris));
    // A row that has gone away must not turn into a drop on the workspace folder.
    if (target !== undefined && !this.shown.has(target)) return;
    await this.drops.handleDrop(this.shown.get(target), data, { visiting });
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

  update() {
    this.dirty = true;
    return this.flush();
  }

  // A visibility change alone needs no tree walk or message. Coalesce bursts
  // of invalidations, including a ready event arriving during a folder read.
  flush() {
    if (this.pending) return this.pending;
    if (!this.visible || !(this.dirty || (this.ready && this.needsRows))) return this.queue;
    this.pending = Promise.resolve().then(async () => {
      try {
        while (this.visible && this.dirty) await this.settle();
        if (!this.visible || !this.ready || !this.needsRows) return;
        this.sendRows();
        this.needsRows = false;
        if (this.restore) {
          this.restore = false;
          this.sendState(false);
          this.sendDrag();
        }
      } catch (error) {
        this.dirty = true; // allow a later visibility change to retry
        throw error;
      } finally {
        this.pending = undefined;
      }
    });
    this.queue = this.pending.catch((error) => console.error('Explorer 2', error));
    return this.pending;
  }

  async settle() {
    let rows;
    for (;;) {
      if (!this.visible) {
        this.dirty = true;
        return;
      }
      this.dirty = false;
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
    this.needsRows = true;
    const still = (node) => node && this.shown.get(node.key) === node;
    this.setState(this.selection.filter(still), still(this.focused) ? this.focused : undefined);
  }

  /** Lists the rows on screen, and adds the folders that must be read first to `missing`. */
  walk(missing) {
    // Configuration lookups cross the editor API. Read once per pass, not per file.
    const themeId = vscode.workspace.getConfiguration('workbench').get('iconTheme', '');
    const rows = [];
    const below = (node, depth) => {
      const key = node ? node.key : '';
      const children = this.children.get(key);
      if (!children || this.stale.has(key)) {
        missing.push(node);
        return;
      }
      children.forEach((child, i) => {
        const item = this.provider.getTreeItem(child, themeId);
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
    const { mime, drops, outside, needsFolder } = this.provider.webOptions;
    const tree = vscode.workspace.getConfiguration('workbench.tree');
    this.post({
      type: 'rows',
      viewId: this.viewId,
      indent: tree.get('indent', 8),
      guides: tree.get('renderIndentGuides', 'onHover'),
      message: this.note,
      mime,
      drops,
      outside,
      actions: this.provider.actions(),
      empty: needsFolder && !(vscode.workspace.workspaceFolders || []).length,
      icons,
      rows: this.rows.map(({ node, item, depth, open, position, size }) => ({
        key: node.key, label: item.label, detail: item.description, title: item.tooltip, kind: item.contextValue,
        icon: icon(item.iconPath), depth, open, position, size,
        glyph: item.iconPath && GLYPHS[item.iconPath.id] ? item.iconPath.id : undefined, ...item.row,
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
    if (expand || this.shown.get(node.key) !== node) await this.update();
    else await this.flush();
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
    await vscode.commands.executeCommand(`${this.focusId || this.viewId}.focus`);
    const giveUp = Date.now() + 3000;
    while (!(this.visible && this.ready) && Date.now() < giveUp) await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

WebTree.all = new Set();
WebTree.drag = undefined; // { tree, nodes, text } while rows of any view are dragged

module.exports = { WebTree };
