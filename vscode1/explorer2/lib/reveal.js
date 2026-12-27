// Reveal Changed File, once its own extension. The command and setting names
// are still `revealChangedFile.*`, so old settings and key bindings keep working.
const vscode = require("vscode");
const { get, preference } = require("./preferences");

// Source Control hands the command one item per selected row. Each item is a
// file address (Uri) or an object that carries one.
function uriFrom(value) {
  if (!value) return undefined;
  if (value instanceof vscode.Uri) return value;
  // Changes 2 passes the exact file or folder, not a list of descendants.
  if (value.uri instanceof vscode.Uri) return value.uri;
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

async function reveal(uri, showInExplorer2) {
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

  if (get("revealChangedFile.destination") === "explorer2") {
    await showInExplorer2(target);
  } else {
    await vscode.commands.executeCommand("revealInExplorer", target);
  }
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

async function run(uri, showInExplorer2) {
  if (!uri) return;
  try {
    await reveal(uri, showInExplorer2);
  } catch (error) {
    vscode.window.showErrorMessage(
      `Reveal Changed File couldn't show ${baseName(uri)}: ${error?.message || error}`,
    );
  }
}

// Git draws this button itself. Only remove a Git setting that we supplied
// for a personal default, and leave explicit user and workspace choices alone.
async function syncGitDefault(context) {
  const { info, fallback } = preference("revealChangedFile.hideOpenFileIcon");
  const git = vscode.workspace.getConfiguration("git");
  const linked = git.inspect("showInlineOpenFileAction");
  const key = "gitIconFromDefaults";
  const supplied = context.globalState.get(key) === true;
  if (info.globalValue !== undefined || info.workspaceValue !== undefined || info.workspaceFolderValue !== undefined ||
      linked?.workspaceValue !== undefined || linked?.workspaceFolderValue !== undefined) return;
  if (linked?.globalValue !== undefined && !(supplied && linked.globalValue === false)) return;
  if (!fallback && !supplied) return;
  try {
    const next = fallback ? false : undefined;
    if (linked?.globalValue !== next) await git.update("showInlineOpenFileAction", next, vscode.ConfigurationTarget.Global);
    if (supplied !== fallback) await context.globalState.update(key, fallback || undefined);
  } catch (error) {
    vscode.window.showWarningMessage(`Explorer 2 couldn't apply the Git icon default: ${error.message}`);
  }
}

// "Hide Open File icon" and Cursor's own git.showInlineOpenFileAction are the
// same switch, opposite ways round. When one changes, set the other to match.
async function syncOpenFileSetting(event) {
  if (!event.affectsConfiguration("revealChangedFile.hideOpenFileIcon") &&
      !event.affectsConfiguration("git.showInlineOpenFileAction")) return;
  const ours = vscode.workspace.getConfiguration("revealChangedFile");
  const git = vscode.workspace.getConfiguration("git");
  // A workspace override must never be copied back to the user's preferences.
  for (const item of [ours.inspect?.("hideOpenFileIcon"), git.inspect?.("showInlineOpenFileAction")]) {
    if (item?.workspaceValue !== undefined || item?.workspaceFolderValue !== undefined) return;
  }
  const hide = get("revealChangedFile.hideOpenFileIcon") === true;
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

// Explorer folder cycle: open, expand everything inside, collapse everything.
// There is no API for the Explorer's selection or for "expand all", so read the
// selected path through Copy Path and expand by revealing items inside.
const CYCLE = "revealChangedFile.cycleFolder";
const MAX_FOLDERS = 200;
const SKIP = new Set([".git", "node_modules"]);
const nextStep = new Map();
let busy = false;

async function selectedUri() {
  const before = await vscode.env.clipboard.readText();
  try {
    await vscode.env.clipboard.writeText("");
    await vscode.commands.executeCommand("copyFilePath");
    const path = await vscode.env.clipboard.readText();
    if (!path) return undefined;
    const root = vscode.workspace.workspaceFolders?.[0]?.uri;
    const file = vscode.Uri.file(path);
    return root && root.scheme !== "file" ? root.with({ path: file.path }) : file;
  } finally {
    await vscode.env.clipboard.writeText(before);
  }
}

async function children(folder) {
  const entries = await vscode.workspace.fs.readDirectory(folder);
  // Hidden entries last: files.exclude may keep them out of the Explorer.
  entries.sort(([a], [b]) => a.startsWith(".") - b.startsWith("."));
  return entries.map(([name, type]) => ({
    uri: vscode.Uri.joinPath(folder, name),
    isFolder: type === vscode.FileType.Directory,
    name,
  }));
}

// The folder and every folder inside it, parents before children.
async function tree(folder) {
  const found = [{ uri: folder, items: await children(folder) }];
  for (let i = 0; i < found.length && found.length < MAX_FOLDERS; i++) {
    for (const item of found[i].items) {
      if (found.length >= MAX_FOLDERS) break;
      if (item.isFolder && !SKIP.has(item.name)) {
        found.push({ uri: item.uri, items: await children(item.uri) });
      }
    }
  }
  return found;
}

const show = (uri) => vscode.commands.executeCommand("revealInExplorer", uri);

async function cycleFolder() {
  if (busy) return;
  busy = true;
  try {
    const folder = await selectedUri();
    if (!folder) return;
    const key = folder.toString();
    const step = nextStep.get(key) || 0;
    if (step === 0) {
      const [first] = await children(folder);
      if (first) await show(first.uri);
    } else if (step === 1) {
      for (const { items } of await tree(folder)) {
        const open = items.some((item) => item.isFolder && !SKIP.has(item.name));
        if (!open && items.length) await show(items[0].uri);
      }
    } else {
      for (const { uri, items } of (await tree(folder)).reverse()) {
        if (uri.toString() === key || !items.length) continue;
        await show(uri);
        await vscode.commands.executeCommand("list.collapse");
      }
      await show(folder);
      await vscode.commands.executeCommand("list.collapse");
    }
    if (step !== 2) await show(folder);
    nextStep.set(key, (step + 1) % 3);
  } catch (error) {
    vscode.window.showErrorMessage(`Cycle Folder failed: ${error?.message || error}`);
  } finally {
    busy = false;
  }
}

const OLD_EXTENSION = "local.reveal-changed-file";

// The old extension registers the same commands, and a second registration
// fails. While it is installed, leave the work to it and say what to do.
async function askToUninstall() {
  const show = "Show It";
  const answer = await vscode.window.showWarningMessage(
    "Reveal Changed File is now part of Explorer 2. Uninstall the old Reveal Changed File extension, then reload the window.",
    show,
  );
  if (answer === show) {
    await vscode.commands.executeCommand("workbench.extensions.search", "@installed reveal changed file");
  }
}

function activateReveal(context, showInExplorer2) {
  if (vscode.extensions.getExtension(OLD_EXTENSION)) {
    askToUninstall().catch(() => {});
    return;
  }
  // One command per icon choice (package.json shows only the chosen one).
  // They all do the same thing; only the picture differs.
  for (const { command } of require("../package.json").contributes.commands) {
    if (!command.startsWith("revealChangedFile.") || command === CYCLE) continue;
    const folder = command.startsWith("revealChangedFile.revealFolderInExplorer");
    const handler = (...resources) => {
      const uris = resources.map(uriFrom).filter(Boolean);
      if (uris.length) return run(folder ? sharedFolder(uris) : uris[0], showInExplorer2);
    };
    context.subscriptions.push(vscode.commands.registerCommand(command, handler));
  }
  context.subscriptions.push(vscode.commands.registerCommand(CYCLE, cycleFolder));
  context.subscriptions.push(vscode.workspace.onDidChangeConfiguration(syncOpenFileSetting));
}

module.exports = { activateReveal, syncGitDefault };
