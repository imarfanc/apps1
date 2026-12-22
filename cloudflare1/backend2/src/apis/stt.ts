import {check} from '../core.ts';
import {gemini,generate,router} from '../providers/request.ts';
import type {Api} from './model.ts';
export const stt:Api={id:'ai-stt1',label:'Transcription',unit:'seconds',attempts:100,units:3600,models:[
  {provider:'gemini',id:'gemini-transcribe-1',label:'Gemini Transcribe',options:{}},
  {provider:'openrouter',id:'openai/gpt-4o-transcribe',label:'GPT-4o Transcribe',options:{}},
  {provider:'fixture',id:'test-transcript',label:'Test transcript · no charge',options:{}}
],async read(r){
  const size=Number(r.headers.get('Content-Length'));check(r.headers.get('Content-Type')==='audio/wav'&&size>44&&size<=3840044&&size%2===0,'Send up to two minutes of WAV audio.');
  const audio=new Uint8Array(await r.arrayBuffer()),v=new DataView(audio.buffer);
  check(size===audio.length&&v.getUint32(0)===0x52494646&&v.getUint32(4,true)===size-8&&v.getUint32(8)===0x57415645&&v.getUint32(12)===0x666d7420&&v.getUint32(16,true)===16&&v.getUint32(20,true)===65537&&v.getUint32(24,true)===16000&&v.getUint32(28,true)===32000&&v.getUint32(32,true)===1048578&&v.getUint32(36)===0x64617461&&v.getUint32(40,true)===size-44,'Send 16 kHz mono PCM16 WAV.');
  return {settings:{},audio,units:Math.ceil((size-44)/32000)};
},async run({id:model,provider},{audio},key){
  const data=audio!.toBase64();const text=provider==='fixture'?'Test transcript. No audio was stored.':provider==='gemini'?
    await gemini(key,{model,input:[{type:'audio',mime_type:'audio/wav',data}]},blocks=>blocks.filter(b=>b.type==='text').map(b=>b.text).join('')):
    await generate(router+'/audio/transcriptions',key,{model,input_audio:{data,format:'wav'},response_format:'json'},b=>JSON.parse(new TextDecoder().decode(b)).text);
  check(typeof text==='string'&&text.length<=20000,'Invalid transcript.',502,'provider_error');return {text:text.trim()};
}};
