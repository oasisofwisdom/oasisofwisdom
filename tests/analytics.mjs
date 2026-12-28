import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const tracker=read('assets/analytics-tracker.js');
function fixture({path='/media/',page='media',consent=null,basic=null,search='',hash='',dnt=false,gpc=false,referrer='https://www.google.com/search?q=private'}={}){
 const calls=[],saved=new Map(),button={hidden:true};if(consent!==null)saved.set('oasis-analytics',consent?'yes':'no');if(basic!==null)saved.set('oasis-basic-analytics',basic?'yes':'no');
 const context=vm.createContext({URL,Date,JSON,Set,RegExp,location:{pathname:path,hostname:'www.oowbc.com.ng',search,hash,reload(){}},document:{body:{dataset:{page}},referrer,visibilityState:'visible',querySelector:()=>button},navigator:{userAgent:'iPhone Mobile',doNotTrack:dnt?'1':'0',globalPrivacyControl:gpc},localStorage:{getItem:k=>saved.get(k)??null,setItem:(k,v)=>saved.set(k,v),removeItem:k=>saved.delete(k)},crypto:{randomUUID:()=> '99999999-9999-4999-8999-999999999999'},OasisAPI:{configured:true,rpc:(name,data,auth)=>{calls.push({name,data,auth});return Promise.resolve(true)}}});
 context.window=context;vm.runInContext(tracker,context);return {calls,saved,button,context};
}
const f=fixture();assert.equal(f.calls.length,1);assert.equal(f.calls[0].name,'oasis_analytics_count');assert.equal(f.calls[0].data.p_kind,'page_view');assert.equal(f.calls[0].data.p_source,'google');assert.equal(f.calls[0].data.p_device,'mobile');assert(!JSON.stringify(f.calls).includes('private'));assert.equal(f.calls[0].auth,undefined);assert(!('p_browser' in f.calls[0].data));assert(!f.saved.has('oasis-analytics-browser-v1'));
f.context.OasisAnalytics.record('page_view');assert.equal(f.calls.length,1);
f.context.OasisAnalytics.record('video_open','UZ0DXDjORMw');assert.equal(f.calls.length,2);
f.context.OasisAnalytics.record('podcast_play','https://example.com/private');assert.equal(f.calls.length,2);
f.context.OasisAnalytics.record('podcast_play','99999999-9999-4999-8999-999999999999');assert.equal(f.calls.length,3);
f.context.OasisAnalytics.bindBasic(f.button);assert.equal(f.button.hidden,true);assert.equal(f.button.onclick,null);const previouslyOff=fixture({basic:false});previouslyOff.context.OasisAnalytics.bindBasic(previouslyOff.button);assert.equal(previouslyOff.button.hidden,false);assert.equal(previouslyOff.button.textContent,'Restore anonymous measurement on this browser');previouslyOff.button.onclick();assert(!previouslyOff.saved.has('oasis-basic-analytics'));previouslyOff.context.OasisAnalytics.record('video_open','UZ0DXDjORMw');assert.equal(previouslyOff.calls.length,1);for(const args of [{basic:false,dnt:true},{basic:false,gpc:true}]){const p=fixture(args);p.context.OasisAnalytics.bindBasic(p.button);assert.equal(p.button.hidden,true);assert.equal(p.button.onclick,null)}
// The former optional preference must not block anonymous counts, nor create a browser identifier.
for(const consent of [true,false]){const p=fixture({consent});assert.equal(p.calls[0].name,'oasis_analytics_count');assert(!('p_browser' in p.calls[0].data));assert(!p.saved.has('oasis-analytics-browser-v1'));assert.equal(p.context.OasisAnalytics.status().reason,'active')}
for(const args of [{basic:false},{consent:true,basic:false},{consent:false,basic:false},{page:'member',path:'/member-update/'},{page:'form',path:'/form/'},{path:'/admin/'},{search:'?token=private'},{hash:'#access_token=private'},{dnt:true},{gpc:true},{page:'privacy',path:'/privacy/'}]){const p=fixture(args);p.context.OasisAnalytics.record('video_open','UZ0DXDjORMw');assert.equal(p.calls.length,0,JSON.stringify(args))}
const memberMedia=fixture({path:'/member/media/',consent:true});assert.equal(memberMedia.calls.length,0);memberMedia.context.OasisAnalytics.record('page_view');assert.equal(memberMedia.calls.length,0);memberMedia.context.OasisAnalytics.record('video_open','UZ0DXDjORMw');assert.equal(memberMedia.calls[0].name,'oasis_analytics_count');assert.equal(memberMedia.calls[0].data.p_page,'media');assert.equal(memberMedia.calls[0].data.p_source,'direct');assert(!('p_browser' in memberMedia.calls[0].data));assert.equal(memberMedia.calls[0].auth,undefined);assert.equal(fixture({consent:false,basic:true}).calls[0].name,'oasis_analytics_count');
assert.equal(fixture({path:'/programs/',page:'calendar'}).calls[0].data.p_page,'programs');
const context=vm.createContext({Intl,Date,Map,Set,Math,Number,String,JSON});context.window=context;vm.runInContext(read('assets/analytics-admin.js'),context);
const data={from:'2026-12-01',to:'2026-12-28',website:{views:2,browsers:1,anonymous_views:1,opt_in_views:1,previous_views:0,daily:[{day:'2026-12-28',views:2,browsers:1}],pages:[{label:'home',total:2}],devices:[],sources:[]},membership:{members:121,accounts:13,verified_accounts:13,linked:10,missing_contact:0,missing_gender:5,new_accounts:6,growth:[],gender:[],groups:[],account_states:[],departments:[]},church:{visitors:1,membership_forms:2,followup:[],services:[],events:[{day:'2026-12-26',label:'<script>bad</script>',registered:3,attended:2,complete:true}]},media:{podcast_plays:2,video_opens:3,live_opens:1,top:[]},communication:{subscribers:8,devices:9,inbox_notices:4,read_notices:2,emails_sent:1,email_states:[],push_states:[]}};
const html=context.OasisAnalyticsAdmin.renderReport(data,new Map());for(const section of ['Website engagement','Membership & My Oasis','Church activity','Media performance','Communication'])assert(html.includes(section));assert(html.includes('&lt;script&gt;bad&lt;/script&gt;'));assert(!html.includes('<script>bad'));assert(!html.includes('undefined'));assert(html.includes('View data table'));
const el={textContent:''};context.OasisAnalyticsAdmin.mount(el,{role:'membership'});assert(el.textContent.includes('full access'));context.OasisAnalyticsAdmin.mount(el,{role:'owner',demo:true});assert(el.textContent.includes('full access'));
const admin=read('assets/admin.js'),sql=read('supabase/migrations/20261228032838_oasis_analytics_dashboard.sql'),adminPage=read('admin/index.html');assert(admin.includes("['analytics','Analytics',role==='owner'&&!demo]"));assert(admin.includes('OasisAnalyticsAdmin.mount'));assert(adminPage.includes('analytics-admin.js'));assert(adminPage.includes('analytics-admin.css'));assert(sql.includes("oasis_private.my_role() is distinct from 'owner'"));assert(sql.includes('enable row level security'));assert(sql.includes('revoke all on oasis_private.analytics_events'));assert(sql.includes('cron.schedule'));const basicSql=read('supabase/migrations/20261228034039_oasis_default_anonymous_analytics.sql');assert(basicSql.includes('analytics_daily_counts enable row level security'));assert(basicSql.includes('revoke all on oasis_private.analytics_daily_counts'));assert(basicSql.includes("oasis_private.my_role() is distinct from 'owner'"));assert(basicSql.includes('null::uuid as browser'));
for(const p of ['index.html','media/index.html','member/media/index.html','watch-live/index.html','radio-player/index.html','privacy/index.html'])assert(read(p).includes('analytics-tracker.js'),p);
for(const p of ['admin/index.html','member/index.html','first-timer/index.html','member-update/index.html','form/index.html','bbc/index.html'])assert(!read(p).includes('analytics-tracker.js'),p);
assert(!read('assets/site.js').includes('googletagmanager.com/gtag/js'));
for(const p of ['index.html','media/index.html','member/media/index.html','radio-player/index.html'])assert(!read(p).includes('Allow optional analytics'),p);
assert(!html.includes('Opt-in browsers'));
console.log('Analytics: default anonymous counts independent of legacy consent, private routes, safe payload, explicit disable-all, privacy signals, media, owner guard, safe rendering and integration passed.');

