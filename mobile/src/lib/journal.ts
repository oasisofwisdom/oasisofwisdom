import AsyncStorage from '@react-native-async-storage/async-storage';
import {supabase} from './api';
import {SUPABASE_KEY,SUPABASE_URL} from './config';
export type JournalEntry={id:string;kind:'note'|'verse';ref:string;title:string;body:string;color:string;bookmarked:boolean;created_at:string;updated_at:string;_pending?:boolean;_conflict?:boolean};
export type JournalDraft=Pick<JournalEntry,'kind'|'ref'|'title'|'body'|'color'|'bookmarked'>;
type Queue={action:'save'|'delete';id:string;expected:string|null;draft?:JournalDraft;queued_at:string;conflict?:boolean};
type State={rows:JournalEntry[];queue:Queue[]};
const key=(uid:string)=>'oasis-offline-journal-v1:'+uid;
const locks=new Map<string,Promise<unknown>>();
let identity:{uid:string;offline:boolean}|null=null;
export function setJournalIdentity(uid?:string,offline=false){identity=uid?{uid,offline}:null}
const fields=(p:JournalDraft):JournalDraft=>({kind:p.kind,ref:p.ref,title:p.title,body:p.body,color:p.color,bookmarked:p.bookmarked});
const same=(a:JournalDraft,b:JournalDraft)=>JSON.stringify(fields(a))===JSON.stringify(fields(b));
const view=(state:State)=>[...state.queue.filter(q=>q.action==='save'&&q.draft).map(q=>({...q.draft!,id:q.conflict?'conflict:'+q.id:q.id,updated_at:q.queued_at,created_at:q.queued_at,_pending:true,_conflict:!!q.conflict})),...state.rows.filter(x=>!state.queue.some(q=>q.id===x.id&&!q.conflict))];
async function read(uid:string):Promise<State>{try{return JSON.parse(await AsyncStorage.getItem(key(uid))||'null')||{rows:[],queue:[]}}catch{return {rows:[],queue:[]}}}
const write=(uid:string,s:State)=>AsyncStorage.setItem(key(uid),JSON.stringify(s));
async function remote(uid:string,action:string,payload:Record<string,unknown>={}){
 const {data:{session}}=await supabase.auth.getSession();if(!session||session.user.id!==uid||identity?.uid!==uid)throw Error('Account session unavailable.');
 const response=await fetch(SUPABASE_URL+'/rest/v1/rpc/oasis_personal_journal',{method:'POST',headers:{apikey:SUPABASE_KEY,Authorization:'Bearer '+session.access_token,'Content-Type':'application/json'},body:JSON.stringify({action,payload})});
 const result=await response.json();if(!response.ok)throw Error(result.message||'Journal request failed.');return result;
}
async function sync(uid:string,state:State){
 const rows=await remote(uid,'list') as JournalEntry[];if(!Array.isArray(rows))throw Error('Invalid journal response.');
 let server=rows;const remaining:Queue[]=[];
 for(const q of state.queue){
  if(identity?.uid!==uid){remaining.push(q);continue}const current=server.find(x=>x.id===q.id);
  try{
   if(q.action==='delete'){if(current){await remote(uid,'delete',{id:q.id,expected_updated_at:q.expected});server=server.filter(x=>x.id!==q.id)}}
   else if(q.draft){
    if(q.expected&&current&&same(current,q.draft)){}
    else if(q.expected&&(!current||current.updated_at!==q.expected)){remaining.push({...q,conflict:true});continue}
    else if(!q.expected&&server.some(x=>same(x,q.draft!)&&Date.parse(x.created_at)>=Date.parse(q.queued_at)-1000)){}
    else{const r=await remote(uid,'save',{...q.draft,...(q.expected?{id:q.id,expected_updated_at:q.expected}:{})}) as JournalEntry;server=[r,...server.filter(x=>x.id!==r.id)]}
   }
  }catch(e:any){remaining.push({...q,conflict:/changed on another|unavailable/i.test(String(e.message))||q.conflict})}
 }
 state.rows=server;state.queue=remaining;await write(uid,state);
}
function scoped<T>(fn:(uid:string,state:State,offline:boolean)=>Promise<T>):Promise<T>{
 const active=identity;if(!active)return Promise.reject(Error('Sign in to access your private journal.'));
 const {uid,offline}=active;const previous=locks.get(uid)||Promise.resolve();const next=previous.catch(()=>{}).then(async()=>{if(identity?.uid!==uid)throw Error('Account changed.');return fn(uid,await read(uid),offline)});
 locks.set(uid,next);return next.finally(()=>{if(locks.get(uid)===next)locks.delete(uid)})
}
export const listJournal=()=>scoped(async(uid,state,offline)=>{if(!offline)try{await sync(uid,state)}catch(e){if(!state.rows.length&&!state.queue.length)throw e}return view(state)});
export const saveJournal=(draft:JournalDraft,prior?:JournalEntry)=>scoped(async(uid,state,offline)=>{
 draft=fields(draft);if(draft.kind==='note'&&(!draft.title.trim()||!draft.body.trim()))throw Error('Add a title and note text.');
 if(prior?._conflict)throw Error('Copy the conflict text into a new note before removing this copy.');
 const existing=state.queue.find(q=>q.id===prior?.id);
 if(!offline&&!existing){try{const result=await remote(uid,'save',{...draft,...(prior?{id:prior.id,expected_updated_at:prior.updated_at}:{})}) as JournalEntry;state.rows=[result,...state.rows.filter(x=>x.id!==result.id)];await write(uid,state);return result}catch(e:any){if(!/Network request failed|fetch failed|failed to fetch|network error/i.test(String(e.message)))throw e}}
 const id=prior?.id||'local-'+Date.now()+'-'+Math.random().toString(36).slice(2),queued_at=new Date().toISOString();
 state.queue=[...state.queue.filter(q=>q.id!==id),{action:'save',id,expected:existing?existing.expected:prior?.updated_at||null,draft,queued_at}];await write(uid,state);
 return {...draft,id,created_at:prior?.created_at||queued_at,updated_at:queued_at,_pending:true};
});
export const removeJournal=(entry:JournalEntry)=>scoped(async(uid,state,offline)=>{
 if(entry._conflict){state.queue=state.queue.filter(q=>'conflict:'+q.id!==entry.id);await write(uid,state);return}
 const existing=state.queue.find(q=>q.id===entry.id);if(!offline&&!existing){await remote(uid,'delete',{id:entry.id,expected_updated_at:entry.updated_at});state.rows=state.rows.filter(x=>x.id!==entry.id)}
 else{state.queue=state.queue.filter(q=>q.id!==entry.id);if(!existing||existing.expected)state.queue.push({action:'delete',id:entry.id,expected:existing?.expected||entry.updated_at,queued_at:new Date().toISOString()})}
 await write(uid,state);
});
export const verseKey=(v:string,b:string,c:number,n:string)=>[v,b,c,n].join(':');
