const { filesTitle } = require('./labels');
const vscode = require('vscode');
const { get } = require('./preferences');
const path = require('path').posix;
const { Folds, Redraw } = require('./folds');
const { fileIcon, folderIcon } = require('./icons');
const { Notice } = require('./notice');
const { WebTree } = require('./webtree');
const { isShownInBrowser } = require('./browser');
const { compareNodes, compileExcludes, isInside, nameProblem, planTransfer, topmost } = require('./model');

const MIME = 'application/vnd.code.tree.explorer2.files';
const URI_LIST = 'text/uri-list';
const SKIP = new Set(['.git', 'node_modules']); // left closed by "expand all"
const MAX_FOLDERS = 500;                        // "expand all" stops here

const quote = (name) => `“${name}”`;
const describe = (names) => (names.length === 1 ? quote(names[0]) : `${names.length} items`);

/** EXPLORER 2: the workspace's own files. */
class FilesTree {
  /**
   * @param viewId      the view in the Explorer, or its copy in the activity bar
   * @param ignored     knows which files Git ignores
   * @param createView  draws the tree
   */
  constructor(viewId, ignored, createView = (id, options) => new WebTree(id, options)) {
    this.viewId = viewId;
    this.nodes = new Map();
    this.roots = [];
    this.changed = new vscode.EventEmitter();
    this.redraw = new Redraw();
    this.onDidChangeTreeData = this.changed.event;
    this.folds = new Folds({
      refresh: (node) => this.refresh(node),
      reveal: (node, options) => this.reveal(node, options),
      folders: (node) => this.foldersBelow(node),
    });
    this.webOptions = { title: filesTitle, mime: MIME, drops: 'folders', outside: true, needsFolder: true };
    this.ignored = ignored;
    this.view = createView(viewId, {
      treeDataProvider: this,
      dragAndDropController: this,
      canSelectMany: true,
    });

    this.notice = new Notice(this.view, `${viewId}.refresh`, filesTitle);
    this.problems = new Map(); // folder -> why it could not be read
    this.pending = new Set();
    const watcher = vscode.workspace.createFileSystemWatcher('**/*', false, true, false);
    this.disposables = [
      this.view,
      this.notice,
      this.changed,
      watcher,
      ...(ignored ? [ignored.onDidChange(() => this.checkIgnored())] : []),
      watcher.onDidCreate((uri) => this.touched(uri)),
      watcher.onDidDelete((uri) => this.touched(uri)),
      this.view.onDidExpandElement((e) => this.folds.open.add(e.element.key)),
      this.view.onDidCollapseElement((e) => this.folds.open.delete(e.element.key)),
      vscode.workspace.onDidChangeWorkspaceFolders(() => this.refresh()),
      vscode.workspace.onDidChangeConfiguration((e) => {
        if (e.affectsConfiguration('files.exclude')) this.refresh();
      }),
    ];
  }

  dispose() {
    clearTimeout(this.timer);
    clearTimeout(this.ignoredTimer);
    this.disposables.forEach((d) => d.dispose());
  }

  // --- tree ---

  loadRoots() {
    this.roots = (vscode.workspace.workspaceFolders || []).map((folder) => this.node(folder.uri, folder.name, undefined));
    return this.roots;
  }

  /** With one workspace folder its row is not shown, only its contents. */
  isHiddenRoot(node) {
    return !!node && !node.parent && this.roots.length === 1;
  }

  keyFor(root, uriPath) {
    return `${root.uri.toString()}|${uriPath}`;
  }

  node(uri, label, parent, type = vscode.FileType.Directory) {
    const root = parent ? parent.root : undefined;
    const key = root ? this.keyFor(root, uri.path) : `${uri.toString()}|${uri.path}`;
    const node = this.nodes.get(key) || { key, childKeys: [], ignored: !!parent && parent.ignored };
    Object.assign(node, {
      uri, label, parent,
      file: !(type & vscode.FileType.Directory),
      link: !!(type & vscode.FileType.SymbolicLink),
    });
    node.root = root || node;
    this.nodes.set(key, node);
    return node;
  }