const wire=[],events={},storage=new Map([['oasis-analytics','no'],['oasis-analytics-browser-v1','old-id']]);
const real=vm.createContext({URL,Date,JSON,Set,RegExp,location:{pathname:'/about/',hostname:'www.oowbc.com.ng',search:'',hash:''},document:{body:{dataset:{page:'about'}},referrer:'https://www.oowbc.com.ng/',visibilityState:'visible'},navigator:{userAgent:'Android Mobile',doNotTrack:'0',onLine:true},localStorage:{getItem:k=>storage.get(k)??null,removeItem:k=>storage.delete(k)},OASIS_CONFIG:{supabaseUrl:'https://example.supabase.co',supabaseAnonKey:'sb_publishable_TEST'},addEventListener:(k,fn)=>{events[k]=fn},fetch:async(url,opt)=>{wire.push({url,opt});return {ok:true,json:async()=>true}}});
real.window=real;vm.runInContext(tracker,real);
assert.equal(wire.length,1);assert(wire[0].url.endsWith('/rpc/oasis_analytics_count'));assert.equal(wire[0].opt.keepalive,true);assert.equal(wire[0].opt.credentials,'omit');assert.equal(wire[0].opt.referrerPolicy,'no-referrer');assert(!wire[0].opt.headers.Authorization);assert(!wire[0].opt.body.includes('old-id'));assert(!storage.has('oasis-analytics-browser-v1'));assert.equal(JSON.parse(wire[0].opt.body).p_page,'about');events.pageshow({persisted:false});assert.equal(wire.length,1);events.pageshow({persisted:true});assert.equal(wire.length,2);await new Promise(r=>setImmediate(r));assert.equal(real.OasisAnalytics.status().delivery,'recorded');
real.navigator.onLine=false;real.OasisAnalytics.record('page_view');assert.equal(wire.length,2);
events.pageshow({persisted:true});assert.equal(wire.length,2);assert.equal(real.OasisAnalytics.status().delivery,'offline');real.navigator.onLine=true;events.online();await new Promise(r=>setImmediate(r));assert.equal(wire.length,3);
console.log('Anonymous keepalive delivery, restored page visits, offline deferral and legacy preference regression passed.');

