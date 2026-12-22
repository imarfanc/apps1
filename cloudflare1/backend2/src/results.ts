import {body,check,json,sql,type Env,type Who} from './core.ts';
import {expose,fields} from './apis/index.ts';
export async function results(r:Request,e:Env,w:Who,p:string[]){
  const a=[w.site,w.uid],q=new URL(r.url).searchParams;
  if(!p.length&&r.method==='GET'){
    const api=q.get('api')||'',after=q.get('after')||'';
    const rows=(await sql(e,`SELECT ${fields} FROM results WHERE site=? AND uid=? AND ready=1 AND (?='' OR api=?) AND (?='' OR id<?) ORDER BY id DESC LIMIT 21`,...a,api,api,after,after).all()).results;
    return json({results:rows.slice(0,20).map(expose),next:rows.length>20?rows[19].id:null});
  }
  check(p.length===1||p.length===2&&p[1]==='file'&&r.method==='GET','Result not found.',404,'not_found');
  a.push(p[0]);const where='site=? AND uid=? AND id=? AND ready=1',row=await sql(e,`SELECT ${fields} FROM results WHERE ${where}`,...a).first();
  check(row,'Result not found.',404,'not_found');const path=a.join('/');
  if(p[1]){
    const file=row.mime?await e.FILES.get(path):null;check(file,'No file found.',404,'not_found');
    return new Response(file.body,{headers:{'Content-Type':String(row.mime)}});
  }
  if(r.method==='GET')return json(expose(row));
  if(r.method==='DELETE'){
    await sql(e,`DELETE FROM results WHERE ${where}`,...a).run();if(row.mime)await e.FILES.delete(path);return json({deleted:p[0]});
  }
  check(r.method==='PUT'&&row.api==='ai-stt1','Only transcripts are editable.',405);
  const {text,version}=await body(r);check(typeof text==='string'&&text.trim()&&text.length<=20000&&Number.isSafeInteger(version),'Send text and the last version you read.');
  const saved=await sql(e,`UPDATE results SET text=?,version=version+1 WHERE ${where} AND version=? RETURNING ${fields}`,text,...a,version).first();
  check(saved,'This transcript changed. Copy your edits before reloading.',409,'version_conflict');return json(expose(saved));
}
