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
const body=new Node();let host=new Node(),calls=[],intervals=new Set(),timers=0;const mediaActions={},mediaSession={playbackState:'none',position:null,setPositionState(x){this.position=x||null},setActionHandler(name,fn){mediaActions[name]=fn}};
const pod=[['old','2026-12-01'],['Grace and hope | Rev Test','2026-12-28'],['Faith for today','2026-12-27'],['Divine help','2026-12-26']].map(([title,date],i)=>({title,date,id:'99999999-9999-4999-8999-99999999999'+i,audio:'https://example.invalid/'+i+'.mp3'}));
const video=[{source:'youtube-live',title:pod[1].title,date:pod[1].date,videoId:'UZ0DXDjORMw'},{source:'youtube-live',title:'Grace video only',date:'2026-12-25',videoId:'UZ0DXDjORMx'}];
const document=new Node();document.body=body;document.createElement=()=>new Node();document.getElementById=id=>id==='radio-player-host'?host:null;document.querySelector=()=>null;
const context=vm.createContext({document,URL,URLSearchParams,Date,Math,Number,Set,Map,JSON,Intl,AbortSignal,location:{hash:''},navigator:{mediaSession},localStorage:{getItem:()=>null,setItem(){}},fetch:async u=>u.includes('sermon-catalog')?{ok:true,json:async()=>({podcast:pod,video,artwork:''})}:{ok:false},setInterval:()=>{const n=++timers;intervals.add(n);return n},clearInterval:n=>intervals.delete(n),addEventListener(){},removeEventListener(){},OasisAnalytics:{record:(...args)=>calls.push(args)}});
context.window=context;vm.runInContext(source,context);
const media=context.OasisMedia;
assert.deepEqual(Array.from(media.latestAudio(pod),x=>x.title),[pod[1].title,pod[2].title,pod[3].title]);
assert.equal(media.latestAudio([pod[1],...pod]).length,3);
const rows=media.combine(pod,video);const match=rows.filter(r=>media.sermonMatches(r,'grace'));assert.equal(match.length,2);assert(match.some(r=>r.audio&&r.videoId));assert(match.some(r=>!r.audio&&r.videoId));assert(media.sermonMatches(match[0],'test grace'));
await media.mount({},{root:'/'});assert.equal(intervals.size,1);assert.equal(host.querySelector('#latest-audio-list').innerHTML.match(/data-radio-action="listen"/g).length,3);
const dock=body.appended,audio=dock.querySelector('#sermon-audio');assert(dock.hidden);host.querySelector('#shuffle-sermon').onclick();assert(!dock.hidden);assert(!audio.paused);assert(media.active());assert.equal(calls.length,1);const src=audio.src;audio.currentTime=20;audio.duration=120;audio.readyState=4;
assert.equal(mediaSession.playbackState,'playing');assert.equal(audio.preload,'auto');assert.equal(media.clockLabel(3661),'1:01:01');assert.equal(media.clampedPosition(-5,120),0);
assert(host.innerHTML.includes('id="radio-progress"'));assert(host.innerHTML.includes('id="radio-back"'));assert(dock.innerHTML.includes('id="mini-speed"'));assert(dock.innerHTML.includes('id="mini-forward"'));
host.querySelector('#radio-back').onclick();assert.equal(audio.currentTime,5);
dock.querySelector('#mini-forward').onclick();assert.equal(audio.currentTime,20);
dock.querySelector('#mini-speed').onchange({target:{value:'1.5'}});assert.equal(audio.playbackRate,1.5);assert.equal(host.querySelector('#sermon-speed').value,'1.5');assert.equal(mediaSession.position.playbackRate,1.5);
host.querySelector('#sermon-speed').onchange({target:{value:'0.75'}});assert.equal(dock.querySelector('#mini-speed').value,'0.75');assert.equal(audio.defaultPlaybackRate,0.75);
audio.currentTime=3;dock.querySelector('#mini-back').onclick();assert.equal(audio.currentTime,0);
audio.currentTime=115;host.querySelector('#radio-forward').onclick();assert.equal(audio.currentTime,120);
mediaActions.seekbackward({seekOffset:15});assert.equal(audio.currentTime,105);
mediaActions.seekto({seekTime:20});assert.equal(audio.currentTime,20);
assert.equal(host.querySelector('#radio-progress').value,'20');assert.equal(host.querySelector('#radio-elapsed').textContent,'0:20');assert.equal(mediaSession.position.position,20);
assert.equal(calls.length,1,'seek/speed changes must not count a new podcast start');
document.hidden=true;document.emit('visibilitychange');assert(!audio.paused);document.emit('freeze');assert(!audio.paused);document.hidden=false;document.emit('resume');assert(!audio.paused);

