const { vscode, reset } = require('./fake-vscode');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { FilesTree } = require('../lib/files');
const { Ignored } = require('../lib/ignored');

function setup(t, files) {
  const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'explorer2-git-')));
  t.after(() => fs.rmSync(base, { recursive: true }));
  const git = (...args) => execFileSync('git', args, { cwd: base, stdio: 'pipe' });
  for (const [file, text] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(base, file)), { recursive: true });
    fs.writeFileSync(path.join(base, file), text);
  }
  git('init', '-q');
  reset([base]);
  const at = (file) => path.join(base, file);
  const among = async (...names) => [...await new Ignored('git').among(names.map(at))].map((p) => path.relative(base, p)).sort();
  return { base, git, at, among };
}

test("Git's rules decide, including nested files, exceptions and tracked files", async (t) => {
  const { git, among } = setup(t, {
    '.gitignore': '/build/\n*.log\n!keep.log\n', 'build/out/x.js': '', 'a.log': '', 'keep.log': '', 'forced.log': '',
    'sub/.gitignore': 'local\n', 'sub/local': '', local: '', ':(top)odd.log': '', 'spaced name.log': '',
  });
  git('add', '-f', 'forced.log');
  assert.deepEqual(
    await among('build', 'build/out/x.js', 'a.log', 'keep.log', 'forced.log', 'sub', 'sub/local', 'local', ':(top)odd.log', 'spaced name.log'),
    [':(top)odd.log', 'a.log', 'build', 'build/out/x.js', 'spaced name.log', 'sub/local'],
  );
});

test('a nested repository answers for itself, and one bad path does not spoil the rest', async (t) => {
  const { base, among } = setup(t, { '.gitignore': '*.log\n', 'a.log': '', 'inner/b.log': '', 'inner/c.tmp': '', 'inner/.gitignore': '*.tmp\n', 'real/d.log': '' });
  execFileSync('git', ['init', '-q'], { cwd: path.join(base, 'inner') });
  fs.symlinkSync('real', path.join(base, 'link'));
  assert.deepEqual(await among('a.log', 'inner/b.log', 'inner/c.tmp', 'link/d.log'), ['a.log', 'inner/c.tmp']);
});

test('without Git, or outside a repository, nothing is ignored', async (t) => {
  const { base, at } = setup(t, { 'a.log': '', '.gitignore': '*.log' });
  assert.equal((await new Ignored().among([at('a.log')])).size, 0);
  assert.equal((await new Ignored('/no/such/git').among([at('a.log')])).size, 0);
  assert.equal((await new Ignored('git').among([path.join(path.dirname(base), 'x')])).size, 0);
});

test('ignored folders pass it on, and rows follow a changed .gitignore', async (t) => {
  const { at } = setup(t, { '.gitignore': '/reports/\n', 'reports/old/x.html': '', 'src/y.js': '' });
  let redraws = 0;
  const ignored = new Ignored('git');
  const tree = new FilesTree('explorer2.files', ignored, (...args) => Object.assign(
    vscode.window.createTreeView(...args), { update: async () => { redraws++; } },
  ));
  t.after(() => { tree.dispose(); ignored.dispose(); });
  await tree.getChildren();
  const find = (file) => tree.find(vscode.Uri.file(at(file)));
  const reports = await find('reports');
  await tree.markIgnored();
  assert.equal(redraws, 1);
  // Read afterwards: ignored at once, before Git is asked again.
  assert.equal((await find('reports/old/x.html')).ignored, true);
  const item = tree.getTreeItem(reports);
  assert.equal(item.row.ignored, true);
  assert.match(item.tooltip, /Ignored by Git$/);
  assert.equal(tree.getTreeItem(await find('src/y.js')).row.ignored, false);
  await tree.markIgnored();
  assert.equal(redraws, 1, 'nothing changed, so nothing is drawn');
  fs.writeFileSync(at('.gitignore'), 'src\n');
  await tree.markIgnored();
  assert.deepEqual([reports.ignored, (await find('reports/old/x.html')).ignored, (await find('src/y.js')).ignored], [false, false, true]);
});
