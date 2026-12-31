import type {Item} from './api';
export type Chapter={start:number;title:string};
export function podcastChapters(item:Item,duration=Infinity):Chapter[]{
 if(!Array.isArray(item.chapters))return [];
 const seen=new Set<number>();
 return item.chapters.filter((x:any)=>x&&typeof x.start==='number'&&Number.isFinite(x.start)&&x.start>=0&&x.start<duration&&typeof x.title==='string'&&x.title.trim()).sort((a:any,b:any)=>a.start-b.start).filter((x:any)=>{if(seen.has(x.start))return false;seen.add(x.start);return true}).slice(0,100).map((x:any)=>({start:x.start,title:x.title.slice(0,180)}))
}
