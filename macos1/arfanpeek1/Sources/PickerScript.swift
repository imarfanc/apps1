/// Runs in its own content world: pages can't see or change it, and it never edits the page.
/// It only answers questions about the DOM. Input and highlighting are native, in PickOverlay.
/// " >>> " in a selector steps into a shadow root or a same-origin iframe.
let pickerScript = #"""
const SEP = ' >>> ';
let current = null, held = null, trail = [];

const frameDoc = el => { try { return /^i?frame$/.test(el.localName) ? el.contentDocument : null; } catch { return null; } };
const inside = el => el.shadowRoot || frameDoc(el);
const hostOf = root => root.host || root.defaultView?.frameElement || null;
const parentOf = el => el.parentElement || hostOf(el.getRootNode());
const HIDDEN = /^(head|script|style|link|meta|title|template|noscript|base)$/;
const childOf = el => [...(inside(el)?.children || []), ...el.children].find(c => !HIDDEN.test(c.localName));

// Where a frame's own viewport starts, in its parent's viewport.
function frameOrigin(frame) {
  const r = frame.getBoundingClientRect(), s = getComputedStyle(frame);
  return {x: r.x + frame.clientLeft + parseFloat(s.paddingLeft), y: r.y + frame.clientTop + parseFloat(s.paddingTop)};
}
function hit(x, y) {
  let root = document, el = null;
  while (root) {
    const next = root.elementFromPoint(x, y);
    if (!next || next === el || (el && next.getRootNode() !== root)) break;
    el = next;
    const doc = frameDoc(el);
    if (doc) { const o = frameOrigin(el); x -= o.x; y -= o.y; }
    root = el.shadowRoot || doc;
  }
  return el;
}
const box = r => ({left: r.left, top: r.top, right: r.right, bottom: r.bottom});
const clip = (a, b) => ({left: Math.max(a.left, b.left), top: Math.max(a.top, b.top), right: Math.min(a.right, b.right), bottom: Math.min(a.bottom, b.bottom)});
function bounds(el) {
  let r = el.getBoundingClientRect();
  if (!r.width && !r.height) { // display: contents has no box of its own.
    const range = el.ownerDocument.createRange(); range.selectNodeContents(el); r = range.getBoundingClientRect();
  }
  return box(r);
}
const shift = (r, o) => ({left: r.left + o.x, top: r.top + o.y, right: r.right + o.x, bottom: r.bottom + o.y});
// The element's box and the part of it on screen, both in the top page's viewport.
function measure(el) {
  let full = bounds(el), seen = {...full};
  for (let node = el;;) {
    const win = node.ownerDocument.defaultView;
    let position = getComputedStyle(node).position;
    for (let up = node.assignedSlot || parentOf(node); up && up.ownerDocument === node.ownerDocument; up = up.assignedSlot || parentOf(up)) {
      const s = getComputedStyle(up);
      if (position === 'fixed') break;
      if (position === 'absolute' && s.position === 'static') continue;
      if (up !== up.ownerDocument.documentElement && up !== up.ownerDocument.body && s.overflow !== 'visible') seen = clip(seen, box(up.getBoundingClientRect()));
      position = s.position;
    }
    seen = clip(seen, {left: 0, top: 0, right: win.innerWidth, bottom: win.innerHeight});
    const frame = win.frameElement;
    if (!frame) break;
    const o = frameOrigin(frame);
    full = shift(full, o); seen = shift(seen, o); node = frame;
  }
  const rect = r => ({x: r.left, y: r.top, width: Math.max(0, r.right - r.left), height: Math.max(0, r.bottom - r.top)});
  return {full: rect(full), seen: rect(seen)};
}

