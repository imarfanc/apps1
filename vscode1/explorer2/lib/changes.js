const { changesTitle } = require('./labels');
const vscode = require('vscode');
const { get } = require('./preferences');
const path = require('path');
const { Folds, Redraw } = require('./folds');
const { fileIcon, folderIcon } = require('./icons');
const { Notice } = require('./notice');
const { WebTree } = require('./webtree');
const { isShownInBrowser } = require('./browser');
const { changeTree, diffSides, isDeleted, isUntracked, statusInfo } = require('./model');

const MIME = 'application/vnd.code.tree.explorer2.changes'; // shared, so rows can go between the two views

const GROUPS = [
  { id: 'merge', label: 'Merge Changes', read: (state) => state.mergeChanges },
  { id: 'staged', label: 'Staged Changes', read: (state) => state.indexChanges },
  { id: 'working', label: 'Changes', read: (state) => state.workingTreeChanges },
  { id: 'untracked', label: 'Untracked Changes', read: (state) => state.untrackedChanges },
];
const HEADER_ICONS = {
  staged: vscode.Uri.file(path.join(__dirname, '..', 'media', 'staged.svg')),
  working: new vscode.ThemeIcon('edit'),
};
const FILTERS = {
  all: { label: 'All', groups: ['merge', 'staged', 'working', 'untracked'], empty: 'No changes.' },
  staged: { label: 'Staged', groups: ['staged'], empty: 'No staged changes.' },
  changes: { label: 'Changes', groups: ['merge', 'working', 'untracked'], empty: 'No unstaged changes.' },
};
const STAGEABLE = ['merge', 'working', 'untracked'];
const DISCARDABLE = ['working', 'untracked'];

const count = (n, noun) => `${n} ${noun}${n === 1 ? '' : 's'}`;

/** CHANGES 2: merge, staged, unstaged and untracked changes as folders. */
class ChangesTree {
  /**
   * @param viewId  the view in Source Control, or its copy in the activity bar
   * @param memory  where the chosen filter is kept between sessions
   * @param createView  draws the tree
   */
  constructor(viewId, memory, createView = (id, options) => new WebTree(id, options)) {
    this.viewId = viewId;
    this.memory = memory;
    this.groups = []; // every group, including those the filter hides
    this.filter = FILTERS[memory.get('changesFilter')] ? memory.get('changesFilter') : 'all';
    this.nodes = new Map();
    this.extras = new Map(); // key -> filter button, divider or line of text
    this.roots = [];
    this.repositories = new Map(); // root path -> subscription
    this.changed = new vscode.EventEmitter();
    this.redraw = new Redraw();
    this.onDidChangeTreeData = this.changed.event;
    this.folds = new Folds({
      refresh: () => this.refresh(),
      reveal: async (node, options) => {
        const generation = this.folds.generation;
        await this.redraw.idle();
        if (generation !== this.folds.generation || this.nodes.get(node.key) !== node) return;
        await this.view.reveal(node, options);
      },
      folders: (node) => ({ below: this.below(node).filter((n) => !n.file), complete: true }),
    });
    this.webOptions = { title: changesTitle, mime: MIME, drops: 'groups' };
    this.view = createView(viewId, {
      treeDataProvider: this,
      dragAndDropController: this,
      canSelectMany: true,
    });
    this.notice = new Notice(this.view, `${viewId}.refresh`, changesTitle);
    this.notice.setBase('Looking for Git repositories…');
    this.disposables = [
      this.view,
      this.notice,
      this.changed,
      this.view.onDidExpandElement((e) => this.folds.open.add(e.element.key)),
      this.view.onDidCollapseElement((e) => this.folds.open.delete(e.element.key)),
    ];
  }

  dispose() {
    clearTimeout(this.timer);
    this.disposables.forEach((d) => d.dispose());
    this.repositories.forEach((d) => d.dispose());
  }

  async connect() {
    try {
      const extension = vscode.extensions.getExtension('vscode.git');
      const git = await extension.activate();
      const start = () => {
        this.git = git.getAPI(1);
        this.git.repositories.forEach((repo) => this.watch(repo));
        this.disposables.push(
          this.git.onDidOpenRepository((repo) => { this.watch(repo); this.schedule(); }),
          this.git.onDidCloseRepository((repo) => {
            const root = repo.rootUri.fsPath;
            this.repositories.get(root)?.dispose();
            this.repositories.delete(root);
            this.schedule();
          }),
        );
        this.build();
      };
      if (git.enabled) return start();
      this.notice.setBase('Git is turned off. See the git.enabled setting.');
      const waiting = git.onDidChangeEnablement((enabled) => {
        if (!enabled || this.git) return;
        waiting.dispose();
        start();
      });
      this.disposables.push(waiting);
    } catch (error) {
      this.notice.setBase(`Git is not available: ${error.message}`);
    }
  }

