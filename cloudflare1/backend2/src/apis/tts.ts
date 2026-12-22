import {body,check} from '../core.ts';
import {generate,router} from '../providers/request.ts';
import {model,speak,voices} from '../providers/speech.ts';
import {parse,type Api} from './model.ts';
const voice=(choices:string[])=>({choices,default:choices[0]}),style={default:'',max:200};
export const tts:Api={id:'ai-tts1',label:'Speech',unit:'characters',attempts:100,units:20000,reuse:true,models:[
  {id:model,provider:'gemini',label:'Gemini Flash Lite',options:{voice:voice(voices),style}},
  {id:'inworld-tts-2',provider:'inworld',label:'Inworld TTS 2',options:{voice:voice(['Dennis','Ashley','Olivia']),style}},
  {id:'google/gemini-3.8-flash-tts',provider:'openrouter',label:'Gemini Flash via OpenRouter',options:{voice:voice(voices)}},
  {id:'gpt-4o-mini-tts',provider:'openai',label:'GPT-4o Mini TTS',options:{voice:voice(['alloy','coral','nova']),style}},
  {id:'test-tone',provider:'fixture',label:'Test tone · no charge',options:{voice:voice(['Tone'])}}
],async read(r,m){const settings=parse(await body(r),m,'text');return {settings,units:[...settings.text+(settings.style||'')].length}},
async run({id:model,provider},{settings:{text,voice,style=''}},key){
  let bytes:Uint8Array<ArrayBuffer>;
  if(provider==='fixture'){
    bytes=new Uint8Array(32044);const v=new DataView(bytes.buffer);bytes.set(new TextEncoder().encode('RIFF    WAVEfmt '));bytes.set(new TextEncoder().encode('data'),36);
    for(const [i,n] of [[4,32036],[16,16],[20,65537],[24,16000],[28,32000],[32,1048578],[40,32000]])v.setUint32(i,n,true);
    for(let i=44;i<bytes.length;i+=2)v.setInt16(i,1600*Math.sin(i*0.0864),true);
  }else if(provider==='gemini')bytes=await speak({text,voice,style},key);
  else bytes=await generate(({openai:'https://api.openai.com/v1',inworld:'https://api.inworld.ai/v1',openrouter:router})[provider]+'/audio/speech',key,
    {model,input:text,voice,response_format:'wav',...(style?{instructions:style}:{})},b=>b);
  const v=new DataView(bytes.buffer);check(bytes.length>44&&v.getUint32(0)===0x52494646&&v.getUint32(8)===0x57415645,'Invalid WAV audio.',502,'provider_error');
  v.setUint32(4,bytes.length-8,true);if(v.getUint32(36)===0x64617461)v.setUint32(40,bytes.length-44,true);
  return {bytes,mime:'audio/wav'};
}};
