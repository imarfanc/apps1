import {execFileSync} from 'node:child_process';
const cli=(...args)=>JSON.parse(execFileSync('node_modules/.bin/wrangler',[...args,'--json'],{encoding:'utf8'}));
const info=cli('whoami');if(info.accounts.length!==1)throw Error('Select one Cloudflare account first.');
export const account=info.accounts[0].id;
const auth=cli('auth','token').token;
export async function cf(path,body,method){
 const res=await fetch(`https://api.cloudflare.com/client/v4/accounts/${account}/${path}`,{method:method||(body?'POST':'GET'),headers:{Authorization:'Bearer '+auth,'Content-Type':'application/json'},body:body?JSON.stringify(body):undefined});
 const result=await res.json();if(!result.success)throw Error(`${path.split('?')[0]}: ${result.errors?.map(e=>e.message).join('; ')||res.status}`);return result.result;
}
export const domain=(await cf('workers/subdomain')).subdomain+'.workers.dev';
