// Fast offline rendering regression. Run with node tests/pwa-regression.cjs.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
class Element{
 constructor(tag='div',text=''){this.tagName=tag;this._text=text;this.children=[];this.dataset={};this.style={setProperty(){}};this.classList={toggle(){},add(){},remove(){}};this.attributes={};this.value='';this.hidden=false;}
 get textContent(){return this._text+this.children.map(e=>typeof e==='string'?e:e.textContent).join(' ')}
 set textContent(s){this._text=String(s);this.children=[]}
 append(...args){this.children.push(...args)} prepend(...args){this.children.unshift(...args)} before(){} replaceChildren(...args){this._text='';this.children=args}
 get firstElementChild(){return this.children[0]} get lastElementChild(){return this.children.at(-1)} get lastChild(){return this.children.at(-1)}
 setAttribute(k,v){this.attributes[k]=String(v)} addEventListener(k,fn){this["on"+k]=fn} querySelector(){return null} querySelectorAll(){return []} remove(){}
}
const elements=new Map(),el=s=>{if(!elements.has(s))elements.set(s,new Element(s));return elements.get(s)};
const storage=new Map();const document={createElement:t=>new Element(t),createTextNode:t=>new Element('text',t),createDocumentFragment:()=>new Element('fragment'),querySelector:el,querySelectorAll:()=>[],documentElement:new Element('html'),body:new Element('body'),addEventListener(){}};
const RealDate=Date;class FixedDate extends RealDate{constructor(...args){super(...(args.length?args:['2027-01-01T11:00:00Z']))}static now(){return new FixedDate().getTime()}}
const context={console,fetch:async()=>({ok:true,json:async()=>({categories:[{id:'original',title:'Original group',first:1,last:2,keywords:['hope']}],points:[{number:1,text:'Original prayer one'},{number:2,text:'Original prayer two'}]})}),document,localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v)},matchMedia:()=>({matches:false,addEventListener(){}}),window:{addEventListener(){},scrollTo(){}},navigator:{},location:{search:'',origin:'https://fixture.invalid'},history:{pushState(){},replaceState(){}},setTimeout:()=>0,clearTimeout(){},setInterval(){},URL,URLSearchParams,Intl,TextDecoder,Date:FixedDate,Promise,Map,Set,supabase:{createClient:()=>({rpc:async()=>({data:null,error:null}),auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange(){}}})}};
context.window=context;context.addEventListener=()=>{};context.scrollTo=()=>{};
const app=fs.readFileSync(path.join(__dirname,'../app/oasis.js'),'utf8');
const stop=app.indexOf("metric('launch');readRoute();void refreshPublic();");assert(stop>0,'Boot marker missing');
vm.createContext(context);
vm.runInContext(app.slice(0,stop)+`
data={content:[{kind:'event',slug:'fixture-programme',title:'Fixture programme',start:'2099-01-01'},{kind:'discipleship',slug:'course-fixture',title:'Course fixture',description:'Study together'},{kind:'discipleship-lesson',slug:'lesson-fixture',course:'course-fixture',title:'Fixture lesson',description:'Lesson body',order:1},{kind:'news',slug:'news-fixture',title:'Fixture article',body:'Article body',image:'/cover.png',gallery_images:['/cover.png','/photo-1.png','/photo-2.png']},{kind:'prayer-category',slug:'prayer-group',title:'New prayer group'},{kind:'prayer-point',slug:'prayer-a',category:'prayer-group',title:'Fixture prayer A',description:'1. First grouped prayer',order:1},{kind:'prayer-point',slug:'prayer-b',category:'prayer-group',title:'Fixture prayer B',description:'2. Second grouped prayer',order:2},{kind:'featured',slug:'feature-fixture',placement:'all',title:'Featured fixture'},{kind:'reading-plan-detail',slug:'plan-fixture',title:'Custom plan fixture',days:'Genesis 1'},{kind:'giving-account',title:'Unverified fixture',verified:false},{kind:'prophecy',year:2026,title:'Previous watchword'},{kind:'prophecy',year:2027,title:'Boundless Advantages',description:'Fixture approved 2027 declaration',scripture:'Genesis 45:17-18, Isaiah 1:19',scripture_text:'Genesis 45:17 — Fixture scripture'},{kind:'monthly',year:2027,month:1,title:'Month of Divine Insight',scripture:'Deuteronomy 29:29',scripture_text:'Deuteronomy 29:29 — Fixture January scripture'},{kind:'monthly',year:2027,month:2,title:'Future month'},{kind:'monthly',year:2027,month:3,title:'Unpublished month',published:false}],media:cleanMediaCatalogue({videos:[{videoId:'abcdefghijk',title:'Fixture video'},{videoId:'podcastcopy',title:'Hidden RSS duplicate'}],podcast_video_ids:['podcastcopy'],podcast_episodes:[{id:'fixture-audio',title:'Fixture audio',audio:'https://fixture.invalid/audio.mp3'}],podcast_artwork:'https://fixture.invalid/cover.png'}),dev:{current:{id:'fixture-dev',title:'Fixture devotional',publish_day:'2027-01-01',scripture_ref:'John 1:1'},archive:[]},lib:[{id:'fixture-pdf',title:'Fixture publication',author:'Oasis'}],ended:[]};authReady=true;
globalThis.testRender=render;globalThis.testPeriod=date=>currentDeclarations(data.content,date);globalThis.testHelpers=()=>{markPlayed('audio','fixture-audio');return [played('audio','fixture-audio'),formatClock(3661),artwork(data.media.podcast_episodes[0],'audio')]};
`,context);
(async()=>{
 async function check(tab,params,expected){context.testRender(tab,params);for(let i=0;i<30;i++)await Promise.resolve();const screen=el('#screen').textContent;assert(!screen.includes('Unable to open'),screen);for(const s of expected)assert(screen.includes(s),tab+' missing '+s+'; '+screen.slice(0,200));assert(!screen.includes('Hidden RSS duplicate'));assert(!screen.includes('Previous watchword'));assert(!screen.includes('Future month'));assert(!screen.includes('Unpublished month'));console.log('PASS',tab,params);}
 await check('home',{},['Featured fixture','Fixture article','Fixture video','Messages for you','Fixture devotional','2027 in Prophecy','Boundless Advantages','January 2027','My Month of Divine Insight']);
 await check('media',{},['Audio','Video','Fixture audio','Share','Download']);
 await check('media',{type:'video'},['Audio','Video','Fixture video']);
 await check('grow',{},['Bible','Prayer room','Devotionals','Digital library','Fixture devotional','Boundless Advantages','My Month of Divine Insight']);
 await check('prophecy',{},['2027 in Prophecy','Fixture approved 2027 declaration','Fixture scripture','Fixture January scripture','View and share declaration artwork']);
 assert.equal(context.testPeriod('2027-02-01').monthly.title,'Future month');assert.equal(context.testPeriod('2027-03-01').monthly,undefined);assert.equal(context.testPeriod('2026-12-31').annual.title,'Previous watchword');
 await check('grow',{type:'lib'},['Fixture publication']);
 await check('events',{},['Fixture programme','My attendance history']);
 await check('managed',{kind:'discipleship',id:'course-fixture'},['Course fixture','Fixture lesson','Lesson body']);
 await check('managed',{kind:'reading-plan-detail',id:'plan-fixture'},['Custom plan fixture','Genesis 1']);
 await check('managed',{kind:'news',id:'news-fixture'},['Fixture article','Article body','Photos']);
 await check('prayers',{},['Original group','New prayer group','2 prayer points']);
 const find=(n,q)=>n.tagName==='button'&&n.textContent.includes(q)?n:n.children?.map(c=>typeof c==='object'?find(c,q):null).find(Boolean);const root=el('#screen');assert(!root.textContent.includes('First grouped prayer'),'group contents should not appear on index');
 const button=find(root,'New prayer group');assert(button);button.onclick();for(let i=0;i<8;i++)await Promise.resolve();assert(root.textContent.includes('First grouped prayer'));assert(root.textContent.includes('Second grouped prayer'));assert(!root.textContent.includes('Original prayer one'));console.log('PASS custom prayer grouping');
 await check('profile',{},['Sign in','Welcome back']);
 assert.deepEqual(Array.from(context.testHelpers()),[true,'1:01:01','https://fixture.invalid/cover.png']);
 console.log('PASS played state, timer and distributor artwork');
 vm.runInContext(`account={user_id:'fixture-staff'};db.rpc=async(name,args)=>{
 const action=args?.action;
 if(name==='my_role')return {data:'owner'};
 if(name==='oasis_attendance'&&action==='staff_sessions')return {data:[{id:'past',title:'Ended fixture',kind:'event',starts_at:'2026-12-31T10:00:00Z',attendance_complete:true},{id:'next',title:'Next fixture',kind:'event',starts_at:'2027-01-02T10:00:00Z'},{id:'later',title:'Later fixture',kind:'event',starts_at:'2027-02-01T10:00:00Z'}]};
 if(name==='oasis_manual_message'&&action==='recipients')return {data:{email_enabled:true,recipients:[{user_id:'fixture-person',eligible:true,name:'Example member',departments:['Media']} ]}};
 if(name==='oasis_manual_message'&&action==='history')return {data:[]};
 return {data:[]};
 };globalThis.shareFixture=sharePublication;`,context);
 await check('staff-events',{},['Current and upcoming events','Past events / archive (1)','Next fixture','0 registrations']);
 const selectors=(n)=>[...(n.tagName==='select'?[n]:[]),...(n.children||[]).flatMap(c=>typeof c==='object'?selectors(c):[])];const [current,past]=selectors(el('#screen'));assert.equal(current.value,'next');assert(!current.textContent.includes('Ended fixture'));assert(past.textContent.includes('Ended fixture'));console.log('PASS current versus archived events');
 await check('staff-notifications',{},['Church communications','Email','Choose individuals or department','1 eligible accounts','Delivery history']);
 vm.runInContext(`const existingRPC=db.rpc;globalThis.fixtureRole='owner';db.rpc=async(name,args)=>{
 const action=args?.action;
 if(name==='my_role')return {data:globalThis.fixtureRole};
 if(name==='oasis_staff_workspaces')return {data:{active_role:globalThis.fixtureRole,roles:['owner','events','communications']}};
 if(name==='oasis_attendance'&&action==='staff_sessions')return {data:[{id:'active',title:'Active service fixture',kind:'service',starts_at:'2027-01-01T10:00:00Z',active:true,published:true,checkin_open:true,start_time_confirmed:true},{id:'future',title:'Future programme fixture',kind:'event',starts_at:'2027-01-04T10:00:00Z',active:false},{id:'closed',title:'Past programme fixture',kind:'event',starts_at:'2026-12-31T10:00:00Z',attendance_complete:true}]};
 if(name==='oasis_attendance'&&action==='staff_stats')return {data:{attended:2,members:2,unlinked:0}};
 if(name==='oasis_operations'&&action==='staff_home')return {data:{programmes:[{id:'active',title:'Active service fixture',kind:'service',starts_at:'2027-01-01T10:00:00Z',published:true,start_time_confirmed:true}]}};
 if(name==='oasis_operations'&&action==='portal_home')return {data:{leader_units:[]}};
 if(name==='oasis_sms_admin'&&action==='config')return {data:{enabled:true,owner:true,max_recipients:50,balance:100,senders:[{id:'Oasis',label:'Oasis',active:true,approved:true,roles:['communications']}]}};
 if(name==='oasis_sms_admin'&&action==='recipients')return {data:[{id:'recipient',name:'Example SMS recipient',last4:'0000'}]};
 if(name==='oasis_sms_admin'&&action==='history')return {data:[]};
 return existingRPC(name,args);
 }`,context);
 await check('staff',{},['Switch staff workspace','Attendance','SMS Centre']);
 await check('staff-attendance',{},['Active programmes','Active service fixture','Upcoming programmes','Previous programmes','Create a programme','Edit selected programme','Attendance totals','Record attendance']);
 await check('staff-sms',{},['SMS Centre','1 eligible members','Compose SMS','Review SMS and cost','SMS sending history']);
 vm.runInContext("globalThis.fixtureRole='usher'",context);
 await check('staff-attendance',{},['Active service fixture','Record attendance']);
 assert(!el('#screen').textContent.includes('Create a programme'),'Usher must not see programme creation');
 assert(!el('#screen').textContent.includes('Edit selected programme'),'Usher must not see programme editing');
 context.testRender('staff-sms',{});for(let i=0;i<30;i++)await Promise.resolve();assert(el('#screen').textContent.includes('SMS access required'),'Usher must not access SMS');
 console.log('PASS owner versus usher staff access and SMS/attendance rendering');
 let shared;context.navigator.share=async v=>{shared=v};await context.shareFixture({id:'12345678-1234-1234-1234-123456789abc',title:'Fixture book'});assert.equal(shared.url,'https://fixture.invalid/resources/library/?publication=12345678-1234-1234-1234-123456789abc');assert(!shared.files);console.log('PASS link-only publication share');

})().catch(e=>{console.error(e);process.exitCode=1});
