import { InputError, parseYaml, readDocument } from './document';
import { BinStore } from './store';
export { BinStore };

interface Env {
  BINS: DurableObjectNamespace<BinStore>;
  YAMLBIN_KEY?: string;
  YAMLBIN_APPS?: string;
}

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type, If-Match, X-Access-Key, X-Master-Key, X-App-Name, X-App-URL, X-Bin-Name, X-Bin-Private, X-Bin-Versioning',
  'Access-Control-Expose-Headers': 'ETag, X-Bin-Name, Location',
  'Cache-Control': 'no-store, no-transform',
  'X-Content-Type-Options': 'nosniff',
  'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
};

type App = { id: string; name: string; url: string; key: string };

// A stable scope ID keeps bins attached when the app moves or changes its display name.
function registeredApps(env: Env): App[] {
  const apps: App[] = [];
  for (const [id, value] of Object.entries(JSON.parse(env.YAMLBIN_APPS || '{}'))) {
    if (!id || !value || typeof value !== 'object') continue;
    const { name, url, key } = value as Partial<App>;
    if (!key || typeof key !== 'string' || key === env.YAMLBIN_KEY) continue;
    if (!name || typeof name !== 'string' || name !== name.trim() || !/^[ -~]{1,100}$/.test(name)) continue;
    if (typeof url !== 'string' || !URL.canParse(url)) continue;
    const parsed = new URL(url);
    if (!['http:', 'https:'].includes(parsed.protocol) || parsed.username || parsed.password ||
        parsed.search || parsed.hash || parsed.href !== url) continue;
    apps.push({ id, name, url, key });
  }
  return apps;
}

// null = owner, App = scoped access, undefined = unauthorized.
function authenticate(request: Request, env: Env) {
  const supplied = request.headers.get('X-Access-Key')
    ?? request.headers.get('Authorization')?.match(/^Bearer (.+)$/i)?.[1]
    ?? request.headers.get('X-Master-Key') ?? '';
  const encoder = new TextEncoder();
  const a = encoder.encode(supplied);
  function matches(key: unknown) {
    if (!key || typeof key !== 'string') return false;
    const b = encoder.encode(key);
    return a.length === b.length && crypto.subtle.timingSafeEqual(a, b);
  }
  if (matches(env.YAMLBIN_KEY)) return null;
  return registeredApps(env).find(app => matches(app.key));
}

function error(status: number, message: string) {
  return Response.json({ message }, { status, headers });
}

// Admin reads are same-origin only. Never return secrets with the overview.
async function admin(request: Request, env: Env, path: string) {
  const reply = (data: unknown, status = 200) => Response.json(data, { status, headers: {
    'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff',
    'Cross-Origin-Resource-Policy': 'same-origin',
  } });
  const origin = request.headers.get('Origin');
  if (origin && origin !== new URL(request.url).origin) return reply({ message: 'Same origin required.' }, 403);
  const scope = authenticate(request, env);
  if (!env.YAMLBIN_KEY || scope !== null) {
    return reply({ message: 'An owner key is required.' }, scope === undefined ? 401 : 403);
  }
  const apps = registeredApps(env);
  if (path === '/admin/overview' && request.method === 'GET') {
    const bins = await env.BINS.getByName('workspace').overview();
    return reply({ bins, apps: apps.map(({ id, name, url, key }) => ({
      id, name, url, suffix: key.length >= 12 ? key.slice(-4) : '',
    })) });
  }
  if (path === '/admin/key' && request.method === 'POST') {
    const body = await request.json<{ app?: string }>().catch(() => null);
    const key = apps.find(app => app.id === body?.app)?.key;
    return key ? reply({ key }) : reply({ message: 'App not found.' }, 404);
  }
  return reply({ message: 'Method not allowed.' }, 405);
}

async function api(request: Request, env: Env) {
  const { pathname } = new URL(request.url);
  if (pathname === '/admin/overview' || pathname === '/admin/key') return admin(request, env, pathname);
  const route = /^\/b(?:\/([\w-]+)(\/latest)?)?\/?$/.exec(pathname);
  if (!route) return error(404, 'Unknown endpoint.');
  const [, id, latest] = route;
  const { method } = request;
  if (method === 'OPTIONS') return new Response(null, { status: 204, headers });
  if (!env.YAMLBIN_KEY) return error(503, 'Set the YAMLBIN_KEY Worker secret first.');
  const app = authenticate(request, env);
  if (app === undefined) return error(401, 'Missing or incorrect API key.');
  const scope = app?.id ?? null;

  const bins = env.BINS.getByName('workspace');
  if (method === 'GET') {
    if (!id) return Response.json({ bins: await bins.list(scope) }, { headers });
    const bin = await bins.read(id, scope);
    if (!bin) return error(404, 'Bin not found.');
    const { yaml, ...metadata } = bin;
    const info = { ...headers, 'X-Bin-Name': bin.name, ETag: `"${bin.version}"` };
    if (latest) return Response.json({ record: parseYaml(yaml), metadata }, { headers: info });
    return new Response(yaml, { headers: { ...info, 'Content-Type': 'application/yaml; charset=utf-8' } });
  }
  if (method === 'POST' && !id) {
    const { name, yaml } = await readDocument(request);
    const metadata = await bins.create(name ?? 'Untitled', yaml, scope);
    return Response.json({ metadata }, { status: 201,
      headers: { ...headers, ETag: '"1"', Location: `/b/${metadata.id}` } });
  }
  if (id && !latest && (method === 'PUT' || method === 'DELETE')) {
    const update = method === 'PUT' ? await readDocument(request) : undefined;
    const result = await bins.change(id, scope, request.headers.get('If-Match'), update);
    if (result.status === 404) return error(404, 'Bin not found.');
    if (result.status === 412) return error(412, 'This bin changed. Copy your edits and reload before saving.');
    if (result.status === 204) return new Response(null, { status: 204, headers });
    return Response.json({ metadata: result.metadata }, {
      headers: { ...headers, ETag: `"${result.metadata.version}"` },
    });
  }
  return error(405, 'Method not allowed.');
}

export default {
  async fetch(request, env) {
    try {
      return await api(request, env);
    } catch (cause) {
      if (cause instanceof InputError) return error(cause.status, cause.message);
      console.error(cause);
      return error(500, 'Unable to process this request.');
    }
  },
} satisfies ExportedHandler<Env>;
