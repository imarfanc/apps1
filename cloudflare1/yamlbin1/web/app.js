import './style.css';
import { createIcons, createElement, BookOpen, CircleCheck, Copy, Download, FileCode,
  FlaskConical, KeyRound, Layers, LockKeyhole, LogOut, Pencil, Plus, RefreshCw, Search, ShieldCheck, Trash2 } from 'lucide';
import { parseYaml } from '../src/document.ts';
import { openEditor } from './editor';
import { client, examples } from './bins';

const $ = id => document.getElementById(id);
createIcons({ icons: { BookOpen, CircleCheck, Copy, Download, FlaskConical, KeyRound, Layers,
  LockKeyhole, LogOut, Pencil, Plus, RefreshCw, Search, ShieldCheck, Trash2 } });
let api, current, editor, noticeTimer, validationTimer;
let bins = examples;
let dirty = false;

function notify(message) {
  $('notice').textContent = message;
  $('notice').hidden = false;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => $('notice').hidden = true, 3800);
}

async function run(work, scope = $('bins')) {
  if (scope.inert) return;
  scope.inert = true;
  try {
    await work();
  } catch (error) {
    if (scope === $('login-form')) $('login-error').textContent = error.message;
    else notify(error.message);
  } finally {
    scope.inert = false;
  }
}

const discard = () => !dirty || confirm('Discard your unsaved edits?');
const source = () => editor.state.doc.toString();
const date = new Intl.DateTimeFormat(undefined, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });

function renderList() {
  const query = $('search').value.toLowerCase().trim();
  $('count').textContent = bins.length;
  const list = $('list');
  list.replaceChildren();
  for (const bin of bins) {
    if (!`${bin.name} ${bin.id}`.toLowerCase().includes(query)) continue;
    const row = document.createElement('button');
    row.setAttribute('aria-pressed', bin.id === current?.id);
    const name = document.createElement('strong');
    name.textContent = bin.name;
    const sub = document.createElement('small');
    sub.textContent = bin.updatedAt ? date.format(new Date(bin.updatedAt)) : 'Example';
    row.append(createElement(FileCode), name, sub);
    row.onclick = () => {
      if (bin.id !== current?.id && discard()) run(async () => show(api ? await api.read(bin.id) : bin));
    };
    list.append(row);
  }
  if (!list.childElementCount) list.textContent = query ? 'No matches' : 'No bins';
}

function show(bin) {
  clearTimeout(validationTimer);
  current = bin;
  dirty = false;
  editor?.destroy();
  renderList();
  $('empty').hidden = !!bin;
  $('detail').hidden = !bin;
  if (!bin) return;
  $('name').value = bin.name;
  $('delete').hidden = !bin.id;
  $('cancel').hidden = !!bin.id;
  $('save').textContent = bin.id ? 'Save changes' : 'Create bin';
  document.querySelector('.endpoint').hidden = !api || !bin.id;
  $('url').textContent = `${location.origin}/b/${bin.id}`;
  editor = openEditor(bin.yaml, edit);
  validate();
}

function edit() {
  dirty = true;
  $('valid').hidden = true;
  $('save').disabled = false;
  clearTimeout(validationTimer);
  validationTimer = setTimeout(validate, 200);
}

function validate() {
  const yaml = source();
  const bytes = new TextEncoder().encode(yaml).length;
  const name = $('name').value.trim();
  dirty = !current.id || yaml !== current.yaml || name !== current.name;
  $('size').textContent = `${bytes} B`;
  let error = '';
  try {
    if (!/^[ -~]{1,100}$/.test(name)) throw new Error('Name must be 1–100 printable ASCII characters.');
    if (bytes > 128 * 1024) throw new Error('Maximum size is 128 KiB.');
    parseYaml(yaml);
  } catch (e) {
    error = e.message.split('\n')[0];
  }
  $('invalid').textContent = error;
  $('valid').hidden = !!error;
  $('save').disabled = !!error || !dirty;
  return !error && dirty;
}