media.unmount();assert.equal(intervals.size,0);host.isConnected=false;host=new Node();await media.mount({},{root:'/'});assert.equal(body.appended,dock);assert.equal(audio.src,src);assert.equal(audio.currentTime,20);assert(!audio.paused);assert.equal(intervals.size,1);
host.querySelector('#radio-toggle').onclick();assert(audio.paused);assert.equal(mediaSession.playbackState,'paused');dock.querySelector('#mini-forward').onclick();assert(audio.paused);host.querySelector('#radio-toggle').onclick();assert(!audio.paused);assert.equal(mediaSession.playbackState,'playing');assert.equal(calls.length,1);
dock.querySelector('#mini-next').onclick();assert.notEqual(audio.src,src);assert.equal(calls.length,2);dock.querySelector('#mini-close').onclick();assert(dock.hidden);assert(!media.active());assert(audio.paused);
console.log('Sermon player: synchronized speed, 15-second seeks, bounded timeline, native Media Session, background events, latest audio, persistent player and deduplicated analytics passed.');

// Separate secure and public documents restore only a verified catalogue ID and position.
function handoffFixture(storage,portal=false,privacy=false){
 const body=new Node(),host=new Node(),doc=new Node(),events={},wire=[],opened=[],ls=new Map();doc.body=body;doc.createElement=()=>new Node();doc.getElementById=id=>id==='radio-player-host'?host:null;doc.querySelector=()=>null;
 const c=vm.createContext({document:doc,URL,URLSearchParams,Date,Math,Number,Set,Map,JSON,Intl,AbortSignal,location:{hash:''},navigator:{userAgent:'Android Mobile',doNotTrack:privacy?'1':'0'},localStorage:{getItem:k=>ls.get(k)||null,setItem:(k,v)=>ls.set(k,v)},sessionStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},fetch:async u=>u.includes('sermon-catalog')?{ok:true,json:async()=>({podcast:pod,video,artwork:''})}:{ok:false},setInterval:()=>1,clearInterval(){},addEventListener:(k,fn)=>{events[k]=fn},removeEventListener(){},OasisAPI:{configured:false,rpc:(name,payload,auth)=>{wire.push({name,payload,auth});return Promise.resolve(true)}}});
 c.window=c;c.open=(...args)=>opened.push(args);vm.runInContext(source,c);if(portal)c.OasisMedia.configurePortal(()=>{});else c.OasisAnalytics={record:(kind,id,page)=>wire.push({kind,id,page})};
 return {media:c.OasisMedia,host,body,events,wire,opened,ls};
}
const storage=new Map(),publicDoc=handoffFixture(storage);await publicDoc.media.mount({},{root:'/'});
publicDoc.host.querySelector('#shuffle-sermon').onclick();
const audio1=publicDoc.body.appended.querySelector('#sermon-audio');audio1.currentTime=147.25;publicDoc.media.savePosition();
const state=JSON.parse(storage.get('oasis-podcast-handoff-v1'));assert.equal(state.position,147.25);assert(state.playing&&state.tracked);assert.deepEqual(Object.keys(state).sort(),['auto','id','playing','position','rate','saved','tracked'].sort());
assert(!JSON.stringify(state).includes('http'));publicDoc.events.pagehide({persisted:false});assert(!audio1.paused,'ordinary pagehide must not explicitly pause native audio');publicDoc.events.pagehide({persisted:true});assert(audio1.paused);assert(JSON.parse(storage.get('oasis-podcast-handoff-v1')).playing);
const portalDoc=handoffFixture(storage,true);await portalDoc.media.restore({},'/');const audio2=portalDoc.body.appended.querySelector('#sermon-audio');assert.equal(audio2.src,audio1.src);assert.equal(audio2.currentTime,147.25);assert(!audio2.paused);assert.equal(portalDoc.wire.length,0,'resumed start must not count twice');
await portalDoc.media.mount({},{root:'/',portal:true});assert.equal(portalDoc.body.appended.querySelector('#sermon-audio'),audio2);
portalDoc.media.unmount();assert(!audio2.paused);
portalDoc.body.appended.querySelector('#mini-next').onclick();assert.equal(portalDoc.wire.length,1);assert.equal(portalDoc.wire[0].name,'oasis_analytics_count');assert.equal(portalDoc.wire[0].auth,false);assert.equal(portalDoc.wire[0].payload.p_page,'media');assert(!JSON.stringify(portalDoc.wire[0]).includes('member'));
portalDoc.media.close();assert(!storage.has('oasis-podcast-handoff-v1'));
const privateDoc=handoffFixture(new Map(),true,true);await privateDoc.media.mount({},{root:'/',portal:true});privateDoc.host.querySelector('#shuffle-sermon').onclick();assert.equal(privateDoc.wire.length,0);
const memberSource=fs.readFileSync(new URL('../assets/member-portal.js',import.meta.url),'utf8'),memberPage=fs.readFileSync(new URL('../member/index.html',import.meta.url),'utf8');
assert(memberSource.includes('media:portalMedia'));assert(memberSource.includes("data-pane=\"media\""));assert(!memberSource.includes("if(id==='media'){location.assign"));assert(memberSource.includes("g.OasisMedia?.unmount()"));assert(memberSource.includes("g.OasisMedia?.close()"));assert(memberSource.includes("portal:true,saved:pendingSavedSermon"));assert(memberPage.includes("frame-src 'none'"));assert(memberPage.includes("form-action 'none'"));assert(memberPage.includes('/assets/media.js?v=20261228podcastvideo1'));assert(!memberPage.includes('analytics-tracker.js'));
console.log('Secure My Oasis: public episode handoff, exact position, no duplicated start, persistent portal player, anonymous media-only analytics, privacy signal, close and security invariants passed.');

