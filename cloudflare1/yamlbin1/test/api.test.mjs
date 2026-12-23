import { unstable_dev } from 'wrangler';
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';

let worker;
before(async () => {
  worker = await unstable_dev('src/index.ts', {
    config: 'wrangler.jsonc', persist: false, local: true, logLevel: 'error',
    vars: { YAMLBIN_KEY: 'owner', YAMLBIN_APPS: JSON.stringify({
      demo: { key: 'demo-key', name: 'Demo', url: 'https://example.com/demo/' },
      other: { key: 'other-key', name: 'Other', url: 'https://example.com/other/' },
      legacy: 'legacy-key',
      invalid: { key: 'invalid-key', name: 'Invalid', url: 'javascript:alert(1)' },
    }) },
    experimental: { disableExperimentalWarning: true, watch: false },
  });
});
after(() => worker?.stop());
const send = (method, path, body, headers = {}) => worker.fetch('/b' + path, {
  method, body, headers: { 'X-Access-Key': 'demo-key', ...headers },
});

test('dashboard and preflight are public, bins are not', async () => {
  const page = await (await worker.fetch('/')).text();
  assert.match(page, /YAMLBin/);
  assert.doesNotMatch(page, /href="\/admin|id="app-name"|id="app-url"/);
  assert.equal((await worker.fetch('/b')).status, 401);
  assert.equal((await send('GET', '', undefined, { 'X-Access-Key': 'wrong' })).status, 401);
  const preflight = await worker.fetch('/b/id', { method: 'OPTIONS' });
  assert.equal(preflight.status, 204);
  for (const name of ['If-Match', 'X-Access-Key']) {
    assert.ok(preflight.headers.get('Access-Control-Allow-Headers').includes(name));
  }
});

test('private YAML, JSONBin interop, scoped access and atomic updates', async () => {
  const text = '# My list\ntodos:\n  ada: []\n';
  const create = await send('POST', '', text, { 'X-Bin-Name': 'todos', 'Content-Type': 'application/yaml' });
  assert.equal(create.status, 201);
  const { metadata } = await create.json();
  const path = '/' + metadata.id;
  const read = await send('GET', path);
  assert.equal(await read.text(), text);
  assert.equal(read.headers.get('X-Bin-Name'), 'todos');
  const tag = read.headers.get('ETag');
  const owner = { 'X-Access-Key': 'owner' }, other = { 'X-Access-Key': 'other-key' };
  assert.deepEqual((await (await send('GET', '', undefined, owner)).json()).bins, [metadata]);
  assert.deepEqual((await (await send('GET', '', undefined, other)).json()).bins, []);
  for (const method of ['GET', 'PUT', 'DELETE']) {
    assert.equal((await send(method, path, method === 'PUT' ? 'wrong: 1' : undefined, other)).status, 404);
  }
  const record = { todos: { ada: [{ text: '🥭: test', done: true }] } };
  const write = () => send('PUT', path, JSON.stringify(record), { 'Content-Type': 'application/json', 'If-Match': `W/${tag}` });
  assert.deepEqual((await Promise.all([write(), write()])).map(r => r.status).sort(), [200, 412]);
  const latest = await (await send('GET', path + '/latest')).json();
  assert.deepEqual(latest.record, record);
  assert.equal(latest.metadata.version, 2);
  assert.match(await (await send('GET', path)).text(), /^todos:/);
  assert.equal((await send('DELETE', path, undefined, { 'If-Match': tag })).status, 412);
  assert.equal((await send('DELETE', path, undefined, owner)).status, 204);
  assert.equal((await send('GET', path)).status, 404);
});

test('invalid or oversized data never becomes a bin', async () => {
  for (const text of ['', 'x: [', 'a: 1\na: 2', 'a: &id [*id]', '---\na\n---\nb', 'a: .inf']) {
    assert.equal((await send('POST', '', text)).status, 400, text);
  }
  assert.equal((await send('POST', '', 'x'.repeat(131073))).status, 413);
  assert.equal((await send('POST', '', 'bad', { 'Content-Type': 'application/json' })).status, 400);
  assert.deepEqual((await (await send('GET', '')).json()).bins, []);
});

test('admin endpoints require the owner even when an app key is valid', async () => {
  const page = await worker.fetch('/admin');
  assert.equal(page.status, 200);
  const html = await page.text();
  assert.match(html, /Owner access/);
  assert.doesNotMatch(html, /demo-key|other-key/);
  for (const [path, method] of [['/admin/overview', 'GET'], ['/admin/key', 'POST']]) {
    for (const [token, code] of [['', 401], ['wrong', 401], ['demo-key', 403], ['other-key', 403]]) {
      const res = await worker.fetch(path, { method, headers: { 'X-Access-Key': token } });
      assert.equal(res.status, code);
      assert.equal(res.headers.get('Access-Control-Allow-Origin'), null);
      assert.doesNotMatch(await res.text(), /demo-key|other-key/);
    }
    const denied = await worker.fetch(path, { method, headers: { 'X-Access-Key': 'owner', Origin: 'https://elsewhere.example' } });
    assert.equal(denied.status, 403);
  }
});

test('admin overview lists scopes without exposing documents or keys; reveal returns only one app key', async () => {
  const headers = { 'X-Access-Key': 'owner' };
  const created = await send('POST', '', 'text: private-example\n');
  const { metadata } = await created.json();
  try {
    const res = await worker.fetch('/admin/overview', { headers });
    assert.equal(res.status, 200);
    assert.match(res.headers.get('Cache-Control'), /no-store/);
    const overview = await res.json();
    assert.doesNotMatch(JSON.stringify(overview), /demo-key|other-key|private-example|owner/);
    assert.deepEqual(overview.apps.map(app => app.name), ['Demo', 'Other']);
    assert.equal(overview.apps[0].url, 'https://example.com/demo/');
    assert.deepEqual(overview.bins, [{ ...metadata, scope: 'demo', bytes: 22 }]);
    const reveal = app => worker.fetch('/admin/key', { method: 'POST', headers, body: JSON.stringify({ app }) });
    assert.equal((await reveal('unknown')).status, 404);
    assert.equal((await reveal('__proto__')).status, 404);
    const key = await reveal('demo');
    assert.match(key.headers.get('Cache-Control'), /no-store/);
    assert.deepEqual(await key.json(), { key: 'demo-key' });
  } finally { await send('DELETE', '/' + metadata.id); }
});

test('the key alone selects the app; client-supplied metadata cannot change scope', async () => {
  const headers = { 'X-Access-Key': 'demo-key' };
  const created = await worker.fetch('/b', { method: 'POST', headers, body: 'todos: []' });
  assert.equal(created.status, 201);
  const { metadata } = await created.json();
  try {
    const spoof = { 'X-App-Name': 'Other', 'X-App-URL': 'https://example.com/other/' };
    assert.deepEqual((await (await send('GET', '', undefined, spoof)).json()).bins, [metadata]);
    assert.equal((await worker.fetch('/b', { headers: spoof })).status, 401);
    for (const key of ['legacy-key', 'invalid-key']) {
      assert.equal((await send('GET', '', undefined, { 'X-Access-Key': key })).status, 401);
    }
  } finally {
    await worker.fetch('/b/' + metadata.id, { method: 'DELETE', headers });
  }
});