const quote = v => '"' + v.replace(/["\\]/g, '\\$&').replace(/\n/g, '\\a ') + '"';
const matches = (root, selector, el) => { try { const m = root.querySelectorAll(selector); return m.length === 1 && m[0] === el; } catch { return false; } };
// A short selector that says what the element is. Skips ids and classes that look generated.
function named(el, root) {
  const tag = CSS.escape(el.localName), tries = [];
  if (el.id && !/[:«»]|\d{4,}/.test(el.id)) tries.push('#' + CSS.escape(el.id));
  for (const a of ['data-testid', 'data-test', 'data-test-id', 'data-cy', 'name', 'aria-label']) {
    const v = el.getAttribute(a);
    if (v && v.length <= 80 && !v.includes('>>>')) tries.push(`${tag}[${a}=${quote(v)}]`);
  }
  for (const c of el.classList) if (/^[a-z][a-z_-]*\d?$/i.test(c)) tries.push(`${tag}.${CSS.escape(c)}`);
  return tries.find(s => matches(root, s, el));
}
function selectorIn(el, root) {
  let path = '';
  for (let e = el; e; e = e.parentElement) {
    const name = named(e, root);
    if (name) return name + path;
    const twins = [...e.parentNode.children].filter(c => c.localName === e.localName && c.namespaceURI === e.namespaceURI);
    const step = CSS.escape(e.localName) + (twins.length > 1 ? `:nth-of-type(${twins.indexOf(e) + 1})` : '');
    if (matches(root, step + path, el)) return step + path;
    path = ' > ' + step + path;
  }
  return path.slice(3);
}
function selectorOf(el) {
  const root = el.getRootNode(), host = hostOf(root);
  return (host ? selectorOf(host) + SEP : '') + selectorIn(el, root);
}
function find(selector) {
  let root = document, el = null;
  for (const part of selector.split('>>>').map(s => s.trim())) {
    if (el) root = inside(el);
    if (!root) throw new Error(`${selectorOf(el)} has no shadow root or same-origin iframe to look in`);
    let all;
    try { all = root.querySelectorAll(part); } catch { throw new Error(`"${part}" is not a CSS selector`); }
    if (!all.length) throw new Error(`Nothing matches ${part}`);
    if (all.length > 1) throw new Error(`${all.length} elements match ${part}. The first is ${selectorOf(all[0])}`);
    el = all[0];
  }
  return el;
}

const short = el => el.localName + (el.id ? '#' + el.id : '') + [...el.classList].slice(0, 2).map(c => '.' + c).join('');
function info() {
  if (!current) return null;
  const {full, seen} = measure(current);
  return {rect: seen, label: `${short(current)}  ${Math.round(full.width)}×${Math.round(full.height)}`};
}
function hover(x, y) {
  if (held && current?.isConnected && Math.hypot(x - held.x, y - held.y) < 10) return info();
  held = null;
  const next = x < 0 ? null : hit(x, y);
  if (next !== current) { current = next; trail = []; }
  return info();
}
// Up goes to the parent. Down retraces the way up, then goes to the first child.
function move(up, x, y) {
  if (!current?.isConnected) { current = hit(x, y) || document.body; trail = []; }
  else if (up) { const p = parentOf(current); if (p) { trail.push(current); current = p; } }
  else {
    const back = trail.pop();
    if (back?.isConnected && parentOf(back) === current) current = back;
    else { trail = []; current = childOf(current) || current; }
  }
  held = {x, y}; // Keep this choice until the pointer really moves.
  return info();
}
// The preview's arrows. False when there is nowhere to go.
function step(up) {
  if (!current?.isConnected) throw new Error('That element is no longer on the page');
  const from = current;
  move(up, -1, -1);
  return current !== from;
}
function selected() { return current?.isConnected ? info() : null; }
function reset() { current = held = null; trail = []; }

let scrolled = [];
// Scrolls the element into view when part of it is off screen. unprepare() puts everything back.
function prepare(el) {
  scrolled = [];
  const {full, seen} = measure(el);
  if (seen.width >= full.width - 1 && seen.height >= full.height - 1) return;
  for (let e = el; e; e = parentOf(e)) scrolled.push([e, e.scrollLeft, e.scrollTop]);
  const tall = full.height > innerHeight, wide = full.width > innerWidth;
  el.scrollIntoView({behavior: 'instant', block: tall ? 'start' : 'center', inline: wide ? 'start' : 'center'});
}
function unprepare() {
  for (const [e, left, top] of scrolled) if (e.scrollLeft !== left || e.scrollTop !== top) e.scrollTo({left, top, behavior: 'instant'});
  scrolled = [];
}
let target = null;
function choose(how) {
  let el = how.selector ? find(how.selector) : how.selected ? current : how.current ? (hover(how.x, how.y), current) : hit(how.x, how.y);
  if (!el) throw new Error('There is no element there');
  for (let i = 0; i < (how.up || 0); i++) el = parentOf(el) || el;
  target = el;
  const s = getComputedStyle(el), {full} = measure(el), path = [];
  for (let e = el; e; e = parentOf(e)) path.unshift(short(e));
  const style = {};
  for (const p of ['display', 'position', 'color', 'background-color', 'font-size', 'font-weight', 'font-family']) style[p] = s.getPropertyValue(p);
  const text = (el.innerText ?? el.textContent ?? '').replace(/\s+/g, ' ').trim();
  const label = ['aria-label', 'alt', 'title', 'placeholder'].map(a => el.getAttribute(a)).find(Boolean);
  const answer = {
    url: location.href, title: document.title, selector: selectorOf(el), tag: el.localName, path: path.join(' > '),
    text: text.length > 200 ? text.slice(0, 200) + '…' : text, style,
    x: Math.round(full.x), y: Math.round(full.y), width: Math.round(full.width), height: Math.round(full.height),
    viewportWidth: innerWidth, viewportHeight: innerHeight, html: el.outerHTML
  };
  if (el.getAttribute('role')) answer.role = el.getAttribute('role');
  if (label) answer.label = label;
  if (el.ownerDocument !== document) answer.frameURL = el.ownerDocument.location.href;
  prepare(el);
  return answer;
}
// The page's icon addresses, best first: SVG, then the largest. Sites without one often have /favicon.ico.
function icons() {
  const size = l => l.type === 'image/svg+xml' || /\.svg(\?|$)/i.test(l.href) ? 1e6 : parseInt(l.getAttribute('sizes')) || 0;
  const links = [...document.querySelectorAll('link[rel~="icon" i], link[rel="apple-touch-icon" i]')]
    .filter(l => l.href && (!l.media || matchMedia(l.media).matches));
  const own = l => l.relList.contains('icon') ? 1 : 0;
  const found = links.sort((a, b) => own(b) - own(a) || size(b) - size(a)).map(l => l.href);
  return /^http/.test(location.protocol) ? [...found, new URL('/favicon.ico', location.href).href] : found;
}
const targetBox = () => measure(target);
globalThis.peek = {hover, move, step, selected, reset, choose, targetBox, unprepare, icons};
"""#
