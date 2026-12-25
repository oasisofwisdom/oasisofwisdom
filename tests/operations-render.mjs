import assert from 'node:assert/strict';import fs from 'node:fs';import vm from 'node:vm';
const load=n=>fs.readFileSync(new URL('../assets/'+n+'.js',import.meta.url),'utf8');
const seed=JSON.parse(fs.readFileSync(new URL('../db/seed.json',import.meta.url)));
function make(){const kids=new Map();return {children:kids,innerHTML:'',textContent:'',value:'',isConnected:true,hidden:false,dataset:{},classList:{add(){},toggle(){}},querySelector(s){if(!kids.has(s))kids.set(s,make());return kids.get(s)},querySelectorAll(){return[]},setAttribute(){},contains(){return true},append(){},remove(){},showModal(){},close(){},addEventListener(){}}}
const doc=make(),body=make();doc.body=body;doc.createElement=()=>make();
const userId='22222222-2222-4222-8222-222222222222',mid='11111111-1111-4111-8111-111111111111',m={id:mid,full_name:'Example Member',phone:'',email:'',details:{birthday_month_day:'01-02',student_status:'Currently studying'}},unit=seed.content.find(x=>x.kind==='ministry');
const p={id:'33333333-3333-4333-8333-333333333333',title:'Example programme',kind:'event',starts_at:'2027-01-05T09:00:00+01:00',published:true,registration_open:true,checkin_open:true,registered:0,attended:0};
const account={user_id:userId,display_name:m.full_name,email:'sample@example.invalid',member_id:mid,state:'approved',created_at:'2026-12-23T09:00:00Z'};
const sample={role:'owner',programmes:[p],accounts:[account],profile_changes:[],templates:[],unit_leaders:[{unit_slug:unit.slug,user_id:userId,display_name:m.full_name}],staff:[{id:userId,role:'owner',email:'sample@example.invalid'}]};
const home={profile:{full_name:m.full_name,birthday_month_day:'01-02'},changes:[],registrations:[],reading:[],saved:[],care:[],units:[{unit_slug:unit.slug,title:unit.title,status:'active'}],leader_units:[{slug:unit.slug,title:unit.title}],bbc:[]};
const outputs={staff_home:sample,members_brief:[{id:mid,full_name:m.full_name}],participants:[],followups:[],care_list:[],prayer_tracker:[],unit_roster:[],account:{account,email:account.email},portal_home:home,portal_programmes:[p],audit:[],recovery:[],inbox:{unread:0,items:[],preferences:{programmes:false,birthdays:false,bbc:false}},unit_dashboard:{can_manage:true,events:[],announcements:[]},security_status:{staff:1,enrolled:0,current_enrolled:false,require_mfa:false},email_status:{enabled:false,counts:{},today:0,month:0,recent:[]},report:{programmes:[],membership:null}};
let assignments=[];const api={rpc:async(name,args)=>name==='bbc_access'?assignments:outputs[args.action]??{ok:true},loadContent:async()=>({items:seed.content}),configured:true,hasSession:()=>true,needsMfa:async()=>false};
const c=vm.createContext({TextEncoder,TextDecoder,document:doc,location:{origin:'https://www.oowbc.com.ng',hash:'',pathname:'/member/',search:''},history:{replaceState(){}},URL,URLSearchParams,Date,Intl,console,JSON,Math,OasisAPI:api,OASIS_CONFIG:{siteUrl:'https://www.oowbc.com.ng'},OASIS_SEED:seed.content,localStorage:{getItem(){return null},setItem(){}},setTimeout(){},navigator:{}});
c.window=c;for(const s of ['birthday','bible-data','bible','operations-ui','member-picker','backup-crypto','connect-tools','operations-admin','member-portal'])vm.runInContext(load(s),c,{filename:s+'.js'});
const tick=()=>new Promise(r=>setImmediate(r));await tick();await tick();
const root=doc.querySelector('#portal'),portalPane=root.querySelector('#portal-pane'),staffEl=make(),staffArea=staffEl.querySelector('[data-ops-area]');
const press=(el,dataset)=>el.onclick({target:{closest(){return {dataset,disabled:false}}}});
c.OasisOpsAdmin.show({el:staffEl,role:'owner',cache:{members:[m]},demo:false,onGoto(){}});await tick();await tick();
assert(staffArea.innerHTML.includes('Quick actions'));
for(const [pane,label] of [['events','Example programme'],['followups','First-timer follow-up'],['directory','Membership insights'],['reports','Leadership reports'],['accounts','My Oasis account approvals'],['units','Department membership'],['care','Pastoral care'],['comms','Communication centre'],['security','Account security &amp; private recovery']]){
 await press(staffEl,{pane});await tick();assert(staffArea.innerHTML.includes(label)||staffArea.innerHTML.includes(label.replace('&amp;','&')),pane+' not rendered');
}
assert(root.innerHTML.includes('Welcome, Example.'));
assert(!root.innerHTML.includes('data-pane="bbc"'),'Uninvited BBC navigation must be absent');
for(const [pane,label] of [['notifications','My notifications'],['profile','My profile'],['events','Example programme'],['word','Bible in a year'],['units','My departments'],['care','Prayer &amp; pastoral care'],['security','Account security']]){
 await press(root,{pane});await tick();assert(portalPane.innerHTML.includes(label)||portalPane.innerHTML.includes(label.replace('&amp;','&')),pane+' not rendered');
}
assert(!portalPane.innerHTML.includes('undefined'));
assignments=[{exam_id:'exam',title:'Fictional BBC exam',published:false,opens_at:'2027-04-30',closes_at:'2027-05-01'}];
await press(root,{op:'reload'});await tick();await tick();
assert(root.innerHTML.includes('data-pane="bbc"'),'Invited account missing BBC navigation');
await press(root,{pane:'bbc'});await tick();assert(portalPane.innerHTML.includes('Fictional BBC exam'));
const sql=fs.readFileSync(new URL('../db/operations.sql',import.meta.url),'utf8'),hard=fs.readFileSync(new URL('../db/operations-hardening.sql',import.meta.url),'utf8');
assert(sql.includes("revoke all on function public.oasis_operations(text,jsonb) from public,anon,authenticated")&&sql.includes("grant execute on function public.oasis_operations(text,jsonb) to authenticated"));
for(const key of ['mfa_ok','reading_import','staff_guest','prayer_tracker','approved_fields','unit_leader','ops_recovery','No direct client access'])assert(hard.includes(key),key);
assert(!fs.readFileSync(new URL('../sw.js',import.meta.url),'utf8').includes("'member/index.html'"));
console.log('Staff and member portal render tests passed; private RPC and cache boundaries verified.');
