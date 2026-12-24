const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../Resources/Web/settings.js'), 'utf8');
const method = source.slice(source.indexOf('    statistics(page) {'), source.indexOf('    about(page) {'));
let refreshes = 0;
let renders = 0;
const node = (tag, attributes, children = []) => ({ tag, ...attributes, children });
const context = {
  state: { statistics: { counts: {}, keepAwakeSeconds: 90061, since: 0 } },
  header: () => node('header', {}),
  card: (title, children) => node('card', { title }, children),
  row: (title, detail, children) => node('row', { title, detail }, children),
  el: node,
  button: (text, onclick) => node('button', { text, onclick }),
  request: async (name) => {
    assert.equal(name, 'state.get');
    refreshes++;
    return { statistics: { counts: { middleClicks: 7 }, keepAwakeSeconds: 0, since: 0 } };
  },
  render: () => renders++,
  report: (error) => { throw error; },
};
vm.createContext(context);
const page = vm.runInContext('({' + method + '}).statistics', context);
const rows = () => page({}).flatMap(card => card.children).flatMap(child => child.tag === 'div' ? child.children : [child]);
const group = (title) => page({}).flatMap(card => card.children).find(child => child.tag === 'div' && child.children[0].text === title);
const find = (title) => rows().find(row => row.title === title);
assert.equal(find('Middle clicks').children[0].text, '0');
assert.equal(find('Window cycles').children[0].text, '0');
// Every counter in UsageStatistics.Counter has a row, under a named group.
const counters = /case middleClicks[\s\S]*?\n    }/.exec(fs.readFileSync(path.join(__dirname, '../Sources/Support/UsageStatistics.swift'), 'utf8'))[0].match(/\b[a-z]\w+/g).filter(word => word !== 'case');
for (const counter of counters) assert.ok(source.includes(`["${counter}", "`), counter + ' has no row');
for (const title of ['App Launcher', 'App Switcher']) assert.equal(group(title).children.slice(1).map(row => row.title).join(), 'Opens,Apps opened');
assert.equal(group('Extras').children[1].title, 'Keep awake');
assert.equal(find('Keep awake').detail, '1 day, 1 hour, 1 minute, 1 second total');
assert.match(find('Local statistics only').detail, /never sent anywhere/);
(async () => {
  const control = { disabled: false, textContent: 'Refresh' };
  await find('Since').children[0].onclick({ currentTarget: control });
  assert.equal(refreshes, 1);
  assert.equal(renders, 1);
  assert.equal(control.disabled, false);
  assert.equal(find('Middle clicks').children[0].text, '7');
  assert.equal(find('Keep awake').detail, '0 seconds total');
  context.state = {};
  assert.equal(find('Middle clicks').children[0].text, '—');
  console.log('Statistics page tests passed');
})().catch(error => { console.error(error); process.exitCode = 1; });
