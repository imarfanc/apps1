import { parseDocument, stringify } from 'yaml';

export class InputError extends Error {
  constructor(message: string, readonly status = 400) { super(message); }
}

const limit = 128 * 1024;

// Limit the stream too: Content-Length isn't guaranteed on a browser upload.
async function text(request: Request) {
  const bytes = new Uint8Array(limit);
  let length = 0;
  if (request.body) {
    for await (const chunk of request.body) {
      if (length + chunk.length > limit) throw new InputError('Bins are limited to 128 KiB.', 413);
      bytes.set(chunk, length);
      length += chunk.length;
    }
  }
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes.subarray(0, length));
  } catch {
    throw new InputError('Expected UTF-8 text.');
  }
}

// Keep the original YAML for lossless reads, but require one JSON-compatible document
// so the same bin is usable from a browser without installing a YAML parser.
export function parseYaml(source: string) {
  if (!source.trim()) throw new InputError('Enter a YAML document.');
  try {
    const doc = parseDocument(source, { stringKeys: true, resolveKnownTags: false, schema: 'core' });
    const issue = doc.errors[0] ?? doc.warnings[0];
    if (issue) throw new InputError(issue.message);
    if (!doc.contents) throw new InputError('Enter a YAML document.');
    return doc.toJS({ maxAliasCount: 0, reviver(_key, value) {
      if (typeof value === 'number' && !Number.isFinite(value)) {
        throw new InputError('Numbers must be finite.');
      }
      return value;
    } });
  } catch (error) {
    if (error instanceof InputError) throw error;
    throw new InputError('Use a single YAML document without aliases or excessive nesting.');
  }
}

export async function readDocument(request: Request) {
  const name = request.headers.get('X-Bin-Name');
  if (name !== null && !/^[ -~]{1,100}$/.test(name)) {
    throw new InputError('Use 1–100 printable ASCII characters for the bin name.');
  }
  const type = request.headers.get('Content-Type')?.split(';')[0].trim().toLowerCase();
  let yaml = await text(request);
  if (type === 'application/json') {
    try {
      yaml = stringify(JSON.parse(yaml), { lineWidth: 0 });
    } catch {
      throw new InputError('Invalid JSON.');
    }
    if (new TextEncoder().encode(yaml).length > limit) throw new InputError('Bins are limited to 128 KiB.', 413);
  } else if (type && !['application/yaml', 'text/yaml', 'application/x-yaml', 'text/plain'].includes(type)) {
    throw new InputError('Send application/yaml or application/json.', 415);
  }
  parseYaml(yaml);
  return { name, yaml };
}
