/* global acquireVsCodeApi, TreeSelection, FilePaths, GLYPHS */
// Draws the rows sent by lib/webtree.js and turns the mouse and keyboard into
// messages. Only the rows near the visible part are in the page. What differs
// between EXPLORER 2 and CHANGES 2 comes with the rows, so nothing here names either.
(() => {
  const vscode = acquireVsCodeApi();
  const HEIGHT = 22;
  const SPARE = 10; // rows kept above and below the visible part
  const LIMIT = 100 * 1024 * 1024; // of files dragged in from outside
  const MAC = /Mac/.test(navigator.platform);
  const ONE_ADDRESS = /AppleWebKit/.test(navigator.userAgent) && !/Chrom/.test(navigator.userAgent);

  const tree = document.getElementById('tree');
  const list = document.getElementById('rows');
  const empty = document.getElementById('empty');
  const message = document.getElementById('message');
  const state = new TreeSelection();
  const drawn = new Map(); // key -> element
  let view = { icons: [], actions: {}, indent: 8, guides: 'onHover', viewId: '' };
  let dragged; // rows being dragged from this tree
  let visiting; // a drag from another Explorer 2 view that may be dropped here
  let over; // the folder a drop would go into, or null for the workspace folder
  let opening; // timer that opens a folder held under a drag
  let typed = { text: '', at: 0 };

  // --- drawing ---

  function guideOwner() {
    const row = state.row(state.focus);
    return row && (row.open ? row.key : state.parentOf(row.key));
  }

  function build(row) {
    const element = document.createElement('div');
    element.setAttribute('role', row.divider ? 'separator' : 'treeitem');
    element.dataset.key = row.key;
    return element;
  }

  function glyph(name, className) {
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    svg.setAttribute('viewBox', '0 0 16 16');
    svg.setAttribute('class', className);
    svg.setAttribute('aria-hidden', 'true');
    GLYPHS[name].split('|').forEach((d, i) => {
      const path = document.createElementNS(svg.namespaceURI, 'path');
      path.setAttribute('d', d);
      if (i) path.setAttribute('class', 'filled');
      svg.append(path);
    });
    return svg;
  }

  function fill(element, row) {
    element.row = row;
    element.id = `row-${state.index.get(row.key)}`;
    // Leave an unchanged row alone, since replacing it mid-click loses the click.
    const look = JSON.stringify([row, view.indent, view.icons[row.icon], view.actions, document.body.className]);
    if (element.look === look) return;
    element.look = look;
    element.draggable = !!row.draggable;
    if (row.divider) {
      element.replaceChildren();
      return;
    }
    element.title = row.title || '';
    element.setAttribute('aria-label', [row.label, row.detail, row.ignored && 'ignored by Git'].filter(Boolean).join(', '));
    element.setAttribute('aria-level', row.depth + 1);
    element.setAttribute('aria-posinset', row.position);
    element.setAttribute('aria-setsize', row.size);
    if (row.open === undefined) element.removeAttribute('aria-expanded');
    else element.setAttribute('aria-expanded', row.open);
    const parts = [];
    const add = (tag, className) => {
      const part = document.createElement(tag);
      part.className = className;
      parts.push(part);
      return part;
    };
    for (let i = 0; i < row.depth; i++) add('span', 'guide').style.width = `${view.indent}px`;
    add('span', 'arrow');
    const icon = view.icons[row.icon];
    if (row.glyph) parts.push(glyph(row.glyph, 'icon'));
    else if (icon || row.glyph === undefined) add(icon ? 'img' : 'span', 'icon');
    if (icon) {
      const picture = parts.at(-1);
      picture.src = icon[document.body.classList.contains('vscode-light') ? 0 : 1];
      picture.alt = '';
      picture.draggable = false;
    }
    add('span', 'label').textContent = row.label;
    if (row.detail) add('span', 'detail').textContent = row.detail;
    element.style.setProperty('--tint', row.color ? `var(--vscode-gitDecoration-${row.color}ResourceForeground, var(--${row.color}))` : 'inherit');
    if (row.buttons?.length) {
      const buttons = add('span', 'buttons');
      for (const id of row.buttons) {
        const { icon: name, title, selected } = view.actions[id];
        const button = document.createElement('button');
        button.className = selected ? 'button when-selected' : 'button';
        button.dataset.action = id;
        button.tabIndex = -1; // the keyboard has the menu
        button.title = title;
        button.setAttribute('aria-label', title);
        button.append(glyph(name, ''));
        buttons.append(button);
      }
    }
    element.replaceChildren(...parts);
  }

  function draw() {
    if (!tree.clientHeight && state.rows.length) return; // keep the viewport mounted while hidden
    const first = Math.max(0, Math.floor(tree.scrollTop / HEIGHT) - SPARE);
    const last = Math.min(state.rows.length, Math.ceil((tree.scrollTop + tree.clientHeight) / HEIGHT) + SPARE);
    const wanted = new Set(state.rows.slice(first, last).map((row) => row.key));
    // Screen readers need the focused row, and a drag ends without the row it started on.
    if (state.focus !== undefined) wanted.add(state.focus);
    if (dragged && state.index.has(dragged.from)) wanted.add(dragged.from);
    for (const [key, element] of drawn) {
      if (wanted.has(key)) continue;
      element.remove();
      drawn.delete(key);
    }
    // The open folder the focus is in has a brighter line along its contents.
    const many = state.selected.size > 1;
    const manyInBrowser = many && [...state.selected].every((key) => state.row(key).browser);
    const owner = state.row(guideOwner());
    const start = owner ? state.index.get(owner.key) : -1;
    let end = start + 1;
    while (owner && end < state.rows.length && state.rows[end].depth > owner.depth) end++;
    for (const key of wanted) {
      const i = state.index.get(key);
      const row = state.rows[i];
      let element = drawn.get(key);
      if (!element) {
        element = build(row);
        drawn.set(key, element);
        list.append(element);
      }
      fill(element, row);
      element.style.top = `${i * HEIGHT}px`;
      const selected = state.selected.has(key);
      if (row.divider) {
        element.className = 'divider';
        continue;
      }
      element.className = `row ${row.open === undefined ? 'file' : 'folder'}`;
      element.classList.toggle('text', !!row.skip);
      element.classList.toggle('open', !!row.open);
      element.classList.toggle('ignored', !!row.ignored);
      element.classList.toggle('selected', selected);
      element.classList.toggle('focused', key === state.focus);
      element.classList.toggle('drop', !!over && key === over.key);
      element.setAttribute('aria-selected', selected);
      element.querySelectorAll('.guide').forEach((guide, depth) => {
        guide.classList.toggle('active', !!owner && depth === owner.depth && i > start && i < end);
      });
      // What VS Code's menu conditions see, and what the command is given.
      if (row.skip) continue;
      element.context = {
        preventDefaultContextMenuItems: true,
        explorer2View: view.viewId,
        explorer2Key: key,
        explorer2Kind: row.kind,
        explorer2Group: row.group || '',
        explorer2Many: selected && many,
        explorer2Browser: !!(selected && many ? manyInBrowser : row.browser),
      };
      element.dataset.vscodeContext = JSON.stringify(element.context);
    }
    const focused = drawn.get(state.focus);
    if (focused) tree.setAttribute('aria-activedescendant', focused.id);
    else tree.removeAttribute('aria-activedescendant');
  }

  function scrollTo(key) {
    if (!state.index.has(key)) return;
    const top = state.index.get(key) * HEIGHT;
    if (top < tree.scrollTop) tree.scrollTop = top;
    else if (top + HEIGHT > tree.scrollTop + tree.clientHeight) tree.scrollTop = top + HEIGHT - tree.clientHeight;
  }

  /** Draws and tells the extension, after the user changed the selection or focus. */
  function changed(key) {
    if (key !== undefined) scrollTo(key);
    draw();
    vscode.postMessage({ type: 'state', selected: [...state.selected], focus: state.focus });
  }

  const run = (key, options) => vscode.postMessage({ type: 'run', key, ...options });

  function toggle(row) {
    if (row.open === undefined) return;
    if (row.open) {
      state.closing(row.key);
      changed();
    }
    vscode.postMessage({ type: 'toggle', key: row.key, open: !row.open });
  }

  // --- mouse ---

  const rowAt = (event) => {
    const row = event.target.closest?.('.row')?.row;
    return row && !row.skip ? row : undefined;
  };
  /** The rows a command on `key` is for, exactly as they are shown now. */
  const shownWith = (key) => (state.selected.has(key) ? [...state.selected] : [key]);

  tree.addEventListener('click', (event) => {
    const row = rowAt(event);
    const many = MAC ? event.metaKey : event.ctrlKey;
    if (!row) {
      if (event.shiftKey || many || event.clientX >= tree.clientWidth) return; // the scroll bar
      state.clear();
      changed();
      return;
    }
    const button = event.target.closest('.button');
    if (button) {
      vscode.postMessage({ type: 'action', id: button.dataset.action, key: row.key, keys: shownWith(row.key) });
      return;
    }
    if (event.target.closest('.arrow') && row.open !== undefined) {
      toggle(row);
      return;
    }
    if (event.shiftKey) state.extend(row.key);
    else if (many) state.toggle(row.key);
    else state.only(row.key);
    changed();
    if (event.shiftKey || many) return;
    if (row.open === undefined) run(row.key, { pin: event.detail > 1, side: event.altKey });
    else run(row.key);
  });

  // Like VS Code's trees, the menu moves the focus but keeps the selection.
  tree.addEventListener('contextmenu', (event) => {
    const row = rowAt(event);
    if (!row) return;
    state.focusOn(row.key);
    changed();
    // The menu may stay open while the list changes, so it takes its rows along.
    const element = drawn.get(row.key);
    element.dataset.vscodeContext = JSON.stringify({ ...element.context, explorer2Keys: shownWith(row.key) });
  }, true);

  // --- keyboard ---

  function go(key, extend) {
    if (key === undefined) return;
    if (extend) state.extend(key);
    else {
      state.focusOn(key);
      state.anchor = key;
    }
    changed(key);
  }

  tree.addEventListener('keydown', (event) => {
    if (event.isComposing) return;
    const row = state.row(state.focus);
    const command = MAC ? event.metaKey : event.ctrlKey;
    const page = Math.max(1, Math.floor(tree.clientHeight / HEIGHT) - 1);
    const done = () => event.preventDefault();
    const plain = !event.metaKey && !event.ctrlKey && !event.altKey;

    if (command && !event.altKey && !event.shiftKey && event.key.toLowerCase() === 'a') {
      done();
      state.all();
      changed();
      return;
    }
    if (plain) {
      const steps = { ArrowDown: 1, ArrowUp: -1, PageDown: page, PageUp: -page };
      if (steps[event.key]) {
        done();
        return go(state.step(steps[event.key]), event.shiftKey);
      }
      switch (event.key) {
        case 'Home': case 'End':
          done();
          return go(state.rows[event.key === 'Home' ? 'find' : 'findLast']((r) => !r.skip)?.key, event.shiftKey);
        case 'ArrowRight':
          done();
          if (!row || row.open === undefined) return;
          if (!row.open) return toggle(row);
          return go(state.rows[state.index.get(row.key) + 1]?.depth > row.depth ? state.step(1) : undefined);
        case 'ArrowLeft':
          done();
          if (!row) return;
          return row.open ? toggle(row) : go(state.parentOf(row.key));
        case 'Enter':
          done();
          if (!row) return;
          state.only(row.key);
          changed(row.key);
          return run(row.key, { pin: true });
        case 'Escape':
          state.clear();
          return changed();
        case 'F10':
          if (event.shiftKey) menu(event);
          return;
        case 'ContextMenu':
          return menu(event);
      }
      const typing = Date.now() - typed.at < 800;
      if (event.key === ' ' && !(typing && typed.text)) {
        done();
        if (!row) return;
        if (row.open !== undefined) return toggle(row);
        state.only(row.key);
        changed(row.key);
        return run(row.key);
      }
      if (event.key.length === 1) {
        done();
        typed = { text: (typing ? typed.text : '') + event.key, at: Date.now() };
        go(state.match(typed.text));
      }
    }
  });

  function menu(event) {
    const element = drawn.get(state.focus);
    if (!element) return;
    event.preventDefault();
    const { left, bottom } = element.getBoundingClientRect();
    element.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true, clientX: left + 24, clientY: bottom }));
  }

  // --- drag and drop ---

  /** The row a drop on `row` goes into: a folder, or in CHANGES 2 a whole group. Null is the workspace folder. */
  function placeFor(row) {
    if (view.drops === 'groups') {
      while (row && row.depth) row = state.row(state.parentOf(row.key));
      return row?.takesDrops ? row : undefined;
    }
    return (row && row.open === undefined ? state.row(state.parentOf(row.key)) : row) || null;
  }

  function mark(folder) {
    if (folder === over) return;
    unmark();
    over = folder;
    (folder ? drawn.get(folder.key) : tree)?.classList.add('drop');
    if (folder && !folder.open) opening = setTimeout(() => toggle(folder), 500);
  }

  function unmark() {
    clearTimeout(opening);
    over = undefined;
    document.querySelectorAll('.drop').forEach((element) => element.classList.remove('drop'));
  }

  tree.addEventListener('dragstart', (event) => {
    const row = rowAt(event);
    if (!row) return;
    const rows = shownWith(row.key).map((key) => state.row(key)).filter((r) => r.draggable)
      .sort((a, b) => state.index.get(a.key) - state.index.get(b.key));
    const keys = rows.map((r) => r.key);
    dragged = { from: row.key, keys };
    event.dataTransfer.effectAllowed = 'copyMove';
    event.dataTransfer.setData(view.mime, JSON.stringify(keys));
    // For other apps. These are not real file references, which a page cannot make.
    const { text = '', uris } = FilePaths.exported(rows.map((r) => r.path).filter(Boolean), ONE_ADDRESS);
    if (uris) event.dataTransfer.setData('text/uri-list', uris);
    if (text) event.dataTransfer.setData('text/plain', text);
    vscode.postMessage({ type: 'drag', keys, text });
  });
  const has = (event, type) => event.dataTransfer.types.includes(type);
  tree.addEventListener('dragover', (event) => {
    const own = dragged || (visiting && !has(event, 'Files'));
    const place = own || (view.outside && (has(event, 'text/uri-list') || has(event, 'Files'))) ? placeFor(rowAt(event)) : undefined;
    if (place === undefined) return unmark();
    event.preventDefault();
    event.dataTransfer.dropEffect = own ? 'move' : 'copy';
    mark(place);
  });
  tree.addEventListener('dragleave', (event) => { if (!tree.contains(event.relatedTarget)) unmark(); });
  tree.addEventListener('drop', (event) => {
    event.preventDefault();
    const target = rowAt(event)?.key;
    const uris = event.dataTransfer.getData('text/uri-list');
    // Compared, in case the end of an earlier drag was missed.
    const visit = visiting && !has(event, 'Files') && event.dataTransfer.getData('text/plain') === visiting.text;
    if (placeFor(rowAt(event)) === undefined) {} // nowhere to go
    else if (dragged) vscode.postMessage({ type: 'drop', target, keys: dragged.keys });
    else if (visit) vscode.postMessage({ type: 'drop', target, visiting: true });
    else if (!view.outside) {} // only its own rows
    else if (uris) vscode.postMessage({ type: 'drop', target, uris });
    else receiveFiles(target, event.dataTransfer);
    unmark();
  });
  /** Files from outside arrive without their paths, so their contents are sent instead. */
  async function receiveFiles(target, transfer) {
    // Entries must be taken before the first await, when the drop's data goes away.
    const entries = [...transfer.items].map((item) => item.webkitGetAsEntry?.()).filter(Boolean);
    const files = [];
    let size = 0;
    const read = async (entry, path) => {
      if (entry.isFile) {
        const file = await new Promise((resolve, reject) => entry.file(resolve, reject));
        size += file.size;
        if (size > LIMIT) throw new Error('That is more than 100 MB. Copy it in Finder instead.');
        files.push({ path, data: new Uint8Array(await file.arrayBuffer()) });
        return;
      }
      files.push({ path });
      const reader = entry.createReader();
      for (;;) { // each call returns only some of the entries
        const some = await new Promise((resolve, reject) => reader.readEntries(resolve, reject));
        if (!some.length) return;
        for (const child of some) await read(child, `${path}/${child.name}`);
      }
    };
    try {
      for (const entry of entries) await read(entry, entry.name);
      if (files.length) vscode.postMessage({ type: 'drop', target, files });
    } catch (error) {
      vscode.postMessage({ type: 'problem', text: error.message });
    }
  }

  tree.addEventListener('dragend', () => {
    dragged = undefined;
    vscode.postMessage({ type: 'dragend' });
    unmark();
    draw();
  });

  // --- messages and focus ---

  tree.addEventListener('scroll', () => {
    draw();
    vscode.setState({ top: tree.scrollTop });
  });
  new ResizeObserver(draw).observe(tree);
  // A retained page can change light/dark theme without receiving new rows.
  new MutationObserver(draw).observe(document.body, { attributes: true, attributeFilter: ['class'] });
  window.addEventListener('focus', () => { if (document.activeElement === document.body) tree.focus(); });
  document.getElementById('open').addEventListener('click', () => vscode.postMessage({ type: 'openFolder' }));

  let restored = false;
  window.addEventListener('message', ({ data }) => {
    if (data.type === 'rows') {
      view = data;
      empty.hidden = !data.empty;
      tree.hidden = data.empty;
      message.hidden = !data.message;
      message.textContent = data.message || '';
      state.setRows(data.rows);
      // One empty row at the end leaves a place to click when the list is full.
      list.style.height = `${(data.rows.length + 1) * HEIGHT}px`;
      tree.className = `guides-${data.guides}`;
      if (!restored) tree.scrollTop = vscode.getState()?.top || 0;
      restored = true;
      draw();
    } else if (data.type === 'state') {
      state.set(data.selected, data.focus);
      if (data.take) tree.focus();
      draw();
    } else if (data.type === 'visiting') {
      visiting = data.text === undefined ? undefined : data;
    } else if (data.type === 'scroll') {
      scrollTo(data.key);
      draw();
    }
  });
  vscode.postMessage({ type: 'ready' });
})();