// Report polling is visible-only, stops when the workspace is replaced, and does not apply unsaved dates.
const fields=new Map();const node=()=>({value:'',innerHTML:'',textContent:'',isConnected:true,disabled:false,querySelectorAll:()=>[]});
const reportEl={...node(),querySelector(k){if(!fields.has(k))fields.set(k,node());return fields.get(k);}};
let poll,stopped=false,reads=0,fail=false;
const polling=vm.createContext({Intl,Date,Map,Set,Math,Number,String,JSON,document:{visibilityState:'visible'},setInterval:(fn,ms)=>{assert.equal(ms,15000);poll=fn;return 1},clearInterval:()=>{stopped=true},fetch:async()=>({ok:true,json:async()=>({})}),OasisAPI:{rpc:async(_n,_p,auth)=>{assert.equal(auth,true);reads++;if(fail)throw Error('offline');return data}}});
polling.window=polling;vm.runInContext(read('assets/analytics-admin.js'),polling);polling.OasisAnalyticsAdmin.mount(reportEl,{role:'owner'});
// A real select receives its selected default from HTML; fake elements need it explicitly.
fields.get('[data-analytics-period]').value='30';fields.get('[data-analytics-period]').onchange();
await new Promise(r=>setImmediate(r));const initial=reads;
poll();await new Promise(r=>setImmediate(r));assert.equal(reads,initial+1);
assert(fields.get('[data-analytics-status]').textContent.includes('Automatically refreshes'));
polling.document.visibilityState='hidden';poll();assert.equal(reads,initial+1);
polling.document.visibilityState='visible';fail=true;poll();await new Promise(r=>setImmediate(r));
assert(fields.get('[data-analytics-status]').textContent.includes('last successful report'));assert(fields.get('[data-analytics-report]').innerHTML.includes('Website engagement'));
fields.get('[data-analytics-from]').onchange();poll();assert.equal(reads,initial+2);
reportEl.isConnected=false;poll();assert(stopped);
console.log('Analytics polling, retained last successful report, unsaved date handling and cleanup passed.');

// An administrator can restore an earlier explicit site preference without navigating away.
const priorOff=new Map([['oasis-basic-analytics','no']]), restoreNodes=new Map();
const restoreEl={...node(),querySelector(k){if(!restoreNodes.has(k))restoreNodes.set(k,node());return restoreNodes.get(k)}};
const restoreContext=vm.createContext({Intl,Date,Map,Set,Math,Number,String,JSON,document:{visibilityState:'visible'},navigator:{doNotTrack:'0',globalPrivacyControl:false},localStorage:{getItem:k=>priorOff.get(k)??null,removeItem:k=>priorOff.delete(k)},setInterval:()=>1,clearInterval(){},fetch:async()=>({ok:true,json:async()=>({})}),OasisAPI:{rpc:async()=>data}});
restoreContext.window=restoreContext;vm.runInContext(read('assets/analytics-admin.js'),restoreContext);restoreContext.OasisAnalyticsAdmin.mount(restoreEl,{role:'owner'});
assert(restoreNodes.get('[data-analytics-browser-notice]').innerHTML.includes('Restore measurement on this browser'));restoreNodes.get('[data-analytics-restore]').onclick();assert(!priorOff.has('oasis-basic-analytics'));assert(restoreNodes.get('[data-analytics-browser-notice]').textContent.includes('has been restored'));
console.log('Admin-only self-test preference restoration passed.');

