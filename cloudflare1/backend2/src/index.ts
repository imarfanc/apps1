import {admin} from './admin.ts';
import {exchange,identify,signin} from './auth.ts';
import {collections} from './collections.ts';
import {check,json,limit,page,Problem,sql,type Env} from './core.ts';
import {run} from './apis/index.ts';
import {results} from './results.ts';
import docs from '../web/llms.txt';
import client from '../web/client.txt';
async function api(r:Request,e:Env,url:URL,ctx:ExecutionContext){
  const [route,...p]=url.pathname.slice(1).split('/'),get=r.method==='GET',post=r.method==='POST';
  if(r.method==='OPTIONS')return new Response(null,{status:204});
  if(get&&url.pathname==='/')return json({service:'backend2',build:e.BUILD,help:'/llms.txt'});
  if(get&&url.pathname==='/llms.txt')return new Response(docs);
  if(get&&url.pathname==='/client.js')return new Response(client,{headers:{'Content-Type':'text/javascript'}});
  if(get&&/^\/shoo\/callback\/?$/.test(url.pathname))return page('<script src="https://shoo.dev/shoo.js" data-shoo-scope="profile email"></script>');
  if(get&&url.pathname==='/confirm')return page(`<!doctype html><title>Confirm sign-in</title><button id="go">Confirm sign-in</button><p>Only continue if you requested this link in this browser.</p><script>go.onclick=async()=>{const r=await fetch('/confirm',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({code:location.hash.slice(1)})});const b=await r.json();if(b.redirect)location.replace(b.redirect);else document.querySelector('p').textContent=b.error.message}</script>`);
  if(post&&url.pathname==='/confirm')return exchange(r,e,'link');
  if(route==='sites'&&p.length===2&&['sign-in','local-session'].includes(p[1]))return signin(r,e,p[0],url,ctx);
  if(post&&url.pathname==='/session')return exchange(r,e,'code');
  const w=await identify(r,e);
  if(get&&url.pathname==='/me')return json({siteId:w.site,userId:w.uid,access:w.method==='shared'?'shared':'personal',collectionsEnabled:w.config.collections,apis:Object.keys(w.config.grants)});
  if(post&&url.pathname==='/sign-out'){await sql(e,'DELETE FROM tokens WHERE hash=?',w.hash).run();return json({signedOut:true});}
  if(route==='collections')return collections(r,e,w,p);
  if(route==='results')return results(r,e,w,p);
  if(route==='apis'&&p.length===1)return run(r,e,w,p[0]);
  throw new Problem(404,'not_found','Not found.');
}
export default {
  async scheduled(_,e){await sql(e,'DELETE FROM tokens WHERE expires<?',Date.now()).run()},
  async fetch(r,e,ctx){
    const url=new URL(r.url),publicHost=url.host===e.HOST;
    let response:Response;
    try{
      await limit(e.LIMIT,r.headers.get('CF-Connecting-IP')||'unknown');
      check(publicHost||url.host===e.ADMIN_HOST,'Not found.',404);
      response=publicHost?await api(r,e,url,ctx):await admin(r,e,url);
    }catch(err){
      if(!(err instanceof Problem))console.error('Worker failure',err instanceof Error?err.name:'unknown',err instanceof Error?err.stack?.split('\n')[1]:'');
      const problem=err instanceof Problem?err:new Problem(500,'internal_error','Something went wrong. Try again later.');
      response=json({error:{code:problem.code,message:problem.message,...problem.details}},problem.status);
      if(problem.details.retryAfter)response.headers.set('Retry-After',String(problem.details.retryAfter));
    }
    response.headers.set('Cache-Control','private, no-store');response.headers.set('X-Content-Type-Options','nosniff');response.headers.set('Referrer-Policy','no-referrer');
    if(publicHost&&(!url.pathname.startsWith('/sites/')||url.pathname.endsWith('/local-session'))&&url.pathname!=='/confirm'){
      response.headers.set('Access-Control-Allow-Origin','*');response.headers.set('Access-Control-Allow-Methods','GET,POST,PUT,DELETE');response.headers.set('Access-Control-Allow-Headers','Content-Type,Authorization');
    }
    return response;
  }
} satisfies ExportedHandler<Env>;
