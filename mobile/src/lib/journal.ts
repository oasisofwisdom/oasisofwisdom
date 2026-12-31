import {rpc} from './api';
export type JournalEntry={id:string;kind:'note'|'verse';ref:string;title:string;body:string;color:string;bookmarked:boolean;created_at:string;updated_at:string};
export type JournalDraft=Pick<JournalEntry,'kind'|'ref'|'title'|'body'|'color'|'bookmarked'>;
export const listJournal=async():Promise<JournalEntry[]>=>{const r=await rpc('oasis_personal_journal',{action:'list',payload:{}});return Array.isArray(r)?r:[]};
export const saveJournal=(draft:JournalDraft,prior?:JournalEntry):Promise<JournalEntry>=>rpc('oasis_personal_journal',{action:'save',payload:{...draft,...(prior?{id:prior.id,expected_updated_at:prior.updated_at}:{})}});
export const removeJournal=(entry:JournalEntry)=>rpc('oasis_personal_journal',{action:'delete',payload:{id:entry.id,expected_updated_at:entry.updated_at}});
export const verseKey=(v:string,b:string,c:number,n:string)=>[v,b,c,n].join(':');
