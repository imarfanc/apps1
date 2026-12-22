'use strict';
const tabs = Array.from(document.querySelectorAll('[role="tab"]'));
function selectTab(selected) {
  for (const tab of tabs) {
    const active = tab === selected;
    tab.setAttribute('aria-selected', String(active));
    tab.tabIndex = active ? 0 : -1;
    document.getElementById(tab.getAttribute('aria-controls')).hidden = !active;
  }
}
tabs.forEach((tab, index) => {
  tab.onclick = () => selectTab(tab);
  tab.onkeydown = event => {
    if (!['ArrowUp', 'ArrowDown'].includes(event.key)) return;
    event.preventDefault();
    const step = event.key === 'ArrowUp' ? -1 : 1;
    const next = tabs[(index + step + tabs.length) % tabs.length];
    selectTab(next);
    next.focus();
  };
});

const send = (action,id='') => window.webkit.messageHandlers.libraryUI.postMessage({action,id});
document.getElementById('add').onclick = () => send('add');
window.render = state => {
  document.getElementById("version").textContent = `Version ${state.version}`;
  const items = state.libraries.map(lib => {
    const row = document.createElement('section');
    row.className = 'item';
    const details = document.createElement('div');
    const name = document.createElement('strong');
    name.textContent = `${lib.name} · ${lib.port}`;
    const path = document.createElement('span');
    path.textContent = lib.folder;
    details.append(name,path);
    const run = document.createElement('button');
    run.textContent = 'Run in Rex';
    run.onclick = () => send('run',lib.name);
    run.disabled = state.busy;
    const remove = document.createElement('button');
    remove.className = 'remove';
    remove.textContent = 'Remove';
    remove.onclick = () => send('remove',lib.name);
    remove.disabled = state.busy;
    row.append(details,run,remove);
    return row;
  });
  document.getElementById('libraries').replaceChildren(...items);
  document.getElementById('note').textContent = state.note;
};
