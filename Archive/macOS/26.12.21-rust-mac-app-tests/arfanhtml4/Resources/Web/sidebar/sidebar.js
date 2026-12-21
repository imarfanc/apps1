'use strict';
const $ = id => document.getElementById(id);
const send = (action, fields = {}) => window.webkit.messageHandlers.libraryUI.postMessage({action, ...fields});
let current;
for (const action of ['finder', 'refresh', 'settings']) $(action).onclick = () => send(action);
$('library').onchange = e => send('switch', {id:e.target.value});
$('search').oninput = draw;
function draw() {
  if (!current) return;
  const {apps, active, library} = current;
  const query = $('search').value.trim().toLowerCase();
  const list = document.createDocumentFragment();
  function item(app, link, index) {
    const button = document.createElement('button');
    button.className = link ? 'link' : 'app';
    button.dataset.letter = link ? '↳' : Array.from(app.name)[0].toUpperCase();
    const label = document.createElement('span');
    label.textContent = link ? link.label : app.name;
    button.append(label);
    button.title = link ? link.url : app.about || app.name;
    button.setAttribute('aria-current', String(!link && active === app.id));
    button.onclick = () => send('open', {library,id:app.id,link:index});
    list.append(button);
  }
  for (const app of apps) {
    if (![app.name,app.about,app.group,app.url,...app.tags].join(' ').toLowerCase().includes(query)) continue;
    item(app,null,null);
    if (app.id === active) app.links.forEach((link,i) => item(app,link,i));
  }
  if (!list.childElementCount) {
    const message = document.createElement('p');
    message.textContent = query ? 'No matches' : current.status;
    list.append(message);
  }
  $('apps').replaceChildren(list);
}
window.render = state => {
  if (current?.library !== state.library) $('search').value = '';
  current = state;
  $('library').replaceChildren(...state.libraries.map(l => new Option(l.name,l.name)));
  $('library').value = state.library;
  $('library').disabled = $('finder').disabled = !state.library;
  $('refresh').textContent = '↻  ' + state.status;
  $('refresh').title = state.status;
  draw();
};
