import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const script=fs.readFileSync(new URL('../assets/admin.js',import.meta.url),'utf8');
const staff=fs.readFileSync(new URL('../assets/staff-access.js',import.meta.url),'utf8');
const w={}; vm.runInNewContext(staff,{window:w});
const roles=w.OasisStaffAccess.roles;
for(const key of ['records','communications','library','devotional','media'])assert.ok(roles[key]);
assert.equal(Object.keys(roles).length,13);
const can=script.split('\n').find(x=>x.startsWith('const clone='));
const nav=script.split('\n').find(x=>x.startsWith('const navItems='));
for(const [role,required] of Object.entries({records:['operations','members','families','pending'],communications:['communications'],library:['digital-library'],devotional:['devotional','content'],media:['content','media-settings'],owner:['staff-access','settings','analytics','account-recovery','digital-library','media-settings','communications','devotional']})){
 const x=vm.runInNewContext(can+'\n'+script.split('\n').find(x=>x.startsWith('const canReadForm='))+'\n'+script.split('\n').find(x=>x.startsWith('const canResponses='))+'\n'+nav+'\nnavItems().filter(x=>x[2]).map(x=>x[0])',{role,demo:false});
 for(const id of required)assert.ok(x.includes(id),role+' missing '+id);
 if(role!=='owner')for(const id of ['staff-access','settings','analytics','account-recovery','documents','pastoral-care'])assert.ok(!x.includes(id),role+' incorrectly has '+id);
}
assert.match(staff,/const requiresMfa=role=>role==='owner'/);
console.log('All 13 staff roles, five scoped workspaces and owner-only MFA UI passed');
