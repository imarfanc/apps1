const fs = require('node:fs/promises');
const path = require('node:path');
const { createHash, randomUUID } = require('node:crypto');

function currentPath({ workspaceFile, workspaceFolders }) {
  const uri = workspaceFile ?? (workspaceFolders?.length === 1 && workspaceFolders[0].uri);
  if (uri?.scheme === 'file' && !uri.authority) return path.normalize(uri.fsPath);
}

// Independent atomic replacements avoid losing another window's updates.
async function remember(directory, target) {
  const stamp = Date.now();
  const key = createHash('sha256').update(target).digest('hex');
  await fs.mkdir(directory, { recursive: true });
  const temporary = path.join(directory, randomUUID());
  await fs.writeFile(temporary, JSON.stringify({ target, stamp }), { mode: 0o600 });
  await fs.rename(temporary, path.join(directory, key));
}

async function recents(directory) {
  const files = await fs.readdir(directory).catch(error => {
    if (error.code === 'ENOENT') return [];
    throw error;
  });
  const records = await Promise.all(files.filter(name => /^[a-f0-9]{64}$/.test(name)).map(async name => {
    try {
      const { target, stamp } = JSON.parse(await fs.readFile(path.join(directory, name), 'utf8'));
      if (typeof target === 'string' && path.isAbsolute(target) && Number.isFinite(stamp)) {
        return { target, stamp };
      }
    } catch { /* Ignore broken or removed records. */ }
  }));
  return records.filter(Boolean).sort((a, b) => b.stamp - a.stamp).map(item => item.target);
}

module.exports = { currentPath, remember, recents };
