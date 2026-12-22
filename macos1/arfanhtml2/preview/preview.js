'use strict';
const $ = id => document.getElementById(id);
const panel = document.querySelector('dialog');
const catalog = {
  'library1':['Grammatical person','Loom','Markdown page','Metronome','Morse','Night windows','Orbits','Recipe scaler','Stamps','Cash drawer','Contrast','Daylight','Kaleidoscope'],
  'pr-library1':['Notebook','Sketchbook']
};
let libraries = Object.keys(catalog).map((name,i)=>({name,folder:`~/Documents/GitHub/${i ? 'libraries1pr' : 'libraries1'}/${name}`,port:24385+i,serverStatus:"Running"}));
// Strings match Application.swift so the preview reads like the app.
const NOTE = 'ArfanHtml2 serves these folders on this Mac while it’s open.';
let searching = false, devMode = false;
let library = libraries[0].name, active = 'Contrast', note = NOTE, serial = 0, theme = '';
function render() {
  const catalogs = Object.fromEntries(libraries.map(({name}) => [name,
    catalog[name].map(app => ({name:app,id:app,tags:[],links:[],group:['Cash drawer','Contrast','Daylight','Kaleidoscope'].includes(app)?'Tests':''}))]));
  $('sidebar').contentWindow.render?.({catalogs,searching,active,library,libraries,
    status:library ? `${catalogs[library].length} apps` : 'Open Settings to add a library'});
  $('settings').contentWindow.render?.({libraries,version:'0.7.6',busy:false,note,devMode});
  document.querySelector('h1').textContent = active;
  document.querySelector('h1').hidden = $('sample').hidden = !active;
  $('sample').textContent = active === 'Contrast' ? 'Aa' : active.slice(0,1);
  $('colors').hidden = active !== 'Contrast';
  $('placeholder').textContent = active ? 'Sample page' : library ? 'Choose an app from the sidebar' : 'Open Settings to add a library';
}
$('colors').oninput = e => $('sample').style[e.target === $('colors').querySelector('input') ? 'color':'backgroundColor'] = e.target.value;
$('toggle').onclick = () => {
  $('sidebar').hidden = !$('sidebar').hidden;
  $('toggle').setAttribute('aria-pressed', !$('sidebar').hidden);
};
$('prefs').onclick = () => { if (!panel.open) panel.showModal(); };
$('close').onclick = $('red').onclick = () => panel.close();
// Appearance: empty follows the system; otherwise force light or dark in every view.
function applyTheme() {
  for (const doc of [document, ...['sidebar','settings'].map(id => $(id).contentDocument)]) {
    if (!doc?.documentElement) continue;
    if (theme) doc.documentElement.dataset.theme = theme; else delete doc.documentElement.dataset.theme;
  }
  for (const b of $('theme').querySelectorAll('button')) b.setAttribute('aria-pressed', b.dataset.theme === theme);
}
$('theme').onclick = e => { const b = e.target.closest('button'); if (b) { theme = b.dataset.theme; applyTheme(); } };
function shortcut(e) {
  if (!(e.metaKey || e.ctrlKey)) return;
  const key = {b:'toggle', ',':'prefs'}[e.key.toLowerCase()];
  if (key) { e.preventDefault(); $(key).click(); }
}
addEventListener('keydown', shortcut);
function switchTo(name) {
  library = name;
  active = catalog[name]?.[0] || '';
}
function action({action,id,enabled,library:source}) {
  switch(action) {
    case 'settings': return $('prefs').click();
    case 'finder': case 'refresh': $('feedback').textContent = `Preview only: ${action} ${library}`; break;
    case 'switch': switchTo(id); break;
    case 'devMode': devMode = enabled; break;
    case 'search': searching = enabled; break;
    case 'open': library = source; searching = false; active = id; if (innerWidth <= 560) $('toggle').click(); break;
    case 'remove': libraries = libraries.filter(l=>l.name!==id); note = `Removed ${id} from this list only.`; if (id===library) switchTo(libraries[0]?.name || ''); break;
    case 'add': {
      const name = `Sample ${++serial}`;
      libraries.push({name,folder:`~/Documents/${name}`,port:8200+serial,serverStatus:"Running"});
      catalog[name] = ['New page'];
      note = `Added ${name}`;
      if (!library) switchTo(name);
      break;
    }
  }
  render();
}
let picking = false, highlighted;
function pick(enabled) {
  picking = enabled;
  $('inspect').textContent = enabled ? 'Cancel' : 'Pick element';
  for (const id of ['pick','inspect']) $(id).setAttribute('aria-pressed',enabled);
  highlighted?.removeAttribute('data-pick');
}
$('pick').onclick = $('inspect').onclick = () => pick(!picking);
panel.onclose = () => pick(false);
function install(frame) {
  const win = frame.contentWindow, doc = win.document;
  Object.defineProperty(win,'webkit',{value:{messageHandlers:{libraryUI:{postMessage:action}}}});
  const style = doc.createElement('style');
  style.textContent = '[data-pick]{outline:2px solid #1778fa!important;outline-offset:-2px}';
  doc.head.append(style);
  doc.addEventListener('keydown', shortcut);
  function target(e) { return e.target.closest('button,select,input,[id],.item') || e.target; }
  doc.addEventListener('pointermove',e=>{
    if (!picking) return;
    highlighted?.removeAttribute('data-pick');
    highlighted = target(e);
    highlighted.setAttribute('data-pick','');
  },true);
  for (const type of ['pointerdown','mousedown','click']) doc.addEventListener(type,e=>{
    if (!picking) return;
    e.preventDefault(); e.stopImmediatePropagation();
    if (type !== 'click') return;
    const el = target(e);
    const label = el.getAttribute('aria-label') || el.textContent.trim().slice(0,48);
    const row = el.closest('[data-library]');
    const selector = el.id ? `#${el.id}` : el.dataset.app ? `[data-app="${el.dataset.app}"]` : el.localName;
    const ref = `${frame.id} / ${row ? row.dataset.library+' / ' : ''}${selector} ${label}`;
    pick(false);
    $('feedback').textContent = ref;
    if (frame.id === 'settings') $('inspect').textContent = 'Picked';
    navigator.clipboard?.writeText(ref).then(()=> $('feedback').textContent = `Copied: ${ref}`).catch(()=>{});
  },true);
  applyTheme();
  render();
}
for (const id of ['sidebar','settings']) {
  $(id).onload = () => install($(id));
  $(id).src = `${id}/${id}.html`;
}
