const test = require('node:test');
const assert = require('node:assert/strict');
const m = require('../lib/model');

test('files.exclude patterns', () => {
  const cases = [
    ['**/.git', '.git', true], ['**/.git', 'a/b/.git', true], ['**/.git', 'a/.github', false],
    ['node_modules', 'node_modules', true], ['node_modules', 'a/node_modules', false],
    ['**/*.log', 'x/y.log', true], ['*.log', 'x/y.log', false],
    ['dist/**', 'dist', true], ['dist/**', 'dist/a/b', true], ['dist/**', 'distant', false],
    ['src/**/*.js', 'src/a.js', true], ['src/**/*.js', 'src/x/y/a.js', true],
    ['**/*.{js,map}', 'a/b.map', true], ['**/{out,{tmp,cache}}', 'q/cache', true],
    ['file?.txt', 'file1.txt', true], ['file[0-9].txt', 'filex.txt', false], ['file[!0-9].txt', 'filex.txt', true],
    ['a.b', 'axb', false], ['broken{', 'broken{', true],
  ];
  for (const [glob, file, expected] of cases) {
    assert.equal(m.compileExcludes({ [glob]: true })(file, new Set()), expected, `${glob} on ${file}`);
  }
  assert.equal(m.compileExcludes({ '**/*.js': false })('a.js', new Set()), false);
  assert.equal(m.compileExcludes(undefined)('a.js', new Set()), false);
});

test('files.exclude "when" looks at siblings', () => {
  const hidden = m.compileExcludes({ '**/*.js': { when: '$(basename).ts' } });
  assert.equal(hidden('src/a.js', new Set(['a.js', 'a.ts'])), true);
  assert.equal(hidden('src/b.js', new Set(['b.js', 'a.ts'])), false);
});

test('names', () => {
  for (const bad of ['', '  ', ' a', 'a ', 'a/b', 'a\\b', '.', '..', 'x'.repeat(256)]) assert.ok(m.nameProblem(bad), bad);
  for (const good of ['a.txt', '.env', 'two words']) assert.equal(m.nameProblem(good), undefined);
  assert.equal(m.nameProblem('a/b.txt', { nested: true }), undefined);
  for (const bad of ['/a', 'a/', 'a//b', '../a', 'a/../b']) assert.ok(m.nameProblem(bad, { nested: true }), bad);
});

test('sorting is folders first, then natural order', () => {
  const nodes = [['file10', 1], ['file2', 1], ['b', 0], ['A', 0]].map(([label, file]) => ({ label, file: !!file }));
  assert.deepEqual(nodes.sort(m.compareNodes).map((n) => n.label), ['A', 'b', 'file2', 'file10']);
});

test('topmost drops children and repeats, not name prefixes', () => {
  assert.deepEqual(m.topmost(['/a/b', '/a', '/ab', '/a'], (p) => p), ['/a', '/ab']);
});

test('planTransfer', () => {
  assert.deepEqual(m.planTransfer(['/w/a.txt'], '/w'), { items: [], problems: [] });
  assert.equal(m.planTransfer(['/w/a'], '/w/a/b').problems.length, 1);
  assert.equal(m.planTransfer(['/w/a'], '/w/a').problems.length, 1);
  assert.equal(m.planTransfer(['/w/1/x', '/w/2/X'], '/w').problems.length, 1);
  assert.deepEqual(m.planTransfer(['/w/1/x'], '/w').items, [{ from: '/w/1/x', name: 'x' }]);
});

test('every Git status has a letter', () => {
  assert.equal([...Array(19).keys()].map((s) => m.statusInfo(s).letter).join(''), 'MADRCMDUIART!!!!!!!');
  assert.equal(m.statusInfo(99).letter, '?');
});

test('changeTree nests, and keeps a file and folder of the same name apart', () => {
  const tree = m.changeTree([{ path: 'x' }, { path: 'x/b' }, { path: 'x/a/c' }]);
  assert.deepEqual(tree.map((n) => [n.label, n.file]), [['x', false], ['x', true]]);
  assert.deepEqual(tree[0].children.map((n) => n.relative), ['x/a', 'x/b']);
});
