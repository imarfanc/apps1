// Small line drawings for buttons and rows, named like VS Code's own icons,
// which a webview cannot use. Each is a path drawn as a
// line in the text color, then after a | a path that is filled.
const ring = (r, x = 8, y = 8) => `M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0z`;
const GLYPHS = {
  add: 'M8 3v10M3 8h10',
  remove: 'M3 8h10',
  discard: 'M3 2.8v4h4M3.3 6.6A5.2 5.2 0 1 1 3.6 10.8',
  'go-to-file': 'M7 14.5H3.5v-13h6l3 3v3M9.5 1.5v3h3M8 11.5h6M11.7 9.2l2.3 2.3-2.3 2.3',
  edit: 'M2.2 13.8l.9-3.6 8-8 2.7 2.7-8 8zM9.6 3.7l2.7 2.7',
  record: `${ring(6.2)}|${ring(3.2)}`,
  'circle-large-outline': ring(6.2),
  eye: `M1.5 8S3.9 3.6 8 3.6 14.5 8 14.5 8 12.1 12.4 8 12.4 1.5 8 1.5 8z${ring(2)}`,
  files: 'M5.5 1.5h5l3 3v7h-8zM10.5 1.5v3h3M5.5 4.5h-3v10h8v-3',
  'folder-opened': 'M1.5 13V3.5h4L7 5h5.5v2M1.5 13l2-6h11l-2 6z',
  'list-tree': 'M2 3h5M5.5 8h5M9 13h5M3.5 3v5h2M7 8v5h2',
  target: `${ring(6)}${ring(3)}${ring(0.5)}`,
  location: `M8 14.5S3 9.7 3 6.3a5 5 0 0 1 10 0C13 9.7 8 14.5 8 14.5z${ring(1.6, 8, 6.3)}`,
};

if (typeof module !== 'undefined') module.exports = { GLYPHS };
