import {check,type Env} from '../core.ts';
export const keys={openai:'OPENAI_API_KEY',gemini:'GEMINI_API_KEY',openrouter:'OPENROUTER_API_KEY',inworld:'INWORLD_API_KEY'} as const;
export type Option={choices?:string[];max?:number;default:string};
export type Model={id:string;label:string;provider:keyof typeof keys|'fixture';options:Record<string,Option>};
export type Output={text?:string;bytes?:Uint8Array<ArrayBuffer>;mime?:string};
export type Input={settings:Record<string,string>;units:number;audio?:Uint8Array<ArrayBuffer>};
export type Api={id:string;label:string;unit:string;attempts:number;units:number;models:Model[];reuse?:boolean;
  read:(r:Request,model:Model)=>Promise<Input>;run:(m:Model,input:Input,key:string)=>Promise<Output>};
export const configured=(e:Env,m:Model)=>m.provider==='fixture'?e.STAGE==='preview':Boolean(e[keys[m.provider]]?.trim());
export function parse(body:Record<string,any>,model:Model,field:string){
  const text=body[field]; check(typeof text==='string'&&text.trim()&&[...text.trim()].length<=2000,`Send 1–2,000 characters for ${field}.`);
  const settings:Record<string,string>={[field]:text.trim()};
  for(const k of Object.keys(body))check(k==='model'||k===field||Object.hasOwn(model.options,k),`${model.label} doesn't support ${k}. Remove it or choose another model.`,400,'unsupported_option',{field:k});
  for(const [k,option] of Object.entries(model.options)){
    const value=body[k]===undefined?option.default:body[k];
    check(typeof value==='string'&&(!option.choices||option.choices.includes(value))&&(!option.max||value.length<=option.max),`Choose a supported ${k}.`,400,'unsupported_option',{field:k});settings[k]=value;
  }
  return settings;
}
