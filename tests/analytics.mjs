import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const tracker=read('assets/analytics-tracker.js');
function fixture({path='/media/',page='media',consent=true,search='',hash='',dnt=false,referrer='https://www.google.com/search?q=private'}={}){
 const calls=[],saved=new Map(consent?[['oasis-analytics','yes']]:[]),button={hidden:true};
 const context=vm.createContext({URL,Date,JSON,Set,RegExp,location:{pathname:path,hostname:'www.oowbc.com.ng',search,hash,reload(){}},document:{body:{dataset:{page}},referrer,visibilityState:'visible',querySelector:()=>button},navigator:{userAgent:'iPhone Mobile',doNotTrack:dnt?'1':'0'},localStorage:{getItem:k=>saved.get(k),setItem:(k,v)=>saved.set(k,v),removeItem:k=>saved.delete(k)},crypto:{randomUUID:()=> '99999999-9999-4999-8999-999999999999'},OasisAPI:{configured:true,rpc:(name,data,auth)=>{calls.push({name,data,auth});return Promise.resolve(true)}}});
 context.window=context;vm.runInContext(tracker,context);return {calls,saved,button,context};
}
const f=fixture();assert.equal(f.calls.length,1);assert.equal(f.calls[0].data.p_kind,'page_view');assert.equal(f.calls[0].data.p_source,'google');assert.equal(f.calls[0].data.p_device,'mobile');assert(!JSON.stringify(f.calls).includes('private'));assert.equal(f.calls[0].auth,undefined);
f.context.OasisAnalytics.record('page_view');assert.equal(f.calls.length,1);
f.context.OasisAnalytics.record('video_open','UZ0DXDjORMw');assert.equal(f.calls.length,2);
f.context.OasisAnalytics.record('podcast_play','https://example.com/private');assert.equal(f.calls.length,2);
f.context.OasisAnalytics.record('podcast_play','99999999-9999-4999-8999-999999999999');assert.equal(f.calls.length,3);
f.context.OasisAnalytics.bind(f.button);f.button.onclick();assert.equal(f.saved.get('oasis-analytics'),'no');assert(!f.saved.has('oasis-analytics-browser-v1'));f.context.OasisAnalytics.record('video_open','UZ0DXDjORMw');assert.equal(f.calls.length,3);
for(const args of [{consent:false},{path:'/member/media/'},{page:'member',path:'/member-update/'},{page:'form',path:'/form/'},{path:'/admin/'},{search:'?token=private'},{hash:'#access_token=private'},{dnt:true},{page:'privacy',path:'/privacy/'}]){const p=fixture(args);p.context.OasisAnalytics.record('video_open','UZ0DXDjORMw');assert.equal(p.calls.length,0,JSON.stringify(args))}
assert.equal(fixture({path:'/programs/',page:'calendar'}).calls[0].data.p_page,'programs');
const context=vm.createContext({Intl,Date,Map,Set,Math,Number,String,JSON});context.window=context;vm.runInContext(read('assets/analytics-admin.js'),context);
const data={from:'2026-12-01',to:'2026-12-28',website:{views:2,browsers:1,previous_views:0,daily:[{day:'2026-12-28',views:2,browsers:1}],pages:[{label:'home',total:2}],devices:[],sources:[]},membership:{members:121,accounts:13,verified_accounts:13,linked:10,missing_contact:0,missing_gender:5,new_accounts:6,growth:[],gender:[],groups:[],account_states:[],departments:[]},church:{visitors:1,membership_forms:2,followup:[],services:[],events:[{day:'2026-12-26',label:'<script>bad</script>',registered:3,attended:2,complete:true}]},media:{podcast_plays:2,video_opens:3,live_opens:1,top:[]},communication:{subscribers:8,devices:9,inbox_notices:4,read_notices:2,emails_sent:1,email_states:[],push_states:[]}};
const html=context.OasisAnalyticsAdmin.renderReport(data,new Map());for(const section of ['Website engagement','Membership & My Oasis','Church activity','Media engagement','Communication'])assert(html.includes(section));assert(html.includes('&lt;script&gt;bad&lt;/script&gt;'));assert(!html.includes('<script>bad'));assert(!html.includes('undefined'));assert(html.includes('View data table'));
const el={textContent:''};context.OasisAnalyticsAdmin.mount(el,{role:'membership'});assert(el.textContent.includes('full access'));context.OasisAnalyticsAdmin.mount(el,{role:'owner',demo:true});assert(el.textContent.includes('full access'));
const admin=read('assets/admin.js'),sql=read('supabase/migrations/20261228032838_oasis_analytics_dashboard.sql'),adminPage=read('admin/index.html');assert(admin.includes("['analytics','Analytics',role==='owner'&&!demo]"));assert(admin.includes('OasisAnalyticsAdmin.mount'));assert(adminPage.includes('analytics-admin.js'));assert(adminPage.includes('analytics-admin.css'));assert(sql.includes("oasis_private.my_role() is distinct from 'owner'"));assert(sql.includes('enable row level security'));assert(sql.includes('revoke all on oasis_private.analytics_events'));assert(sql.includes('cron.schedule'));
for(const p of ['index.html','media/index.html','watch-live/index.html','radio-player/index.html','privacy/index.html'])assert(read(p).includes('analytics-tracker.js'),p);
for(const p of ['admin/index.html','member/index.html','member/media/index.html','first-timer/index.html','member-update/index.html','form/index.html','bbc/index.html'])assert(!read(p).includes('analytics-tracker.js'),p);
console.log('Analytics: consent, private routes, safe payload, opt-out, media, owner guard, safe rendering and integration passed.');