// A listening session may move to another public page; page counts follow the route,
// while the new podcast start is attributed to Media Centre rather than the current page.
const soft=fixture();
soft.context.location.pathname='/about/';soft.context.document.body.dataset.page='about';soft.context.OasisAnalytics.onNavigate();
assert.equal(soft.calls.at(-1).data.p_page,'about');assert.equal(soft.calls.at(-1).data.p_source,'internal');
soft.context.OasisAnalytics.record('podcast_play','99999999-9999-4999-8999-999999999999','media');
assert.equal(soft.calls.at(-1).data.p_page,'media');
soft.context.location.pathname='/member/';soft.context.document.body.dataset.page='member';soft.context.OasisAnalytics.onNavigate();
assert.equal(soft.calls.length,3);soft.context.OasisAnalytics.record('podcast_play','99999999-9999-4999-8999-999999999999','media');assert.equal(soft.calls.length,3);
console.log('Soft navigation counts and persistent player media attribution passed.');
const mediaFixture=fixture({page:'media',path:'/media/'});
mediaFixture.context.OasisAnalytics.record('video_play','UZ0DXDjORMw','media');mediaFixture.context.OasisAnalytics.record('live_play','UZ0DXDjORMx','media');
assert.equal(mediaFixture.calls.at(-2).data.p_kind,'video_play');assert.equal(mediaFixture.calls.at(-1).data.p_kind,'live_play');
const mediaRows={...data,media:{...data.media,podcast_plays:9,video_plays:3,live_plays:1,video_opens:8,live_opens:2,recordings:[{item:'99999999-9999-4999-8999-999999999999',podcast_plays:9,video_plays:0,video_opens:0,live_plays:0,live_opens:0},{item:'UZ0DXDjORMw',podcast_plays:0,video_plays:3,video_opens:8,live_plays:1,live_opens:2}]}};
const mediaHTML=context.OasisAnalyticsAdmin.renderReport(mediaRows,new Map([['99999999-9999-4999-8999-999999999999','New podcast title'],['UZ0DXDjORMw','New video title']]));
assert(mediaHTML.includes('New podcast title'));assert(mediaHTML.includes('New video title'));assert(mediaHTML.includes('Video / live player opens'));assert(mediaHTML.includes('Video plays'));assert(mediaHTML.includes('Livestream plays'));
console.log('Media analytics renders named individual recordings, confirmed video/live starts, and separate opens.');

const aID='99999999-9999-4999-8999-999999999999',vID='UZ0DXDjORMw';
const catalogue=new Map([[aID,{title:'Same sermon | Rev. BOB Fawenu',date:'2026-12-25',youtubeId:vID}],[vID,{title:'Same sermon | Rev. BOB Fawenu',date:'2026-12-25'}]]);
const perf=context.OasisAnalyticsAdmin.mediaGroups(mediaRows.media,new Map(),catalogue);
assert.equal(perf.length,1);assert.equal(perf[0].podcast_plays,9);assert.equal(perf[0].video_plays,3);assert.equal(perf[0].live_plays,1);assert.equal(perf[0].video_opens,8);assert.equal(perf[0].items.length,2);
const ambiguous=new Map([[aID,{title:'Same sermon'}],['88888888-8888-4888-8888-888888888888',{title:'Same sermon'}],[vID,{title:'Same sermon'}]]);
assert.equal(context.OasisAnalyticsAdmin.mediaGroups(mediaRows.media,new Map(),ambiguous).length,2);
const updatedMedia={...mediaRows,media:{...mediaRows.media,new_metrics_from:'2026-12-28',downloads:3,saves:5,audio_seconds:120,audio_samples:2,video_seconds:90,video_samples:3,daily:[{day:'2026-12-28',podcast_plays:9,video_plays:3,live_plays:1}]}};
const perfHTML=context.OasisAnalyticsAdmin.renderReport(updatedMedia,new Map(),catalogue,{query:'Same',format:'all',sort:'plays',trend:'week',page:0,selected:aID});
for(const label of ['Sermon performance','Same sermon','Audio downloads','Saved to My Oasis','Avg listening segment','1m 0s','30s','Minister engagement','Listening &amp; viewing trends','Sermon report','View trend data'])assert(perfHTML.includes(label)||perfHTML.includes(label.replace('&amp;','&')),label);
assert(perfHTML.indexOf('Media performance')<perfHTML.indexOf('Membership & My Oasis'));
assert.equal(context.OasisAnalyticsAdmin.durationAverage(120,0),'—');
console.log('Combined sermon performance, safe catalogue pairing, media trend data, measured averages, and detail report passed.');