  watch(repo) {
    const root = repo.rootUri.fsPath;
    this.repositories.get(root)?.dispose();
    this.repositories.set(root, repo.state.onDidChange(() => this.schedule()));
  }

  schedule() {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.build(), 50);
  }

  // --- tree ---

  build() {
    const before = this.nodes;
    this.nodes = new Map();
    this.groups = [];
    const repos = this.git.repositories;

    const add = (key, props) => {
      const node = Object.assign(before.get(key) || { key }, props, { children: [] });
      this.nodes.set(key, node);
      return node;
    };
    const addAll = (items, parent, base) => items.map((item) => {
      // A deleted file and a new folder can share a path, hence the slash.
      const key = `${parent.repo.rootUri.fsPath}|${parent.group}|${item.relative}${item.file ? '' : '/'}`;
      const node = add(key, {
        gone: item.file && (isDeleted(item.change.status) || (parent.group === 'staged' && parent.missing.has(item.change.uri.fsPath))),
        missing: parent.missing, parent, label: item.label, file: item.file, change: item.change, repo: parent.repo, group: parent.group,
        uri: item.file ? item.change.uri : vscode.Uri.file(path.join(base, item.relative)),
      });
      node.children = addAll(item.children, node, base);
      return node;
    });

    for (const repo of repos) {
      const base = repo.rootUri.fsPath;
      const missing = new Set((repo.state.workingTreeChanges || []).filter((c) => isDeleted(c.status)).map((c) => c.uri.fsPath));
      for (const { id, label, read } of GROUPS) {
        const changes = read(repo.state) || [];
        if (!changes.length) continue;
        const key = `${base}|${id}`;
        if (!before.has(key)) this.folds.set(key, true); // a new group starts open
        const group = add(key, {
          parent: undefined, label, isGroup: true, missing, repo, group: id, count: changes.length,
          repoName: repos.length > 1 ? path.basename(base) : '',
        });
        group.children = addAll(changeTree(changes.map((change) => ({
          path: path.relative(base, change.uri.fsPath).split(path.sep).join('/'),
          uri: change.uri, originalUri: change.originalUri, status: change.status,
        }))), group, base);
        this.groups.push(group);
      }
    }
    for (const key of before.keys()) if (!this.nodes.has(key)) this.folds.set(key, false);
    this.draw();
  }

  /** Shows the groups the All / Staged / Changes buttons let through. */
  draw() {
    const passes = (filter) => this.groups.filter((n) => FILTERS[filter].groups.includes(n.group));
    const hasRepo = !!this.git && this.git.repositories.length > 0;
    // Rows rather than title bar buttons: those are hidden until hovered, and
    // three words there leave no room for the view's name.
    // Kept from one redraw to the next, so that a selected button stays selected.
    const extra = (key, props) => {
      if (!this.extras.has(key)) this.extras.set(key, { key, file: true, children: [] });
      return Object.assign(this.extras.get(key), props);
    };
    const buttons = hasRepo ? Object.keys(FILTERS).map((filter) => extra(`filter|${filter}`, {
      filter, label: FILTERS[filter].label, count: passes(filter).reduce((sum, n) => sum + n.count, 0),
    })) : [];
    const shown = passes(this.filter);
    this.roots = [...buttons];
    for (const group of shown) {
      if (group.group === 'staged' || group.group === 'working') {
        this.roots.push(extra(`divider|${group.key}`, { label: '', divider: true }));
      }
      this.roots.push(group);
    }
    if (this.git) this.notice.setBase(!hasRepo ? 'No Git repository is open.' : undefined);
    if (hasRepo && !shown.length) this.roots.push(extra('empty', { label: FILTERS[this.filter].empty }));
    this.refresh();
  }

  refresh() {
    this.redraw.started();
    this.changed.fire(undefined);
  }

  /** The refresh button: asks Git for a new status and reports how it went. */
  refreshNow() {
    return this.notice.track(async () => {
      if (!this.git) throw new Error('Git is not available.');
      if (!this.git.repositories.length) throw new Error('No Git repository is open.');
      await Promise.all(this.git.repositories.map((repo) => this.checkStatus(repo)));
      clearTimeout(this.timer);
      this.build();
      await this.redraw.idle();
    });
  }

  /**
   * Resolves once Git has finished a status. `status()` alone is not proof: it
   * also returns, without an error, when a newer check cancels it halfway.
   */
  async checkStatus(repo, patience = 15000) {
    let finished;
    const done = new Promise((resolve) => { finished = resolve; });
    const subscription = repo.state.onDidChange(() => finished(true));
    let timer;
    try {
      await repo.status();
      const late = new Promise((resolve) => { timer = setTimeout(resolve, patience, false); });
      if (!(await Promise.race([done, late]))) throw new Error('Git did not finish checking for changes.');
    } finally {
      clearTimeout(timer);
      subscription.dispose();
    }
  }

  async show(filter) {
    this.filter = filter;
    this.draw();
    await this.memory.update('changesFilter', filter);
  }

  getChildren(node) {
    this.redraw.started();
    return node ? node.children : this.roots;
  }

  getParent(node) {
    return node.parent;
  }

  /** The buttons at the end of rows, left to right. Open File is only for selected ones. */
  actions() {
    const icon = get('revealChangedFile.icon');
    const title = get('revealChangedFile.destination') === 'explorer2' ? 'Reveal in Explorer 2' : 'Reveal in Explorer';
    return {
      reveal: { icon, title, command: 'revealChangedFile.revealInExplorer' },
      openFile: { icon: 'go-to-file', title: 'Open File', command: 'explorer2.openFile', selected: true },
      discard: { icon: 'discard', title: 'Discard Changes...', command: 'explorer2.discard' },
      stage: { icon: 'add', title: 'Stage Changes', command: 'explorer2.stage' },
      unstage: { icon: 'remove', title: 'Unstage Changes', command: 'explorer2.unstage' },
    };
  }

  buttons(node) {
    const revealed = !node.isGroup && (node.file || get('revealChangedFile.showOnFolders'));
    return [
      revealed && 'reveal',
      node.file && 'openFile',
      DISCARDABLE.includes(node.group) && 'discard',
      node.group === 'staged' ? 'unstage' : 'stage',
    ].filter(Boolean);
  }

  /** Rows can go between the two copies of this view. */
  takesFrom(provider) {
    return provider instanceof ChangesTree;
  }

  inBrowser(node) {
    return !!node.group && !!node.file && !node.gone && isShownInBrowser(node.uri);
  }

  getTreeItem(node, themeId) {
    const { None, Expanded, Collapsed } = vscode.TreeItemCollapsibleState;
    if (!node.group) { // a filter button, divider, or the "No changes." line
      const row = new vscode.TreeItem(node.label, None);
      row.id = node.key;
      row.contextValue = 'info';
      row.row = node.divider ? { divider: true, skip: true } : node.filter ? { alone: true } : { skip: true, glyph: null };
      if (node.filter) {
        const selected = node.filter === this.filter;
        row.iconPath = new vscode.ThemeIcon(selected ? 'record' : 'circle-large-outline');
        row.description = `${node.count}${selected ? ' · selected' : ''}`;
        row.command = { command: 'explorer2.show', title: 'Show', arguments: [this.viewId, node.filter] };
      }
      return row;
    }
    const item = new vscode.TreeItem(node.label, node.file ? None : this.folds.open.has(node.key) ? Expanded : Collapsed);
    item.id = this.folds.id(node.key);
    item.contextValue = node.isGroup ? 'group' : node.file ? 'file' : 'folder';
    item.row = {
      group: node.group,
      draggable: true,
      takesDrops: node.isGroup && node.group !== 'merge',
      buttons: this.buttons(node),
      browser: this.inBrowser(node),
      path: this.onDisk(node) ? node.uri.path : undefined,
    };
    if (node.isGroup) {
      item.iconPath = HEADER_ICONS[node.group];
      if (!item.iconPath) item.row.glyph = null; // no icon at all
      item.description = [node.count, node.repoName].filter(Boolean).join(' · ');
    } else if (node.file) {
      const { status, originalUri, uri } = node.change;
      const renamed = originalUri && originalUri.fsPath !== uri.fsPath;
      item.row.color = statusInfo(status).color;
      item.iconPath = fileIcon(path.basename(uri.fsPath), false, themeId);
      item.tooltip = `${renamed ? `${originalUri.fsPath} → ` : ''}${uri.fsPath} • ${statusInfo(status).text}`;
      item.description = statusInfo(status).letter + (renamed ? ` ← ${path.basename(originalUri.fsPath)}` : '');
      item.command = { command: 'explorer2.openChange', title: 'Open Change', arguments: [this.viewId, node.key] };
    } else {
      item.iconPath = folderIcon(node.label);
      item.tooltip = node.uri.fsPath;
    }
    if (!node.file) {
      item.command = { command: 'explorer2.cycle', title: 'Open, expand all, collapse all', arguments: [this.viewId, node.key] };
    }
    return item;
  }

  /** False for a deleted file, and for a folder with nothing but deleted files. */
  onDisk(node) {
    return !!node.group && !node.isGroup && node.uri.scheme === 'file'
      && (node.file ? !node.gone : node.children.some((n) => this.onDisk(n)));
  }

  below(node) {
    return node.children.flatMap((n) => [n, ...this.below(n)]);
  }

  // --- actions ---

  targets(node, nodes) {
    if (!node) return [...this.view.selection];
    return nodes && nodes.includes(node) ? nodes : [node];
  }

  /** The changed files under these rows, without repeats, limited to some groups. */
  files(nodes, groups) {
    // A row can be older than the latest git status, so look each one up again.
    const current = nodes.map((n) => this.nodes.get(n.key)).filter(Boolean);
    const files = current.flatMap((n) => (n.file ? [n] : this.below(n).filter((c) => c.file)));
    return [...new Set(files)].filter((n) => groups.includes(n.group));
  }

  /** Never calls `action` with an empty list: Git would take that as "everything". */
  async perRepository(files, action, pathsOf = (n) => [n.uri.fsPath]) {
    const byRoot = new Map();
    for (const file of files) {
      const root = file.repo.rootUri.fsPath;
      if (!byRoot.has(root)) byRoot.set(root, { repo: file.repo, paths: new Set() });
      pathsOf(file).forEach((p) => byRoot.get(root).paths.add(p));
    }
    for (const { repo, paths } of byRoot.values()) if (paths.size) await action(repo, [...paths]);
  }

  async stage(nodes) {
    const files = this.files(nodes, STAGEABLE);
    const conflicts = files.filter((n) => n.group === 'merge');
    if (conflicts.length) {
      const answer = await vscode.window.showWarningMessage(
        `Mark ${count(conflicts.length, 'conflicted file')} as resolved?`,
        { modal: true, detail: 'Staging a conflicted file tells Git the conflict is settled.' },
        'Mark as Resolved',
      );
      if (answer !== 'Mark as Resolved') return;
    }
    await this.perRepository(files, (repo, paths) => repo.add(paths));
  }

  async unstage(nodes) {
    // A rename is two staged paths. Undo both, or the old one stays staged as deleted.
    await this.perRepository(this.files(nodes, ['staged']), (repo, paths) => repo.revert(paths), (n) => [
      n.uri.fsPath,
      ...(n.change.status === 3 && n.change.originalUri ? [n.change.originalUri.fsPath] : []),
    ]);
  }

  async discard(nodes) {
    const files = this.files(nodes, DISCARDABLE);
    if (!files.length) return;
    const asked = new Map(files.map((n) => [n, n.change.status]));
    const untracked = files.filter((n) => isUntracked(n.change.status));
    const tracked = files.length - untracked.length;
    const toTrash = vscode.workspace.getConfiguration('git').get('discardUntrackedChangesToTrash', true);
    const button = tracked ? 'Discard' : toTrash ? 'Move to Trash' : 'Delete';
    const answer = await vscode.window.showWarningMessage(
      files.length === 1 ? `Discard changes in “${files[0].label}”?` : `Discard changes in ${files.length} files?`,
      {
        modal: true,
        detail: [
          files.length > 1 && files.slice(0, 10).map((n) => n.label).join('\n')
            + (files.length > 10 ? `\nand ${files.length - 10} more` : ''),
          tracked && `Edits to ${count(tracked, 'tracked file')} will be lost. This cannot be undone.`,
          untracked.length && `${count(untracked.length, 'untracked file')} will be ${toTrash ? 'moved to the Trash' : 'deleted permanently'}.`,
        ].filter(Boolean).join('\n\n'),
      },
      button,
    );
    if (answer !== button) return;
    // Git may have reported again while the question was open. What was agreed to
    // must still hold for every file, or nothing is discarded.
    const same = files.every((n) => {
      const now = this.nodes.get(n.key);
      return now && now.change.status === asked.get(n);
    });
    if (!same) throw new Error('These changes are not the same any more, so nothing was discarded. Try again.');
    await this.perRepository(files, (repo, paths) => repo.clean(paths));
  }

  async pickRepository(node) {
    const known = node || this.view.selection[0];
    if (known && known.repo) return known.repo;
    const repos = this.git ? this.git.repositories : [];
    if (repos.length < 2) return repos[0];
    const pick = await vscode.window.showQuickPick(
      repos.map((repo) => ({ label: path.basename(repo.rootUri.fsPath), description: repo.rootUri.fsPath, repo })),
      { placeHolder: 'Commit in which repository?' },
    );
    return pick && pick.repo;
  }

  /**
   * Asks for the message, then hands over to Git's own commit command. That keeps
   * its signing, hooks, branch protection and "stage everything?" question.
   */
  async commit(node) {
    const repo = await this.pickRepository(node);
    if (!repo) return;
    const written = repo.inputBox.value;
    if (written.includes('\n')) {
      // The prompt below has one line and would flatten this message, so use it as it is.
      const answer = await vscode.window.showInformationMessage(
        'Commit with the message written in Source Control?', { modal: true, detail: written }, 'Commit',
      );
      if (answer !== 'Commit') return;
    } else {
      const branch = repo.state.HEAD && repo.state.HEAD.name;
      const staged = repo.state.indexChanges.length;
      const message = await vscode.window.showInputBox({
        title: `Commit${branch ? ` on ${branch}` : ''} in ${path.basename(repo.rootUri.fsPath)}`,
        prompt: staged ? `${count(staged, 'staged file')} will be committed.` : 'Nothing is staged yet.',
        placeHolder: 'Commit message',
        value: written,
        ignoreFocusOut: true,
        validateInput: (value) => (value.trim() ? undefined : 'Type a commit message.'),
      });
      if (!message || !message.trim()) return;
      repo.inputBox.value = message;
    }
    await vscode.commands.executeCommand('git.commit', repo.rootUri);
  }

  async openChange(node, { pin = false, side: beside = false } = {}) {
    if (!node || !node.file) return;
    const { uri, originalUri, status } = node.change;
    const config = vscode.workspace.getConfiguration('git', node.repo.rootUri);
    const options = { preview: !pin, preserveFocus: !pin, ...(beside && { viewColumn: vscode.ViewColumn.Beside }) };
    if ((node.repo.state.submodules || []).some((s) => path.join(node.repo.rootUri.fsPath, s.path) === uri.fsPath)) {
      await vscode.commands.executeCommand('git.openChange', uri);
      return;
    }
    if ((status === 16 || status === 18) && config.get('mergeEditor', false)) {
      await vscode.commands.executeCommand('git.openMergeEditor', uri);
      return;
    }
    const { left, right, note } = diffSides(status);
    const side = (ref, file) => (ref === 'file' ? file : this.git.toGitUri(file, ref));
    const title = note ? `${node.label} (${note})` : node.label;
    if (left === undefined || !config.get('openDiffOnClick', true)) {
      await vscode.commands.executeCommand('vscode.open', side(right, uri), options, title);
    } else {
      const from = side(left, left === 'HEAD' ? originalUri || uri : uri);
      await vscode.commands.executeCommand('vscode.diff', from, side(right, uri), title, options);
    }
  }

  async openFiles(nodes) {
    const files = nodes.filter((n) => n.file);
    for (const n of files) await vscode.commands.executeCommand('vscode.open', n.uri, { preview: files.length === 1 });
  }

  // --- drag and drop: between the groups, to stage or unstage ---

  handleDrag(nodes, data) {
    const dragged = nodes.filter((n) => n.group);
    if (!dragged.length) return;
    data.set(MIME, new vscode.DataTransferItem(JSON.stringify(dragged.map((n) => n.key))));
    const files = dragged.filter((n) => this.onDisk(n)).map((n) => n.uri.toString());
    if (files.length) data.set('text/uri-list', new vscode.DataTransferItem(files.join('\r\n')));
  }

  async handleDrop(target, data) {
    const own = data.get(MIME);
    if (!target || !target.group || !own) return;
    try {
      const nodes = JSON.parse(await own.asString()).map((key) => this.nodes.get(key)).filter(Boolean);
      const sameRepo = nodes.filter((n) => n.repo.rootUri.fsPath === target.repo.rootUri.fsPath);
      if (target.group === 'staged') await this.stage(sameRepo);
      else if (target.group !== 'merge') await this.unstage(sameRepo);
    } catch (error) {
      vscode.window.showErrorMessage(`Explorer 2: ${error.message}`);
    }
  }
}

module.exports = { ChangesTree };
