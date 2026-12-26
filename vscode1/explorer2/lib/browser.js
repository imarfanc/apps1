const vscode = require('vscode');
const path = require('path');
const { promisify } = require('util');
const run = promisify(require('child_process').execFile);

const TYPES = new Set([
  '.html', '.htm', '.xhtml', '.svg', '.pdf',
  '.png', '.apng', '.jpg', '.jpeg', '.gif', '.webp', '.avif', '.bmp', '.ico',
]);
const MOST = 10; // files at a time

/** True for a local file that a browser can show. */
const isShownInBrowser = (uri) => uri.scheme === 'file' && TYPES.has(path.extname(uri.path).toLowerCase());

const BROWSER = `ObjC.import('AppKit');
$.NSWorkspace.sharedWorkspace.URLForApplicationToOpenURL($.NSURL.URLWithString('https://example.com')).path.js`;

/**
 * Opens files in the default browser. `vscode.env.openExternal` is not enough on
 * a Mac: it opens a file in the app for its type, so a PDF goes to Preview, and
 * RSCode encodes the address twice, so a name with # in it is not found.
 */
async function openInBrowser(uris, { platform = process.platform, exec = run } = {}) {
  if (!uris.length) return;
  if (uris.length > MOST) throw new Error(`Open in Browser takes up to ${MOST} files at a time. ${uris.length} are selected.`);
  for (const uri of uris) {
    try {
      await vscode.workspace.fs.stat(uri);
    } catch {
      throw new Error(`“${path.posix.basename(uri.path)}” is not on the disk any more.`);
    }
  }
  if (platform !== 'darwin') {
    for (const uri of uris) await vscode.env.openExternal(uri);
    return;
  }
  const { stdout } = await exec('/usr/bin/osascript', ['-l', 'JavaScript', '-e', BROWSER]);
  const browser = stdout.trim();
  if (!browser.startsWith('/')) throw new Error('No default browser was found.');
  await exec('/usr/bin/open', ['-a', browser, ...uris.map((uri) => uri.fsPath)]);
}

module.exports = { isShownInBrowser, openInBrowser };
