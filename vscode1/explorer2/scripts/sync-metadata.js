const fs = require('node:fs');
const path = require('node:path');
const { parseJsonc } = require('../lib/jsonc');

function sync() {
  const directory = path.join(__dirname, '..');
  const file = path.join(directory, 'package.json');
  const original = fs.readFileSync(file, 'utf8');
  const pkg = JSON.parse(original);
  const data = parseJsonc(fs.readFileSync(path.join(directory, 'metadata.jsonc'), 'utf8'));
  if (typeof data.prefix !== 'string') throw Error('Use a string for prefix, or "" for none.');
  const labels = ['commandCategory', 'filesView', 'changesView'];
  const fields = ['displayName', 'description', 'version', 'icon', 'vscode', ...labels];
  for (const key of fields) {
    if (typeof data?.[key] !== 'string' || !data[key].trim()) throw Error('Missing or empty ' + key);
  }
  for (const key of Object.keys(data)) {
    if (key !== 'prefix' && !fields.includes(key) && key !== 'categories') throw Error('Unknown field ' + key);
  }
  if (!Array.isArray(data.categories) || !data.categories.length || data.categories.some(v => typeof v !== 'string' || !v.trim())) {
    throw Error('Expected a list of categories');
  }
  if (!/^\d+\.\d+\.\d+$/.test(data.version)) throw Error('Expected a version like 1.2.3');
  const icon = path.resolve(directory, data.icon);
  if (!icon.startsWith(directory + path.sep) || !fs.statSync(icon).isFile()) throw Error('Invalid icon');
  pkg.displayName = [data.prefix.trim(), data.displayName.trim()].filter(Boolean).join(' ');
  for (const key of ['description', 'version', 'icon', 'categories']) pkg[key] = data[key];
  pkg.engines.vscode = data.vscode;
  const { contributes } = pkg;
  const { views, viewsContainers, commands, configuration } = contributes;
  for (const view of Object.values(views).flat()) {
    if (view.id.startsWith('explorer2.files')) view.name = data.filesView;
    if (view.id.startsWith('explorer2.changes')) view.name = data.changesView;
  }
  for (const bar of viewsContainers.activitybar) bar.title = views[bar.id][0].name;
  for (const cmd of commands) {
    if (cmd.category && cmd.command.startsWith('explorer2.')) cmd.category = data.commandCategory;
    if (cmd.command === 'explorer2.toggleFilesActivityBar') cmd.title = 'Show or Hide ' + data.filesView + ' in the Activity Bar';
    if (cmd.command === 'explorer2.toggleActivityBar') cmd.title = 'Show or Hide ' + data.changesView + ' in the Activity Bar';
  }
  configuration[0].title = data.commandCategory;
  for (const key of ['files', 'changes']) {
    const setting = configuration[0].properties['explorer2.' + key + 'InActivityBar'];
    setting.description = 'Also show ' + data[key + 'View'] + ' as its own activity bar entry, with its own icon.';
  }
  const output = JSON.stringify(pkg, null, 2) + '\n';
  if (output !== original) fs.writeFileSync(file, output);
  console.log(pkg.displayName);
}

try {
  sync();
} catch (error) {
  console.error('Check metadata.jsonc. ' + error.message);
  process.exitCode = 1;
}