const videoFixture=handoffFixture(new Map(),true);
await videoFixture.media.mount({},{root:'/',portal:true});
const videoDock=videoFixture.body.appended,videoAudio=videoDock.querySelector('#sermon-audio');
const mainWatch=videoFixture.host.querySelector('#radio-watch'),miniWatch=videoDock.querySelector('#mini-watch');
assert(mainWatch.hidden&&miniWatch.hidden,'no episode selected');
const listenLatest=index=>videoFixture.host.emit('click',{target:{closest:()=>({dataset:{radioGroup:'latest',radioIndex:String(index),radioAction:'listen'}})}});
listenLatest(0);
assert.equal(videoAudio.src,pod[1].audio);assert(!mainWatch.hidden&&!miniWatch.hidden);assert(!mainWatch.disabled&&!miniWatch.disabled);
assert.equal(videoFixture.media.matchedTrackVideo(pod[1],rows).videoId,video[0].videoId);
mainWatch.onclick();assert(videoAudio.paused);assert.equal(videoFixture.opened.at(-1)[0],'/media/#video='+video[0].videoId);
listenLatest(0);assert(!videoAudio.paused);miniWatch.onclick();assert(videoAudio.paused);assert.equal(videoFixture.opened.at(-1)[0],'/media/#video='+video[0].videoId);
assert.equal(videoFixture.media.matchedTrackVideo({...pod[2],title:pod[1].title},rows),null,'a matching title alone is insufficient');
assert.equal(videoFixture.media.matchedTrackVideo(pod[1],[...rows,rows.find(r=>r.audio===pod[1].audio)]),null,'ambiguous audio associations are not offered');
listenLatest(1);assert.equal(videoAudio.src,pod[2].audio);assert(mainWatch.hidden&&miniWatch.hidden);
listenLatest(0);assert(!mainWatch.hidden&&!miniWatch.hidden);
// Random/next picks use the same matched audio URL even though the raw track has no video ID.
for(let i=0;i<8;i++){videoDock.querySelector('#mini-next').onclick();const linked=videoAudio.src===pod[1].audio;assert.equal(!mainWatch.hidden,linked);assert.equal(!miniWatch.hidden,linked)}
videoFixture.media.close();assert(mainWatch.hidden&&miniWatch.hidden);
assert(media.radioMarkup().includes('id="radio-watch"'));
const resumeStorage=new Map([['oasis-podcast-handoff-v1',JSON.stringify({id:pod[1].id,position:37,playing:true,rate:1,auto:true,tracked:true,saved:Date.now()})]]);
const resumed=handoffFixture(resumeStorage,true);
resumed.ls.set('oasis-podcast-catalog-v1',JSON.stringify({podcast:pod,saved:Date.now()}));
await resumed.media.restore({},'/');
const resumeDock=resumed.body.appended;
assert.equal(resumeDock.querySelector('#sermon-audio').src,pod[1].audio);assert.equal(resumeDock.querySelector('#sermon-audio').currentTime,37);
assert(!resumeDock.querySelector('#mini-watch').hidden,'video becomes available after archive lookup even when the audio resumes from RSS cache');

