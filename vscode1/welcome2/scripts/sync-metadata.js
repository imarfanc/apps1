const fs = require('node:fs');
const path = require('node:path');

function parseJsonc(source) {
  // Match strings first so comment markers inside quoted text stay intact.
  const json = source.replace(/"(?:[^"\\]|\\.)*"|\/\/[^\r\n]*|\/\*[\s\S]*?\*\//g,
    (part) => part.startsWith('/') ? part.replace(/[^\r\n]/g, ' ') : part);
  return JSON.parse(json);
}

function sync() {
  const directory = path.join(__dirname, '..');
  const file = path.join(directory, 'package.json');
  const original = fs.readFileSync(file, 'utf8');
  const pkg = JSON.parse(original);
  const data = parseJsonc(fs.readFileSync(path.join(directory, 'metadata.jsonc'), 'utf8'));
  if (typeof data.prefix !== 'string') throw Error('Use a string for prefix, or "" for none.');
  const fields = ['displayName', 'description', 'version', 'icon', 'vscode', 'pageTitle', 'showCommand'];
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
  const show = contributes.commands.find(item => item.command === 'local.welcome.show');
  show.category = data.pageTitle;
  show.title = data.showCommand;
  const output = JSON.stringify(pkg, null, 2) + '\n';
  if (output !== original) fs.writeFileSync(file, output);
  const lockPath = path.join(directory, 'package-lock.json');
  const lock = JSON.parse(fs.readFileSync(lockPath, 'utf8'));
  const root = lock.packages[''];
  if (lock.version !== pkg.version || root.version !== pkg.version || root.engines.vscode !== data.vscode) {
    lock.version = root.version = pkg.version;
    root.engines.vscode = data.vscode;
    fs.writeFileSync(lockPath, JSON.stringify(lock, null, 2) + '\n');
  }
  console.log(pkg.displayName);
}

try {
  sync();
} catch (error) {
  console.error('Check metadata.jsonc. ' + error.message);
  process.exitCode = 1;
}
