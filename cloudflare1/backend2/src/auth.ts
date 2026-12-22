import {createRemoteJWKSet,jwtVerify} from 'jose';
import {active,body,check,expired,getSite,hash,json,limit,page,random,redirect,sql,type Config,type Env,type Site,type User,type Who} from './core.ts';
import form from '../web/login.html';

const shoo=createRemoteJWKSet(new URL('https://shoo.dev/.well-known/jwks.json'));
const valid=(s:string)=>typeof s==='string'&&/^[\w-]{43}$/.test(s);
export async function password(value:string,salt=random()){
  check(typeof value==='string'&&value.length>=10&&value.length<=256,'Enter 10–256 characters.');
  // Workers Web Crypto caps each PBKDF2 call at 100,000 rounds.
  const enc=new TextEncoder();let bits=enc.encode(value.normalize('NFKC'));
  for(let i=0;i<6;i++){
    const k=await crypto.subtle.importKey('raw',bits,'PBKDF2',false,['deriveBits']);
    bits=new Uint8Array(await crypto.subtle.deriveBits({name:'PBKDF2',hash:'SHA-256',salt:enc.encode(salt),iterations:100000},k,256));
  }
  return salt+':'+bits.toBase64();
}
export async function identify(r:Request,e:Env):Promise<Who>{
  const value=r.headers.get('Authorization')?.match(/^Bearer ([\w-]{43})$/)?.[1];if(!value)expired();
  const h=await hash(value);
  const w=await sql(e,`SELECT s.*,u.uid,u.method,u.rev AS urev,u.enabled AS ok,t.rev AS issued,t.user_rev,t.expires
    FROM tokens t JOIN sites s ON s.id=t.site JOIN users u ON u.site=t.site AND u.uid=t.uid
    WHERE t.hash=? AND t.kind='session'`,h).first<Site&{uid:string;method:string;urev:number;ok:number;issued:number;user_rev:number;expires:number}>();
  if(!w)expired();active(w);const config:Config=JSON.parse(w.config);
  if(!w.ok||w.expires<Date.now()||w.issued!==w.rev||w.urev!==w.user_rev||!config.methods.includes(w.method))expired();
  return {site:w.id,uid:w.uid,rev:w.rev,urev:w.urev,method:w.method,config,hash:h};
}
type Flow={challenge:string;callback:string;state:string};
async function issue(e:Env,s:Site,u:User,f:Flow,kind:string,ms:number){
  const token=random(),expires=Date.now()+ms;
  const ok=await sql(e,`INSERT INTO tokens SELECT ?,?,?,?,?,?,?,?,?,? FROM sites s JOIN users u ON s.id=u.site
   WHERE s.id=? AND u.uid=? AND s.rev=? AND u.rev=? AND s.enabled=1 AND u.enabled=1 RETURNING hash`,
    await hash(token),kind,s.id,u.uid,s.rev,u.rev,expires,f.challenge,f.callback,f.state,s.id,u.uid,s.rev,u.rev).first();
  if(!ok)expired();return {token,expiresAt:new Date(expires).toISOString()};
}
async function sendCode(e:Env,s:Site,u:User,f:Flow){
  const {token}=await issue(e,s,u,f,'code',90000);return json({redirect:redirect(f.callback,token,f.state)});
}
export async function exchange(r:Request,e:Env,kind:'code'|'link'){
  const {code,verifier}=await body(r,4096); if(!valid(code))expired();
  const h=await hash(code);
  const row=await sql(e,'SELECT * FROM tokens WHERE hash=? AND kind=?',h,kind).first<Flow&{site:string;uid:string;rev:number;user_rev:number;expires:number}>();
  if(!row)expired();const s=await getSite(e,row.site);active(s);
  if(row.rev!==s.rev||row.expires<Date.now()||(kind==='code'&&(!valid(verifier)||await hash(verifier)!==row.challenge)))expired();
  const u=await sql(e,'SELECT * FROM users WHERE site=? AND uid=?',s.id,row.uid).first<User>();
  if(!u?.enabled||u.rev!==row.user_rev||!await sql(e,'DELETE FROM tokens WHERE hash=? RETURNING hash',h).first())expired();
  return kind==='link'?sendCode(e,s,u,row):json(await issue(e,s,u,row,'session',86400000));
}
export async function signin(r:Request,e:Env,id:string,url:URL,ctx:ExecutionContext){
  const s=await getSite(e,id);active(s); const c:Config=JSON.parse(s.config),p=url.searchParams;
  const f={callback:p.get('redirect_uri')||'',challenge:p.get('code_challenge')||'',state:p.get('state')||''};
  const direct=url.pathname.endsWith('/local-session');
  if(direct)check(c.direct===true&&r.method==='POST','Direct sign-in is off.',403);
  else check(c.callbacks.includes(f.callback)&&valid(f.challenge)&&valid(f.state),'Start sign-in again from the registered app.');
  if(r.method==='GET')return page(form.replace('/*SETTINGS*/',()=>JSON.stringify({name:s.name,methods:c.methods,signup:c.signup,host:new URL(f.callback).host}).replaceAll('<','\\u003c')));
  check(r.method==='POST'&&(direct||r.headers.get('Origin')===url.origin),'Use the hosted sign-in form.',403);
  await limit(e.LOGIN,r.headers.get('CF-Connecting-IP')||'unknown');
  const {method,username,secret,create}=await body(r,16000);
  if(direct)check((method==='password'||method==='shared')&&!create,'Use an existing username or shared key.',403);
  check(c.methods.includes(method),'Choose an enabled sign-in method.');
  let login=String(username||'').trim().toLowerCase();
  if(method==='shared')login='shared';
  if(method==='password')check(/^[a-z0-9_-]{2,40}$/.test(login),'Use 2–40 letters, digits, dashes or underscores.');
  if(method==='google'){
    const proof=await jwtVerify(String(secret),shoo,{issuer:'https://shoo.dev',audience:'origin:'+url.origin,algorithms:['ES256'],requiredClaims:['exp','iat','sub'],maxTokenAge:'1h'}).catch(()=>null);
    check(proof?.payload.email_verified===true&&proof.payload.sub===proof.payload.pairwise_sub,'Sign in with a verified Google account.',401);
    login=String(proof.payload.sub);
  }
  if(method==='email')check(/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(login)&&login.length<=254,'Enter your email.');
  await limit(e.LOGIN,await hash(id+':'+method+':'+login));
  const get=()=>sql(e,'SELECT * FROM users WHERE site=? AND method=? AND login=?',id,method,login).first<User>();
  let u=await get();
  if(c.signup&&!u&&(method==='google'||method==='password'&&create===true)){
    const saved=method==='password'?await password(secret):null;
    const made=await sql(e,`INSERT INTO users(site,uid,login,method,secret) SELECT ?,?,?,?,? WHERE (SELECT count(*) FROM users WHERE site=?)<100 AND EXISTS(SELECT 1 FROM sites WHERE id=? AND rev=? AND enabled=1) ON CONFLICT DO NOTHING RETURNING *`,id,random(),login,method,saved,id,id,s.rev).first<User>();
    check(made,'Could not create this account.',409);return sendCode(e,s,made,f);
  }
  if(method==='email'){
    check(e.RESEND_API_KEY&&e.MAIL_FROM,'Email sign-in is not configured.',503);
    if(u?.enabled)ctx.waitUntil((async()=>{
      const {token}=await issue(e,s,u,f,'link',600000);
      const response=await fetch('https://api.resend.com/emails',{method:'POST',redirect:'error',headers:{Authorization:`Bearer ${e.RESEND_API_KEY}`,'Content-Type':'application/json'},body:JSON.stringify({from:e.MAIL_FROM,to:[login],subject:'Confirm your sign-in',text:`Open in the browser where you started. Expires in 10 minutes.\n${url.origin}/confirm#${token}`})});
      if(!response.ok)console.error('Email delivery failed',response.status);
    })());
    return json({message:'If invited, check your email. Open the link in this browser.'});
  }
  if(method==='password'||method==='shared'){
    const stored=u?.secret||'';
    const actual=stored.startsWith('key:')?'key:'+await hash(String(secret)):await password(secret,stored.split(':')[0]||random());
    const enc=new TextEncoder();check(stored.length===actual.length&&(crypto.subtle as SubtleCrypto & {timingSafeEqual(a:Uint8Array,b:Uint8Array):boolean}).timingSafeEqual(enc.encode(stored),enc.encode(actual)),'Check your sign-in details.',401);
  }
  check(u?.enabled,'This account cannot sign in.',403);
  if(direct)return json(await issue(e,s,u,{callback:'',challenge:'',state:''},'session',86400000));
  return sendCode(e,s,u,f);
}
