import {images} from './images.ts';
import {tts} from './tts.ts';
import {stt} from './stt.ts';
import {configured,keys} from './model.ts';
import {check,expired,hash,json,sql,type Env,type Who} from '../core.ts';
export const apis=[images,tts,stt];
export function catalog(e:Env){return apis.map(({id,label,attempts,unit,units,models})=>({id,label,attempts,unit,units,
  models:models.filter(m=>m.provider!=='fixture'||e.STAGE==='preview').map(m=>({...m,configured:configured(e,m)}))}));}
export const fields='id,api,model,settings,created,text,mime,size,version';
export function expose(row:Record<string,unknown>){return {...row,settings:JSON.parse(String(row.settings)),...(row.mime?{file:`/results/${row.id}/file`}:{})}}
export async function run(r:Request,e:Env,w:Who,id:string){
  const api=apis.find(a=>a.id===id),grant=w.config.grants[id];check(api&&grant,'This API is off for this site.',403,'api_disabled');
  const models=grant.models.map(x=>api.models.find(m=>m.id===x)).filter(m=>m&&configured(e,m));
  if(r.method==='GET')return json({id,defaultModel:grant.models[0],models,limits:{attempts:grant.attempts,units:grant.units,unit:api.unit}});
  check(r.method==='POST','Use GET or POST.',405);
  const query=new URL(r.url).searchParams;let selected:unknown=query.get('model')??grant.models[0];
  if(r.headers.get('content-type')?.startsWith('application/json')){
    check(Number(r.headers.get('content-length'))<=100000,'Input too large.',413);
    const b=await r.clone().json<{model?:unknown}>().catch(()=>null);selected=b?.model??selected;
  }
  const model=models.find(m=>m?.id===selected);check(model,'Choose an available model.',400,'model_unavailable');
  const input=await api.read(r,model),settings=JSON.stringify(input.settings),owner=[w.site,w.uid];
  const fp=api.reuse?await hash(JSON.stringify([id,model.id,settings])):null;
  const item=crypto.randomUUID(),path=[...owner,item].join('/'),now=Date.now();
  if(fp)await sql(e,'DELETE FROM results WHERE site=? AND uid=? AND fingerprint=? AND ready=0 AND created<?',...owner,fp,now-180000).run();
  const claim=await sql(e,`INSERT INTO results(site,uid,id,api,model,settings,fingerprint,created) VALUES(?,?,?,?,?,?,?,?) ON CONFLICT DO NOTHING RETURNING id`,...owner,item,id,model.id,settings,fp,now).first();
  if(!claim){const row=await sql(e,`SELECT ${fields} FROM results WHERE site=? AND uid=? AND fingerprint=? AND ready=1`,...owner,fp).first();
    check(row,'Already generating. Try again shortly.',409,'in_progress');return json({...expose(row),reused:true});}
  const live=`EXISTS(SELECT 1 FROM sites s JOIN users u ON u.site=s.id WHERE s.id=? AND u.uid=? AND s.rev=? AND u.rev=? AND s.enabled=1 AND u.enabled=1)`,args=[...owner,w.rev,w.urev];
  let uploaded=false,done=false;
  try{
    const reserved=await sql(e,`INSERT INTO usage(site,api,day,attempts,units) SELECT ?,?,date('now'),1,? WHERE ?<=? AND ${live}
      ON CONFLICT(site,api,day) DO UPDATE SET attempts=attempts+1,units=units+excluded.units WHERE attempts<? AND units+excluded.units<=? RETURNING attempts`,w.site,id,input.units,input.units,grant.units,...args,grant.attempts,grant.units).first();
    check(reserved,'Daily limit reached. Try again after midnight UTC.',429,'limit_reached',{retryAfter:86400-Math.floor(now/1000)%86400});
    const output=await api.run(model,input,model.provider==='fixture'?'':e[keys[model.provider]]!.trim());
    if(output.text==='')return json({id:null,text:''});
    if(output.bytes){await e.FILES.put(path,output.bytes);uploaded=true;}
    const row=await sql(e,`UPDATE results SET ready=1,text=?,mime=?,size=? WHERE site=? AND uid=? AND id=? AND ${live} RETURNING ${fields}`,
      output.text??null,output.mime??null,output.bytes?.length??null,...owner,item,...args).first();
    if(!row)expired(); done=true;return json(expose(row),201);
  }finally{if(!done){if(uploaded)await e.FILES.delete(path);await sql(e,'DELETE FROM results WHERE site=? AND uid=? AND id=? AND ready=0',...owner,item).run();}}
}
