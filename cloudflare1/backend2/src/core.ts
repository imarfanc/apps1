export type Env = {
  DB:D1Database; FILES:R2Bucket; LIMIT:RateLimit; LOGIN:RateLimit;
  HOST:string; ADMIN_HOST:string; ADMIN_EMAIL:string; ACCESS_AUD:string; ACCESS_ISSUER:string;
  STAGE:string; BUILD:string; OPENAI_API_KEY?:string; OPENROUTER_API_KEY?:string;
  GEMINI_API_KEY?:string; INWORLD_API_KEY?:string; RESEND_API_KEY?:string; MAIL_FROM?:string;
};
export type Grant = {models:string[]; attempts:number; units:number};
export type Config = {direct?:boolean; callbacks:string[]; methods:string[]; signup:boolean; collections:boolean; grants:Record<string,Grant>};
export type Site = {id:string;name:string;enabled:number;rev:number;config:string};
export type User = {uid:string; login:string; method:string; secret:string|null; enabled:number; rev:number};
export type Who = {site:string;uid:string;method:string;rev:number;urev:number;config:Config;hash:string};
export class Problem extends Error {
  status:number; code:string; details:Record<string,unknown>;
  constructor(status:number,code:string,message:string,details={}) { super(message); this.status=status;this.code=code;this.details=details; }
}
export function check(ok:unknown, message:string, status=400,code='invalid_request',details={}):asserts ok {
  if(!ok) throw new Problem(status,code,message,details);
}
export function active(site:Site|null): asserts site is Site {
  check(site,'Site not found.',404,'not_found');
  check(site.enabled,'This app is turned off. Your saved work is still here. Contact the app owner.',403,'site_disabled');
}
export const sql=(e:Env,query:string,...args:unknown[])=>e.DB.prepare(query).bind(...args);
export const getSite=(e:Env,id:string)=>sql(e,'SELECT * FROM sites WHERE id=?',id).first<Site>();
export const random=()=>crypto.getRandomValues(new Uint8Array(32)).toBase64({alphabet:'base64url',omitPadding:true});
export const encode=(s:string)=>new TextEncoder().encode(s);
export const hash=async(s:string)=>new Uint8Array(await crypto.subtle.digest('SHA-256',encode(s))).toBase64({alphabet:'base64url',omitPadding:true});
export const json=(v:unknown,status=200)=>Response.json(v,{status});
export const name=(s:string)=>{check(/^[a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,79}$/.test(s),'Use letters, numbers, underscores or dashes.'); return s};
export async function body(r:Request,max=100000) {
  check(r.headers.get('content-type')?.split(';')[0]==='application/json','Send JSON.',415);
  const size=Number(r.headers.get('content-length')); check(size>0&&size<=max,'Missing or oversized request.',413);
  const v=await r.json().catch(()=>null); check(v&&typeof v==='object'&&!Array.isArray(v),'Send a JSON object.'); return v as Record<string,any>;
}
export async function limit(binding:RateLimit,key:string){check((await binding.limit({key})).success,'Too many requests. Wait a minute.',429,'limit_reached',{retryAfter:60})}
export function expired():never {throw new Problem(401,'sign_in_required','Sign in again.');}
export const page=(html:string)=>new Response(html,{headers:{'Content-Type':'text/html; charset=utf-8','Content-Security-Policy':"frame-ancestors 'none'; base-uri 'none'; object-src 'none'; form-action 'self'"}});
export function redirect(callback:string,code:string,state:string){const url=new URL(callback); url.searchParams.set('code',code);url.searchParams.set('state',state);return url.href;}
