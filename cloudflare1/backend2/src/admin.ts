import {createRemoteJWKSet,jwtVerify} from 'jose';
import {body,check,getSite,hash,json,name,page,random,sql,type Config,type Env,type Grant} from './core.ts';
import {catalog} from './apis/index.ts';
import {password} from './auth.ts';
import adminHtml from '../web/admin.html';
let keys:ReturnType<typeof createRemoteJWKSet>|undefined;
async function authorize(r:Request,e:Env){
  const jwt=r.headers.get('Cf-Access-Jwt-Assertion');
  check(jwt&&e.ADMIN_EMAIL&&e.ACCESS_AUD&&/^https:\/\/[a-z0-9-]+\.cloudflareaccess\.com$/.test(e.ACCESS_ISSUER),'Admin access required.',403,'forbidden');
  keys??=createRemoteJWKSet(new URL(e.ACCESS_ISSUER+'/cdn-cgi/access/certs'));
  const proof=await jwtVerify(jwt,keys,{issuer:e.ACCESS_ISSUER,audience:e.ACCESS_AUD,algorithms:['RS256'],requiredClaims:['exp','sub','email']}).catch(()=>null);
  check(proof&&String(proof.payload.email).toLowerCase()===e.ADMIN_EMAIL.toLowerCase(),'Admin access required.',403,'forbidden');
  if(r.method!=='GET')check(r.headers.get('Origin')==='https://'+e.ADMIN_HOST&&r.headers.get('X-Backend2')==='admin','Use the admin panel.',403);
}
function config(e:Env,b:Record<string,any>):Config{
  check(Array.isArray(b.callbacks)&&b.callbacks.length<=12&&b.callbacks.every((a:unknown)=>{
    if(typeof a!=='string'||a.length>1024)return false;const u=URL.parse(a);return u&&u.protocol==='https:'&&u.href===a&&!u.username&&!u.password&&!u.hash&&!u.search&&u.host!==e.ADMIN_HOST;
  }),'Enter complete HTTPS callback URLs, one per line, including the trailing slash.');
  check(Array.isArray(b.methods)&&b.methods.every((m:string)=>['email','google','shared','password'].includes(m)),'Choose sign-in methods.');
  const grants:Record<string,Grant>={};
  for(const api of catalog(e)){
    const g=b.grants?.[api.id];if(!g)continue;
    check(Array.isArray(g.models)&&g.models.length&&g.models.every((m:string)=>api.models.some(a=>a.id===m)),'Pick at least one model.');
    for(const k of ['attempts','units'] as const)check(Number.isInteger(g[k])&&g[k]>=1&&g[k]<=api[k],`Set ${k} between 1 and ${api[k]}.`);
    grants[api.id]={models:g.models,attempts:g.attempts,units:g.units};
  }
  if(b.direct)check(b.methods.includes('shared')||b.methods.includes('password'),'Direct sign-in needs a key or password.');
  return {direct:b.direct===true,callbacks:b.callbacks,methods:b.methods,collections:b.collections===true,signup:b.signup===true,grants};
}
export async function admin(r:Request,e:Env,url:URL){
  await authorize(r,e);const parts=url.pathname.slice(1).split('/'),[route,id,action,uid]=parts;
  if(url.pathname==='/'&&r.method==='GET')return page(adminHtml);
  check(route==='sites'&&parts.length<=4,'Not found.',404);
  if(!id&&r.method==='GET'){
    const rows=(await sql(e,`SELECT s.*,(SELECT count(DISTINCT collection) FROM records WHERE site=s.id) AS collections,(SELECT count(*) FROM users WHERE site=s.id) AS people FROM sites s ORDER BY s.name`).all()).results;
    return json({stage:e.STAGE,host:e.HOST,apis:catalog(e),sites:rows.map(s=>({...s,config:JSON.parse(String(s.config))})),usage:(await sql(e,"SELECT * FROM usage WHERE day=date('now')").all()).results});
  }
  check(id,'Enter a site ID.');name(id);const s=await getSite(e,id);
  if(r.method==='GET'&&s){
    const people=await sql(e,'SELECT uid,method,login,enabled FROM users WHERE site=?',id).all();
    const collections=await sql(e,'SELECT collection,count(*) AS count FROM records WHERE site=? GROUP BY collection',id).all();
    return json({people:people.results,collections:collections.results});
  }
  const b=await body(r);check(r.method==='PUT','Use PUT.',405);
  const audit=sql(e,'INSERT INTO audit(actor,site,action) VALUES(?,?,?)','imarfanc',id,action||'settings');
  if(!action){
    check(typeof b.name==='string'&&b.name.trim()&&b.name.length<=80,'Give the site a name.');const c=config(e,b);
    if(s?.enabled)check((c.direct||c.callbacks.length)&&c.methods.length,'Select a sign-in method and callback.');
    check(!s||b.rev===s.rev,'Site already exists or changed. Reload it.',409);
    const stmt=s?sql(e,'UPDATE sites SET name=?,config=?,rev=rev+1 WHERE id=? AND rev=? RETURNING id',b.name,JSON.stringify(c),id,s.rev):
      sql(e,'INSERT INTO sites(name,config,id) VALUES(?,?,?) ON CONFLICT DO NOTHING RETURNING id',b.name,JSON.stringify(c),id);
    const [changed]=await e.DB.batch([stmt,audit]);check(changed.results.length,'Reload this site.',409);return json({id});
  }
  check(s,'Site not found.',404);const c:Config=JSON.parse(s.config);
  if(action==='status'){
    check(typeof b.enabled==='boolean','Choose on or off.');
    if(b.enabled)check((c.direct||c.callbacks.length)&&c.methods.length,'Set a callback and sign-in method first.');
    await e.DB.batch([sql(e,'UPDATE sites SET enabled=?,rev=rev+1 WHERE id=?',+b.enabled,id),audit]);return json({enabled:b.enabled});
  }
  check(action==='people','Not found.',404);
  if(uid){
    check(typeof b.enabled==='boolean','Choose on or off.');
    await e.DB.batch([sql(e,'UPDATE users SET enabled=?,rev=rev+1 WHERE site=? AND uid=?',+b.enabled,id,uid),audit]);return json({uid});
  }
  const method=b.method;check(c.methods.includes(method)&&method!=='google','Select an enabled login.');
  const login=method==='shared'?'shared':String(b.login||'').toLowerCase().trim();
  check(method==='email'?/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(login)&&login.length<=254:/^[a-z0-9_-]{2,40}$/.test(login),'Enter a valid account name or email.');
  const key=method==='shared'&&!b.secret?random():undefined;
  const secret=key?'key:'+await hash(key):method==='email'?null:await password(b.secret);
  await e.DB.batch([sql(e,`INSERT INTO users(site,uid,method,login,secret) VALUES(?,?,?,?,?) ON CONFLICT(site,method,login) DO UPDATE SET secret=excluded.secret,rev=rev+1`,id,random(),method,login,secret),audit]);
  return json({login,key});
}
