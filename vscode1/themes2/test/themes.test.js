const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const themes = require('../package.json').contributes.themes;
const root = path.join(__dirname, '..');

test('theme picker labels match the color files, with separate stable settings IDs', () => {
  assert.equal(themes.filter(t => t.uiTheme === 'vs-dark').length, 7);
  assert.equal(themes.filter(t => t.uiTheme === 'vs').length, 2);
  assert.equal(new Set(themes.map(t => t.id)).size, themes.length);
  assert.equal(new Set(themes.map(t => t.label)).size, themes.length);
  for (const entry of themes) {
    const theme = require(path.join(root, entry.path));
    assert.ok(entry.id);
    assert.equal(theme.name, entry.label);
    if (theme.type) assert.equal(theme.type, entry.uiTheme === 'vs-dark' ? 'dark' : 'light');
  }
});

function luminance(hex) {
  assert.match(hex, /^#[0-9a-f]{6}$/i);
  const [r, g, b] = hex.slice(1).match(/../g).map(s => parseInt(s, 16) / 255)
    .map(x => x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

for (const entry of themes.filter(t => t.id.startsWith('themes2.'))) {
  test(entry.label + ' has readable syntax, selections, panels and buttons', () => {
    const theme = require(path.join(root, entry.path));
    const colors = theme.colors;
    function check(fg, bg) {
      const [a, b] = [luminance(fg), luminance(bg)].sort((a, b) => a - b);
      assert.ok((b + 0.05) / (a + 0.05) >= 4.5, fg + ' on ' + bg);
    }
    const syntax = theme.tokenColors.map(t => t.settings.foreground).filter(Boolean);
    for (const fg of [...syntax, ...Object.values(theme.semanticTokenColors)]) {
      for (const bg of ['editor.background', 'editor.lineHighlightBackground', 'editor.selectionBackground']) {
        check(fg, colors[bg]);
      }
    }
    for (const item of ['editor', 'sideBar', 'terminal', 'button', 'statusBar', 'activityBar']) {
      check(colors[item + '.foreground'], colors[item + '.background']);
    }
  });
}

test('changing the format and one name preserves every settings ID and palette', t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'themes2-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  for (const item of ['scripts','themes','theme.json','package.json','icon.png']) {
    fs.cpSync(path.join(root, item), path.join(dir, item), { recursive: true });
  }
  const metadata = fs.readFileSync(path.join(root, 'metadata.jsonc'), 'utf8')
    .replace(/"themeLabelFormat": ".*"/, '"themeLabelFormat": "{mode} · {name}"')
    .replace(/"\.\/themes\/carbon-ink.json": ".*"/, '"./themes/carbon-ink.json": "Test Ink"');
  fs.writeFileSync(path.join(dir, 'metadata.jsonc'), metadata);
  execFileSync(process.execPath, ['scripts/sync-metadata.js'], { cwd: dir });
  const updated = require(path.join(dir, 'package.json')).contributes.themes;
  assert.deepEqual(updated.map(t => t.id), themes.map(t => t.id));
  assert.equal(updated.find(t => t.id === 'themes2.carbon-ink').label, 'dark · Test Ink');
  for (const entry of updated) {
    const original = require(path.join(root, entry.path));
    assert.deepEqual(require(path.join(dir,entry.path)), { ...original, name: entry.label });
  }
});
