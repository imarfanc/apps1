const vscode = require('vscode');
const path = require('path');
const fs = require('fs/promises');
const { execFile } = require('child_process');

/** Runs `git check-ignore` in `cwd`. Rejects if Git cannot answer. */
function checkIgnore(git, cwd, relatives) {
  return new Promise((resolve, reject) => {
    const child = execFile(git, ['check-ignore', '-z', '--stdin'], { cwd, timeout: 10000, maxBuffer: 1 << 28 }, (error, out) => {
      if (error && error.code !== 1) reject(error); // 1 means nothing is ignored
      else resolve(out.split('\0').filter(Boolean).map((name) => name.slice(2)));
    });
    child.stdin.on('error', () => {}); // Git left early, and the callback says why
    child.stdin.end(relatives.map((name) => `./${name}\0`).join('')); // ./ keeps ":name" from being read as pathspec magic
  });
}

/**
 * Asks Git which files it ignores. Git's own rules apply, so tracked files are
 * never ignored, and nested repositories answer for their own files.
 */
class Ignored {
  /** @param git  path of the git program. Without it nothing is ignored until `connect`. */
  constructor(git) {
    this.git = git;
    this.changed = new vscode.EventEmitter();
    this.onDidChange = this.changed.event;
    const watcher = vscode.workspace.createFileSystemWatcher('**/.gitignore');
    const changed = () => this.changed.fire();
    this.repositories = new Map();
    this.disposables = [
      this.changed, watcher,
      watcher.onDidCreate(changed), watcher.onDidChange(changed), watcher.onDidDelete(changed),
    ];
  }

  dispose() {
    this.disposables.forEach((d) => d.dispose());
    this.repositories.forEach((d) => d.dispose());
  }

  /** Uses the built-in Git extension's program, and its news about each repository. */
  async connect() {
    const extension = vscode.extensions.getExtension('vscode.git');
    if (!extension) return;
    const git = await extension.activate();
    const start = () => {
      if (this.git) return;
      const api = git.getAPI(1);
      this.git = api.git.path;
      const watch = (repo) => this.repositories.set(repo, repo.state.onDidChange(() => this.changed.fire()));
      api.repositories.forEach(watch);
      this.disposables.push(
        api.onDidOpenRepository((repo) => { watch(repo); this.changed.fire(); }),
        api.onDidCloseRepository((repo) => {
          this.repositories.get(repo)?.dispose();
          this.repositories.delete(repo);
          this.changed.fire();
        }),
      );
      this.changed.fire();
    };
    if (git.enabled) start();
    else this.disposables.push(git.onDidChangeEnablement((enabled) => { if (enabled) start(); }));
  }

  /** The ignored ones among `paths`. What Git cannot answer counts as not ignored. */
  async among(paths) {
    const ignored = new Set();
    if (!this.git) return ignored;
    const roots = new Map(); // folder -> the repository it is in
    const rootOf = (folder) => {
      if (!roots.has(folder)) {
        roots.set(folder, fs.access(path.join(folder, '.git')).then(() => folder, () => {
          const parent = path.dirname(folder);
          return parent === folder ? undefined : rootOf(parent);
        }));
      }
      return roots.get(folder);
    };
    const repositories = new Map(); // root -> folder -> paths in it
    for (const file of paths) {
      const folder = path.dirname(file);
      const root = await rootOf(folder);
      if (!root) continue;
      if (!repositories.has(root)) repositories.set(root, new Map());
      const folders = repositories.get(root);
      if (!folders.has(folder)) folders.set(folder, []);
      folders.get(folder).push(path.relative(root, file));
    }
    await Promise.all([...repositories].map(async ([root, folders]) => {
      const ask = async (names) => {
        for (const name of await checkIgnore(this.git, root, names)) ignored.add(path.join(root, name));
      };
      try {
        await ask([...folders.values()].flat());
      } catch {
        // One odd path (inside a submodule, say) fails the whole question.
        if (folders.size > 1) for (const names of folders.values()) await ask(names).catch(() => {});
      }
    }));
    return ignored;
  }
}

module.exports = { Ignored };
