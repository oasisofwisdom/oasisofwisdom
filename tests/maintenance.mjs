import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const size=p=>fs.statSync(new URL('../'+p,import.meta.url)).size;
const help=read('help/index.html'),sitemap=read('sitemap.xml'),site=read('assets/site.js'),sw=read('sw.js');
assert(help.includes('Oasis Help Centre')&&sitemap.includes('https://www.oowbc.com.ng/help/'));
for(const path of ['/member/','/attendance/','/reset-password/','/member-update/','/first-timer/','/resources/library/prayers/','/resources/devotionals/','/media/']){
 assert(help.includes('href="'+path+'"')&&size(path.slice(1)+'index.html')>0,path);
}
assert(site.includes("['Help Centre','help/']"));assert(read('assets/member-portal.js').includes('href="/help/"'));
for(const name of ['church-19','church-13','go-1','church-21','church-35']){
 assert(size('assets/gallery/'+name+'-640.webp')<size('assets/gallery/'+name+'.webp'),name);
}
assert(site.includes("featured&&i===0?'eager':'lazy'")&&site.includes('srcset='));
assert(sw.includes("versioned&&version===assetVersion(path)&&cache"));
assert(!sw.includes("'member/index.html'")&&!sw.includes("'admin/index.html'"));
const calls=[],exports=[],nodes=new Map();
const elem=key=>{if(!nodes.has(key))nodes.set(key,{value:key.includes('gran')?'week':'',innerHTML:'',isConnected:true});return nodes.get(key)};
const root={isConnected:true,innerHTML:'',contains:()=>true};
const row={title:'Synthetic meeting',starts_at:'2026-11-05T10:00:00+01:00',attendance_complete:true,staff_verified:4,self_reported:2,registered:6};
const report={from:'2026-11-01',to:'2026-11-30',programmes:[row],membership:{current_members:20,visitor_submissions:2,marked_returned:1,marked_closed:0,snapshots:[{day:'2026-11-01',total:18},{day:'2026-11-30',total:19}],personal_details:true,education:[{name:'Confidential example'}]}};
const U={E:String,Q:(r,k)=>elem(k),btn:()=>'',table:()=>'',stat:()=>'',field:()=>'',select:()=>'',check:()=>'',form:()=>'',modal:()=>{},bindForm:()=>{},status:()=>{},empty:()=>'',badge:()=>'',localDate:()=> '2026-12-29',date:String,download:()=>{},csv:(name,rows)=>exports.push({name,rows})};
const c=vm.createContext({window:{OasisOpsUI:U,OasisAPI:{rpc:async(n,args)=>{calls.push(args.payload);return report}}},Intl,Date,Math,JSON,console});
vm.runInContext(read('assets/connect-tools.js'),c);
c.window.OasisConnect.reports(root);await new Promise(r=>setImmediate(r));
const click=act=>root.onclick({target:{closest:()=>({dataset:{connect:act},disabled:false})}});
await click('month-previous');assert.equal(calls.at(-1).from,'2026-11-01');assert.equal(calls.at(-1).to,'2026-11-30');
await click('summary-export');assert(exports[0].name.includes('2026-11-01'));assert(!JSON.stringify(exports[0]).includes('Confidential example'));assert(exports[0].rows.some(r=>r.metric.includes('Staff-verified')&&r.value===4));
const follow=read('assets/operations-admin.js');assert(follow.includes('Due now (consent recorded)')&&follow.includes("x.permission==='Yes'")&&follow.includes('not an automatic message'));
console.log('Help links, responsive photo reductions, safe cache, prior-month dates, aggregate-only export and consented follow-up controls passed.');
