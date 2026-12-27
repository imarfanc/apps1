const vscode = acquireVsCodeApi();
const statusLine = document.getElementById('status');
const groups = document.getElementById('groups');

document.getElementById('settings').onclick = () => vscode.postMessage({ type: 'settings' });
document.getElementById('defaults').onclick = () => vscode.postMessage({ type: 'defaults' });

function request(row, type, value) {
  row.querySelector('[role="alert"]').textContent = '';
  if (type !== 'settings') row.setAttribute('aria-busy', 'true');
  vscode.postMessage({ type, id: row.id, value });
}

groups.addEventListener('change', ({ target }) => {
  request(target.closest('.row'), 'set', target.type === 'checkbox' ? target.checked : target.value);
});

function display(value, inputs) {
  if (typeof value === 'boolean') return value ? 'On' : 'Off';
  const choice = inputs.find((input) => input.value === value);
  return choice ? choice.parentElement.textContent.trim() : String(value);
}

// Update in place so an external edit or an acknowledgement preserves focus.
function update({ id, value, fallback, userValue, scope, gitScope }, done, error) {
  const row = document.getElementById(id);
  const action = row.querySelector('button');
  const source = document.getElementById(id + '-source');
  const user = userValue !== undefined;
  const locked = scope || gitScope;
  const inputs = [...row.querySelectorAll('input')];
  if (done === id) {
    row.removeAttribute('aria-busy');
    row.querySelector('[role="alert"]').textContent = error ? `Couldn’t complete the change. ${error}` : '';
  }
  if (row.hasAttribute('aria-busy') && !locked) return;
  for (const input of inputs) {
    input.disabled = !!locked;
    input.checked = input.type === 'checkbox' ? value === true : input.value === value;
  }
  const defaultValue = display(fallback, inputs);
  const note = row.querySelector('.override');
  note.textContent = '';
  if (locked) {
    source.textContent = scope ? `${scope} override · ${display(value, inputs)}` : 'Git override';
    const underlying = user ? `User setting · ${display(userValue, inputs)}` : `Default · ${defaultValue}`;
    note.textContent = scope ? underlying : `Git controls this icon in the ${gitScope.toLowerCase()} settings.`;
  } else {
    source.textContent = user ? 'User' : `Default · ${defaultValue}`;
  }
  if (inputs[0].type === 'radio' && !inputs.some((input) => input.checked)) {
    note.textContent = 'Unknown value. Choose one of the available options in Settings.';
  }
  action.textContent = locked ? 'Edit in Settings' : `Reset to ${defaultValue}`;
  action.setAttribute('aria-label', action.textContent + ' · ' + id);
  action.onclick = () => request(row, locked ? 'settings' : 'reset');
  if (!user && !locked && action === document.activeElement) {
    (inputs.find((input) => input.checked) || inputs[0]).focus();
  }
  action.hidden = !user && !locked;
}

window.addEventListener('message', ({ data }) => {
  if (data?.type !== 'options') return;
  for (const row of data.rows) update(row, data.done, data.error);
  groups.hidden = false;
  statusLine.textContent = data.done ? '' : data.error || '';
});

vscode.postMessage({ type: 'ready' });