async function refresh(connection, id) {
  const rows = await connection.list();
  const selected = rows.find(row => row.id === id) || rows[0];
  const bin = selected && await connection.read(selected.id);
  bins = rows;
  api = connection;
  $('admin-link').hidden = !api.owner;
  $('connect').hidden = $('playground').hidden = true;
  $('disconnect').hidden = $('reload').hidden = $('private').hidden = false;
  $('search').value = '';
  show(bin);
}

$('open-key').onclick = $('connect').onclick = () => {
  if (discard()) $('login').showModal();
};
$('login-form').onsubmit = event => {
  event.preventDefault();
  run(async () => {
    const key = $('key').value.trim();
    await refresh(client(key));
    sessionStorage.setItem('yamlbin-key', key);
    $('login').close();
  }, $('login-form'));
};
$('login').onclose = () => { $('key').value = $('login-error').textContent = ''; };
$('disconnect').onclick = () => {
  if (!discard()) return;
  dirty = false;
  sessionStorage.removeItem('yamlbin-key');
  location.reload();
};
$('search').oninput = renderList;
$('reload').onclick = () => { if (discard()) run(() => refresh(api, current?.id)); };
$('name').oninput = edit;
$('rename').onclick = () => { $('name').focus(); $('name').select(); };
$('first').onclick = $('new').onclick = () => {
  if (!discard()) return;
  $('create-form').reset();
  $('create').showModal();
};
$('create-form').onsubmit = event => {
  event.preventDefault();
  $('create').close();
  show({ name: $('new-name').value.trim(), yaml: $('template').value + '\n' });
  editor.focus();
};
$('cancel').onclick = () => {
  if (confirm('Discard this new bin?')) run(() => api ? refresh(api) : show(bins[0]));
};
$('save').onclick = () => run(async () => {
  if (!validate()) return;
  const name = $('name').value.trim(), yaml = source();
  const saved = api ? await api.save(current, name, yaml)
    : { id: current.id || crypto.randomUUID(), name, yaml };
  bins = [saved, ...bins.filter(bin => bin.id !== saved.id)];
  $('search').value = '';
  show(saved);
  notify(api ? 'Bin saved' : 'Saved in the playground until refresh');
});
$('delete').onclick = () => run(async () => {
  if (!confirm(`Delete “${current.name}”? This cannot be undone.`)) return;
  if (api) await api.remove(current);
  bins = bins.filter(bin => bin.id !== current.id);
  show(null);
  if (bins.length) show(api ? await api.read(bins[0].id) : bins[0]);
  notify('Bin deleted');
});
function copy(value) {
  navigator.clipboard.writeText(value).then(() => notify('Copied'), () => notify('Clipboard not available'));
}
$('copy').onclick = () => copy(source());
$('copy-id').onclick = () => copy(current.id);
$('copy-url').onclick = () => copy($('url').textContent);
$('download').onclick = () => {
  const link = document.createElement('a');
  link.href = URL.createObjectURL(new Blob([source()], { type: 'application/yaml' }));
  link.download = `${$('name').value || 'bin'}.yaml`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 1000);
};
for (const btn of document.querySelectorAll('[data-close]')) btn.onclick = () => btn.closest('dialog').close();
for (const el of document.querySelectorAll('.origin')) el.textContent = location.origin;
function navigate() {
  $('bins').hidden = location.hash === '#api';
  $('api').hidden = !$('bins').hidden;
  document.title = $('bins').hidden ? 'API reference · YAMLBin' : 'Bins · YAMLBin';
  const active = $('bins').hidden ? '#api' : '#bins';
  for (const a of document.querySelectorAll('nav a')) a.classList.toggle('active', a.hash === active);
}
window.onhashchange = navigate;
window.onbeforeunload = event => { if (dirty) event.preventDefault(); };
window.onkeydown = event => {
  if ((event.metaKey || event.ctrlKey) && event.key === 's' && !$('bins').hidden && !document.querySelector('dialog[open]')) {
    event.preventDefault();
    if (current) $('save').click();
  }
};
navigate();
show(bins[0]);
const key = sessionStorage.getItem('yamlbin-key');
if (key) run(() => refresh(client(key), new URLSearchParams(location.search).get('bin')));
