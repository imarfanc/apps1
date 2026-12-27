const schema = require('./package.json').contributes.configuration.properties;
const durations = { minutes: 60000, hours: 3600000, days: 86400000 };

function valid(value, rule) {
  if (rule.type === 'integer') {
    return Number.isInteger(value) && value >= rule.minimum && value <= rule.maximum;
  }
  if (rule.type === 'string') {
    return typeof value === 'string' && value.length <= rule.maxLength && new RegExp(rule.pattern).test(value);
  }
  return typeof value === rule.type;
}

function timeGroups(value, rule) {
  const { label, range, amount } = rule.items.properties;
  if (!Array.isArray(value) || value.length < rule.minItems || value.length > rule.maxItems) return rule.default;
  for (const [index, group] of value.entries()) {
    if (!group || !valid(group.label, label) || !range.enum.includes(group.range) ||
        Object.keys(group).some(key => !Object.hasOwn(rule.items.properties, key)) ||
        (group.range === 'older' && index !== value.length - 1)) return rule.default;
    if (Object.hasOwn(durations, group.range) ? !valid(group.amount, amount) : Object.hasOwn(group, 'amount')) {
      return rule.default;
    }
  }
  return value.at(-1).range === 'older' ? value : [...value, rule.default.at(-1)];
}

// Keep defaults and bounds in one place, even when settings.json bypasses validation.
function settings(config) {
  const result = {};
  for (const [key, rule] of Object.entries(schema)) {
    const name = key.slice('welcome2.'.length);
    const value = config.get(name);
    result[name] = name === 'timeGroups' ? timeGroups(value, rule) : valid(value, rule) ? value : rule.default;
  }
  return result;
}

function groupHistory(entries, options, now) {
  const date = new Date(now);
  const day = date.getDate();
  const midnight = d => new Date(date.getFullYear(), date.getMonth(), d).getTime();
  const today = midnight(day);
  const calendar = {
    today, yesterday: midnight(day - 1), thisWeek: midnight(day - (date.getDay() + 6) % 7),
    thisMonth: midnight(1), older: -Infinity
  };
  const pinned = [];
  const groups = options.timeGroups.map(({ label }) => ({ label, paths: [] }));
  let nextChange = midnight(day + 1);
  let count = 0;
  for (const { target, stamp, pinned: isPinned } of entries) {
    if (isPinned) {
      if (options.showPinned) pinned.push(target);
      continue;
    }
    if (options.maxRecents && count >= options.maxRecents) continue;
    count++;
    for (const [index, { range, amount }] of options.timeGroups.entries()) {
      if (durations[range]) {
        const end = stamp + amount * durations[range];
        if (now >= end) continue;
        nextChange = Math.min(nextChange, end);
      } else if (stamp < calendar[range] || (range === 'yesterday' && stamp >= today)) {
        continue;
      }
      groups[index].paths.push(target);
      break;
    }
  }
  return { pinned, groups: groups.filter(group => group.paths.length), nextChange };
}

module.exports = { settings, groupHistory };
