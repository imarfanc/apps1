/**
 * Remembers which folders are open and runs the three folder clicks:
 * open, expand everything below, collapse everything.
 *
 * VS Code has no call to collapse one folder, and it keeps the old open/closed
 * state for as long as a row's id stays the same. So a folder gets a new id
 * whenever its state is changed from here.
 */
class Folds {
  /**
   * @param refresh  redraws the whole tree
   * @param reveal   reveal(node, options), the tree view's own
   * @param folders  every folder below a node, parents first (may be async)
   */
  constructor({ refresh, reveal, folders }) {
    Object.assign(this, { refresh, reveal, folders });
    this.open = new Set();
    this.versions = new Map();
    this.queue = Promise.resolve();
  }

  id(key) {
    return `${key}#${this.versions.get(key) || 0}`;
  }

  set(key, open) {
    if (this.open.has(key) === open) return;
    if (open) this.open.add(key);
    else this.open.delete(key);
    this.versions.set(key, (this.versions.get(key) || 0) + 1);
  }

  /** Runs clicks one at a time, so quick clicks cannot overlap. */
  click(node) {
    const run = this.queue.then(() => this.step(node));
    this.queue = run.catch(() => {});
    return run;
  }

  async step(node) {
    if (!this.open.has(node.key)) {
      this.open.add(node.key);
      await this.reveal(node, { expand: true, select: true, focus: true });
      return 'opened';
    }
    const below = await this.folders(node);
    if (below.some((n) => !this.open.has(n.key))) {
      for (const n of below) this.set(n.key, true);
      this.refresh(); // VSRustium keeps rows closed if only this branch is redrawn
      return 'expanded';
    }
    for (const n of [node, ...below]) this.set(n.key, false);
    this.refresh();
    await this.reveal(node, { expand: false, select: true, focus: true });
    return 'collapsed';
  }

  collapseAll() {
    for (const key of [...this.open]) this.set(key, false);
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
