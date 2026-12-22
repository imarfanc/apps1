import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {parseEnv} from 'node:util';
const settings=parseEnv(readFileSync('keys.env','utf8'));
const host=settings.PREVIEW_ADMIN_HOST,issuer=settings.ACCESS_ISSUER;
if (!host || !settings.PREVIEW_ACCESS_AUD || !settings.ADMIN_EMAIL || !/^https:\/\/[a-z0-9-]+\.cloudflareaccess\.com$/.test(issuer)) {
  console.error('Admin locked. Configure the owner-only Cloudflare Access application in keys.env first. See README.md.');
  process.exit(1);
}
const url=`https://${host}/`;
if(!/^[a-z0-9.-]+\.[a-z]+$/.test(host)||host.endsWith('.workers.dev'))throw Error('Use a dedicated Access hostname.');
const res=await fetch(url,{redirect:'manual',signal:AbortSignal.timeout(12000)});
const location=res.headers.get('location');
if(res.status<300||res.status>=400||!location||new URL(location,url).origin!==issuer)throw Error('Cloudflare Access login not detected. Check the Access application and hostname.');
execFileSync('open',['-a','Ardia',url]);
