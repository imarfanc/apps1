const vscode = require('vscode');
const path = require('path');
const fs = require('fs');

// Folder pictures from the "icons 2" theme (apps1/vscode1/icons2). VS Code does
// not use a theme's named folder icons in extension views, so they are set here.
let theme;

function load() {
  const extension = vscode.extensions.getExtension('local.icons2');
  if (!extension) return null;
  try {
    const json = JSON.parse(fs.readFileSync(path.join(extension.extensionPath, 'theme.json'), 'utf8'));
    return { ...json, dir: extension.extensionPath };
  } catch {
    return null;
  }
}

function resetIcons() {
  theme = undefined;
}

function folderIcon(name, isRoot = false) {
  if (theme === undefined) theme = load();
  if (!theme) return vscode.ThemeIcon.Folder;
  const lookUp = (names) => names && (names[name] || names[name.toLowerCase()]);
  const file = (id) => {
    const icon = theme.iconDefinitions && theme.iconDefinitions[id];
    return icon && icon.iconPath && vscode.Uri.file(path.join(theme.dir, icon.iconPath));
  };
  const dark = file(lookUp(theme.folderNames) || (isRoot && theme.rootFolder) || theme.folder);
  if (!dark) return vscode.ThemeIcon.Folder;
  const light = file(lookUp(theme.light && theme.light.folderNames));
  return light ? { light, dark } : dark;
}

module.exports = { folderIcon, resetIcons };
