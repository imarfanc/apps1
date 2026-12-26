// Which rows are selected and which one the keyboard is on. No page or VS Code
// calls, so node can test it. Rows are the visible ones, in order. A row marked
// `skip` is never selected or focused. One marked `alone` is a button, so it is
// not selected together with others.
class TreeSelection {
  constructor() {
    this.rows = [];
    this.index = new Map(); // key -> position in rows
    this.selected = new Set();
    this.focus = undefined;
    this.anchor = undefined; // where a Shift selection starts
    this.last = 0; // where the keyboard was, for after the focus is gone
  }

  row(key) {
    return this.rows[this.index.get(key)];
  }

  /** Takes a new list of rows. Rows that are gone lose their selection. */
  setRows(rows) {
    this.rows = rows;
    this.index = new Map(rows.map((row, i) => [row.key, i]));
    this.selected = new Set([...this.selected].filter((key) => this.index.has(key)));
    if (!this.index.has(this.focus)) this.focus = undefined;
    if (!this.index.has(this.anchor)) this.anchor = this.focus;
    if (this.focus !== undefined) this.last = this.index.get(this.focus);
  }

  set(selected, focus) {
    this.selected = new Set(selected.filter((key) => this.index.has(key)));
    this.focusOn(focus);
    this.anchor = this.focus;
  }

  focusOn(key) {
    this.focus = this.index.has(key) ? key : undefined;
    if (this.focus !== undefined) this.last = this.index.get(key);
  }

  only(key) {
    this.set([key], key);
  }

  toggle(key) {
    if (this.row(key).alone) return this.only(key);
    for (const other of this.selected) if (this.row(other).alone) this.selected.delete(other);
    if (!this.selected.delete(key)) this.selected.add(key);
    this.focusOn(key);
    this.anchor = key;
  }

  /** Selects from the anchor to `key`. */
  extend(key) {
    if (!this.index.has(this.anchor)) this.anchor = this.focus ?? key;
    const [from, to] = [this.index.get(this.anchor), this.index.get(key)].sort((a, b) => a - b);
    this.selected = this.several(this.rows.slice(from, to + 1));
    this.focusOn(key);
  }

  all() {
    this.selected = this.several(this.rows);
  }

  several(rows) {
    return new Set(rows.filter((row) => !row.skip && !row.alone).map((row) => row.key));
  }

  /** Nothing selected and nothing focused. The next arrow key starts where the keyboard was. */
  clear() {
    this.selected.clear();
    this.focus = undefined;
    this.anchor = undefined;
  }

  /** The key `delta` rows away, stopping at the ends. */
  step(delta) {
    if (!this.rows.length) return undefined;
    const from = this.focus === undefined ? this.last : this.index.get(this.focus) + delta;
    const start = Math.max(0, Math.min(this.rows.length - 1, from));
    const way = delta < 0 ? -1 : 1;
    for (const next of [way, -way]) {
      for (let i = start; i >= 0 && i < this.rows.length; i += next) if (!this.rows[i].skip) return this.rows[i].key;
    }
    return undefined;
  }

  parentOf(key) {
    const depth = this.row(key).depth;
    for (let i = this.index.get(key) - 1; i >= 0; i--) if (this.rows[i].depth < depth) return this.rows[i].key;
    return undefined;
  }

  /** Moves the focus to the folder that is closing if it would be hidden with its contents. */
  closing(key) {
    for (let up = this.focus; up !== undefined; up = this.parentOf(up)) if (up === key) return this.focusOn(key);
  }

  /** The next row whose name starts with `text`, going around the end. */
  match(text) {
    const wanted = text.toLowerCase();
    // One letter moves on to the next match. More letters may stay on this one.
    const start = (this.focus === undefined ? -1 : this.index.get(this.focus)) + (wanted.length === 1 || this.focus === undefined ? 1 : 0);
    for (let i = 0; i < this.rows.length; i++) {
      const row = this.rows[(start + i) % this.rows.length];
      if (!row.skip && row.label.toLowerCase().startsWith(wanted)) return row.key;
    }
    return undefined;
  }
}

if (typeof module !== 'undefined') module.exports = { TreeSelection };
