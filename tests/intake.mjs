import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const seed=JSON.parse(read('db/seed.json'));
const liveUnits=seed.content.filter(x=>x.kind==='ministry'&&x.published!==false).map(x=>x.title).sort();
for(const slug of ['first-timer','member-update','youth-update']){
 const f=seed.forms.find(x=>x.slug===slug),fields=Object.fromEntries(f.fields.map(x=>[x.key,x]));
 for(const key of ['preferred_title','other_title','full_name','phone','whatsapp_phone','gender','marital_status','work_study_status','interested_unit','prayer_request','prayer_contact'])assert(fields[key],slug+': '+key);
 assert.deepEqual(fields.interested_unit.options.slice(0,liveUnits.length),liveUnits);
 for(const key of ['preferred_title','gender','marital_status','work_study_status','whatsapp_phone','prayer_request','prayer_contact'])assert.equal(fields[key].required,false);
 assert.equal(fields.phone.label,'Call number');
 assert.equal(fields.born_again?.required,slug==='first-timer'?false:undefined);
 if(slug!=='first-timer')for(const k of ['student_status','expected_graduation','graduation_date','relocation','relocation_date','unit'])assert(fields[k]);
}
const c=vm.createContext({window:{}});vm.runInContext(read('assets/member-review.js'),c);const M=c.window.OasisMemberReview;
const member={id:'fiction',full_name:'Sample Person',phone:'08012345678',details:{whatsapp_phone:'09012345678'}};
assert.equal(M.candidates({phone:'+2349012345678'},[member])[0].contact_match,true);
assert.equal(M.candidates({whatsapp_phone:'+2348012345678'},[member])[0].contact_match,true);
assert.equal(M.rows({whatsapp_phone:'+2349012345678'},member)[0].kind,'same');
assert.equal(M.rows({whatsapp_phone:'09012345679'},member)[0].kind,'changed');
const sql=read('db/intake-upgrade.sql'),admin=read('assets/admin.js'),site=read('assets/site.js');
for(const v of ['a_route_intake_prayer','new.data:=new.data-\'prayer_request\'-\'prayer_contact\'','new.data->\'prayer_contact\'=\'true\'::jsonb','sync_intake_ministries',"updates ? 'whatsapp_phone'"])assert(sql.includes(v),v);
for(const v of ['First-time Visitors','Prayer Requests',"demographicFilters('visitor'","demographicFilters('member'","'phone','email','prayer_request','prayer_contact'"])assert(admin.includes(v),v);
for(const v of ['Use call number','Explore ministries','Prayer and care','sent privately to the prayer team'])assert(site.includes(v),v);
console.log('Intake forms: demographics, separate call/WhatsApp contacts, live ministry list, private prayer route and admin filtering checked.');