console.log('Current sermon: video actions appear only for the matched current track and clear on audio-only tracks or close.');


// New feed checks must run even when a recently saved catalogue is available.
// A fresh same-day episode is sorted by its full publication timestamp.
const official='https://anchor.fm/s/b3f408cc/podcast/play/123/'+encodeURIComponent('https://d3ctxlq1ktw2nl.cloudfront.net/staging/example/episode.mp3');
const direct='https://d3ctxlq1ktw2nl.cloudfront.net/staging/example/episode.mp3';
const published=(title,id,date)=>({title,id,published:date,date:date.slice(0,10),audio:official});
const first=published('Hope: / A New Day | Rev. Test','99999999-9999-4999-8999-999999999998','2026-12-28T08:00:00.000Z');
const second={...published('New message','99999999-9999-4999-8999-999999999999','2026-12-28T09:00:00.000Z'),audio:direct.replace('episode.mp3','new.mp3')};
assert.deepEqual(Array.from(media.downloadSources(first)),[direct,official]);
assert.equal(media.downloadFilename(first,direct),'Hope A New Day - Rev. Test.mp3');
assert.equal(media.downloadSources({audio:'https://example.invalid/private.mp3'}).length,0);
assert.equal(media.downloadSources({audio:'https://anchor.fm.evil.invalid/s/b3f408cc/podcast/play/123/file.mp3'}).length,0);
assert.equal(media.latestAudio([first,second])[0].id,second.id);

