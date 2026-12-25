const host = acquireVsCodeApi();
const container = document.getElementById('terminal');
const styles = getComputedStyle(document.body);
const term = new Terminal({
  fontFamily: styles.getPropertyValue('--vscode-editor-font-family') || 'Menlo, monospace',
  fontSize: 12,
  cursorBlink: true,
  scrollback: 3000,
  theme: { background: styles.backgroundColor, foreground: styles.color, cursor: styles.color }
});
const fit = new FitAddon.FitAddon();
term.loadAddon(fit);
term.open(container);

let exited = false;
function sendSize(type) {
  host.postMessage({ type, cols: term.cols, rows: term.rows });
}
term.onData(data => {
  if (!exited) {
    host.postMessage({ type: 'input', data });
  } else if (data === '\r') {
    exited = false;
    term.reset();
    sendSize('start');
  }
});
window.addEventListener('message', ({ data }) => {
  if (data.type === 'output') term.write(data.data);
  if (data.type === 'exit') {
    exited = true;
    term.write(`\r\n${data.data} Press Enter to restart.\r\n`);
  }
});
new ResizeObserver(() => {
  if (container.clientWidth && container.clientHeight) fit.fit();
}).observe(container);
fit.fit();
term.onResize(() => sendSize('resize'));
sendSize('start');
term.focus();
