const vscode = require("vscode");

// Source Control hands the command one item per selected row. Each item is a
// file address (Uri) or an object that carries one.
function uriFrom(value) {
  if (!value) return undefined;
  if (value instanceof vscode.Uri) return value;
  if (value.resourceUri instanceof vscode.Uri) return value.resourceUri;
  if (value.sourceUri instanceof vscode.Uri) return value.sourceUri;
  return undefined;
}

async function exists(uri) {
  try {
    await vscode.workspace.fs.stat(uri);
    return true;
  } catch {
    return false;
  }
}

// A deleted file is no longer in the Explorer, so show the closest folder
// that still exists instead. Stops at the workspace folder it belongs to.
async function closestExisting(uri, workspaceFolder) {
  let current = uri;
  while (!(await exists(current))) {
    const parent = vscode.Uri.joinPath(current, "..");
    if (parent.toString() === current.toString()) return undefined;
    if (!parent.path.startsWith(workspaceFolder.uri.path)) return undefined;
    current = parent;
  }
  return current;
}

async function reveal(uri) {
  const workspaceFolder = vscode.workspace.getWorkspaceFolder(uri);
  if (!workspaceFolder) {
    vscode.window.showInformationMessage(
      `${baseName(uri)} is outside the folders open in this window, so the Explorer can't show it.`,
    );
    return;
  }

  const target = await closestExisting(uri, workspaceFolder);
  if (!target) {
    vscode.window.showInformationMessage(`${baseName(uri)} was deleted, and so was its folder.`);
    return;
  }
  if (target.toString() !== uri.toString()) {
    vscode.window.setStatusBarMessage(
      `${baseName(uri)} was deleted. Showing ${baseName(target)} instead.`,
      4000,
    );
  }

  await vscode.commands.executeCommand("revealInExplorer", target);
}

function baseName(uri) {
  return uri.path.split("/").filter(Boolean).pop() || uri.path;
}

// A folder row doesn't hand over the folder itself: Source Control hands over
// every changed file inside it. The folder is the deepest one they all share.
function sharedFolder(uris) {
  const folders = uris.map((uri) => vscode.Uri.joinPath(uri, ".."));
  const first = folders[0];
  if (folders.some((uri) => uri.scheme !== first.scheme || uri.authority !== first.authority)) {
    return undefined;
  }
  let parts = first.path.split("/");
  for (const uri of folders.slice(1)) {
    const other = uri.path.split("/");
    let same = 0;
    while (same < parts.length && same < other.length && parts[same] === other[same]) same++;
    parts = parts.slice(0, same);
  }
  return first.with({ path: parts.join("/") || "/" });
}

async function run(uri) {
  if (!uri) return;
  try {
    await reveal(uri);
  } catch (error) {
    vscode.window.showErrorMessage(
      `Reveal Changed File couldn't show ${baseName(uri)}: ${error?.message || error}`,
    );
  }
}

// A file row. With several rows selected, show the first one: the Explorer
// can only highlight one item at a time.
function revealFile(...resources) {
  return run(resources.map(uriFrom).find(Boolean));
}

// A folder row (tree view only).
function revealFolder(...resources) {
  const uris = resources.map(uriFrom).filter(Boolean);
  return run(uris.length ? sharedFolder(uris) : undefined);
}

// "Hide Open File icon" and Cursor's own git.showInlineOpenFileAction are the
// same switch, opposite ways round. When one changes, set the other to match.
async function syncOpenFileSetting(event) {
  const ours = vscode.workspace.getConfiguration("revealChangedFile");
  const git = vscode.workspace.getConfiguration("git");
  const hide = ours.get("hideOpenFileIcon", false) === true;
  const shown = git.get("showInlineOpenFileAction", true) !== false;
  if (hide !== shown) return; // already in step
  const global = vscode.ConfigurationTarget.Global;
  try {
    if (event.affectsConfiguration("revealChangedFile.hideOpenFileIcon")) {
      await git.update("showInlineOpenFileAction", !hide, global);
    } else if (event.affectsConfiguration("git.showInlineOpenFileAction")) {
      await ours.update("hideOpenFileIcon", !shown, global);
    }
  } catch (error) {
    vscode.window.showWarningMessage(
      `Reveal Changed File couldn't change the Open File icon setting: ${error?.message || error}`,
    );
  }
}

function activate(context) {
  // One command per icon choice (package.json shows only the chosen one).
  // They all do the same thing; only the picture differs.
  for (const { command } of require("./package.json").contributes.commands) {
    const handler = command.startsWith("revealChangedFile.revealFolderInExplorer")
      ? revealFolder
      : revealFile;
    context.subscriptions.push(vscode.commands.registerCommand(command, handler));
  }
  context.subscriptions.push(vscode.workspace.onDidChangeConfiguration(syncOpenFileSetting));
}

function deactivate() {}

module.exports = { activate, deactivate };
