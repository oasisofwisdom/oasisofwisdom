// Local browser integration test. All API responses are synthetic; never contact the live database.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import {createRequire} from 'node:module';
const {chromium}=createRequire(import.meta.url)('playwright');
const root=path.resolve(path.dirname(new URL(import.meta.url).pathname),'..');
const seed=JSON.parse(fs.readFileSync(path.join(root,'db/seed.json'),'utf8'));
const member={id:'11111111-1111-4111-8111-111111111111',full_name:'Synthetic Member',phone:'07000000001',email:'sample@example.invalid',details:{birthday_month_day:'01-02',student_status:'Currently studying',school:'Example school'}};
const account={user_id:'22222222-2222-4222-8222-222222222222',display_name:'Synthetic Member',call_phone:'07000000001',member_id:member.id,state:'approved',contact_opt_in:false,email:'sample@example.invalid',created_at:'2026-12-23T09:00:00Z'};
const programme={id:'33333333-3333-4333-8333-333333333333',title:'Synthetic Programme',kind:'service',starts_at:'2027-01-05T09:00:00+01:00',description:'Sample service',published:true,registration_open:true,checkin_open:true,attendance_complete:false,archived:false,fee_copy:'',checkin_code:'44444444-4444-4444-8444-444444444444',registered:0,attended:0};
const unit=seed.content.find(x=>x.kind==='ministry');const syntheticVisitor={id:'55555555-5555-4555-8555-555555555555',name:'Synthetic Visitor',phone:'07000000002',permission:'Yes',stage:'new',created_at:'2026-12-23T09:00:00Z'};
const sampleChange={id:'66666666-6666-4666-8666-666666666666',full_name:member.full_name,member_id:member.id,data:{birthday_month_day:'02-28'},state:'pending',created_at:'2026-12-23T09:00:00Z'};
const sampleCare={id:'77777777-7777-4777-8777-777777777777',display_name:member.full_name,category:'counselling',request:'Synthetic request',status:'new',created_at:'2026-12-23T09:00:00Z'};
const rows=seed.content.map(({kind,slug,title,description,published,...payload})=>({kind,slug,title,description,published:published!==false,payload}));
const profile={full_name:member.full_name,phone:member.phone,email:member.email,birthday_month_day:'01-02',school:'Example school'};
let reading=[],registrations=[],saved=[],actions=[];
const server=http.createServer((req,res)=>{const url=new URL(req.url,'http://localhost'),filepath=path.join(root,decodeURIComponent(url.pathname).replace(/^\//,''));let file=filepath;try{if(fs.statSync(file).isDirectory())file=path.join(file,'index.html');const b=fs.readFileSync(file);const ext=path.extname(file);res.setHeader('Content-Type',({'.html':'text/html','.js':'application/javascript','.css':'text/css','.json':'application/json','.png':'image/png','.webp':'image/webp','.jpg':'image/jpeg'})[ext]||'application/octet-stream');res.end(b)}catch{res.statusCode=404;res.end('Not found')}});
await new Promise(r=>server.listen(0,'127.0.0.1',r));const base='http://127.0.0.1:'+server.address().port;
const b=await chromium.launch({headless:true,executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',args:['--no-sandbox']});
const ctx=await b.newContext({viewport:{width:1440,height:900},serviceWorkers:'block'});const pg=await ctx.newPage();const errors=[];
pg.on('pageerror',e=>errors.push(e.message));
const jwt='a.'+Buffer.from(JSON.stringify({aal:'aal1'})).toString('base64url')+'.b';
await ctx.route('**/*',async route=>{const req=route.request(),url=new URL(req.url());if(url.origin===base)return route.continue();if(!url.hostname.endsWith('.supabase.co'))return route.abort();if(req.method()==='OPTIONS')return route.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'*'}});let payload={};try{payload=req.postDataJSON()||{}}catch{}let out=[];const sub=url.pathname.split('/').pop();
 if(url.pathname.includes('/auth/v1/token'))out={access_token:jwt,refresh_token:'fake',expires_at:Math.floor(Date.now()/1000)+3600,user:{id:account.user_id,email:account.email}};
 else if(sub==='user')out={id:account.user_id,email:account.email,factors:[]};
 else if(sub==='my_role')out='owner';else if(sub==='content')out=rows;else if(sub==='forms')out=seed.forms;
 else if(sub==='members')out=[member];else if(sub==='submissions'||sub==='exams')out=[];
 else if(sub==='oasis_pending_reviews')out={accounts:1,profile_changes:1};
 else if(sub==='oasis_connect'){
  const o={inbox:{unread:0,items:[],preferences:{programmes:false,birthdays:false,bbc:false}},unit_dashboard:{can_manage:true,events:[],announcements:[]},security_status:{staff:1,enrolled:0,current_enrolled:false,require_mfa:false},email_status:{enabled:false,counts:{},today:0,month:0,recent:[]},report:{programmes:[],membership:null}};out=o[payload.action]||{ok:true};
 }else if(sub==='oasis_push')out={public_key:null,enabled:false};
 else if(sub==='oasis_operations'){
  const a=payload.action,p=payload.payload||{};actions.push(a);
  switch(a){
   case 'staff_home':out={role:'owner',programmes:[programme],accounts:[account],profile_changes:[sampleChange],templates:[],unit_leaders:[{unit_slug:unit.slug,user_id:account.user_id,display_name:account.display_name}],staff:[{id:account.user_id,email:account.email,role:'owner'}]};break;
   case 'members_brief':out=[{id:member.id,full_name:member.full_name}];break;
   case 'participants':out=registrations;break;
   case 'followups':out=[syntheticVisitor];break;case 'care_list':out=[sampleCare];break;
   case 'prayer_tracker':out=[{id:'88888888-8888-4888-8888-888888888888',name:'Synthetic prayer',state:'received',created_at:sampleCare.created_at}];break;
   case 'unit_roster':out=[{member_id:member.id,full_name:member.full_name,status:'active',role_label:'Member'}];break;
   case 'absence_report':out={sessions:0,not_recorded:[]};break;
   case 'audit':out=[{object_type:'members',action:'UPDATE',occurred_at:sampleCare.created_at,actor:'sample@example.invalid',row_key:member.id}];break;
   case 'recovery':out=[];break;
   case 'account':out={account,email:account.email,staff_role:null};break;
   case 'portal_home':out={profile,changes:[],registrations,reading,saved,care:[{category:'counselling',status:'new',created_at:sampleCare.created_at}],units:[{unit_slug:unit.slug,title:unit.title,role_label:'Member',status:'active'}],leader_units:[{slug:unit.slug,title:unit.title}],bbc:[]};break;
   case 'portal_programmes':out=[programme];break;
   case 'register':registrations=[{id:'99999999-9999-4999-8999-999999999999',title:programme.title,programme_id:programme.id,starts_at:programme.starts_at,display_name:member.full_name,pass_code:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',payment_status:'not required',attended_at:null,certificate:false,feedback:''}];out={registered:true,title:programme.title};break;
   case 'reading':reading.push(p.year+':'+p.day);out={ok:true};break;
   case 'save_sermon':saved.push({id:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',title:p.title,url:p.url});out={ok:true};break;
   default:out={ok:true};
  }
 }
 return route.fulfill({status:200,contentType:'application/json',headers:{'access-control-allow-origin':'*'},body:JSON.stringify(out)});
});
try{
 await pg.goto(base+'/admin/');await pg.locator('#admin-email').fill('sample@example.invalid');await pg.locator('#admin-password').fill('syntheticPassword');await pg.locator('#login button[type=submit]').click();await pg.locator('[data-tab=operations]').click();await pg.getByRole('heading',{name:'Quick actions'}).waitFor();
 await pg.locator('[data-pane=events]').click();await pg.getByRole('heading',{name:'Synthetic Programme'}).waitFor();await pg.locator('[data-op=programme-open]').click();await pg.locator('[data-op=attendance-qr]').click();assert.equal(await pg.locator('dialog canvas').count(),1);await pg.locator('[data-close-dialog]').click();
 await pg.locator('[data-pane=followups]').click();await pg.getByText('Synthetic Visitor',{exact:true}).waitFor();await pg.locator('[data-op=follow-edit]').click();await pg.locator('dialog [name=state]').selectOption('contacted');await pg.locator('dialog button[type=submit]').click();await pg.locator('dialog').waitFor({state:'hidden'});
 await pg.locator('[data-pane=directory]').click();await pg.getByRole('heading',{name:'Membership insights'}).waitFor();assert(await pg.getByText('2 January',{exact:true}).count());
 await pg.locator('[data-pane=accounts]').click();await pg.locator('[data-op=profile-review]').click();assert(await pg.locator('dialog input[name=approved_field]').count());await pg.locator('[data-close-dialog]').click();
 await pg.locator('[data-pane=units]').click();await pg.getByText('Synthetic Member',{exact:true}).first().waitFor();
 await pg.locator('[data-pane=care]').click();await pg.getByRole('heading',{name:'Pastoral care & appointments'}).waitFor();await pg.locator('[data-op=prayer-track]').click();await pg.locator('[data-close-dialog]').click();
 await pg.locator('[data-pane=comms]').click();await pg.getByRole('heading',{name:'Communication centre'}).waitFor();
 await pg.locator('[data-pane=security]').click();await pg.locator('[data-op=audit]').click();await pg.getByRole('heading',{name:'Latest activity'}).waitFor();
 await pg.goBack();await pg.getByRole('heading',{name:'Overview',exact:true}).waitFor();
 // A separate member session must sign in without consuming the admin credentials.
 await pg.goto(base+'/member/');await pg.locator('input[name=email]').fill('sample@example.invalid');await pg.locator('input[name=password]').fill('syntheticPassword');await pg.getByRole('button',{name:'Sign in',exact:true}).click();await pg.getByRole('heading',{name:'Welcome, Synthetic.'}).waitFor();
 await pg.locator('[data-pane=events]').click();await pg.getByRole('heading',{name:programme.title}).waitFor();pg.once('dialog',dialog=>dialog.accept());await pg.locator('[data-op=register]').click();await pg.locator('[data-op=pass]').waitFor();await pg.locator('[data-op=pass]').click();assert.equal(await pg.locator('dialog canvas').count(),1);await pg.locator('[data-close-dialog]').click();
 await pg.locator('[data-pane=profile]').click();await pg.locator('[data-op=edit-profile]').click();assert.equal(await pg.locator('dialog [data-birthday-field]').count(),1);await pg.locator('[data-close-dialog]').click();
 await pg.locator('[data-pane=word]').click();await pg.locator('[data-op=reading-toggle]').click();await pg.getByText('1 of 365 days completed',{exact:false}).waitFor();await pg.locator('[data-op=save-sermon]').click();await pg.locator('dialog [name=title]').fill('Synthetic sermon');await pg.locator('dialog [name=url]').fill('https://example.invalid/sermon');await pg.locator('dialog button[type=submit]').click();await pg.getByText('Synthetic sermon',{exact:true}).waitFor();
 await pg.locator('[data-pane=units]').click();await pg.locator('[data-op=unit-edit]').waitFor();await pg.locator('[data-pane=care]').click();await pg.locator('[data-op=care-request]').click();await pg.locator('[data-close-dialog]').click();await pg.locator('[data-pane=bbc]').click();await pg.locator('#portal-quiz').waitFor();
 await pg.setViewportSize({width:390,height:844});await pg.locator('[data-pane=overview]').click();assert(await pg.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'Member portal overflows on mobile');
 await pg.goto(base+'/admin/#operations');await pg.getByRole('heading',{name:'Church Operations'}).waitFor();await pg.locator('[data-pane=directory]').click();await pg.getByRole('heading',{name:'Membership insights'}).waitFor();assert(await pg.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'Staff workspace overflows on mobile');
 await pg.goto(base+'/index.html');await pg.locator('#menu').click();assert(await pg.getByRole('link',{name:'My Oasis',exact:true}).first().isVisible());assert(await pg.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'Public home overflows on mobile');
 assert.deepEqual(errors,[]);assert(actions.includes('followup_save')&&actions.includes('reading')&&actions.includes('register')&&actions.includes('save_sermon'));
 console.log('Operations browser integration passed: admin tabs, Back, QR, follow-up, approvals, units, private care, member sign-in, programme registration, reading, saved sermons and mobile widths.');
}finally{await ctx.close();await b.close();server.close()}
