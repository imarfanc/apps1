const fs = require('node:fs/promises');
const path = require('node:path');
const { createHash, randomUUID } = require('node:crypto');

function currentPath({ workspaceFile, workspaceFolders }) {
  const uri = workspaceFile ?? (workspaceFolders?.length === 1 && workspaceFolders[0].uri);
  if (uri?.scheme === 'file' && !uri.authority) return path.normalize(uri.fsPath);
}

function recordPath(directory, target) {
  return path.join(directory, createHash('sha256').update(target).digest('hex'));
}

// Independent atomic replacements avoid losing another window's updates.
async function writeRecord(directory, record) {
  await fs.mkdir(directory, { recursive: true });
  const temporary = path.join(directory, randomUUID());
  try {
    await fs.writeFile(temporary, JSON.stringify(record), { mode: 0o600 });
    await fs.rename(temporary, recordPath(directory, record.target));
  } catch (error) {
    await fs.rm(temporary, { force: true }).catch(() => {});
    throw error;
  }
}

function remember(directory, target, stamp = Date.now()) {
  return writeRecord(directory, { target, stamp });
}

// A pin is a separate marker. Neither operation touches the last-opened record.
function setPinned(directory, target, pinned) {
  if (pinned) return writeRecord(directory, { target });
  return fs.rm(recordPath(directory, target), { force: true });
}

async function readRecords(directory) {
  const files = await fs.readdir(directory).catch(error => {
    if (error.code === 'ENOENT') return [];
    throw error;
  });
  const records = await Promise.all(files.filter(name => /^[a-f0-9]{64}$/.test(name)).map(async name => {
    try {
      const { target, stamp } = JSON.parse(await fs.readFile(path.join(directory, name), 'utf8'));
      if (typeof target === 'string' && path.isAbsolute(target) && !target.includes('\0')) {
        return { target, stamp };
      }
    } catch { /* Ignore broken or removed records. */ }
  }));
  return records.filter(Boolean);
}

async function recents(directory) {
  const records = await readRecords(directory);
  return records.filter(item => Number.isFinite(item.stamp)).sort((a, b) => b.stamp - a.stamp);
}

async function readHistory(storage) {
  const [entries, markers] = await Promise.all([
    recents(path.join(storage, 'recents')), readRecords(path.join(storage, 'pins'))
  ]);
  const pins = new Set(markers.map(item => item.target));
  return entries.map(item => ({ ...item, pinned: pins.has(item.target) }));
}

module.exports = { currentPath, remember, recents, readHistory, setPinned };
