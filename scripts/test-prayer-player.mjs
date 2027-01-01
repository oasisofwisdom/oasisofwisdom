import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {renderPreview} from './generate-share-previews.mjs';

const source=readFileSync(new URL('../prayer-player/index.html',import.meta.url),'utf8').match(/<script>([\s\S]*?)<\/script>/)[1];
function simulate(query) {
 const timers=new Map(),messages=[];let n=0,mutations,frames=0;
 const root={clientWidth:720,dataset:{},child:null,replaceChildren(child){this.child=child;if(child?.tag==='iframe')frames++},querySelector(){return this.child?.tag==='div'?this.child.frame:this.child?.tag==='iframe'?this.child:null}};
 const status={hidden:false};
 const ctx={URLSearchParams,location:{search:query,origin:'https://www.oowbc.com.ng'},innerWidth:720,document:{getElementById:id=>id==='player'?root:status,createElement:tag=>({tag,style:{},dataset:{},addEventListener(){}}),head:{append(){}}},parent:{postMessage:m=>messages.push(m)},setTimeout:(f,ms)=>{timers.set(++n,{f,ms});return n},clearTimeout:id=>timers.delete(id),MutationObserver:class{constructor(fn){mutations=fn}observe(){}disconnect(){mutations=null}}};
 ctx.window=ctx;
 const tick=ms=>{for(const [id,t] of [...timers])if(t.ms===ms){timers.delete(id);t.f()}};
 vm.runInNewContext(source,ctx);
 return {ctx,root,messages,tick,frames:()=>frames,mutate:()=>mutations?.()};
}
const known=simulate('?id=1688731052906045&w=580&h=360');
assert.equal(known.frames(),1);assert.equal(known.messages.length,0);assert.match(known.root.child.src,/width=720/);
known.tick(8000);assert.equal(known.frames(),1);
const unknown=simulate('?id=1178039654599835');
unknown.ctx.FB={init(){},XFBML:{parse(root,cb){root.child.frame={style:{visibility:'hidden',width:'720px',height:'1000px'}};cb()}}};unknown.ctx.fbAsyncInit();
unknown.tick(1600);assert.equal(unknown.messages.length,0);
unknown.root.child.frame.style={visibility:'visible',width:'720px',height:'308px'};unknown.mutate();
unknown.root.child.frame.style={visibility:'visible',width:'720px',height:'1280px'};unknown.mutate();unknown.tick(1600);
assert.equal(unknown.messages.length,1);assert.ok(unknown.messages[0].ratio<1);
unknown.root.clientWidth=400;unknown.tick(300);assert.equal(unknown.frames(),1);assert.match(unknown.root.child.src,/width=400/);
unknown.mutate();unknown.tick(8000);assert.equal(unknown.frames(),1);assert.equal(unknown.messages.length,1);
const fallback=simulate('?id=1178039654599835');fallback.tick(10000);assert.equal(fallback.frames(),1);assert.equal(fallback.messages.length,0);
assert.match(readFileSync(new URL('../assets/site.js',import.meta.url),'utf8'),/\['Home','\/','home'\]/);
const preview=renderPreview({kind:'daily-prayer',slug:'facebook-1688731052906045',image:'/assets/gallery/go-1.webp',title:'Prayer'});
assert.match(preview.html,/og:image" content="https:\/\/www\.oowbc\.com\.ng\/assets\/logo\.png"/);
assert.doesNotMatch(preview.html,/gallery\/go-1\.webp/);
console.log('Prayer player: stable known/portrait/fallback, Home link, and generic preview passed.');
