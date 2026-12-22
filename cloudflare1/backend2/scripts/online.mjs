// Pure HTTPS client: no local server, database, Worker runtime or provider keys.
import {randomBytes} from 'node:crypto';
import assert from 'node:assert/strict';
const random=()=>randomBytes(32).toString('base64url');
export async function verify(base,build,credentials,focus){
 let up=false;for(let i=0;i<18;i++){
  const version=await fetch(base).then(r=>r.json()).catch(()=>null);if(version?.build===build){up=true;break}await new Promise(resolve=>setTimeout(resolve,2000));
 }assert(up,'Preview version is not available over HTTPS yet.');
 // Allow in-flight connections to drain before testing a newly changed route.
 await new Promise(resolve=>setTimeout(resolve,2500));
 async function call(path,method='GET',data,token,status=200){
  const headers={Origin:'null'};if(token)headers.Authorization='Bearer '+token;
  const audio=data instanceof Uint8Array;
  if(data!==undefined)headers['Content-Type']=audio?'audio/wav':'application/json';
  const r=await fetch(base+path,{redirect:'error',method,body:audio?data:JSON.stringify(data),headers});
  if(r.status!==status){const problem=await r.json().catch(()=>null);throw Error(`${method} ${path.split('?')[0]}: ${r.status} ${problem?.error?.message||'unexpected response'}`)}
  return r.headers.get('content-type')?.includes('application/json')?r.json():new Uint8Array(await r.arrayBuffer());
 }
 async function login(site,user='tester'){
  const path=`/sites/${site}/local-session`;
  const cors=await fetch(base+path,{method:'OPTIONS',headers:{Origin:'null','Access-Control-Request-Method':'POST','Access-Control-Request-Headers':'Content-Type'}});
  assert.equal(cors.headers.get('Access-Control-Allow-Origin'),'*');
  const {token}=await call(path,'POST',{method:site==='shared-list'?'shared':'password',username:user,secret:credentials[site][user]});
  const me=await call('/me','GET',undefined,token);assert.equal(me.siteId,site);return token;
 }
 await call('/sites','GET',undefined,null,401);
 for(const site of focus?[focus]:Object.keys(credentials)){
  const token=await login(site),req=(path,method,data,status)=>call(path,method,data,token,status);
  const other=site==='shared-list'?null:await login(site,'second');
  if(['private-notes','shared-list'].includes(site)){
    const path='/collections/checks/'+random();await req(path,'PUT',{data:{value:1}},201);
    await req(path,'PUT',{data:{value:2},version:1});await req(path,'PUT',{data:{value:3},version:1},409);
    if(other)await call(path,'GET',undefined,other,404);await req(path+'?version=2','DELETE');
  }else if(site!=='sign-in'){
    const api={images:'ai-image-gen1',speech:'ai-tts1',transcribe:'ai-stt1'}[site],path='/apis/'+api;
    const info=await req(path);assert(info.models.some(m=>m.id.startsWith('test-')),'No test model enabled');
    let row;
    if(site==='images'){
      await req(path,'POST',{model:'test-square',prompt:'Hello',aspectRatio:'3:2'},400);
      row=await req(path,'POST',{model:'test-image',prompt:'Kite',aspectRatio:'3:2'},201);
    }else if(site==='speech'){
      const input={model:'test-tone',text:random()};row=await req(path,'POST',input,201);assert.equal((await req(path,'POST',input)).id,row.id);
    }else{
      const wav=Buffer.alloc(32044);wav.write('RIFF    WAVEfmt ');wav.write('data',36);for(const [i,n] of [[4,32036],[16,16],[20,65537],[24,16000],[28,32000],[32,1048578],[40,32000]])wav.writeUInt32LE(n,i);
      row=await req(path+'?model=test-transcript','POST',wav,201);
      await req('/results/'+row.id,'PUT',{text:'Edited',version:1});await req('/results/'+row.id,'PUT',{text:'Stale',version:1},409);
    }
    if(row.file){assert((await req(row.file)).length>44);await call(row.file,'GET',undefined,other,404)}
    await req('/results/'+row.id,'DELETE');
  }
  for(const t of [token,other].filter(Boolean)){await call('/sign-out','POST',undefined,t);await call('/me','GET',undefined,t,401)}
  console.log('Passed online:',site);
 }
}
