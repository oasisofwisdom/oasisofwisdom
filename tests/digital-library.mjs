import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const id='11111111-1111-4111-8111-111111111111', other='22222222-2222-4222-8222-222222222222';
const row={id,drive_id:'exampleFile1234',resource_key:'0-test',title:'A & B',author:'Test author',category:'Sermon notes',series:'Series 1',publication_date:'2026-12-29',media_title:'A & B',video_url:'https://www.youtube.com/watch?v=abcdefghijk',audio_url:'https://example.org/sermon.mp3'};
let calls=[],session=false,assigned='',data=[row,{...row,id:other,title:'Other',author:'Other author',series:'Series 2',media_title:'Other',video_url:'',audio_url:''}];
function element(){return {dataset:{},innerHTML:'',textContent:'',hidden:false,isConnected:true,classList:{toggle(){}},events:{},addEventListener(name,fn){this.events[name]=fn}}}
function host(){const nodes=new Map();return Object.assign(element(),{querySelector(s){if(!nodes.has(s))nodes.set(s,element());return nodes.get(s)}})}
const admin=host();
const wire=[],navigator={doNotTrack:'0',globalPrivacyControl:false};const window={OASIS_CONFIG:{supabaseUrl:'https://example.supabase.co',supabaseAnonKey:'sb_publishable_TEST'},OasisAPI:{hasSession:()=>session,rpc:async(name,args)=>{calls.push({name,args});if(name==='oasis_library_catalog')return data;if(args.p_action==='saved')return [{...row,reading_state:'reading',last_page:3,page_count:10}];return {ok:true}}}};
const location={search:'',assign(s){assigned=s}};
const ctx=vm.createContext({window,URL,URLSearchParams,location,navigator,fetch:async (url,opt)=>{wire.push({url,opt});return {ok:true}},localStorage:{getItem:()=>null},document:{querySelector:()=>admin},console});
for(const f of ['digital-library.js','digital-library-admin.js'])vm.runInContext(fs.readFileSync(new URL('../assets/'+f,import.meta.url),'utf8'),ctx);
const L=window.OasisDigitalLibrary;
const tick=()=>new Promise(r=>setImmediate(r));
assert.equal(L.validId(id),true);assert.equal(L.validId('bad'),false);
assert.equal(L.driveURL(row,'preview'),'https://drive.google.com/file/d/exampleFile1234/preview?resourcekey=0-test');
assert.match(L.driveURL(row,'download'),/export=download&id=exampleFile1234&resourcekey=0-test/);
assert.equal(L.driveURL({...row,drive_id:'https://evil.example'},'preview'),'');
const link=window.OasisDigitalLibraryAdmin.driveLink;
assert.equal(link('https://drive.google.com/file/d/exampleFile1234/view?resourcekey=0-test').resource_key,'0-test');
for(const invalid of ['https://evil.example/file/d/exampleFile1234','https://drive.google.com/drive/folders/exampleFile1234','http://drive.google.com/file/d/exampleFile1234/view'])assert.throws(()=>link(invalid));
const h=host();L.mountPublic(h);await tick();assert.match(h.querySelector('[data-dl-results]').innerHTML,/A &amp; B/);
h.querySelector('[data-dl-search]').events.input({target:{value:'Other author'}});assert.doesNotMatch(h.querySelector('[data-dl-results]').innerHTML,/A &amp; B/);assert.match(h.querySelector('[data-dl-results]').innerHTML,/Other/);
await h.onclick({target:{closest:s=>s==='[data-dl-save]'?({dataset:{dlSave:id}}):null}});assert.equal(assigned,'/member/#library&save_publication='+id);
location.search='?publication='+id;const detail=host();L.mountPublic(detail);await tick();assert.match(detail.querySelector('[data-dl-results]').innerHTML,/iframe data-src="https:\/\/drive.google.com\/file\/d\/exampleFile1234\/preview/);
const rel=element();L.related(rel,{videoId:'abcdefghijk'});await tick();assert.match(rel.innerHTML,new RegExp(id));assert.doesNotMatch(rel.innerHTML,new RegExp(other));
session=true;const member=host();L.mountMember(member,{approved:true,saveId:id});await tick();assert.match(member.querySelector('[data-dlm-results]').innerHTML,/Last page read/);assert.ok(calls.some(c=>c.args.p_action==='save'&&c.args.p_data.id===id));
data=[];location.search='';const empty=host();L.mountPublic(empty);await tick();assert.match(empty.querySelector('[data-dl-results]').innerHTML,/The library is ready/);
console.log('Digital Library catalogue, search, reader, validated Drive links, related media and member save: passed');


assert.match(detail.querySelector('[data-dl-results]').innerHTML,/Oasis Digital Library/);
assert.match(detail.querySelector('[data-dl-results]').innerHTML,/Download PDF/);
assert.match(detail.querySelector('[data-dl-results]').innerHTML,/data-dl-native-controls hidden/);
for(const label of ['Previous','Next','Fit width','125%','150%','200%','Open original PDF','Save to My Oasis']) assert.ok(detail.querySelector('[data-dl-results]').innerHTML.includes(label));
await L.libraryCount('download',id);assert.ok(wire.some(x=>JSON.parse(x.opt.body).p_kind==='download'));
const payload=wire.find(x=>JSON.parse(x.opt.body).p_kind==='open');assert.equal(payload.opt.credentials,'omit');assert.equal(payload.opt.referrerPolicy,'no-referrer');assert.deepEqual(JSON.parse(payload.opt.body),{p_kind:'open',p_id:id});assert.equal(payload.opt.headers.Authorization,undefined);
const before=wire.length;navigator.doNotTrack='1';await L.libraryCount('open',id);assert.equal(wire.length,before);navigator.doNotTrack='0';navigator.globalPrivacyControl=true;await L.libraryCount('open',id);assert.equal(wire.length,before);navigator.globalPrivacyControl=false;
const a=vm.createContext({Intl,Date,Map,Set,Math,Number,String,JSON});a.window=a;vm.runInContext(fs.readFileSync(new URL('../assets/analytics-admin.js',import.meta.url),'utf8'),a);
const report={from:'2026-12-01',to:'2026-12-28',website:{views:2,anonymous_views:2,previous_views:0,daily:[],pages:[],devices:[],sources:[]},membership:{members:120,accounts:12,verified_accounts:10,linked:9,missing_contact:0,missing_gender:0,new_accounts:1,growth:[],gender:[],groups:[],account_states:[],departments:[]},church:{visitors:0,membership_forms:0,followup:[],services:[],events:[]},media:{podcast_plays:0,top:[]},communication:{subscribers:0,devices:0,inbox_notices:0,read_notices:0,emails_sent:0,email_states:[],push_states:[]},library:{published:1,catalog:5,opens:3,engaged:2,downloads:1,saves:1,completions:0,page_turns:2,publications:[{id,title:'<unsafe> Sermon',author:'Pastor Test',category:'Sermon notes',state:'published',opens:3,engaged:2,downloads:1,saves:1,completions:0,page_turns:2}],daily:[{day:'2026-12-28',opens:3,engaged:2}]}};
const html=a.OasisAnalyticsAdmin.renderReport(report,new Map());for(const label of ['Digital Library','Publication performance','Reading visits ≥30 sec','Most opened ministers / authors','&lt;unsafe&gt; Sermon'])assert.ok(html.includes(label),label);assert.ok(!html.includes('<unsafe>'));
console.log('Reader controls, anonymous event payloads, privacy choices, publication rankings and analytics report: passed');
