const test = require('node:test');
const assert = require('node:assert/strict');
const { TreeSelection } = require('../media/selection');

const ROWS = [['a', 0, true], ['a/b', 1, true], ['a/b/c', 2], ['d', 0], ['Data', 0], ['e', 0]]
  .map(([key, depth, open]) => ({ key, depth, open, label: key.split('/').pop() }));
function setup(...rows) {
  const state = new TreeSelection();
  state.setRows(rows.length ? rows : ROWS);
  return state;
}
const picked = (state) => [[...state.selected], state.focus];

test('clearing leaves nothing selected or focused, and arrows resume where they were', () => {
  const state = setup();
  state.only('d');
  state.clear();
  assert.deepEqual(picked(state), [[], undefined]);
  assert.equal(state.step(1), 'd');
  state.focusOn('d');
  assert.equal(state.step(1), 'Data');
});

test('arrows move the focus only, and stop at the ends', () => {
  const state = setup();
  state.only('a');
  assert.equal(state.step(-1), 'a');
  state.focusOn(state.step(100));
  assert.deepEqual(picked(state), [['a'], 'e']);
  assert.equal(new TreeSelection().step(1), undefined);
});

test('Shift selects from the anchor, in both directions', () => {
  const state = setup();
  state.only('a/b/c');
  state.extend('Data');
  assert.deepEqual(picked(state), [['a/b/c', 'd', 'Data'], 'Data']);
  state.extend('a');
  assert.deepEqual(picked(state), [['a', 'a/b', 'a/b/c'], 'a']);
  state.clear();
  state.extend('d');
  assert.deepEqual(picked(state), [['d'], 'd']);
});

test('Cmd-click adds and removes', () => {
  const state = setup();
  state.only('a');
  state.toggle('d');
  state.toggle('a');
  assert.deepEqual(picked(state), [['d'], 'a']);
});

test('rows that go away are no longer selected', () => {
  const state = setup();
  state.set(['a/b/c', 'd'], 'a/b/c');
  state.closing('a');
  assert.equal(state.focus, 'a');
  state.setRows(ROWS.filter((row) => !row.key.startsWith('a/')));
  assert.deepEqual(picked(state), [['d'], 'a']);
  state.setRows([]);
  assert.deepEqual(picked(state), [[], undefined]);
});

test('typing finds names, going around the end', () => {
  const state = setup();
  state.focusOn('d');
  assert.equal(state.match('d'), 'Data');
  assert.equal(state.match('da'), 'Data');
  state.focusOn('Data');
  assert.equal(state.match('d'), 'd');
  assert.equal(state.match('x'), undefined);
});

test('dividers are stepped over, and button rows are only selected alone', () => {
  const tree = new TreeSelection();
  tree.setRows([
    { key: 'all', label: 'All', depth: 0, alone: true }, { key: 'line', label: '', depth: 0, skip: true },
    { key: 'a', label: 'a', depth: 0 }, { key: 'line2', label: '', depth: 0, skip: true },
  ]);
  tree.only('all');
  assert.equal(tree.step(1), 'a');
  tree.toggle('a');
  assert.deepEqual([...tree.selected], ['a']);
  assert.equal(tree.step(1), 'a'); // the last row that can have the focus
  assert.equal(tree.step(-1), 'all');
  tree.all();
  assert.deepEqual([...tree.selected], ['a']);
  tree.extend('all');
  assert.deepEqual([...tree.selected], ['a']);
  tree.toggle('all');
  assert.deepEqual([...tree.selected], ['all']);
  assert.equal(tree.match('x'), undefined);
});