const freshHost=new Node(),freshBody=new Node(),freshDocument=new Node(),refreshEvents={},downloads=[],fetches=[],store=new Map();
freshDocument.body=freshBody;freshDocument.getElementById=id=>id==='radio-player-host'?freshHost:null;freshDocument.querySelector=()=>null;
freshDocument.createElement=tag=>{const n=new Node();if(tag==='a'){n.click=()=>downloads.push({name:n.download,href:n.href});n.remove=()=>{}}return n};
function rssField(localName,textContent='',attrs={}){return {localName,textContent,children:[],getAttribute:k=>attrs[k]||null}}
function rssItem(row){return {localName:'item',children:[rssField('title',row.title),rssField('guid',row.id),rssField('pubDate',row.published),rssField('duration','00:30:00'),rssField('enclosure','',{type:'audio/mpeg',url:row.audio})]}}
let feed=[first],now=Date.now(),poll,blockDirect=false;
class TestDate extends Date {static now(){return now}}
class TestParser {parseFromString(){return {querySelector:k=>k==='channel'?{children:[rssField('title','Oasis'),...feed.map(rssItem)]}:null}}}
class TestURL extends URL {static createObjectURL(){return 'blob:fixture'}static revokeObjectURL(){}}
store.set('oasis-podcast-catalog-v1',JSON.stringify({podcast:pod,saved:now}));
const freshContext=vm.createContext({document:freshDocument,URL:TestURL,URLSearchParams,DOMParser:TestParser,Date:TestDate,Math,Number,Set,Map,JSON,Intl,AbortSignal,location:{hash:''},navigator:{},localStorage:{getItem:k=>store.get(k)||null,setItem:(k,v)=>store.set(k,v)},fetch:async(u,opts)=>{
 fetches.push([u,opts]);if(blockDirect&&(u.includes('cloudfront.net')||u.includes('/podcast/play/')))throw Error('Cross-origin response unavailable');if(u.includes('sermon-catalog'))return {ok:true,json:async()=>({podcast:pod,video,artwork:''})};
 if(u.includes('/podcast/rss'))return {ok:true,text:async()=>'<rss/>'};
 return {ok:true,url:u,headers:{get:()=> 'audio/mpeg'},blob:async()=>({size:123})};
},setInterval:fn=>{poll=fn;return 1},clearInterval(){},setTimeout(){},addEventListener:(k,fn)=>refreshEvents[k]=fn,removeEventListener(){}});
freshContext.window=freshContext;vm.runInContext(source,freshContext);
await freshContext.OasisMedia.mount({},{root:'/'});
assert(fetches.some(([u,o])=>u.includes('/podcast/rss?oasis_refresh=')&&o.cache==='no-store'));
assert(freshHost.querySelector('#latest-audio-list').innerHTML.includes('Hope: / A New Day'));
const freshDock=freshBody.appended;freshHost.querySelector('#shuffle-sermon').onclick();const freshAudio=freshDock.querySelector('#sermon-audio');assert.equal(freshAudio.src,official);
freshAudio.currentTime=31;freshAudio.duration=120;freshAudio.readyState=4;freshAudio.emit('timeupdate');assert.equal(freshDock.querySelector('#mini-progress').value,'31');
await freshDock.querySelector('#mini-download').onclick();assert.equal(downloads[0].name,'Hope A New Day - Rev. Test.mp3');assert.equal(downloads[0].href,'blob:fixture');
await freshHost.querySelector('#radio-download').onclick();assert.equal(downloads.length,2);
assert(fetches.some(([u,o])=>u===direct&&o.credentials==='omit'));
feed=[second,first];now+=61000;poll();await new Promise(r=>setImmediate(r));
assert(freshHost.querySelector('#latest-audio-list').innerHTML.includes('New message'));assert(freshHost.querySelector('#latest-audio-list').innerHTML.indexOf('New message')<freshHost.querySelector('#latest-audio-list').innerHTML.indexOf('Hope: / A New Day'));
assert.equal(freshAudio.src,official);assert.equal(freshAudio.currentTime,31);assert(!freshAudio.paused);
now+=1000;feed=[first];freshDocument.hidden=false;freshDocument.emit('visibilitychange');await new Promise(r=>setImmediate(r));
assert(!freshHost.querySelector('#latest-audio-list').innerHTML.includes('New message'),'foreground return refreshes even within polling interval');
console.log('Podcast freshness: cached entry revalidation, scheduled updates and foreground refresh; full timestamps, named downloads, download origin restrictions, and uninterrupted current track passed.');

