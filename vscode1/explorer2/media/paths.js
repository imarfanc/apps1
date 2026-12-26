// How dragged files are written for other apps. No page calls, so node can test it.
const FilePaths = {
  /** The address of a `/` path. */
  uri: (path) => `file://${encodeURI(path).replace(/[?#]/g, encodeURIComponent)}`,

  /** The path as one word in a shell: as it is, or quoted if any character needs it. */
  word(path) {
    if (/^[\w/.,:=@%+-]+$/.test(path)) return path;
    // A real line break would run a half-typed command, so control characters are spelled out.
    if (/[\x00-\x1f\x7f]/.test(path)) {
      const spelled = path.replace(/[\\']/g, '\\$&')
        .replace(/[\x00-\x1f\x7f]/g, (c) => `\\${c.charCodeAt(0).toString(8).padStart(3, '0')}`);
      return `$'${spelled}'`;
    }
    return `'${path.replace(/'/g, `'\\''`)}'`;
  },

  /**
   * What a drag offers other apps. WebKit has room for one address: it writes a
   * longer list there as it is, which then reads as one broken address. So with
   * `oneAddress`, several files go as text only, rather than quietly as the first.
   */
  exported(paths, oneAddress) {
    if (!paths.length) return {};
    const text = paths.map(FilePaths.word).join(' ');
    return oneAddress && paths.length > 1 ? { text } : { text, uris: paths.map(FilePaths.uri).join('\r\n') };
  },
};

if (typeof module !== 'undefined') module.exports = { FilePaths };
