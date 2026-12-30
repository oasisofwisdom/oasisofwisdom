import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const window={OasisAPI:{}};vm.runInNewContext(read('assets/sms-centre.js'),{window,Intl});
const {meter,can,plain}=window.OasisSMS;
for(const [message,unicode,pages,units] of [
 ['a'.repeat(160),false,1,160],['a'.repeat(161),false,2,161],['a'.repeat(306),false,2,306],['a'.repeat(307),false,3,307],['^'.repeat(81),false,2,162],['😀'.repeat(35),true,1,70],['😀'.repeat(36),true,2,72],['😀'.repeat(67),true,3,134]
]){const m=meter(message,unicode);assert.equal(m.pages,pages);assert.equal(m.units,units);assert.equal(m.valid,true)}
assert.equal(meter('😀').valid,false);
assert.equal(meter('').valid,false);
assert.equal(plain('It’s a blessing — amen!'),'It\'s a blessing - amen!');
assert.equal(can('owner'),true);assert.equal(can('graphics'),false);assert.equal(can('usher'),false);
assert.match(read('admin/index.html'),/sms-centre\.js\?v=20261230sms2/);
for(const [file,pattern] of [['admin.js',/data-reply="sms_dashboard"/],['admin.js',/data-profile-sms/],['celebrations.js',/data-sms-centre/],['operations-admin.js',/event-registration-sms/],['operations-admin.js',/data-follow-sms/],['operations-admin.js',/goto-sms/],['api.js',/functions\/v1\/oasis-sms/]])assert.match(read('assets/'+file),pattern);
console.log('SMS counters, role navigation and integrations passed.');
