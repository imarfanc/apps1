const vscode = require('vscode');
const path = require('path');
const fs = require('fs');

// Tree icons from the "icons 2" theme (apps1/vscode1/icons2). VS Code does
// not use a theme's named folder icons in extension views, so they are set here.
let theme;

function load() {
  const extension = vscode.extensions.getExtension('local.icons2');
  if (!extension) return null;
  try {
    const json = JSON.parse(fs.readFileSync(path.join(extension.extensionPath, 'theme.json'), 'utf8'));
    return { ...json, dir: extension.extensionPath, uris: new Map() };
  } catch {
    return null;
  }
}

function resetIcons() {
  theme = undefined;
}

function iconUri(id) {
  const icon = theme.iconDefinitions?.[id];
  if (!icon?.iconPath) return;
  if (!theme.uris.has(id)) theme.uris.set(id, vscode.Uri.file(path.join(theme.dir, icon.iconPath)));
  return theme.uris.get(id);
}

// Changes uses a status URI, which RSCode does not recognize as a local file.
// `always` gives files the theme does not know its plain file icon.
function fileIcon(name, always = false, themeId = vscode.workspace.getConfiguration('workbench').get('iconTheme', '')) {
  if (themeId !== 'icons2') return;
  if (theme === undefined) theme = load();
  if (!theme) return;
  const lower = name.toLowerCase();
  const lookup = (kind, key) => {
    const id = theme[kind]?.[key];
    const dark = id && iconUri(id);
    if (!dark) return;
    const light = iconUri(theme.light?.[kind]?.[key]);
    return light ? { light, dark } : dark;
  };
  const named = lookup('fileNames', name) || lookup('fileNames', lower);
  if (named) return named;
  // Prefer compound extensions such as d.ts over ts.
  for (let dot = lower.indexOf('.'); dot !== -1; dot = lower.indexOf('.', dot + 1)) {
    const icon = lookup('fileExtensions', lower.slice(dot + 1));
    if (icon) return icon;
  }
  return always ? iconUri(theme.file) : undefined;
}

/** Where the icons are loaded from, or undefined without the theme. */
function iconFolder() {
  if (theme === undefined) theme = load();
  return theme ? theme.dir : undefined;
}

function folderIcon(name, isRoot = false) {
  if (theme === undefined) theme = load();
  if (!theme) return vscode.ThemeIcon.Folder;
  const lookUp = (names) => names && (names[name] || names[name.toLowerCase()]);
  const dark = iconUri(lookUp(theme.folderNames) || (isRoot && theme.rootFolder) || theme.folder);
  if (!dark) return vscode.ThemeIcon.Folder;
  const light = iconUri(lookUp(theme.light && theme.light.folderNames));
  return light ? { light, dark } : dark;
}

module.exports = { fileIcon, folderIcon, iconFolder, resetIcons };
