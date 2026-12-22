import {readFileSync,writeFileSync,existsSync,mkdirSync,cpSync,readdirSync,unlinkSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {parseEnv} from 'node:util';
import {randomBytes,createHash} from 'node:crypto';
import {resolve} from 'node:path';
import {cf,domain,account} from './account.mjs';
import {verify} from './online.mjs';
process.umask(0o077);
const [cmd,focus]=process.argv.slice(2),live=cmd==='publish',stage=live?'live':'preview';
const name='backend2-'+stage,host=name+'.'+domain,root='.backend2',dir=root+'/'+stage;
const keys=parseEnv(readFileSync('keys.env','utf8'));
const read=path=>JSON.parse(readFileSync(path,'utf8'));
const save=(path,data)=>writeFileSync(path,JSON.stringify(data,null,2)+'\n',{mode:0o600});
const models={images:['ai-image-gen1',['test-image','test-square'],20,20],speech:['ai-tts1',['test-tone'],100,20000],transcribe:['ai-stt1',['test-transcript'],100,3600]};
const sites=['sign-in','shared-list','private-notes',...Object.keys(models)];
const hash=s=>createHash('sha256').update(s).digest('base64url');
const random=()=>randomBytes(32).toString('base64url');
if(focus&&!sites.includes(focus))throw Error('Choose '+sites.join(', '));
if(!['test','discard','try','publish'].includes(cmd))throw Error('Use try, discard, test or publish.');
mkdirSync(dir,{recursive:true});
const statePath=dir+'/state.json';const state=existsSync(statePath)?read(statePath):{account,host};
if(state.account!==account||state.host!==host)throw Error('Wrong Cloudflare account.');
const adminHost=keys[stage.toUpperCase()+'_ADMIN_HOST']||'',aud=keys[stage.toUpperCase()+'_ACCESS_AUD']||'';
if(adminHost||live){
 if(!/^[a-z0-9.-]+\.[a-z]+$/.test(adminHost)||adminHost.endsWith('.workers.dev')||!/^[\da-f]{64}$/.test(aud)||!/^https:\/\/[a-z0-9-]+\.cloudflareaccess\.com$/.test(keys.ACCESS_ISSUER)||!keys.ADMIN_EMAIL?.includes('@'))throw Error('Configure the Access hostname, issuer, audience and verified admin email first.');
 if(keys.PREVIEW_ADMIN_HOST===keys.LIVE_ADMIN_HOST||keys.PREVIEW_ACCESS_AUD===keys.LIVE_ACCESS_AUD)throw Error('Access applications must be separate.');
}
if(live&&process.env.BACKEND2_RELEASE!=='confirmed')throw Error('Verify Access and the online checklist before setting BACKEND2_RELEASE=confirmed.');
const pointer=root+'/verified.json',previous=root+'/previous.json';
function digest(folder){const h=createHash('sha256');for(const dir of ['src','web','migrations'])for(const f of readdirSync(folder+'/'+dir,{recursive:true,withFileTypes:true}).filter(x=>x.isFile()).sort((a,b)=>(a.parentPath+'/'+a.name).localeCompare(b.parentPath+'/'+b.name))){h.update(f.name);h.update(readFileSync(f.parentPath+'/'+f.name))}h.update(readFileSync(folder+'/pnpm-lock.yaml'));return h.digest('hex').slice(0,16)}
let build,folder;
if(cmd==='try'){
 execFileSync('pnpm',['check'],{stdio:'inherit'});build=digest('.');folder=root+'/'+build;
 for(const path of ['src','web','migrations','pnpm-lock.yaml'])cpSync(path,folder+'/'+path,{recursive:true});
}else if(cmd==='test'){build=state.build;if(!build)throw Error('Run pnpm try first.');}
else{
 if(!existsSync(pointer))throw Error('Run the full online suite first.');
 build=read(pointer).build;
 if(!live&&build===state.build&&existsSync(previous))build=read(previous).build;
 folder=root+'/'+build;
 if(digest(folder)!==build||hash(readFileSync(folder+'/pnpm-lock.yaml'))!==hash(readFileSync('pnpm-lock.yaml')))throw Error('Verified snapshot or dependencies changed.');
}
async function setup(){
 if(!state.db){
  if((await cf('workers/scripts')).some(x=>x.id===name))throw Error(`Refusing to replace an existing ${name} Worker without its deployment state.`);
  console.log('Creating isolated '+stage+' database.');state.db=(await cf('d1/database',{name})).uuid;save(statePath,state);
 }
 if(!state.bucket){console.log('Creating private '+stage+' bucket.');await cf('r2/buckets',{name});state.bucket=name;save(statePath,state)}
 if(state.bucket!==name)throw Error('Bucket mismatch.');
}
async function query(sql,params=[]){const result=await cf(`d1/database/${state.db}/query`,{sql,params});if(result.some(x=>!x.success))throw Error('Remote SQL failed.');return result[0].results}
const credsPath=root+'/test-logins.json';
async function seed(){
 if(!existsSync(credsPath))save(credsPath,Object.fromEntries(sites.map(id=>[id,{tester:random(),second:random()}])));
 const creds=read(credsPath);
 for(const id of sites){
  const shared=id==='shared-list',method=shared?'shared':'password',grants={};
  if(models[id]){const [api,choices,attempts,units]=models[id];grants[api]={models:choices,attempts,units}}
  const config={methods:[method],direct:true,callbacks:[],collections:!models[id],signup:false,grants};
  await query('INSERT OR IGNORE INTO sites(id,name,enabled,config) VALUES(?,?,1,?)',[id,id,JSON.stringify(config)]);
  for(const login of shared?['tester']:['tester','second'])await query('INSERT OR IGNORE INTO users(site,uid,login,method,secret) VALUES(?,?,?,?,?)',[id,random(),shared?'shared':login,method,'key:'+hash(creds[id][login])]);
 }
}
async function migrate(){
 await query('CREATE TABLE IF NOT EXISTS migrations (name TEXT PRIMARY KEY)');
 const applied=(await query('SELECT name FROM migrations')).map(x=>x.name);
 for(const file of readdirSync(folder+'/migrations').filter(f=>f.endsWith('.sql')).sort())if(!applied.includes(file)){
  console.log('Applying',file,'to',stage);const text=readFileSync(folder+'/migrations/'+file,'utf8');
  await query(text+`\nINSERT INTO migrations VALUES('${file.replaceAll("'","''")}');`);
 }
}
async function deploy(){
 const vars={STAGE:stage,HOST:host,BUILD:build,ADMIN_HOST:adminHost,ACCESS_ISSUER:adminHost?keys.ACCESS_ISSUER:'',ACCESS_AUD:aud};
 const config={name,account_id:account,main:'../'+build+'/src/index.ts',compatibility_date:'2026-12-01',workers_dev:true,preview_urls:false,
  routes:adminHost?[{pattern:adminHost,custom_domain:true}]:[],vars,
  rules:[{type:'Text',globs:['**/*.html','**/*.txt'],fallthrough:true}],
  d1_databases:[{binding:'DB',database_name:name,database_id:state.db}],r2_buckets:[{binding:'FILES',bucket_name:state.bucket}],
  ratelimits:['LIMIT','LOGIN'].map((k,i)=>({name:k,namespace_id:String((live?8200:8300)+i),simple:{limit:i?30:600,period:60}})),triggers:{crons:['17 3 * * *']}};
 const path=dir+'/wrangler.json',secrets=dir+'/secrets.json';save(path,config);
 const allowed=['ANTHROPIC_API_KEY','OPENAI_API_KEY','GEMINI_API_KEY','OPENROUTER_API_KEY','INWORLD_API_KEY','MAIL_FROM','RESEND_API_KEY',...(adminHost?['ADMIN_EMAIL']:[])];
 const entries=Object.fromEntries(allowed.filter(k=>keys[k]?.trim()).map(k=>[k,keys[k].trim()]));
 const args=['deploy','--config',path,'--no-autoconfig'];
 if(Object.keys(entries).length){save(secrets,entries);args.push('--secrets-file',secrets)}
 try{execFileSync('node_modules/.bin/wrangler',args,{stdio:'inherit'})}finally{if(existsSync(secrets))unlinkSync(secrets)}
 state.previous=state.build;state.build=build;save(statePath,state);
}
if(cmd!=='test'){
 await setup();await migrate();if(!live)await seed();await deploy();
}
console.log(`https://${host}  ${build}`);
if(!live){
 await verify('https://'+host,build,read(credsPath),focus);
 if(cmd==='try'&&!focus){if(existsSync(pointer)&&read(pointer).build!==build)save(previous,read(pointer));save(pointer,{build})}
 console.log('Preview sign-ins: '+resolve(credsPath));

}
if(adminHost&&!live&&cmd==='try'&&!focus)await import('./admin.mjs');
console.log(adminHost?'Admin: https://'+adminHost:'Admin locked. Configure Cloudflare Access in keys.env.');
