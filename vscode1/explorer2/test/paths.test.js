const test = require('node:test');
const assert = require('node:assert/strict');
const { execFileSync } = require('child_process');
const { FilePaths } = require('../media/paths');

const NAMES = ['/a/plain-1.2_x.txt', '/a/two words.txt', "/a/it's.txt", '/a/$HOME `x` "q" \\n.txt', '/a/#1 é (2) & [3]*?.html',
  "/a/line\nbreak's\\ \x1b.txt", '/a/~!;<>|{}.txt'];

test('a dragged path is one word in the shell, quoted only when needed', () => {
  assert.equal(FilePaths.word(NAMES[0]), NAMES[0]);
  assert.equal(FilePaths.word(NAMES[1]), "'/a/two words.txt'");
  const line = NAMES.map(FilePaths.word).join(' ');
  assert.doesNotMatch(line, /[\n\x1b]/); // nothing that would run or control the terminal
  for (const shell of ['/bin/zsh', '/bin/bash']) {
    const out = execFileSync(shell, ['-c', `printf '%s\\0' ${line}`], { encoding: 'utf8' });
    assert.deepEqual(out.split('\0').slice(0, -1), NAMES, shell);
  }
});

test('addresses survive spaces, # and ?', () => {
  assert.equal(FilePaths.uri('/a b/#1 100%?.html'), 'file:///a%20b/%231%20100%25%3F.html');
  for (const name of NAMES.filter((n) => !/[\n\x1b]/.test(n))) assert.equal(require('url').fileURLToPath(FilePaths.uri(name)), name);
});

test('several files are never joined into one address where only one fits', () => {
  const two = ['/a b', '/c'];
  assert.deepEqual(FilePaths.exported(two, true), { text: "'/a b' /c" });
  assert.deepEqual(FilePaths.exported(two, false), { text: "'/a b' /c", uris: 'file:///a%20b\r\nfile:///c' });
  assert.deepEqual(FilePaths.exported(['/c'], true), { text: '/c', uris: 'file:///c' });
  assert.deepEqual(FilePaths.exported([], true), {});
});
