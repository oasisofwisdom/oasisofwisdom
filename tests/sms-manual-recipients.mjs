import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read=p=>fs.readFileSync(new URL('../'+p,import.meta.url),'utf8');
const window={OasisAPI:{}};vm.runInNewContext(read('assets/sms-centre.js'),{window,Intl});
const parse=window.OasisSMS.parseManualNumbers;
function check(value,numbers,invalid,duplicates){
 const result=parse(value);assert.deepEqual([...result.numbers],numbers);assert.equal(result.invalid,invalid);assert.equal(result.duplicates,duplicates);
}
check('08012345678\n+2348012345678; 07012345678, 7012345678',['2348012345678','2347012345678'],0,2);
check('08012345678 07012345678',['2348012345678','2347012345678'],0,0);
check('+234 801 234 5678\n(070) 123-45678',['2348012345678','2347012345678'],0,0);
check('08012345678\n0801234567a\n+12025550123',['2348012345678'],2,0);
check('',[],0,0);
check('080123 45678',['2348012345678'],0,0);
const ui=read('assets/sms-centre.js');
assert.match(ui,/data-manual-numbers/);assert.match(ui,/manual_consent:manualConsent.checked/);assert.match(ui,/manual_allowed===true/);assert.match(ui,/manual_roles:\[/);assert.match(ui,/manual_count/);
console.log('Manual SMS number parsing, duplicate counts, Nigerian format validation and permissions wiring passed.');
