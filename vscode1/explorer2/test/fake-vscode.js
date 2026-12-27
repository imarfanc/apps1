// A small stand-in for the `vscode` module, with real files on disk, so the
// trees can run under plain node. Require this before anything in lib/.
const Module = require('module');
const fsp = require('fs/promises');
const path = require('path');

class Uri {
  constructor(scheme, p, query = '') { Object.assign(this, { scheme, authority: '', path: p, query }); }
  static file(p) { return new Uri('file', p); }
  static parse(text) { const u = new URL(text); return new Uri(u.protocol.slice(0, -1), decodeURIComponent(u.pathname)); }
  static joinPath(uri, ...parts) { return new Uri(uri.scheme, path.posix.join(uri.path, ...parts)); }
  with(change) { return Object.assign(new Uri(this.scheme, this.path, this.query), change); }
  get fsPath() { return this.path; }
  toString() { return `${this.scheme}://${encodeURI(this.path)}${this.query ? `?${this.query}` : ''}`; }
}

class EventEmitter {
  constructor() {
    this.listeners = new Set();
    this.event = (fn) => { this.listeners.add(fn); return { dispose: () => this.listeners.delete(fn) }; };
  }
  fire(value) { this.listeners.forEach((fn) => fn(value)); }
  dispose() { this.listeners.clear(); }
}

class WorkspaceEdit {
  constructor() { this.steps = []; }
  createFile(uri) { this.steps.push(['create', uri]); }
  renameFile(from, to) { this.steps.push(['rename', from, to]); }
}

const state = {};
function reset(folders = []) {
  Object.assign(state, {
    folders: folders.map((p) => ({ uri: Uri.file(p), name: path.basename(p) })),
    settings: { 'files.exclude': { '**/.git': true, '**/.DS_Store': true } },
    answers: [], dialogs: [], errors: [], commands: [], trashed: [], reveals: [], configListeners: [], registered: {}, webviews: {}, extensions: {}, documents: [], external: [], clipboard: '', explorerSelection: '',
  });
}
reset();

// Questions take the next queued answer. A function answer gets the dialog.
async function ask(kind, message, options, ...buttons) {
  state.dialogs.push({ kind, message, options, buttons });
  const answer = state.answers.shift();
  return typeof answer === 'function' ? answer({ message, options, buttons }) : answer;
}
const notFound = (error) => { throw Object.assign(error, { code: error.code === 'ENOENT' ? 'FileNotFound' : error.code }); };
const none = () => ({ dispose() {} });

const vscode = {
  Uri, EventEmitter, WorkspaceEdit,
  FileType: { Unknown: 0, File: 1, Directory: 2, SymbolicLink: 64 },
  TreeItemCollapsibleState: { None: 0, Collapsed: 1, Expanded: 2 },
  StatusBarAlignment: { Left: 1 },
  ConfigurationTarget: { Global: 1 },
  env: { openExternal: async (uri) => { state.external.push(uri); return true; }, clipboard: { readText: async () => state.clipboard, writeText: async (text) => { state.clipboard = text; } } },
  ViewColumn: { Active: -1, Beside: -2 },
  TreeItem: class { constructor(label, collapsibleState) { Object.assign(this, { label, collapsibleState }); } },
  ThemeIcon: Object.assign(class { constructor(id) { this.id = id; } }, { Folder: 'theme-folder' }),
  ThemeColor: class { constructor(id) { this.id = id; } },
  DataTransfer: Map,
  DataTransferItem: class { constructor(value) { this.value = value; } async asString() { return this.value; } },
  extensions: { getExtension: (id) => state.extensions[id], onDidChange: none },
  commands: {
    registerCommand(id, fn) {
      if (state.registered[id]) throw new Error(`command '${id}' already exists`);
      state.registered[id] = fn;
      return none();
    },
    async executeCommand(id, ...args) {
      state.commands.push([id, ...args]);
      if (id === 'copyFilePath') state.clipboard = state.explorerSelection;
    },
  },
  window: {
    createStatusBarItem: () => ({ shown: false, show() { this.shown = true; }, hide() { this.shown = false; }, dispose() { this.shown = false; } }),
    createTreeView(id, options) {
      const select = new EventEmitter();
      const expand = new EventEmitter();
      const collapse = new EventEmitter();
      return {
        id, options, selection: [],
        onDidChangeSelection: select.event, select: (nodes) => select.fire({ selection: nodes }),
        onDidExpandElement: expand.event, onDidCollapseElement: collapse.event,
        async reveal(node, opts) {
          state.reveals.push([node.label, opts]);
          if (opts.select) this.selection = [node];
        },
        dispose() {},
      };
    },
    registerFileDecorationProvider: none,
    registerWebviewViewProvider: (id, provider) => { state.webviews[id] = provider; return none(); },
    showInputBox: (options) => ask('input', options.title, options),
    showWarningMessage: (message, options, ...buttons) => ask('warning', message, options, ...buttons),
    showInformationMessage: (message, options, ...buttons) => ask('info', message, options, ...buttons),
    showErrorMessage: async (message) => { state.errors.push(message); },
    showQuickPick: (items) => ask('pick', '', items),
    showWorkspaceFolderPick: () => ask('folder'),
    setStatusBarMessage: (message) => { state.dialogs.push({ kind: 'status', message }); },
  },
  workspace: {
    get workspaceFolders() { return state.folders; },
    get textDocuments() { return state.documents; },
    getConfiguration: (section) => ({
      get: (key, fallback) => state.settings[`${section}.${key}`] ?? fallback,
      update: async (key, value) => { state.settings[`${section}.${key}`] = value; },
    }),
    getWorkspaceFolder: (uri) => state.folders.find((f) => uri.path.startsWith(`${f.uri.path}/`)),
    createFileSystemWatcher: () => ({ onDidCreate: none, onDidChange: none, onDidDelete: none, dispose() {} }),
    onDidChangeWorkspaceFolders: none,
    onDidChangeConfiguration(fn) {
      state.configListeners.push(fn);
      return { dispose() { state.configListeners = state.configListeners.filter((listener) => listener !== fn); } };
    },
    async applyEdit(edit) {
      for (const [step, from, to] of edit.steps) {
        if (step === 'create') {
          await fsp.mkdir(path.dirname(from.path), { recursive: true });
          await fsp.writeFile(from.path, '', { flag: 'wx' });
        } else await fsp.rename(from.path, to.path);
      }
      return true;
    },
    fs: {
      async readDirectory(uri) {
        const entries = await fsp.readdir(uri.path, { withFileTypes: true }).catch(notFound);
        return entries.map((e) => [e.name, e.isDirectory() ? 2 : 1]);
      },
      stat: (uri) => fsp.stat(uri.path).catch(notFound),
      createDirectory: (uri) => fsp.mkdir(uri.path, { recursive: true }),
      copy: (from, to) => fsp.cp(from.path, to.path, { recursive: true, force: false, errorOnExist: true }),
      async delete(uri, options) { state.trashed.push([uri.path, options]); },
    },
  },
};

const load = Module._load;
Module._load = function (request, ...rest) {
  return request === 'vscode' ? vscode : load.call(this, request, ...rest);
};

module.exports = { vscode, state, reset };
