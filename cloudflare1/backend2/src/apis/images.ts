import {body,check} from '../core.ts';
import {gemini,generate,router} from '../providers/request.ts';
import {parse,type Api} from './model.ts';
const sizes:Record<string,string>={'1:1':'1024x1024','3:2':'1536x1024','2:3':'1024x1536'};
const ratios={aspectRatio:{choices:Object.keys(sizes),default:'1:1'}};
export const images:Api={id:'ai-image-gen1',label:'Images',unit:'images',attempts:20,units:20,models:[
  {provider:'openai',id:'gpt-image-1',label:'GPT Image 1',options:ratios},
  {provider:'openai',id:'gpt-image-2.6-flare',label:'GPT Image 2.6 Flare',options:{}},
  {provider:'gemini',id:'gemini-nano-banana-3',label:'Nano Banana 3',options:{}},
  {provider:'openrouter',id:'black-forest-labs/flux-3-1-image',label:'Flux 3.1',options:{}},
  {provider:'fixture',id:'test-image',label:'Test image · no charge',options:ratios},
  {provider:'fixture',id:'test-square',label:'Test square · no charge',options:{}}
],async read(r,m){return {settings:parse(await body(r),m,'prompt'),units:1}},
async run({provider,id:model},{settings:{prompt,aspectRatio}},key){
  let data:string|undefined;
  if(provider==='fixture')data='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
  else if(provider==='gemini')data=await gemini(key,{model,input:[{type:'text',text:prompt}]},blocks=>blocks.findLast(b=>b.type==='image')?.data);
  else {
    const open=provider==='openai';data=await generate(open?'https://api.openai.com/v1/images/generations':router+'/images',key,
      {model,prompt,...(open?{n:1,size:sizes[aspectRatio||'1:1']}:{response_format:'b64_json'})},b=>JSON.parse(new TextDecoder().decode(b)).data[0].b64_json);
  }
  check(data,'No image returned.',502,'provider_error');const bytes=Uint8Array.fromBase64(data),v=new DataView(bytes.buffer);
  const mime=bytes.length>24&&(v.getUint32(0)===0x89504e47&&v.getUint32(4)===0x0d0a1a0a?'image/png':v.getUint16(0)===0xffd8?'image/jpeg':v.getUint32(0)===0x52494646&&v.getUint32(8)===0x57454250?'image/webp':null);
  check(mime,'Invalid image.',502,'provider_error');return {bytes,mime};
}};
