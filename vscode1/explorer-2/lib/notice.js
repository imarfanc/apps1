/**
 * The line of text above a tree. It normally shows `base` (often nothing), and
 * reports on a refresh: running, done with the time, or failed with the reason.
 */
class Notice {
  constructor(view, visibleFor = 5000) {
    Object.assign(this, { view, visibleFor, latest: 0, base: undefined, report: undefined });
  }

  setBase(text) {
    this.base = text;
    this.show();
  }

  show(report = this.report) {
    this.report = report;
    this.view.message = report || this.base;
  }

  /** Says "Refreshed" only once `work` has really finished. Never throws. */
  async track(work) {
    const id = ++this.latest; // with quick clicks, only the last one reports
    clearTimeout(this.timer);
    this.show('Refreshing…');
    let report;
    let failed = false;
    try {
      await work();
      report = `✓ Refreshed at ${new Date().toLocaleTimeString()}`;
    } catch (error) {
      failed = true;
      const reason = String((error && (error.stderr || error.message)) || error).trim().split('\n')[0];
      report = `✗ Refresh failed at ${new Date().toLocaleTimeString()}: ${reason}`;
    }
    if (id !== this.latest) return;
    this.show(report);
    // A failure stays until the next refresh.
    if (!failed) this.timer = setTimeout(() => this.show(''), this.visibleFor);
  }

  dispose() {
    this.latest++;
    clearTimeout(this.timer);
  }
}

module.exports = { Notice };
