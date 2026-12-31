import {rpc,Item} from './api';
export const attendance=(action:string,payload:Item={})=>rpc('oasis_attendance',{action,payload});
export const messages=(action:string,payload:Item={})=>rpc('oasis_manual_message',{action,payload});
export const formatWAT=(value:string)=>new Date(value).toLocaleString('en-NG',{timeZone:'Africa/Lagos',dateStyle:'medium',timeStyle:'short',hour12:true});
export function parseWAT(date:string,time:string){const d=date.trim(),m=time.trim().match(/^(1[0-2]|0?[1-9]):([0-5][0-9])\s*(AM|PM)$/i);if(!/^\d{4}-\d{2}-\d{2}$/.test(d)||!m)throw Error('Enter a date as YYYY-MM-DD and a time such as 7:30 AM (WAT).');const hour=(Number(m[1])%12)+(m[3].toUpperCase()==='PM'?12:0);const result=new Date(d+'T'+String(hour).padStart(2,'0')+':'+m[2]+':00+01:00');if(!Number.isFinite(result.getTime())||new Date(d+'T00:00:00Z').toISOString().slice(0,10)!==d)throw Error('Enter a valid date.');return result.toISOString()}
export function batchId(){return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g,c=>{const r=Math.floor(Math.random()*16);return (c==='x'?r:r&3|8).toString(16)})}
