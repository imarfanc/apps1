const { contributes } = require('../package.json');
const schema = Object.assign({}, ...contributes.configuration.map((group) => group.properties));

function valid(id, value) {
  if (!Object.hasOwn(schema, id)) return false;
  const choices = schema[id].enum;
  return choices ? choices.includes(value) : typeof value === 'boolean';
}

function parse(text) {
  return validate(JSON.parse(text));
}

function validate(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) throw new Error('Expected a JSON object.');
  for (const [id, value] of Object.entries(data)) {
    if (!valid(id, value)) {
      const choices = schema[id]?.enum?.join(', ') || 'true, false';
      throw new Error(Object.hasOwn(schema, id) ? id + ': choose ' + choices + '.' : 'Unknown setting: ' + id);
    }
  }
  return data;
}

function sourceDefaults() {
  const file = require('node:path').join(__dirname, '..', 'defaults.jsonc');
  const source = require('node:fs').readFileSync(file, 'utf8');
  const values = validate(require('./jsonc').parseJsonc(source));
  const missing = Object.keys(schema).filter((key) => !Object.hasOwn(values, key));
  if (missing.length) throw new Error('Missing settings: ' + missing.join(', '));
  return values;
}

module.exports = { schema, valid, parse, sourceDefaults };
