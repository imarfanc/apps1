// Plain logic with no VS Code imports, so node can test it directly.
const path = require('path');

const collator = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' });

/** Folders first, then names in natural order (file2 before file10). */
function compareNodes(a, b) {
  return Number(!!a.file) - Number(!!b.file) || collator.compare(a.label, b.label) || (a.label < b.label ? -1 : 1);
}

/** True when `child` is `parent` itself or sits somewhere below it. Both are `/` paths. */
function isInside(parent, child) {
  return child === parent || child.startsWith(parent.endsWith('/') ? parent : `${parent}/`);
}

/** Drops repeated paths and those already covered by another selected folder. */
function topmost(items, pathOf) {
  const unique = [...new Map(items.map((item) => [pathOf(item), item])).values()];
  return unique.filter((item) => !unique.some((other) => other !== item && isInside(pathOf(other), pathOf(item))));
}

/** Returns what is wrong with a typed name, or undefined. `nested` allows a/b/c. */
function nameProblem(name, { nested = false } = {}) {
  if (!name.trim()) return 'Type a name.';
  if (name !== name.trim()) return 'A name cannot start or end with a space.';
  if (name.includes('\0')) return 'That name is not valid.';
  if (!nested && /[\\/]/.test(name)) return 'A name cannot contain a slash.';
  if (name.includes('\\')) return 'Use / to separate folders.';
  const parts = name.split('/');
  if (parts.some((part) => !part)) return 'A name cannot start or end with a slash, or have two in a row.';
  if (parts.some((part) => part === '.' || part === '..')) return 'A name cannot be . or ..';
  if (parts.some((part) => Buffer.byteLength(part) > 255)) return 'That name is too long.';
  return undefined;
}

/** Splits `a,{b,c}` on its outer commas. */
function splitAlternatives(text) {
  const parts = [''];
  let depth = 0;
  for (const c of text) {
    if (c === '{') depth++;
    if (c === '}') depth--;
    if (c === ',' && depth === 0) parts.push('');
    else parts[parts.length - 1] += c;
  }
  return parts;
}

const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

function globSource(glob) {
  let out = '';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    const atStart = i === 0 || glob[i - 1] === '/';
    if (atStart && glob.startsWith('**/', i)) {
      out += '(?:[^/]+/)*';
      i += 2;
    } else if (c === '/' && glob.slice(i) === '/**') {
      out += '(?:/.*)?'; // dist/** also matches dist
      break;
    } else if (c === '*' && glob[i + 1] === '*') {
      out += '.*';
      while (glob[i + 1] === '*') i++;
    } else if (c === '*') {
      out += '[^/]*';
    } else if (c === '?') {
      out += '[^/]';
    } else if (c === '[' && glob.indexOf(']', i + 2) > 0) {
      const end = glob.indexOf(']', i + 2);
      const body = glob.slice(i + 1, end).replace(/\\/g, '\\\\').replace(/^!/, '^').replace(/\[/g, '\\[');
      out += `(?!/)[${body}]`;
      i = end;
    } else if (c === '{') {
      let depth = 0;
      let end = i;
      for (; end < glob.length; end++) {
        if (glob[end] === '{') depth++;
        if (glob[end] === '}' && --depth === 0) break;
      }
      if (end === glob.length) {
        out += '\\{';
      } else {
        out += `(?:${splitAlternatives(glob.slice(i + 1, end)).map(globSource).join('|')})`;
        i = end;
      }
    } else {
      out += escapeRegExp(c);
    }
  }
  return out;
}

/**
 * Compiles the `files.exclude` setting. The result answers whether an entry is
 * hidden, given its path inside the workspace folder and its siblings' names.
 */
function compileExcludes(setting) {
  const rules = [];
  for (const [glob, value] of Object.entries(setting || {})) {
    const when = value && typeof value === 'object' ? value.when : undefined;
    if (value !== true && typeof when !== 'string') continue;
    try {
      rules.push({ regex: new RegExp(`^${globSource(glob.replace(/^\.\//, '').replace(/\/$/, ''))}$`), when });
    } catch {} // a broken pattern hides nothing
  }
  return (relative, siblings) => rules.some(({ regex, when }) => {
    if (!regex.test(relative)) return false;
    if (!when) return true;
    const stem = path.posix.parse(relative).name;
    return siblings.has(when.replace(/\$\(basename\)/g, () => stem));
  });
}