  async read(node) {
    let entries;
    try {
      entries = await vscode.workspace.fs.readDirectory(node.uri);
      this.problems.delete(node.key);
    } catch (error) {
      entries = [];
      this.problems.set(node.key, `${node.label}: ${error.message}`);
    }
    const hidden = compileExcludes(vscode.workspace.getConfiguration('files', node.root.uri).get('exclude'));
    const names = new Set(entries.map(([name]) => name));
    const base = path.relative(node.root.uri.path, node.uri.path);
    const children = entries
      .filter(([name]) => !hidden(base ? `${base}/${name}` : name, names))
      .map(([name, type]) => this.node(vscode.Uri.joinPath(node.uri, name), name, node, type))
      .sort(compareNodes);
    const keys = new Set(children.map((n) => n.key));
    for (const key of node.childKeys) if (!keys.has(key)) this.forget(key);
    node.childKeys = [...keys];
    return children;
  }

  forget(key) {
    const node = this.nodes.get(key);
    if (!node) return;
    node.childKeys.forEach((k) => this.forget(k));
    this.nodes.delete(key);
    this.folds.set(key, false);
  }

  getChildren(node) {
    return this.redraw.read(() => this.rows(node));
  }

  async rows(node) {
    this.checkIgnored();
    if (node) return this.read(node);
    const roots = this.loadRoots();
    return roots.length === 1 ? this.read(roots[0]) : roots;
  }

  /** Asks Git again, shortly after the last call, and redraws if the answer changed. */
  checkIgnored() {
    if (!this.ignored) return;
    clearTimeout(this.ignoredTimer);
    this.ignoredTimer = setTimeout(() => {
      this.checking = (this.checking || Promise.resolve()).then(() => this.markIgnored())
        .catch((error) => console.error('Explorer 2', error));
    }, 50);
  }

  async markIgnored() {
    const local = this.roots.filter((root) => root.uri.scheme === 'file');
    const known = (node) => node.childKeys.map((key) => this.nodes.get(key)).filter(Boolean);
    // Everything inside an ignored folder is ignored too, so Git is not asked.
    // It is not asked about paths through a link either, which it refuses.
    const ask = [...local];
    for (const node of ask) if (!node.link) ask.push(...known(node));
    const answer = await this.ignored.among(ask.map((node) => node.uri.fsPath));
    let changed = false;
    const mark = (node, inherited) => {
      const ignored = inherited || answer.has(node.uri.fsPath);
      if (node.ignored !== ignored) changed = true;
      node.ignored = ignored;
      known(node).forEach((child) => mark(child, ignored));
    };
    local.forEach((root) => mark(root, false));
    if (changed) await this.view.update();
  }

  actions() {
    return {};
  }

  /** Any row that is a file or folder on disk can be moved here. */
  takesFrom() {
    return true;
  }

  getParent(node) {
    return this.isHiddenRoot(node.parent) ? undefined : node.parent;
  }

  getTreeItem(node, themeId) {
    const { None, Expanded, Collapsed } = vscode.TreeItemCollapsibleState;
    const item = new vscode.TreeItem(node.label, node.file ? None : this.folds.open.has(node.key) ? Expanded : Collapsed);
    item.id = this.folds.id(node.key);
    item.resourceUri = node.uri;
    item.tooltip = node.uri.fsPath + (node.ignored ? '\nIgnored by Git' : '');
    item.contextValue = !node.parent ? 'root' : node.file ? 'file' : 'folder';
    item.row = {
      ignored: node.ignored,
      draggable: !!node.parent,
      path: node.uri.scheme === 'file' ? node.uri.path : undefined,
      browser: this.inBrowser(node),
    };
    if (node.file) {
      item.iconPath = fileIcon(node.label, true, themeId);
      item.command = { command: 'vscode.open', title: 'Open', arguments: [node.uri] };
    } else {
      item.iconPath = folderIcon(node.label, !node.parent);
      item.command = { command: 'explorer2.cycle', title: 'Open, expand all, collapse all', arguments: [this.viewId, node.key] };
    }
    return item;
  }

  async foldersBelow(top) {
    const all = [];
    let level = [top];
    let complete = true;
    while (level.length && all.length < MAX_FOLDERS) {
      const children = (await Promise.all(level.map((n) => this.read(n)))).flat();
      level = children.filter((n) => !n.file && !n.link && !SKIP.has(n.label)).slice(0, MAX_FOLDERS - all.length);
      if (children.filter(n => !n.file).length !== level.length) complete = false;
      all.push(...level);
    }
    if (all.length >= MAX_FOLDERS) {
      vscode.window.setStatusBarMessage(`Explorer 2: expand all stops at ${MAX_FOLDERS} folders.`, 5000);
    }
    return { below: all, complete: complete && !level.length };
  }

