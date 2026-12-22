// Playground documents never go over the network or into the private workspace.
export const examples = [
  { id: 'todos', name: 'shoo-test-todos', yaml: `# Todo lists by user ID
todos:
  sample-ada:
    - id: a1
      text: Water the basil
      done: true
    - id: a2
      text: Return the library books
      done: false

  sample-ben:
    - id: b1
      text: Fix the squeaky door hinge
      done: false
` },
  { id: 'users', name: 'shoo-test-users', yaml: `users:
  sample-ada:
    name: Ada Sample
    email: ada@example.com
    signInCount: 4
  sample-ben:
    name: Ben Sample
    email: ben@example.com
    signInCount: 1
` },
  { id: 'list', name: 'todo-list', yaml: `todos:
  - id: 1
    text: Create a bin
    done: true
  - id: 2
    text: Read it from my app
    done: false
` },
];

export function client(key) {
  async function request(path, method = 'GET', headers = {}, body) {
    const res = await fetch('/b' + path, {
      method, headers: { ...headers, 'X-Access-Key': key }, body,
    });
    if (!res.ok) {
      const error = await res.json().catch(() => null);
      throw new Error(error?.message || `Request failed (${res.status})`);
    }
    return res;
  }
  return {
    async list() {
      const res = await request('');
      this.owner = res.headers.get('X-YAMLBin-Role') === 'owner';
      return (await res.json()).bins;
    },
    async read(id) {
      const res = await request('/' + id);
      return { id, yaml: await res.text(), tag: res.headers.get('ETag'), name: res.headers.get('X-Bin-Name') };
    },
    async save({ id, tag }, name, yaml) {
      const headers = { 'Content-Type': 'application/yaml', 'X-Bin-Name': name };
      if (tag) headers['If-Match'] = tag;
      const res = await request(id ? '/' + id : '', id ? 'PUT' : 'POST', headers, yaml);
      const { metadata } = await res.json();
      return { ...metadata, yaml, tag: res.headers.get('ETag') };
    },
    remove({ id, tag }) {
      return request('/' + id, 'DELETE', { 'If-Match': tag });
    },
  };
}
