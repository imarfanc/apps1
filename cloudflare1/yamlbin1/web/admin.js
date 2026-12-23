import { createIcons, createElement, BookOpen, KeyRound, Layers, LockKeyhole, LogOut,
  RefreshCw, ShieldCheck, Eye, FileCode, ArrowRight } from 'lucide';

const $ = id => document.getElementById(id);
createIcons({ icons: { BookOpen, Layers, LockKeyhole, LogOut, RefreshCw, ShieldCheck } });
const date = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' });
const session = 'yamlbin-key';
let bins = [];
let scopes = [];
let names = new Map();
const scopeLabel = id => names.get(id) ?? id ?? 'Owner only';
let timer;

async function request(key, app) {
  const reveal = app !== undefined;
  const response = await fetch(reveal ? '/admin/key' : '/admin/overview', {
    method: reveal ? 'POST' : 'GET',
    headers: { 'X-Access-Key': key, 'Content-Type': 'application/json' },
    body: reveal ? JSON.stringify({ app }) : undefined,
    cache: 'no-store',
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.message || 'Unable to load admin data.');
  return data;
}

function row(table, ...values) {
  const tr = $(table).insertRow();
  for (const value of values) tr.insertCell().append(value);
}

function renderBins() {
  const scope = scopes[$('filter').selectedIndex - 1];
  const visible = bins.filter(bin => scope === undefined || bin.scope === scope);
  $('total').textContent = visible.length;
  $('empty-bins').hidden = !!visible.length;
  $('bins-table').replaceChildren();
  for (const bin of visible) {
    const name = document.createElement('a');
    name.href = '/?bin=' + encodeURIComponent(bin.id);
    name.className = 'row';
    name.append(createElement(FileCode), bin.name);
    const id = document.createElement('code');
    id.textContent = bin.id;
    const label = document.createElement('div');
    label.append(name, id);
    const open = document.createElement('a');
    open.href = name.href;
    open.className = 'row';
    open.append('Open', createElement(ArrowRight));
    row('bins-table', label, scopeLabel(bin.scope), `v${bin.version}`,
      `${bin.bytes.toLocaleString()} B`, date.format(new Date(bin.updatedAt)), open);
  }
}

function renderKeys(apps) {
  $('key-count').textContent = apps.length;
  $('empty-keys').hidden = !!apps.length;
  $('keys-table').replaceChildren();
  for (const { id, name, url, suffix } of apps) {
    const label = document.createElement('strong');
    label.className = 'row';
    label.append(createElement(KeyRound), name);
    const link = document.createElement('a');
    link.href = link.textContent = url;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    const masked = document.createElement('code');
    masked.textContent = `••••••••${suffix}`;
    const button = document.createElement('button');
    button.append(createElement(Eye), 'Reveal');
    button.setAttribute('aria-label', `Reveal ${name} key`);
    button.onclick = async () => {
      button.disabled = true;
      try {
        const { key } = await request(sessionStorage.getItem(session), id);
        if (document.hidden || !button.isConnected) return;
        $('key-title').textContent = `${name} app key`;
        $('value').textContent = key;
        $('secret').showModal();
        timer = setTimeout(() => $('secret').close(), 30000);
      } catch (error) {
        $('notice').textContent = error.message;
        $('notice').hidden = false;
        setTimeout(() => $('notice').hidden = true, 3500);
      } finally { button.disabled = false; }
    };
    row('keys-table', label, link, masked, bins.filter(bin => bin.scope === id).length, button);
  }
}

async function connect(key) {
  $('signin').inert = $('refresh').disabled = true;
  try {
    const data = await request(key);
    sessionStorage.setItem(session, key);
    bins = data.bins;
    names = new Map(data.apps.map(app => [app.id, app.name]));
    scopes = [...new Set([...names.keys(), ...bins.map(bin => bin.scope)])];
    $('filter').replaceChildren(new Option('All apps'), ...scopes.map(scope => new Option(scopeLabel(scope))));
    renderBins();
    renderKeys(data.apps);
    $('signin').hidden = true;
    $('overview').hidden = $('disconnect').hidden = false;
  } catch (error) {
    $('error').textContent = error.message;
    $('signin').hidden = false;
    $('overview').hidden = $('disconnect').hidden = true;
    $('bins-table').replaceChildren();
    $('keys-table').replaceChildren();
  } finally {
    $('owner-key').value = '';
    $('signin').inert = $('refresh').disabled = false;
  }
}

$('signin').onsubmit = event => {
  event.preventDefault();
  connect($('owner-key').value.trim());
};
$('refresh').onclick = () => connect(sessionStorage.getItem(session));
$('disconnect').onclick = () => {
  sessionStorage.removeItem(session);
  location.reload();
};
$('filter').onchange = renderBins;
$('hide').onclick = () => $('secret').close();
$('secret').onclose = () => {
  clearTimeout(timer);
  $('value').textContent = '';
  $('copy').textContent = 'Copy key';
};
$('copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText($('value').textContent);
    $('copy').textContent = 'Copied';
  } catch { $('copy').textContent = 'Select and copy manually'; }
};
document.addEventListener('visibilitychange', () => { if (document.hidden) $('secret').close(); });
window.addEventListener('pageshow', event => { if (event.persisted) location.reload(); });
const saved = sessionStorage.getItem(session);
if (saved) connect(saved);
