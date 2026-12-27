const vscode = require('vscode');
const { schema, valid, parse, sourceDefaults } = require('./schema');
const bundled = sourceDefaults();
let personal = {};

// VS Code's get() includes the manifest default. Only explicit settings should
// win over a personal default, including explicit false and explicit resets.
function preference(id) {
  const [section, key] = id.split('.');
  const config = vscode.workspace.getConfiguration(section);
  const info = config.inspect?.(key);
  const base = bundled[id] === schema[id].default ? info?.defaultValue ?? bundled[id] : bundled[id];
  const fallback = personal[id] ?? base;
  const value = info ? info.workspaceFolderValue ?? info.workspaceValue ?? info.globalValue ?? fallback
    : config.get(key, fallback);
  return { value, fallback, info };
}
const get = (id) => preference(id).value;

// Keep the editable copy outside the extension installation so upgrades preserve it.
async function defaultsFile(context, changed) {
  personal = {};
  const dir = context.globalStorageUri;
  if (!dir) return;
  const uri = vscode.Uri.joinPath(dir, 'defaults.json');
  let generation = 0;
  const load = async (notify = true) => {
    const request = ++generation;
    let next;
    try {
      next = parse(Buffer.from(await vscode.workspace.fs.readFile(uri)).toString('utf8'));
    } catch (error) {
      if (request !== generation) return;
      if (error.code === 'FileNotFound') next = {};
      else {
        vscode.window.showWarningMessage('Explorer 2 defaults unchanged. ' + error.message);
        return;
      }
    }
    if (request !== generation || JSON.stringify(next) === JSON.stringify(personal)) return;
    personal = next;
    if (notify) await changed();
  };
  // A watcher on a directory that does not exist yet can miss the first save.
  await vscode.workspace.fs.createDirectory(dir);
  const watcher = vscode.workspace.createFileSystemWatcher(new vscode.RelativePattern(dir, 'defaults.json'));
  context.subscriptions.push(watcher, watcher.onDidChange(load), watcher.onDidCreate(load), watcher.onDidDelete(load));
  context.subscriptions.push(vscode.workspace.onDidSaveTextDocument((document) => {
    if (document.uri.toString() === uri.toString()) return load();
  }));
  await load(false);
  return async () => {
    try {
      await vscode.workspace.fs.stat(uri);
    } catch (error) {
      if (error.code !== 'FileNotFound') throw error;
      const content = JSON.stringify(bundled, null, 2) + '\n';
      await vscode.workspace.fs.writeFile(uri, Buffer.from(content));
    }
    await vscode.window.showTextDocument(uri, { preview: false });
  };
}

module.exports = { defaultsFile, get, preference, schema, valid, parse };
