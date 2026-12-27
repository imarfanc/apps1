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
  const fields = ['displayName', 'description', 'version', 'icon', 'vscode', 'themeLabelFormat'];
  for (const key of fields) {
    if (typeof data?.[key] !== 'string' || !data[key].trim()) throw Error('Missing or empty ' + key);
  }
  for (const key of Object.keys(data)) {
    if (key !== 'prefix' && !fields.includes(key) && key !== 'categories' && key !== 'themeNames') throw Error('Unknown field ' + key);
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
  const themes = contributes.themes;
  const names = data.themeNames;
  const format = data.themeLabelFormat;
  const fieldsPattern = /\{(displayName|mode|name)\}/g;
  if (!format.includes('{name}') || /[{}]/.test(format.replace(fieldsPattern, ''))) {
    throw Error('The format needs {name} and may also use {displayName} and {mode}.');
  }
  if (!names || Object.keys(names).length !== themes.length) throw Error('Provide one name per theme file.');
  const used = new Set();
  const updates = [];
  for (const theme of themes) {
    const name = names[theme.path];
    if (typeof name !== 'string' || !name.trim()) throw Error('Missing theme name for ' + theme.path);
    const mode = theme.uiTheme === 'vs-dark' ? 'dark' : 'light';
    const parts = { displayName: data.displayName.trim(), mode, name: name.trim() };
    const label = format.replace(fieldsPattern, (_, key) => parts[key]).trim();
    if (used.has(label.toLowerCase())) throw Error('Duplicate theme label: ' + label);
    used.add(label.toLowerCase());
    theme.id ??= theme.label;
    theme.label = label;
    const filename = path.join(directory, theme.path);
    const source = fs.readFileSync(filename, 'utf8');
    if (JSON.parse(source).name !== label) {
      // Preserve palette formatting and the names of individual syntax rules.
      const updated = source.replace(/^  "name": ".*",$/m, () => '  "name": ' + JSON.stringify(label) + ',');
      if (JSON.parse(updated).name !== label) throw Error('Cannot update the name in ' + theme.path);
      updates.push([filename, updated]);
    }
  }
  for (const [filename, updated] of updates) fs.writeFileSync(filename, updated);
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
