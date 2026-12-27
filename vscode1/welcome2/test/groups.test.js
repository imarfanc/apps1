const test = require('node:test');
const assert = require('node:assert/strict');
const { settings, groupHistory } = require('../groups');

process.env.TZ = 'America/Chicago';
const options = (values = {}) => settings({ get: key => values[key] });
const entry = (target, stamp, pinned = false) => ({ target, stamp, pinned });
const minute = 60000;
const hour = 60 * minute;
const now = new Date(2026, 11, 2, 0, 15).getTime();

test('rolling ranges can span midnight, expire exactly on time and hide empty groups', () => {
  const entries = [
    entry('/future', now + minute),
    entry('/yesterday/late', now - 29 * minute),
    entry('/boundary', now - 30 * minute),
    entry('/november', new Date(2026, 10, 30, 16).getTime()),
    entry('/older', new Date(2026, 9, 31).getTime())
  ];
  const result = groupHistory(entries, options(), now);
  assert.deepEqual(result.groups, [
    { label: 'Last half hour', paths: ['/future', '/yesterday/late'] },
    { label: 'Yesterday', paths: ['/boundary'] },
    { label: 'This week', paths: ['/november'] },
    { label: 'Older', paths: ['/older'] }
  ]);
  assert.equal(result.nextChange, now + minute);
  assert.deepEqual(groupHistory(entries, options(), now + minute).groups[1].paths,
    ['/yesterday/late', '/boundary']);
});

test('order determines first match, with rolling hours and days and an implicit catch-all', () => {
  const custom = options({ timeGroups: [
    { label: 'Previous day', range: 'yesterday' },
    { label: 'Fresh', range: 'hours', amount: 3 },
    { label: 'Two days', range: 'days', amount: 2 }
  ] });
  const entries = [entry('/a', now), entry('/b', now - hour), entry('/c', now - 40 * hour), entry('/d', now - 48 * hour)];
  assert.deepEqual(groupHistory(entries, custom, now).groups, [
    { label: 'Previous day', paths: ['/b'] }, { label: 'Fresh', paths: ['/a'] },
    { label: 'Two days', paths: ['/c'] }, { label: 'Older', paths: ['/d'] }
  ]);
});

test('calendar days can be 23 or 25 hours, rolling days are always 24 hours', () => {
  for (const [month, day, length] of [[2, 8, 23], [10, 1, 25]]) {
    const start = new Date(2026, month, day).getTime();
    const end = new Date(2026, month, day + 1).getTime();
    const entries = [entry('/test', start)];
    assert.equal(end - start, length * hour);
    assert.equal(groupHistory(entries, options(), end - 1).nextChange, end);
    assert.equal(groupHistory(entries, options(), end - 1).groups[0].label, 'Today');
    assert.equal(groupHistory(entries, options(), end).groups[0].label, 'Yesterday');
    const rolling = options({ timeGroups: [{ label: 'Day', range: 'days', amount: 1 }] });
    assert.equal(groupHistory(entries, rolling, end).groups[0].label, length === 23 ? 'Day' : 'Older');
  }
});

test('week starts Monday, month starts on the first and clock rewinds do not lose entries', () => {
  const monday = new Date(2026, 11, 14, 13).getTime();
  const entries = [entry('/monday', monday), entry('/sunday', monday - 24 * hour), entry('/nov', now - 72 * hour)];
  const custom = options({ timeGroups: [
    { range: 'thisWeek', label: 'Week' }, { range: 'thisMonth', label: 'Month' },
    { range: 'older', label: 'Archive' }
  ] });
  assert.deepEqual(groupHistory(entries, custom, monday).groups, [
    { label: 'Week', paths: ['/monday'] }, { label: 'Month', paths: ['/sunday'] },
    { label: 'Archive', paths: ['/nov'] }
  ]);
  assert.deepEqual(groupHistory(entries, options(), monday - hour).groups[0].paths, ['/monday']);
});

test('pinned items bypass the cap and never leak into recent groups', () => {
  const entries = [entry('/first', now), entry('/second', now - hour), entry('/pinned', now - 2 * hour, true)];
  const result = groupHistory(entries, options({ maxRecents: 1 }), now);
  assert.deepEqual(result.pinned, ['/pinned']);
  assert.deepEqual(result.groups, [{ label: 'Last half hour', paths: ['/first'] }]);
  const hidden = groupHistory(entries, options({ showPinned: false }), now);
  assert.deepEqual(hidden.pinned, []);
  assert.deepEqual(hidden.groups.flatMap(group => group.paths), ['/first', '/second']);
});

test('malformed settings use manifest defaults without discarding other valid settings', () => {
  const older = { label: 'Other', range: 'older' };
  const rolling = { label: 'New', range: 'minutes', amount: 10 };
  for (const timeGroups of ['bad', null, {}, [], [null], [older, rolling], [older, older],
    [{ ...rolling, amount: 0 }], [{ ...rolling, amount: '1' }], [{ ...rolling, amount: 1.5 }],
    [{ ...rolling, amount: Infinity }], [{ ...rolling, label: ' ' }], [{ ...rolling, range: 'constructor' }],
    [{ range: 'days', label: 'Days' }], [{ ...older, amount: 1 }], [{ ...older, extra: true }]]) {
    assert.deepEqual(options({ timeGroups }).timeGroups, options().timeGroups);
  }
  assert.deepEqual(options({
    fontFamily: 'X";}body{color:red}</style>', fontSize: 2, fontWeight: 2000, pageWidth: '100vw',
    shortenHome: 'true', showPinned: 1, maxRecents: -1, pinnedTitle: {}, pageTitle: '', recentsTitle: 'History'
  }), { ...options(), recentsTitle: 'History' });
});
