// Fast offline rendering regression. Run with node tests/pwa-regression.cjs.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
class Element{
 constructor(tag='div',text=''){this.tagName=tag;this._text=text;this.children=[];this.dataset={};this.style={setProperty(){}};this.classList={toggle(){},add(){},remove(){}};this.attributes={};this.value='';this.hidden=false;}
 get textContent(){return this._text+this.children.map(e=>typeof e==='string'?e:e.textContent).join(' ')}
 set textContent(s){this._text=String(s);this.children=[]}
 append(...args){this.children.push(...args)} prepend(...args){this.children.unshift(...args)} before(){} replaceChildren(...args){this._text='';this.children=args}
 get firstElementChild(){return this.children[0]} get lastElementChild(){return this.children.at(-1)} get lastChild(){return this.children.at(-1)}
 setAttribute(k,v){this.attributes[k]=String(v)} addEventListener(){} querySelector(){return null} querySelectorAll(){return []} remove(){}
}
const elements=new Map(),el=s=>{if(!elements.has(s))elements.set(s,new Element(s));return elements.get(s)};
const storage=new Map();const document={createElement:t=>new Element(t),createTextNode:t=>new Element('text',t),createDocumentFragment:()=>new Element('fragment'),querySelector:el,querySelectorAll:()=>[],documentElement:new Element('html'),body:new Element('body'),addEventListener(){}};
const context={console,document,localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v)},matchMedia:()=>({matches:false,addEventListener(){}}),window:{addEventListener(){},scrollTo(){}},navigator:{},location:{search:'',origin:'https://fixture.invalid'},history:{pushState(){}},setTimeout:()=>0,clearTimeout(){},setInterval(){},URL,URLSearchParams,Intl,TextDecoder,Date,Promise,Map,Set,supabase:{createClient:()=>({rpc:async()=>({data:null,error:null}),auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange(){}}})}};
context.window=context;context.addEventListener=()=>{};context.scrollTo=()=>{};
const app=fs.readFileSync(path.join(__dirname,'../app/oasis.js'),'utf8');
const stop=app.indexOf("metric('launch');readRoute();void refreshPublic();");assert(stop>0,'Boot marker missing');
vm.createContext(context);
vm.runInContext(app.slice(0,stop)+`
data={content:[{kind:'event',slug:'fixture-programme',title:'Fixture programme',start:'2099-01-01'}],media:cleanMediaCatalogue({videos:[{videoId:'abcdefghijk',title:'Fixture video'},{videoId:'podcastcopy',title:'Hidden RSS duplicate'}],podcast_video_ids:['podcastcopy'],podcast_episodes:[{id:'fixture-audio',title:'Fixture audio',audio:'https://fixture.invalid/audio.mp3'}],podcast_artwork:'https://fixture.invalid/cover.png'}),dev:{current:{id:'fixture-dev',title:'Fixture devotional',publish_day:'2027-01-01',scripture_ref:'John 1:1'},archive:[]},lib:[{id:'fixture-pdf',title:'Fixture publication',author:'Oasis'}],ended:[]};authReady=true;
globalThis.testRender=render;globalThis.testHelpers=()=>{markPlayed('audio','fixture-audio');return [played('audio','fixture-audio'),formatClock(3661),artwork(data.media.podcast_episodes[0],'audio')]};
`,context);
(async()=>{
 async function check(tab,params,expected){context.testRender(tab,params);for(let i=0;i<8;i++)await Promise.resolve();const screen=el('#screen').textContent;assert(!screen.includes('Unable to open'),screen);for(const s of expected)assert(screen.includes(s),tab+' missing '+s+'; '+screen.slice(0,200));assert(!screen.includes('Hidden RSS duplicate'));console.log('PASS',tab,params);}
 await check('home',{},['Fixture video','Messages for you','Fixture devotional']);
 await check('media',{},['Audio','Video','Fixture audio','Share','Download']);
 await check('media',{type:'video'},['Audio','Video','Fixture video']);
 await check('grow',{},['Bible','Prayer room','Devotionals','Digital library','Fixture devotional']);
 await check('grow',{type:'lib'},['Fixture publication']);
 await check('events',{},['Fixture programme','My attendance history']);
 await check('profile',{},['Sign in','Welcome back']);
 assert.deepEqual(Array.from(context.testHelpers()),[true,'1:01:01','https://fixture.invalid/cover.png']);
 console.log('PASS played state, timer and distributor artwork');
})().catch(e=>{console.error(e);process.exitCode=1});
