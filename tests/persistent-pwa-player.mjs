import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const src=fs.readFileSync(new URL('../app/oasis.js',import.meta.url),'utf8');
const block=src.slice(src.indexOf(' // A single embedded player'),src.indexOf('function watch(p)'));
class Element{
 constructor(tag,text){this.tag=tag;this.textContent=text||'';this.children=[];this.hidden=false;this.isConnected=true;this.classList={values:new Set(),toggle:(k,x)=>x?this.classList.values.add(k):this.classList.values.delete(k),add:k=>this.classList.values.add(k),remove:k=>this.classList.values.delete(k)}}
 append(...nodes){this.children.push(...nodes)} before(n){this.previous=n} replaceChildren(...nodes){this.children=nodes}
 setAttribute(){} get firstElementChild(){return this.children[0]} get lastElementChild(){return this.children.at(-1)}
}
const listeners={},document={hidden:false,body:new Element('body'),addEventListener:(event,fn)=>listeners[event]=fn};
let playing=0,paused=0,destroyed=0;
const context=vm.createContext({document,window:{addEventListener(){}},location:{origin:'https://www.oowbc.com.ng'},encodeURIComponent,activeVideo:null,screen:'video',node:(tag,text)=>new Element(tag,text),add:(el,...nodes)=>{el.append(...nodes);return el},main:new Element('main'),button:(label,fn)=>Object.assign(new Element('button',label),{onclick:fn}),audio:{pause(){paused++},addEventListener(event,fn){listeners['audio-'+event]=fn}},youtubeAPI:async()=>({PlayerState:{PLAYING:1},Player:class{constructor(){playing++}pauseVideo(){paused++}destroy(){destroyed++}}}),markPlayed(){},go(){},console});
vm.runInContext(block,context);
vm.runInContext("openVideoSession('fln3ZlExtQ8','Crossover');globalThis.frame=dockFrame.firstElementChild",context);
await Promise.resolve();await Promise.resolve();
assert.equal(playing,1);
vm.runInContext("screen='grow';syncVideoDock();screen='video';syncVideoDock();openVideoSession('fln3ZlExtQ8','Crossover');",context);
assert(vm.runInContext('frame===dockFrame.firstElementChild',context));
assert.equal(playing,1);
document.hidden=true;listeners.visibilitychange();assert(paused>=2);
listeners['audio-play']();assert.equal(destroyed,1);
assert(vm.runInContext('videoDock.hidden && !activeVideo',context));
console.log('Persistent PWA player: stable iframe across routes, background pause, audio switch and closure passed.');
