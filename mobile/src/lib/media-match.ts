import {Item,https,validVideo} from './api';
const normal=(v:unknown)=>String(v||'').toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g,'').replace(/\b(?:rev|reverend)\.?\s+/gi,'rev ').replace(/\b(?:bro|brother)\.?\s+/gi,'bro ').replace(/[^a-z0-9]+/g,' ').trim();
type Index={byId:Map<string,Item[]>;byAudio:Map<string,Item[]>;byTitle:Map<string,Item[]>};
const indices=new WeakMap<Item[],Index>();
function indexFor(episodes:Item[]):Index{
 const cached=indices.get(episodes);if(cached)return cached;
 const index:Index={byId:new Map(),byAudio:new Map(),byTitle:new Map()};
 function add(map:Map<string,Item[]>,key:string,item:Item){if(!key)return;const list=map.get(key);if(list)list.push(item);else map.set(key,[item])}
 for(const item of episodes){if(!https(item.audio))continue;if(validVideo(item.youtubeId))add(index.byId,item.youtubeId,item);add(index.byAudio,item.audio,item);for(const key of new Set([normal(item.title),normal(item.sourceTitle)]))add(index.byTitle,key,item)}
 indices.set(episodes,index);return index
}
export function audioFor(video:Item|undefined,episodes:Item[]=[]){
 if(!video)return null;const index=indexFor(episodes);
 const linked=[...new Set([...(validVideo(video.videoId)?index.byId.get(video.videoId)||[]:[]),...(https(video.audio)?index.byAudio.get(video.audio)||[]:[])])];
 if(linked.length===1)return linked[0];
 const keys=[normal(video.title),normal(video.sourceTitle),normal(video.audioTitle)].filter(Boolean);
 const matches=[...new Set(keys.flatMap(k=>index.byTitle.get(k)||[]))].filter(e=>(!e.youtubeId||e.youtubeId===video.videoId)&&(()=>{const a=Date.parse(e.published||e.date||''),b=Date.parse(video.date||video.published||'');return !Number.isFinite(a)||!Number.isFinite(b)||Math.abs(a-b)<=21*86400000})());
 return matches.length===1?matches[0]:null;
}