/** Sorts out which dragged paths can go into `folder`. */
function planTransfer(paths, folder) {
  const items = [];
  const problems = [];
  const names = new Set();
  for (const from of topmost(paths, (p) => p)) {
    const name = path.posix.basename(from);
    if (path.posix.dirname(from) === folder) continue; // already there
    if (isInside(from, folder)) problems.push(`“${name}” cannot go inside itself.`);
    else if (names.has(name.toLowerCase())) problems.push(`More than one item is named “${name}”.`);
    else {
      names.add(name.toLowerCase());
      items.push({ from, name });
    }
  }
  return { items, problems };
}

// Index = the Status number in the Git extension's API.
const STATUS = [
  ['M', 'Modified', 'modified'],
  ['A', 'Added', 'added'],
  ['D', 'Deleted', 'deleted'],
  ['R', 'Renamed', 'renamed'],
  ['C', 'Copied', 'added'],
  ['M', 'Modified', 'modified'],
  ['D', 'Deleted', 'deleted'],
  ['U', 'Untracked', 'untracked'],
  ['I', 'Ignored', 'ignored'],
  ['A', 'Intent to add', 'added'],
  ['R', 'Intent to rename', 'renamed'],
  ['T', 'Type changed', 'modified'],
  ['!', 'Conflict: added by us', 'conflicting'],
  ['!', 'Conflict: added by them', 'conflicting'],
  ['!', 'Conflict: deleted by us', 'conflicting'],
  ['!', 'Conflict: deleted by them', 'conflicting'],
  ['!', 'Conflict: both added', 'conflicting'],
  ['!', 'Conflict: both deleted', 'conflicting'],
  ['!', 'Conflict: both modified', 'conflicting'],
].map(([letter, text, color]) => ({ letter, text, color })); // named as in gitDecoration.<color>ResourceForeground

function statusInfo(status) {
  return STATUS[status] || { letter: '?', text: 'Changed' };
}

const isUntracked = (status) => status === 7 || status === 8;
const isDeleted = (status) => status === 2 || status === 6 || status === 17;

/**
 * Which versions of a file to compare. A side is a git ref, or 'file' for the
 * copy on disk. With no `left` there is nothing to compare, so only `right` opens.
 */
function diffSides(status) {
  switch (status) {
    case 0: case 3: return { left: 'HEAD', right: '', note: 'Index' };
    case 1: case 4: return { right: '', note: 'Index' };
    case 2: case 6: case 17: return { right: 'HEAD', note: 'Deleted' };
    case 5: return { left: '~', right: 'file', note: 'Working Tree' };
    case 10: case 11: return { left: 'HEAD', right: 'file', note: 'Working Tree' };
    case 14: return { left: '~1', right: '~3', note: 'Theirs' };
    case 15: return { left: '~1', right: '~2', note: 'Ours' };
    default: return { right: 'file' };
  }
}

/** Nests changed files into folders. Each change needs `path`, relative with `/`. */
function changeTree(changes) {
  const root = { children: [] };
  const folders = new Map([['', root]]);
  for (const change of changes) {
    const parts = change.path.split('/').filter(Boolean);
    let parent = root;
    parts.forEach((label, i) => {
      const relative = parts.slice(0, i + 1).join('/');
      if (i === parts.length - 1) {
        parent.children.push({ label, relative, file: true, change, children: [] });
        return;
      }
      let folder = folders.get(relative);
      if (!folder) {
        folder = { label, relative, file: false, children: [] };
        folders.set(relative, folder);
        parent.children.push(folder);
      }
      parent = folder;
    });
  }
  for (const folder of folders.values()) folder.children.sort(compareNodes);
  return root.children;
}

module.exports = {
  changeTree, compareNodes, compileExcludes, diffSides, isDeleted, isInside, isUntracked, nameProblem, planTransfer, statusInfo, topmost,
};
