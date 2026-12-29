const vscode = require('vscode');
const { openInBrowser } = require('./lib/browser');
const { ChangesTree } = require('./lib/changes');
const { FilesTree } = require('./lib/files');
const { Ignored } = require('./lib/ignored');
const { resetIcons } = require('./lib/icons');
const { Options } = require('./lib/options');
const { activateReveal, syncGitDefault } = require('./lib/reveal');
const { activityBar } = require('./lib/activity');
const { defaultsFile, get } = require('./lib/preferences');

async function activate(context) {
  const ignored = new Ignored();
  const files = new FilesTree('explorer2.files', ignored);
  const changes = new ChangesTree('explorer2.changes', context.workspaceState);
  // The same two trees as activity bar entries. They exist for their icons:
  // VSRustium gives a view dragged there the icon of the container it came from.
  const filesBar = new FilesTree('explorer2.filesBar', ignored);
  const changesBar = new ChangesTree('explorer2.changesBar', context.workspaceState);
  const trees = Object.fromEntries([files, changes, filesBar, changesBar].map((tree) => [tree.viewId, tree]));

  // The tree a row belongs to. With no row (title bar, keyboard), the visible one.
  const owner = (main, bar) => (node) => {
    if (node) return bar.nodes.get(node.key) === node ? bar : main;
    return bar.view.visible && !main.view.visible ? bar : main;
  };
  const filesOf = owner(files, filesBar);
  const changesOf = owner(changes, changesBar);

  const bars = { files: activityBar(context, 'files', filesBar), changes: activityBar(context, 'changes', changesBar) };
  const updateActivityBar = () => Promise.all(Object.values(bars).map((bar) => bar.update()));
  const updateReveal = () => Promise.all(['icon', 'showOnFolders'].map((key) =>
    vscode.commands.executeCommand('setContext', 'explorer2.reveal.' + key, get('revealChangedFile.' + key))));
  const options = new Options();
  options.editDefaults = await defaultsFile(context, async () => {
    await Promise.all([updateActivityBar(), updateReveal(), syncGitDefault(context)]);
    options.refresh?.();
    changes.refresh();
    changesBar.refresh();
  });
  await Promise.all([updateActivityBar(), updateReveal(), context.globalState && syncGitDefault(context)]);
  const toggle = async (name, home) => {
    const on = !bars[name].enabled();
    await vscode.workspace.getConfiguration('explorer2').update(`${name}InActivityBar`, on, vscode.ConfigurationTarget.Global);
    await updateActivityBar();
    if (bars[name].enabled()) await bars[name].show();
    else await vscode.commands.executeCommand(home);
  };

  // Reports in whichever copy is on screen, and quietly redraws the other.
  const refreshShown = (main, bar) => {
    const shown = [main, bar].filter((tree) => tree.view.visible);
    const reporting = shown.length ? shown : [main];
    [main, bar].filter((tree) => !reporting.includes(tree)).forEach((tree) => tree.refresh());
    return Promise.all(reporting.map((tree) => tree.refreshNow()));
  };

  // A menu names its row, and the rows that were shown as selected when it opened.
  const rowsIn = (args) => {
    const [menu] = args;
    if (!menu || typeof menu.explorer2Key !== 'string') return args;
    const tree = trees[menu.explorer2View];
    const node = tree && tree.nodes.get(menu.explorer2Key);
    if (!node) throw new Error('That row is no longer there.');
    return [node, (menu.explorer2Keys || [menu.explorer2Key]).map((key) => tree.nodes.get(key)).filter(Boolean)];
  };

  const command = (name, run) => vscode.commands.registerCommand(`explorer2.${name}`, async (...args) => {
    try {
      return await run(...rowsIn(args));
    } catch (error) {
      vscode.window.showErrorMessage(`Explorer 2: ${error.message || error}`);
    }
  });
  // Rows from either view reach the path commands, which want a uri.
  const onUris = (id) => (node, nodes) => {
    const tree = node && node.group ? changesOf(node) : filesOf(node);
    const uris = tree.targets(node, nodes).filter((n) => n.uri).map((n) => n.uri);
    if (uris.length) return vscode.commands.executeCommand(id, uris[0], uris);
  };
  const showInExplorer2 = async (uri) => {
    if (!(uri instanceof vscode.Uri)) return;
    // Prefer an already visible tree, otherwise use the dedicated shortcut when enabled.
    const tree = files.view.visible || !bars.files.enabled() ? files : filesBar;
    if (await tree.show(uri) === false) {
      vscode.window.showInformationMessage('Explorer 2 could not find this item. Check Files: Exclude and folder access.');
    }
  };

  context.subscriptions.push(
    options,
    command('openOptions', () => options.open()),
    ignored,
    files,
    filesBar,
    changes,
    changesBar,
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration('explorer2')) updateActivityBar();
      if (e.affectsConfiguration('revealChangedFile')) updateReveal();
      if (e.affectsConfiguration('workbench.iconTheme') || e.affectsConfiguration('workbench.tree')
        || e.affectsConfiguration('revealChangedFile')) {
        files.view.update();
        filesBar.view.update();
        changes.refresh();
        changesBar.refresh();
      }
    }),
    vscode.extensions.onDidChange(() => {
      resetIcons();
      for (const { view } of Object.values(trees)) if (view.view) view.allowIcons();
      changes.refresh();
      changesBar.refresh();
      files.refresh();
      filesBar.refresh();
    }),

    command('cycle', (tree, key) => {
      const node = trees[tree] && trees[tree].nodes.get(key);
      return node && !node.file ? trees[tree].folds.click(node) : undefined;
    }),

    command('newFile', (node) => filesOf(node).create(node, false)),
    command('newFolder', (node) => filesOf(node).create(node, true)),
    command('rename', (node) => filesOf(node).rename(node)),
    command('delete', (node, nodes) => filesOf(node).trash(node, nodes)),
    command('refreshFiles', () => refreshShown(files, filesBar)),
    command('collapseFiles', () => {
      for (const tree of [files, filesBar]) {
        if (tree.view.visible || tree === filesOf()) tree.folds.collapseAll();
      }
    }),
    command('openToSide', (node) => vscode.commands.executeCommand('vscode.open', node.uri, vscode.ViewColumn.Beside)),
    command('copyPath', onUris('copyFilePath')),
    command('copyRelativePath', onUris('copyRelativeFilePath')),
    command('revealInFinder', onUris('revealFileInOS')),
    // The tab menu supplies the clicked resource, even when another editor is active.
    command('revealInExplorer2', showInExplorer2),
    command('openInBrowser', (node, nodes) => {
      const tree = node && node.group ? changesOf(node) : filesOf(node);
      return openInBrowser(tree.targets(node, nodes).filter((n) => tree.inBrowser(n)).map((n) => n.uri));
    }),

    command('openChange', (row, key, options) => (typeof row === 'string'
      ? trees[row].openChange(trees[row].nodes.get(key), options) : changesOf(row).openChange(row))),
    command('openFile', (node, nodes) => changesOf(node).openFiles(changesOf(node).targets(node, nodes))),
    command('stage', (node, nodes) => changesOf(node).stage(changesOf(node).targets(node, nodes))),
    command('unstage', (node, nodes) => changesOf(node).unstage(changesOf(node).targets(node, nodes))),
    command('discard', (node, nodes) => changesOf(node).discard(changesOf(node).targets(node, nodes))),
    command('stageAll', () => changes.stage(changes.groups.filter((n) => n.group !== 'merge'))),
    command('unstageAll', () => changes.unstage(changes.groups)),
    command('show', (tree, filter) => trees[tree].show(filter)),
    command('toggleActivityBar', () => toggle('changes', 'workbench.view.scm')),
    command('toggleFilesActivityBar', () => toggle('files', 'workbench.view.explorer')),
    command('resetViews', async () => {
      for (const id of ['explorer2.files', 'explorer2.changes']) {
        await vscode.commands.executeCommand(`${id}.focus`);
        await new Promise((resolve) => setTimeout(resolve, 300)); // the reset acts on the focused view
        await vscode.commands.executeCommand('workbench.action.resetFocusedViewLocation');
      }
    }),
    command('commit', (node) => changesOf(node).commit(node)),
    command('refreshChanges', () => refreshShown(changes, changesBar)),
  );
  activateReveal(context, showInExplorer2);
  return Promise.all([
    changes.connect(),
    changesBar.connect(),
    ignored.connect().catch((error) => console.error('Explorer 2', error)),
  ]);
}

module.exports = { activate };
