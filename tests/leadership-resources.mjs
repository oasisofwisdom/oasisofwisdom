import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const sql=read('supabase/migrations/20261228200937_oasis_leadership_resources.sql');
assert(sql.includes("auth.jwt()->>'aal'='aal2'"));
assert(sql.includes("values('leadership-documents','leadership-documents',false"));
assert(sql.includes('as restrictive for select to authenticated'));
assert(sql.includes('z.user_id=u and not c.archived'));
assert(sql.includes('revoke all on function public.oasis_leadership_resources(text,jsonb) from public,anon,authenticated'));
const alerts=read('supabase/migrations/20261228201332_oasis_leadership_resource_alerts.sql');
assert(alerts.includes("'Private leadership update'"));
assert(!alerts.includes('new.summary')&&!alerts.includes('new.subject'));
assert(read('db/leadership-resource-backup.sql').includes("'oasis_private.leadership_document_grants'"));
for(const p of ['admin/index.html','member/index.html']){
 const h=read(p);assert(h.includes('leadership-resources.js'));assert(h.includes('noindex,nofollow'));
}
const c={window:{OasisAPI:{rpc:async()=>({eligible:true,secure:false,owner:true})},OasisOpsUI:{E:v=>String(v??'')}}};vm.createContext(c);vm.runInContext(read('assets/leadership-resources.js'),c);
const el={classList:{add(){}},isConnected:true,innerHTML:''};
c.window.OasisLeadershipResources.mount(el,{mode:'care'});await new Promise(r=>setTimeout(r,0));assert(el.innerHTML.includes('Two-step verification required'));
const c2={window:{}};vm.createContext(c2);vm.runInContext(read('assets/analytics-admin.js'),c2);
const h=c2.window.OasisAnalyticsAdmin.mediaInsights({podcast_plays:7,video_plays:3,audio_seconds:3600,audio_samples:4,video_seconds:100,video_samples:1,daily:[{day:'2026-12-27',podcast_plays:7,video_plays:3}]},[{name:'Example',speaker:'Minister',podcast_plays:7,video_plays:3,audio_seconds:3600,audio_samples:4,video_seconds:100,video_samples:1}], '2026-12-27','2026-12-28');
assert(h.includes('70.0%')&&h.includes('Sunday')&&h.includes('1h 0m')&&h.includes('Minister'));
console.log('Leadership access, private bucket, generic notice, MFA UI and media insight checks passed.');
