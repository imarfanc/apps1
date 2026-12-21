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
// The tab list is vertical, and horizontal in narrow windows, so both arrow pairs move.
const steps = {ArrowUp:-1, ArrowLeft:-1, ArrowDown:1, ArrowRight:1};
tabs.forEach((tab, index) => {
  tab.onclick = () => selectTab(tab);
  tab.onkeydown = event => {
    let next;
    if (event.key === 'Home') next = tabs[0];
    else if (event.key === 'End') next = tabs[tabs.length - 1];
    else if (event.key in steps) next = tabs[(index + steps[event.key] + tabs.length) % tabs.length];
    else return;
    event.preventDefault();
    selectTab(next);
    next.focus();
  };
});

const send = (action,id='') => window.webkit.messageHandlers.libraryUI.postMessage({action,id});
const {h, createRoot, useState, Button} = UI;
const plus = h('span', {className:'icon', 'aria-hidden':true});

// Removing takes a second press, so a stray click cannot drop a library from the list.
function Remove({name, busy}) {
  const [armed, setArmed] = useState(0);
  function arm() {
    const stamp = Date.now();
    setArmed(stamp);
    setTimeout(() => setArmed(current => current === stamp ? 0 : current), 4000);
  }
  return h(Button, {size:'sm', destructive:true, disabled:busy,
    onBlur:() => setArmed(0),
    onKeyDown:event => { if (event.key === 'Escape') setArmed(0); },
    onClick:() => { if (armed) { setArmed(0); send('remove', name); } else arm(); }},
    armed ? 'Confirm Remove' : 'Remove');
}

const actions = createRoot(document.getElementById('actions'));
const libraries = createRoot(document.getElementById('libraries'));
window.render = state => {
  document.getElementById('version').textContent = `Version ${state.version}`;
  actions.render(h(Button, {id:'add', variant:'filled', icon:plus, disabled:state.busy || state.libraries.some(lib=>lib.launching),
    onClick:() => send('add')}, 'Add Library…'));
  libraries.render(state.libraries.length ? state.libraries.map(lib =>
    h('section', {key:lib.name, className:'item', 'data-library':lib.name, role:'group', 'aria-label':lib.name},
      h('div', {className:'details'},
        h('strong', null, lib.name), h('span', {className:'port'}, `Port ${lib.port}`),
        h('span', {className:'server', 'data-state':lib.serverStatus},lib.serverStatus),
        h('p', null, lib.folder)),
      h('div', {className:'row-actions'},
        h(Button, {size:'sm', disabled:state.busy, onClick:() => send(lib.launching ? 'cancelRun' : 'run',lib.name)},
          lib.launching ? 'Stop waiting' : 'Run in Rex'),
        h(Remove, {name:lib.name, busy:state.busy || lib.launching})))
  ) : h('p', {className:'empty'}, 'No libraries yet. Add a library folder to list its apps in the sidebar.'));
  document.getElementById('note').textContent = state.note;
};