  async reveal(node, options) {
    const generation = this.folds.generation;
    // WebTree serializes its own reads. Only native trees need the quiet
    // period to avoid revealing a row in the middle of a host redraw.
    if (this.view instanceof WebTree) await this.view.queue;
    else await this.redraw.idle();
    if (generation !== this.folds.generation || this.nodes.get(node.key) !== node) return;
    await this.view.reveal(node, options);
  }

  refresh(node) {
    this.redraw.started();
    this.changed.fire(!node || this.isHiddenRoot(node) ? undefined : node);
  }

  /** The refresh button: reads every open folder again and reports how it went. */
  refreshNow() {
    return this.notice.track(async () => {
      const roots = this.loadRoots();
      if (!roots.length) throw new Error('No folder is open.');
      this.problems.clear();
      // Parents first: reading one forgets any folder that has been deleted from it.
      let level = roots;
      while (level.length) {
        const children = (await Promise.all(level.map((n) => this.read(n)))).flat();
        level = children.filter((n) => !n.file && this.folds.open.has(n.key));
      }
      const problems = [...this.problems.values()];
      this.refresh();
      await this.redraw.idle();
      if (problems.length) throw new Error(`${problems[0]}${problems.length > 1 ? ` (and ${problems.length - 1} more)` : ''}`);
    });
  }

