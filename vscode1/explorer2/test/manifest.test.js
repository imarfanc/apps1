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

test('Changes 2 provides one inline stage and discard action without selection', () => {
  const { configuration, menus } = manifest.contributes;
  const actions = menus['view/item/context'].filter(m => m.group.startsWith('inline'));
  for (const id of ['explorer2.stage', 'explorer2.discard']) {
    const matches = actions.filter(m => m.command === id);
    assert.equal(matches.length, 1);
    const { when } = matches[0];
    assert.doesNotMatch(when, /selected/);
    const [view, item] = [...when.matchAll(/=~ \/([^/]+)\//g)].map(m => new RegExp(m[1]));
    for (const name of ['explorer2.changes', 'explorer2.changesBar']) assert.match(name, view);
    for (const kind of ['file', 'folder', 'group']) {
      for (const group of ['working', 'untracked']) assert.match(`${group}.${kind}|`, item);
      assert.doesNotMatch(`staged.${kind}|`, item);
    }
  }
  const icon = configuration.find(c => c.properties['revealChangedFile.icon']).properties['revealChangedFile.icon'];
  assert.equal(icon.default, 'eye');
  assert.ok(actions.some(m => m.command === 'revealChangedFile.revealInExplorer.eye'));
});
