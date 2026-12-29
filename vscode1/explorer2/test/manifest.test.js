const { state, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const manifest = require('../package.json');
const { activate } = require('../extension');

test('identity and views are unchanged', () => {
  assert.equal(`${manifest.publisher}.${manifest.name}`, 'local.explorer-2');
  assert.deepEqual(manifest.contributes.views.explorer.map((v) => v.id), ['explorer2.files']);
  assert.deepEqual(manifest.contributes.views.scm.map((v) => v.id), ['explorer2.changes']);
});

test('the files views are drawn by the extension, with their menus and keys', () => {
  const { views, menus, keybindings } = manifest.contributes;
  for (const [place, type] of [['explorer', 'webview'], ['explorer2-files', 'webview'], ['scm', 'webview'], ['explorer2-changes', 'webview']]) {
    assert.deepEqual(views[place].map((v) => v.type), [type]);
  }
  const of = (view) => menus['webview/context'].filter((m) => m.when.includes(`explorer2\\.${view}/`));
  const names = of('files').map((m) => m.command.replace('explorer2.', ''));
  assert.deepEqual(names, ['newFile', 'newFolder', 'openToSide', 'openInBrowser', 'revealInFinder', 'copyPath', 'copyRelativePath', 'rename', 'delete']);
  assert.deepEqual(of('changes').map((m) => m.command.replace('explorer2.', '')),
    ['openChange', 'openFile', 'openInBrowser', 'stage', 'unstage', 'discard', 'commit', 'revealInFinder', 'copyPath', 'copyRelativePath']);
  for (const { when } of menus['webview/context']) assert.match(when, /^webviewId =~ \/\^explorer2\\\.(files|changes)\/ .*explorer2Kind/);
  assert.equal(menus['view/item/context'], undefined); // only VS Code's own trees use it
  // `listFocus` is never set in a webview.
  for (const { when } of keybindings.slice(0, 2)) assert.equal(when, 'focusedView =~ /^explorer2\\.files/ && !inputFocus');
});

test('file tabs offer Reveal in Explorer 2 after Finder and Explorer View', () => {
  const { commands, menus } = manifest.contributes;
  const command = 'explorer2.revealInExplorer2';
  assert.equal(commands.find((item) => item.command === command).title, 'Reveal in Explorer 2');
  assert.deepEqual(menus['editor/title/context'], [{ command, when: 'isFileSystemResource', group: '2_files@2' }]);
  assert.equal(menus.commandPalette.find((item) => item.command === command).when, 'false');
});

test('More Actions contains options and only the current view’s Activity Bar toggle', () => {
  const menus = manifest.contributes.menus['view/title'];
  const options = 'explorer2.openOptions';
  const files = 'explorer2.toggleFilesActivityBar';
  const changes = 'explorer2.toggleActivityBar';
  const actions = menus.filter(({ command }) => [options, files, changes].includes(command));
  for (const { group } of actions) assert.doesNotMatch(group, /^navigation(@|$)/);
  for (const [view, toggle] of [['files', files], ['changes', changes]]) {
    for (const { id } of Object.values(manifest.contributes.views).flat().filter((v) => v.id.startsWith('explorer2.' + view))) {
      const matching = actions.filter(({ when }) => new RegExp(when.split('/')[1]).test(id));
      assert.deepEqual(matching.map(({ command }) => command).sort(), [options, toggle], id);
    }
  }
});

test('each activity bar entry has its own icon', () => {
  const icons = manifest.contributes.viewsContainers.activitybar.map((c) => c.icon);
  assert.equal(new Set(icons).size, 6);
  const { variants } = require('../lib/activity');
  for (const name of ['files', 'changes']) {
    const choices = variants(name);
    assert.equal(choices.length, 3);
    for (const { container, icon, id } of choices) {
      assert.equal(manifest.contributes.viewsContainers.activitybar.find(c => c.id === container).icon, icon);
      assert.ok(id.startsWith('explorer2.' + name + 'Bar'));
    }
  }
  icons.push(manifest.icon);
  icons.forEach((icon) => assert.ok(fs.existsSync(path.join(__dirname, '..', icon)), icon));
});

test('package.json and the code agree on commands', async () => {
  reset();
  await activate({ subscriptions: [], workspaceState: { get() {}, async update() {} } });
  const { commands, menus, keybindings } = manifest.contributes;
  const declared = commands.map((c) => c.command).sort();
  assert.deepEqual(Object.keys(state.registered).sort(), declared);
  for (const entry of [...Object.values(menus).flat(), ...keybindings]) assert.ok(declared.includes(entry.command), entry.command);
  for (const entry of menus['view/title']) assert.match(entry.when, /^view (==|=~) .*explorer2/);
});

test('the Reveal in Explorer icon has a drawing for every choice', () => {
  const { GLYPHS } = require('../media/glyphs');
  const { properties } = manifest.contributes.configuration.find((c) => c.properties['revealChangedFile.icon']);
  assert.ok(properties['revealChangedFile.icon'].enum.includes(require('../lib/schema').sourceDefaults()['revealChangedFile.icon']));
  for (const name of properties['revealChangedFile.icon'].enum) assert.ok(GLYPHS[name], name);
});

test('the README installs the version produced by packaging', () => {
  const readme = fs.readFileSync(path.join(__dirname, '..', 'README.md'), 'utf8');
  assert.ok(readme.includes(`release/${manifest.name}-$(node -p 'require("./package.json").version').vsix`));
});

test('every tree and Activity Bar variant retains its webview when hidden', async (t) => {
  const { vscode } = require('./fake-vscode');
  reset();
  const register = t.mock.method(vscode.window, 'registerWebviewViewProvider');
  const subscriptions = [];
  t.after(() => subscriptions.forEach((item) => item.dispose()));
  await activate({ subscriptions, workspaceState: new Map() });
  const retained = register.mock.calls.map(({ arguments: [id, , options] }) => {
    assert.equal(options.webviewOptions.retainContextWhenHidden, true, id);
    return id;
  });
  assert.deepEqual(retained.sort(), Object.values(manifest.contributes.views).flat().map((view) => view.id).sort());
});
