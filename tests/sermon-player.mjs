import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const source=fs.readFileSync(new URL('../assets/media.js',import.meta.url),'utf8');
class Node {
 constructor(){this.children=new Map();this.handlers={};this.isConnected=true;this.hidden=false;this.value='';this.checked=true;this.paused=true;this.dataset={};this.classList={toggle(){}}}
 querySelector(selector){if(!this.children.has(selector))this.children.set(selector,new Node());return this.children.get(selector)}
 setAttribute(){} removeAttribute(name){delete this[name]}
 addEventListener(type,fn){(this.handlers[type]??=[]).push(fn)}
 removeEventListener(type,fn){this.handlers[type]=(this.handlers[type]||[]).filter(f=>f!==fn)}
 emit(type,event={}){for(const fn of this.handlers[type]||[])fn(event)}
 play(){this.paused=false;this.emit('playing');return Promise.resolve()}
 pause(){this.paused=true;this.emit('pause')}
 load(){}
 append(node){this.appended=node}
}
const body=new Node();let host=new Node(),calls=[],intervals=new Set(),timers=0;
const pod=[['old','2026-12-01'],['Grace and hope | Rev Test','2026-12-28'],['Faith for today','2026-12-27'],['Divine help','2026-12-26']].map(([title,date],i)=>({title,date,id:'99999999-9999-4999-8999-99999999999'+i,audio:'https://example.invalid/'+i+'.mp3'}));
const video=[{source:'youtube-live',title:pod[1].title,date:pod[1].date,videoId:'UZ0DXDjORMw'},{source:'youtube-live',title:'Grace video only',date:'2026-12-25',videoId:'UZ0DXDjORMx'}];
const document=new Node();document.body=body;document.createElement=()=>new Node();document.getElementById=id=>id==='radio-player-host'?host:null;document.querySelector=()=>null;
const context=vm.createContext({document,URL,URLSearchParams,Date,Math,Number,Set,Map,JSON,Intl,AbortSignal,location:{hash:''},navigator:{},localStorage:{getItem:()=>null,setItem(){}},fetch:async u=>u.includes('sermon-catalog')?{ok:true,json:async()=>({podcast:pod,video,artwork:''})}:{ok:false},setInterval:()=>{const n=++timers;intervals.add(n);return n},clearInterval:n=>intervals.delete(n),addEventListener(){},removeEventListener(){},OasisAnalytics:{record:(...args)=>calls.push(args)}});
context.window=context;vm.runInContext(source,context);
const media=context.OasisMedia;
assert.deepEqual(Array.from(media.latestAudio(pod),x=>x.title),[pod[1].title,pod[2].title,pod[3].title]);
assert.equal(media.latestAudio([pod[1],...pod]).length,3);
const rows=media.combine(pod,video);const match=rows.filter(r=>media.sermonMatches(r,'grace'));assert.equal(match.length,2);assert(match.some(r=>r.audio&&r.videoId));assert(match.some(r=>!r.audio&&r.videoId));assert(media.sermonMatches(match[0],'test grace'));
await media.mount({},{root:'/'});assert.equal(intervals.size,1);assert.equal(host.querySelector('#latest-audio-list').innerHTML.match(/data-radio-action="listen"/g).length,3);
const dock=body.appended,audio=dock.querySelector('#sermon-audio');assert(dock.hidden);host.querySelector('#shuffle-sermon').onclick();assert(!dock.hidden);assert(!audio.paused);assert(media.active());assert.equal(calls.length,1);const src=audio.src;audio.currentTime=20;
media.unmount();assert.equal(intervals.size,0);host.isConnected=false;host=new Node();await media.mount({},{root:'/'});assert.equal(body.appended,dock);assert.equal(audio.src,src);assert.equal(audio.currentTime,20);assert(!audio.paused);assert.equal(intervals.size,1);
host.querySelector('#radio-toggle').onclick();assert(audio.paused);host.querySelector('#radio-toggle').onclick();assert(!audio.paused);assert.equal(calls.length,1);
dock.querySelector('#mini-next').onclick();assert.notEqual(audio.src,src);assert.equal(calls.length,2);dock.querySelector('#mini-close').onclick();assert(dock.hidden);assert(!media.active());assert(audio.paused);
console.log('Sermon player: latest audio ordering and deduplication, combined search, persistent single player, shared controls, next, analytics deduplication and mount cleanup passed.');
