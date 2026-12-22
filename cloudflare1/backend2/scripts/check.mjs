import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
const read=path=>readFileSync(path,'utf8');
for(const script of ['web/client.txt',...['web/admin.html','web/login.html'].map(path=>read(path).split('<script type="module">')[1].split('</script>')[0].replace('/*SETTINGS*/','{}'))]){
 execFileSync(process.execPath,['--input-type=module','--check'],{input:script.includes('\n')?script:read(script)});
}