  /** A file appeared or went away: redraw its folder, if it has been shown. */
  touched(uri) {
    const folder = path.dirname(uri.path);
    for (const root of this.roots) {
      const node = this.nodes.get(this.keyFor(root, folder));
      if (node && !node.file) this.pending.add(node);
    }
    if (!this.pending.size) return;
    clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      const nodes = topmost([...this.pending], (n) => n.key);
      this.pending.clear();
      if (nodes.length > 20) this.refresh();
      else nodes.forEach((n) => this.refresh(n));
    }, 100);
  }

  /** Walks down from the workspace folder to the row for `uri`, if it is visible. */
  async find(uri) {
    const roots = this.roots.length ? this.roots : this.loadRoots();
    const root = roots
      .filter((r) => r.uri.scheme === uri.scheme && r.uri.authority === uri.authority && isInside(r.uri.path, uri.path))
      .sort((a, b) => b.uri.path.length - a.uri.path.length)[0];
    let node = root;
    for (const part of root ? path.relative(root.uri.path, uri.path).split('/').filter(Boolean) : []) {
      node = (await this.read(node)).find((n) => n.label === part);
      if (!node) return undefined;
    }
    return node;
  }

  async show(uri, focus = true) {
    const generation = this.folds.generation;
    this.refresh();
    const node = await this.find(uri);
    if (generation !== this.folds.generation) return;
    if (!node) return false;
    if (this.isHiddenRoot(node)) {
      // A deleted top-level file has no surviving row to select.
      if (focus) {
        await this.view.open();
        this.view.setState([], undefined);
        this.view.sendState(true);
      }
      return true;
    }
    for (let n = node.parent; n; n = n.parent) this.folds.open.add(n.key);
    await this.reveal(node, { select: true, focus });
    return true;
  }

  // --- actions ---

  /** The rows a command applies to: the clicked one, or the selection it is part of. */
  targets(node, nodes) {
    if (!node) {
      const { focused, selection } = this.view;
      return !focused || selection.includes(focused) ? [...selection] : [focused];
    }
    return nodes && nodes.includes(node) ? nodes : [node];
  }

  inBrowser(node) {
    return node.file && isShownInBrowser(node.uri);
  }

  /** The row for a command that takes one and was given none. */
  current() {
    return this.view.focused || this.view.selection[0];
  }

  /** Rows that may be renamed, moved or deleted. Workspace folders may not. */
  movable(nodes) {
    return topmost(nodes.filter((n) => n && n.parent), (n) => n.uri.toString());
  }

  async exists(uri) {
    try {
      await vscode.workspace.fs.stat(uri);
      return true;
    } catch (error) {
      if (error && (error.code === 'FileNotFound' || error.code === 'ENOENT')) return false;
      throw error;
    }
  }

  async folderFor(node) {
    if (node) return node.file ? node.parent : node;
    const roots = this.loadRoots();
    if (roots.length < 2) return roots[0];
    const folder = await vscode.window.showWorkspaceFolderPick();
    return folder && roots.find((r) => r.uri.toString() === folder.uri.toString());
  }

  async create(node, isFolder) {
    const parent = await this.folderFor(node || this.current());
    if (!parent) return;
    const kind = isFolder ? 'folder' : 'file';
    const name = await vscode.window.showInputBox({
      title: `New ${kind} in ${parent.label}`,
      prompt: 'Use / to create folders on the way.',
      validateInput: async (value) => nameProblem(value, { nested: true })
        || (await this.exists(vscode.Uri.joinPath(parent.uri, value)) ? `${quote(value)} already exists.` : undefined),
    });
    if (!name) return;
    const uri = vscode.Uri.joinPath(parent.uri, name);
    if (await this.exists(uri)) throw new Error(`${quote(name)} already exists.`);
    if (isFolder) {
      await vscode.workspace.fs.createDirectory(uri);
    } else {
      const edit = new vscode.WorkspaceEdit();
      edit.createFile(uri, { overwrite: false });
      await this.apply(edit, `Could not create ${quote(name)}.`);
    }
    await this.show(uri, isFolder);
    if (!isFolder) await vscode.commands.executeCommand('vscode.open', uri, { preview: false });
  }

  async rename(node) {
    const target = node || this.current();
    if (!target || !target.parent) return;
    const old = target.label;
    const destination = (name) => vscode.Uri.joinPath(target.uri, '..', name);
    // On a case-insensitive disk, Foo "exists" while renaming foo to Foo.
    const taken = async (name) => name.toLowerCase() !== old.toLowerCase() && this.exists(destination(name));
    const stem = target.file ? old.length - path.extname(old).length : old.length;
    const name = await vscode.window.showInputBox({
      title: `Rename ${old}`,
      value: old,
      valueSelection: [0, stem],
      validateInput: async (value) => (value === old ? undefined
        : nameProblem(value) || (await taken(value) ? `${quote(value)} already exists.` : undefined)),
    });
    if (!name || name === old) return;
    if (await taken(name)) throw new Error(`${quote(name)} already exists.`);
    await this.move([{ node: target, to: destination(name), root: target.root }], `Could not rename ${quote(old)}.`);
    await this.show(destination(name));
  }

  /** Moves rows through a WorkspaceEdit, so open editors follow and imports can update. */
  async move(moves, failure) {
    const edit = new vscode.WorkspaceEdit();
    const reopen = [];
    for (const { node, to, root } of moves) {
      edit.renameFile(node.uri, to, { overwrite: false });
      const oldKey = this.keyFor(node.root, node.uri.path);
      for (const key of this.folds.open) {
        if (isInside(oldKey, key)) reopen.push(this.keyFor(root, to.path) + key.slice(oldKey.length));
      }
    }
    await this.apply(edit, failure);
    reopen.forEach((key) => this.folds.set(key, true)); // moved folders stay open
  }

  async apply(edit, failure) {
    if (!(await vscode.workspace.applyEdit(edit))) throw new Error(failure);
  }

  async trash(node, nodes) {
    const targets = this.movable(this.targets(node, nodes));
    if (!targets.length) return;
    if (get('explorer2.confirmDelete')) {
      const unsaved = vscode.workspace.textDocuments
        .filter((d) => d.isDirty && targets.some((n) => n.uri.scheme === d.uri.scheme && isInside(n.uri.path, d.uri.path))).length;
      const names = targets.map((n) => n.label);
      const answer = await vscode.window.showWarningMessage(`Move ${describe(names)} to the Trash?`, {
        modal: true,
        detail: [
          names.length > 1 && names.slice(0, 10).join('\n') + (names.length > 10 ? `\nand ${names.length - 10} more` : ''),
          unsaved && `${unsaved} open ${unsaved === 1 ? 'file has' : 'files have'} unsaved changes that will be lost.`,
          'You can restore from the Trash.',
        ].filter(Boolean).join('\n\n'),
      }, 'Move to Trash');
      if (answer !== 'Move to Trash') return;
    }
    const generation = this.folds.generation;
    const first = targets[0];
    const parent = first.parent;
    const index = parent.childKeys.indexOf(first.key);
    const parents = new Set(targets.map(target => target.parent));
    const failed = [];
    for (const target of targets) {
      try {
        await vscode.workspace.fs.delete(target.uri, { recursive: true, useTrash: true });
      } catch (error) {
        failed.push(`${quote(target.label)} (${error.message})`);
      }
    }
    // A redraw alone leaves the deleted row in the cache until the host asks
    // for children. Reconcile first, including any pending watcher redraw.
    for (const folder of parents) {
      await this.read(folder);
      this.pending.delete(folder);
    }
    this.refresh(parents.size === 1 ? parent : undefined);
    if (failed.length) throw new Error(`Could not move to the Trash: ${failed.join(', ')}`);

    // Keep repeated keyboard deletes on files, never on their containing folder.
    if (targets.length !== 1 || !first.file || index < 0) return;
    await this.redraw.idle();
    if (generation !== this.folds.generation) return;
    if (this.view.selection.some(row => row.key !== first.key && this.nodes.has(row.key))) return;
    const next = this.nodes.get(parent.childKeys[index] ?? parent.childKeys[index - 1]);
    if (next?.file && next.key !== first.key) {
      await this.view.reveal(next, { select: true, focus: true });
    }
  }

  // --- drag and drop ---

  handleDrag(nodes, data) {
    const dragged = this.movable(nodes);
    if (!dragged.length) return;
    data.set(MIME, new vscode.DataTransferItem(JSON.stringify(dragged.map((n) => n.key))));
    data.set(URI_LIST, new vscode.DataTransferItem(dragged.map((n) => n.uri.toString()).join('\r\n')));
  }

  /** @param visiting  the rows are from another view, so they are found by address */
  async handleDrop(target, data, { visiting } = {}) {
    try {
      const folder = await this.folderFor(target);
      if (!folder) return;
      const own = visiting ? undefined : data.get(MIME);
      let keys;
      try {
        keys = own && JSON.parse(await own.asString());
      } catch {} // not written by handleDrag
      if (Array.isArray(keys)) {
        await this.moveInto(folder, keys.map((k) => this.nodes.get(k)).filter(Boolean), false);
        return;
      }
      const list = data.get(URI_LIST);
      if (!list) return;
      const uris = (await list.asString()).split(/\r?\n/).filter((l) => l && !l.startsWith('#')).map((l) => vscode.Uri.parse(l, true));
      const inside = [];
      const outside = [];
      for (const uri of uris) {
        const node = await this.find(uri);
        if (node) inside.push(node);
        else outside.push(uri);
      }
      if (inside.length) await this.moveInto(folder, inside, true);
      if (outside.length) await this.copyInto(folder, outside);
    } catch (error) {
      vscode.window.showErrorMessage(`Explorer 2: ${error.message}`);
    }
  }

  /** Checks a drop, and refuses all of it rather than overwrite anything. */
  async plan(folder, uris) {
    const { items, problems } = planTransfer(uris.map((u) => u.path), folder.uri.path);
    for (const item of items) {
      item.uri = uris.find((u) => u.path === item.from);
      item.to = vscode.Uri.joinPath(folder.uri, item.name);
      if (await this.exists(item.to)) problems.push(`${quote(item.name)} already exists in ${folder.label}.`);
    }
    if (problems.length) throw new Error(problems.join(' '));
    return items;
  }

  async moveInto(folder, nodes, alwaysAsk) {
    const items = await this.plan(folder, this.movable(nodes).map((n) => n.uri));
    if (!items.length) return;
    const what = describe(items.map((i) => i.name));
    if (alwaysAsk || vscode.workspace.getConfiguration('explorer').get('confirmDragAndDrop', true)) {
      const answer = await vscode.window.showWarningMessage(`Move ${what} into ${quote(folder.label)}?`, { modal: true }, 'Move');
      if (answer !== 'Move') return;
    }
    const moves = items.map((i) => ({ node: nodes.find((n) => n.uri.path === i.from), to: i.to, root: folder.root }));
    await this.move(moves, `Could not move ${what}.`);
    await this.show(items[0].to);
  }

  async copyInto(folder, uris) {
    const items = await this.plan(folder, uris);
    for (const item of items) await vscode.workspace.fs.copy(item.uri, item.to, { overwrite: false });
    if (items.length) await this.show(items[0].to);
  }
}

module.exports = { FilesTree };
