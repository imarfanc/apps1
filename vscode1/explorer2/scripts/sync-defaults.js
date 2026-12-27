// The editor reads package.json before the extension can run. Generate its
// defaults from the same file that the Options page and the trees use.
const fs = require('node:fs');
const path = require('node:path');
const { sourceDefaults, schema } = require('../lib/schema');
const manifest = require('../package.json');

function syncDefaults(directory) {
  const values = sourceDefaults();
  const changed = Object.keys(schema).filter((id) => schema[id].default !== values[id]);
  if (!changed.length) return;
  for (const id of changed) schema[id].default = values[id];
  fs.writeFileSync(path.join(directory, 'package.json'), JSON.stringify(manifest, null, 2) + '\n');
  console.log('Updated packaged defaults for ' + changed.join(', '));
}

try {
  syncDefaults(path.join(__dirname, '..'));
} catch (error) {
  console.error('Cannot package Explorer 2. Check defaults.jsonc. ' + error.message);
  process.exitCode = 1;
}