freshContext.OASIS_CONFIG={supabaseUrl:'https://example.supabase.co',supabaseAnonKey:'publishable-fixture'};
blockDirect=true;await freshDock.querySelector('#mini-download').onclick();
assert.equal(downloads.at(-1).name,'Hope A New Day - Rev. Test.mp3');
const relayCall=fetches.find(([u])=>u.includes('/functions/v1/oasis-sermon-download'));
assert(relayCall&&relayCall[0].endsWith('?id='+first.id));
assert.equal(relayCall[1].headers.apikey,'publishable-fixture');
assert.equal(relayCall[1].credentials,'omit');assert(!relayCall[1].headers.Authorization);
console.log('Cross-origin denial falls back to the catalogue-only relay using a public ID and publishable key, not a member token.');
const beforeVideo=calls.length,videoCount=media.trackVideoPlayback('UZ0DXDjORMw',false);
assert(!videoCount(3));assert(!videoCount(2));assert(videoCount(1));assert(!videoCount(1));assert.equal(calls.length,beforeVideo+1);assert.equal(calls.at(-1)[0],'video_play');
const liveCount=media.trackVideoPlayback('UZ0DXDjORMx',true);assert(liveCount(1));assert.equal(calls.at(-1)[0],'live_play');
const unknownCount=media.trackVideoPlayback('UZ0DXDjORMx',false,false);unknownCount(1);assert.equal(calls.length,beforeVideo+2);
assert(media.saveLink('https://example.invalid/a.mp3','A & B').includes('title=A%20%26%20B'));
const savedFixture=handoffFixture(new Map(),true),savedItems=[];
savedFixture.media.configurePortal(()=>{},async item=>{savedItems.push(item)},url=>savedItems.some(x=>x.url===url));
await savedFixture.media.mount({},{root:'/',portal:true});savedFixture.host.querySelector('#shuffle-sermon').onclick();
const saveDock=savedFixture.body.appended,saveAudio=saveDock.querySelector('#sermon-audio');const saveSrc=saveAudio.src;
await saveDock.querySelector('#mini-save').onclick();assert.equal(savedItems.length,1);assert.equal(savedItems[0].url,saveSrc);
assert(!saveAudio.paused);assert(saveDock.querySelector('#mini-save').disabled);assert(savedFixture.host.querySelector('#radio-save').disabled);
assert(savedFixture.host.querySelector('#radio-status').textContent.includes('Saved to My Oasis'));
assert(media.radioMarkup().includes('radio-save'));
console.log('Video playback counts start only on PLAYING, are deduplicated per player session, and distinguish live; podcast bookmark saves in place and syncs both controls.');

// Measured playback segments exclude seek jumps and time without movement.
const performanceContext=vm.createContext({URL,Date,Math,Map,Set,location:{},navigator:{},document:{},window:{}});performanceContext.window=performanceContext;vm.runInContext(fs.readFileSync(new URL('../assets/media.js',import.meta.url),'utf8'),performanceContext);
let meterTime=0;const reported=[];const meter=performanceContext.OasisMedia.playbackMeter(s=>reported.push(s),()=>meterTime);
meter.sample(0,1);meterTime=4000;meter.sample(4,1);meterTime=5000;meter.sample(100,1);meterTime=8000;meter.sample(103,1);meterTime=10000;meter.sample(103,1);meter.flush();meter.flush();assert.deepEqual(reported,[7]);
meter.sample(0,2);meterTime=13000;meter.sample(6,2);meter.flush();assert.deepEqual(reported,[7,3]);
console.log('Measured playback excludes seeking and stalled time, adjusts for speed and flushes once.');
