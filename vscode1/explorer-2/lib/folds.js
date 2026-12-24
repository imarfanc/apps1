/**
 * Remembers which folders are open and runs the three folder clicks:
 * open, expand everything below, collapse everything.
 *
 * VS Code has no call to collapse one folder, and it keeps the old open/closed
 * state for as long as a row's id stays the same. Native expansion can keep
 * IDs stable; forced redraws need fresh IDs.
 */
class Folds {
  /**
   * @param refresh  redraws the whole tree
   * @param reveal   reveal(node, options), the tree view's own
   * @param folders  { below, complete }: parents first, complete if nothing skipped
   */
  constructor({ refresh, reveal, folders }) {
    Object.assign(this, { refresh, reveal, folders });
    this.generation = 0;
    this.open = new Set();
    this.versions = new Map();
    this.queue = Promise.resolve();
  }

  id(key) {
    return `${key}#${this.generation}:${this.versions.get(key) || 0}`;
  }

  set(key, open) {
    if (this.open.has(key) === open) return;
    if (open) this.open.add(key);
    else this.open.delete(key);
    this.versions.set(key, (this.versions.get(key) || 0) + 1);
  }

  /** Runs clicks one at a time, so quick clicks cannot overlap. */
  click(node) {
    const generation = this.generation;
    const run = this.queue.then(() => generation === this.generation ? this.step(node) : undefined);
    this.queue = run.catch(() => {});
    return run;
  }

  async step(node) {
    if (!this.open.has(node.key)) {
      this.open.add(node.key);
      await this.reveal(node, { expand: true, select: true, focus: true });
      return 'opened';
    }
    const generation = this.generation;
    const { below, complete } = await this.folders(node);
    if (generation !== this.generation) return;
    if (below.some((n) => !this.open.has(n.key))) {
      if (complete && await this.expandNative(node, below, generation)) return 'expanded';
      if (generation !== this.generation) return;
      for (const n of below) this.set(n.key, true);
      this.refresh(); // VSRustium keeps rows closed if only this branch is redrawn
      return 'expanded';
    }
    for (const n of [node, ...below]) this.set(n.key, false);
    this.refresh();
    await this.reveal(node, { expand: false, select: true, focus: true });
    return 'collapsed';
  }

  // TreeView.reveal expands at most three levels including the target. Keep
  // existing rows mounted instead of clearing the whole view. For wide, deep
  // trees prefer one redraw to scrolling through many individual reveals.
  async expandNative(node, below, generation) {
    const depths = new Map([[node, 0]]);
    const batches = [node];
    for (const child of below) {
      const depth = depths.get(child.parent) + 1;
      depths.set(child, depth);
      if (depth % 3 === 0) batches.push(child);
      if (batches.length > 8) return false;
    }
    try {
      for (const target of batches) {
        if (generation !== this.generation) return false;
        await this.reveal(target, { expand: 3, select: false, focus: false });
      }
    } catch {
      // Some hosts cannot reveal a descendant before its parent is rendered.
      return false;
    }
    if (generation !== this.generation) return false;
    for (const child of below) this.open.add(child.key);
    return true;
  }

  collapseAll() {
    // Reset even rows the host expanded without sending an expand event.
    this.generation++;
    this.open.clear();
    this.versions.clear();
    this.refresh();
  }
}

const SETTLE = 120; // ms without a read before a redraw counts as finished

/**
 * Tracks whether a tree is being redrawn. In VSRustium, revealing a row in the
 * middle of a redraw leaves the whole view blank, so reveals wait for `idle`.
 */
class Redraw {
  constructor() {
    this.reading = 0;
    this.quietAt = 0;
  }

  started() {
    this.quietAt = Date.now() + SETTLE;
  }

  /** Wraps each read of a folder's rows. */
  async read(work) {
    this.reading++;
    try {
      return await work();
    } finally {
      this.reading--;
      this.started();
    }
  }

  async idle() {
    const giveUp = Date.now() + 3000;
    while ((this.reading || Date.now() < this.quietAt) && Date.now() < giveUp) {
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
  }
}

module.exports = { Folds, Redraw };
