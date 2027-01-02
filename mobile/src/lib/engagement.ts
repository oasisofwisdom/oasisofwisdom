import {rpc} from './api';
let uid:string|null=null,enabled=false;
export async function prepareEngagement(userId?:string){
 uid=userId||null;enabled=false;if(!uid)return;const active=uid;
 try{const result=await rpc('oasis_engagement',{action:'status',payload:{}});if(uid===active)enabled=!!result.wrapped_enabled}catch{}
}
export function enableWrapped(value:boolean){enabled=value}
export function recordEngagement(kind:'audio'|'video'|'bible',item:string){if(uid&&enabled)void rpc('oasis_engagement',{action:'record',payload:{kind,item:item.slice(0,180)}}).catch(()=>{})}
