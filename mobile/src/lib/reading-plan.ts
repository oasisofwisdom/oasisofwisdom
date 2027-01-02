import {books} from './bibles';
export const planDay=(date:string)=>Math.max(1,Math.min(365,Math.floor((Date.parse(date+'T00:00:00Z')-Date.parse(date.slice(0,4)+'-01-01T00:00:00Z'))/86400000)+1));
const flat=(a:typeof books)=>a.flatMap(b=>Array.from({length:b.chapters},(_,i)=>({book:b.code,name:b.name,chapter:i+1})));
const ot=flat(books.slice(0,39)),nt=flat(books.slice(39));
export function planChapters(n:number){return [...ot.slice(Math.ceil((n-1)*ot.length/365),Math.ceil(n*ot.length/365)),...nt.filter((_,i)=>Math.round(i*364/(nt.length-1))===n-1)]}
