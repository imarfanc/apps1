import {body,check,json,name,sql,type Env,type Who} from './core.ts';
export async function collections(r:Request,e:Env,w:Who,parts:string[]){
  check(w.config.collections,'Collections are turned off.',403,'collections_disabled');
  const query=new URL(r.url).searchParams, a=[w.site,w.uid], read=r.method==='GET';
  if(!parts.length&&read) return json({collections:(await sql(e,'SELECT collection AS name,count(*) AS count FROM records WHERE site=? AND uid=? GROUP BY collection',...a).all()).results});
  check(parts.length===1||parts.length===2,'Choose a collection and record.');
  a.push(name(parts[0]));
  if(parts.length===1&&read){
    const rows=(await sql(e,'SELECT id,data,version FROM records WHERE site=? AND uid=? AND collection=? AND id>? ORDER BY id LIMIT 51',...a,query.get('after')||'').all<{id:string;data:string;version:number}>()).results;
    return json({rows:rows.slice(0,50).map(row=>({...row,data:JSON.parse(row.data)})),next:rows.length>50?rows[49].id:null});
  }
  check(parts.length===2,'Choose a record.'); const id=name(parts[1]); a.push(id);
  const where='site=?1 AND uid=?2 AND collection=?3 AND id=?4';
  if(read){const row=await sql(e,`SELECT data,version FROM records WHERE ${where}`,...a).first<{data:string;version:number}>();
    check(row,'Record not found.',404,'not_found');return json({id,data:JSON.parse(row.data),version:row.version});}
  const del=r.method==='DELETE';check(del||r.method==='PUT','Use GET, PUT or DELETE.',405);
  const v=del?{version:Number(query.get('version'))}:await body(r),version=v.version??0;
  check(Number.isSafeInteger(version)&&version>=(del?1:0),'Send the last version you read.');
  const conflict='Changed somewhere else. Load the latest version before editing.';
  if(del){check(await sql(e,`DELETE FROM records WHERE ${where} AND version=?5 RETURNING id`,...a,version).first(),conflict,409,'version_conflict');return json({deleted:id});}
  check(v.data!==undefined,'Send data.'); const data=JSON.stringify(v.data);
  const fits=`(SELECT count(DISTINCT collection) FROM records WHERE site=?1 AND uid=?2 AND collection<>?3)<50
    AND (SELECT total(length(CAST(data AS blob))+256) FROM records WHERE site=?1 AND uid=?2 AND NOT(collection=?3 AND id=?4))+length(CAST(?5 AS blob))+256<=2000000
    AND (SELECT total(length(CAST(data AS blob))+256) FROM records WHERE site=?1 AND NOT(uid=?2 AND collection=?3 AND id=?4))+length(CAST(?5 AS blob))+256<=50000000`;
  const saved=await sql(e,version?`UPDATE records SET data=?5,version=version+1 WHERE ${where} AND version=?6 AND ${fits} RETURNING version`:
    `INSERT INTO records(site,uid,collection,id,data) SELECT ?1,?2,?3,?4,?5 WHERE ${fits} ON CONFLICT DO NOTHING RETURNING version`,...a,data,...(version?[version]:[])).first();
  if(!saved){check(await sql(e,`SELECT ${fits} AS fits`,...a,data).first('fits'),'Storage is full. Delete something first.',413,'storage_full');check(false,conflict,409,'version_conflict');}
  return json({id,...saved},version?200:201);
}
