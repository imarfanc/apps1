const vscode = require('vscode');

/**
 * What a tree has to say. `base` (often nothing) is the line above the tree.
 * Refreshes report in the status bar instead, so the rows do not move: running,
 * done with the time, or failed with the reason.
 */
class Notice {
  constructor(view, id, name, visibleFor = 5000) {
    Object.assign(this, { view, name, visibleFor, latest: 0 });
    this.status = vscode.window.createStatusBarItem(id, vscode.StatusBarAlignment.Left);
    this.status.name = `${name} refresh`;
  }

  setBase(text) {
    this.view.message = text;
  }

  show(text, detail, failed = false) {
    this.status.text = text;
    this.status.tooltip = detail;
    this.status.backgroundColor = failed ? new vscode.ThemeColor('statusBarItem.errorBackground') : undefined;
    this.status.show();
  }

  /** Says "refreshed" only once `work` has really finished. Never throws. */
  async track(work) {
    const id = ++this.latest; // with quick clicks, only the last one reports
    clearTimeout(this.timer);
    this.show(`$(sync~spin) ${this.name}: refreshing…`);
    let reason;
    try {
      await work();
    } catch (error) {
      reason = String((error && (error.stderr || error.message)) || error).trim().split('\n')[0] || 'unknown error';
    }
    if (id !== this.latest) return;
    const time = new Date().toLocaleTimeString();
    if (reason) { // stays until the next refresh
      const short = reason.length > 60 ? `${reason.slice(0, 59)}…` : reason;
      this.show(`$(error) ${this.name}: refresh failed at ${time}: ${short}`, reason, true);
    } else {
      this.show(`$(check) ${this.name}: refreshed at ${time}`);
      this.timer = setTimeout(() => this.status.hide(), this.visibleFor);
    }
  }

  dispose() {
    this.latest++;
    clearTimeout(this.timer);
    this.status.dispose();
  }
}

module.exports = { Notice };
