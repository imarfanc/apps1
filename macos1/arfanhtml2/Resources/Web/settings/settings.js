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

const send = (action, fields = {}) => window.webkit.messageHandlers.libraryUI.postMessage({action, ...fields});
const devMode = document.getElementById('dev-mode');
devMode.onchange = () => send('devMode', {enabled:devMode.checked});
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
    onClick:() => { if (armed) { setArmed(0); send('remove', {id:name}); } else arm(); }},
    armed ? 'Confirm Remove' : 'Remove');
}

const actions = createRoot(document.getElementById('actions'));
const libraries = createRoot(document.getElementById('libraries'));
window.render = state => {
  devMode.checked = state.devMode;
  if (state.showAbout) selectTab(document.getElementById('about-tab'));
  document.getElementById('version').textContent = `Version ${state.version}`;
  actions.render(h(Button, {id:'add', variant:'filled', icon:plus, disabled:state.busy,
    onClick:() => send('add')}, 'Add Library…'));
  libraries.render(state.libraries.length ? state.libraries.map(lib =>
    h('section', {key:lib.name, className:'item', 'data-library':lib.name, role:'group', 'aria-label':lib.name},
      h('div', {className:'details'},
        h('strong', null, lib.name), h('span', {className:'port'}, `Port ${lib.port}`),
        h('span', {className:'server', 'data-state':lib.serverStatus},lib.serverStatus),
        h('p', null, lib.folder), lib.error && h('p', {role:'alert'}, lib.error)),
      h('div', {className:'row-actions'},
        h(Remove, {name:lib.name, busy:state.busy})))
  ) : h('p', {className:'empty'}, 'Choose a library folder containing _meta/_library.yaml and APPS/.'));
  document.getElementById('note').textContent = state.note;
};
