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

test('each activity bar entry has its own icon', () => {
  const icons = manifest.contributes.viewsContainers.activitybar.map((c) => c.icon);
  assert.equal(new Set(icons).size, 2);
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
  assert.equal(properties['revealChangedFile.icon'].default, 'eye');
  for (const name of properties['revealChangedFile.icon'].enum) assert.ok(GLYPHS[name], name);
});

test('the README installs this version', () => {
  const readme = fs.readFileSync(path.join(__dirname, '..', 'README.md'), 'utf8');
  assert.ok(readme.includes(`release/explorer-2-${manifest.version}.vsix`));
});
