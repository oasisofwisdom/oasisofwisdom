import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
class Node{
 constructor(){this.children=new Map();this.handlers={};this.dataset={};this.value='';this.scrollTop=0;this.innerHTML='';this.textContent='';this.disabled=false}
 querySelector(x){if(!this.children.has(x))this.children.set(x,new Node());return this.children.get(x)}
 querySelectorAll(){return []}
 addEventListener(name,fn){this.handlers[name]=fn}
 setAttribute(){}
 emit(name,e={}){this.handlers[name]?.(e)}
 scrollIntoView(){}
}
const calls=[],instances=[];let pauses=0,listen=null;
const radio={pause(){pauses++},play(r){listen=r}};
const host=new Node(),document={getElementById(){return null}};
const context=vm.createContext({window:null,document,URL,Date,Math,Intl,console,location:{origin:'https://www.oowbc.com.ng',search:'',hash:''},navigator:{},OasisAnalytics:{record(...args){calls.push(args)}},YT:{Player:class{constructor(el,o){this.events=o.events;instances.push(this)}destroy(){this.destroyed=true}getPlayerState(){return 1}getCurrentTime(){return 10}getPlaybackRate(){return 1}}},setInterval:()=>1,clearInterval(){},addEventListener(){},removeEventListener(){}});
context.window=context;
vm.runInContext(fs.readFileSync(new URL('../assets/media.js',import.meta.url),'utf8'),context);
const m=context.OasisMedia;
const uploaded='c6RDjNHkBmc',streamed='BzY1TydFBTI',podcast='fDwXiIs3TsQ',alternate='UZ0DXDjORMw';
const catalog=[
 {title:'Grace message | Rev. Test',audio:'https://example.invalid/sample.mp3',duration:'1:00:00',id:'99999999-9999-4999-8999-999999999999',videoId:uploaded,recordings:[{videoId:uploaded,title:'Grace message | Rev. Test',streamOrder:0,duration:'1:03:00'},{videoId:alternate,title:'Grace alternative',streamOrder:2}]},
 {title:'Faith and hope',videoId:streamed,streamOrder:1},
 {title:'Podcast artwork',videoId:podcast,streamOrder:3},
 {title:'No video',audio:'https://example.invalid/other.mp3'}
];
m.rememberPodcastIds([podcast]);
assert.deepEqual(Array.from(m.videoPlaylistRows(catalog),r=>r.videoId),[uploaded,streamed,alternate]);
const channel=m.createVideoChannel(host,radio,'/');
channel.set(catalog);
const stage=host.querySelector('#sermon-video-stage'),list=host.querySelector('#sermon-video-list'),search=host.querySelector('#sermon-video-search'),random=host.querySelector('#sermon-video-random'),next=host.querySelector('#sermon-video-next'),count=host.querySelector('#sermon-video-count');
assert.equal(count.textContent,'3 videos');assert(!stage.innerHTML.includes('<iframe'));assert(list.innerHTML.includes(uploaded));assert(!list.innerHTML.includes(podcast));assert(list.innerHTML.includes(streamed));
search.value='Faith';search.emit('input');assert.equal(count.textContent,'1 video found');assert(!list.innerHTML.includes(uploaded));assert(list.innerHTML.includes(streamed));
list.emit('click',{target:{closest:()=>({dataset:{inlineVideo:streamed}})}});await Promise.resolve();await Promise.resolve();
assert(stage.innerHTML.includes('youtube-nocookie.com/embed/'+streamed));assert.equal(pauses,1);assert.equal(calls.filter(x=>x[0]==='video_open').length,1);
assert(instances.length);instances[0].events.onStateChange({data:1});instances[0].events.onStateChange({data:1});assert.equal(calls.filter(x=>x[0]==='video_play').length,1);
search.value='';search.emit('input');next.onclick();await Promise.resolve();await Promise.resolve();assert(instances[0].destroyed);assert(stage.innerHTML.includes(alternate));
random.onclick();await Promise.resolve();await Promise.resolve();assert(!stage.innerHTML.includes(alternate));
search.value='unknown';search.emit('input');assert(random.disabled);assert(next.disabled);assert.equal(count.textContent,'0 videos found');
search.value='Grace message';search.emit('input');list.emit('click',{target:{closest:()=>({dataset:{inlineVideo:uploaded}})}});await Promise.resolve();await Promise.resolve();
assert(host.querySelector('#sermon-video-actions').innerHTML.includes('Listen to audio'));
host.querySelector('#sermon-video-actions').emit('click',{target:{closest:()=>true}});assert.equal(listen.audio,catalog[0].audio);assert.equal(listen.duration,catalog[0].duration);assert(!stage.innerHTML.includes('<iframe'));
channel.destroy();assert.equal(stage.innerHTML,'');
for(const path of ['../media/index.html','../media.html','../watch-live/index.html','../watch-live.html']){
 const html=fs.readFileSync(new URL(path,import.meta.url),'utf8');assert.equal((html.match(/id="oasis-video-player-host"/g)||[]).length,1);assert(html.includes('20261228sermonvideo2'));
}
console.log('Video playlist: complete recording list, podcast exclusion, search, lazy inline playback, analytics, next/random, audio handoff and cleanup passed.');
